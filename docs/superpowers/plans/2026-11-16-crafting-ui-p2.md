# Crafting UI and Engine (P2 and P3 UI) Implementation Plan

> **For agentic workers:** Execute inline (Native). Commit steps are omitted: do not commit. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Build the crafting engine, the per-character recipe cache, the merchant buy-price cache, and the UI elements from the design: Crafting page, shopping list pane with "Search in AH", profession-indexing onboarding step, and a price-source ordering control.

**Architecture:** Pure logic in `Domain/CraftEngine.lua` and `Domain/RecipeStore.lua`, with price-cache helpers in `Domain/PriceSource.lua`. The WoW-facing reads are guarded: they check that each API exists and never assume a shape. Unknown or unsupported data is counted and shown on the page, never silently dropped. The recipe read path is unverified until `/gf probe` and an in-game check confirm the shape.

**Tech Stack:** Lua 5.1 syntax, `Tests/run.lua` with `Tests/WowMock.lua`.

**Spec:** `docs/superpowers/specs/2026-11-16-crafting-profit-design.md`

## Global Constraints

- `## Interface: 16001`. Lua 5.1 syntax only.
- No commits. Pure logic in `Domain/` makes no WoW calls and does not read `GF.Settings`.
- A missing price is never zero. An incomplete recipe is shown as incomplete and excluded from profit sorting.
- No new purchase path. "Search in AH" only starts a search.
- No price-addon adapters (TSM, Auctionator, Undermine) in this plan. Their API names could not be confirmed from documentation.
- Recipe reading uses the candidate schematic shape: `outputItemID`, `quantityMin`, `reagentSlotSchematics[i].quantityRequired`, `reagentSlotSchematics[i].reagents[1].itemID`. Unconfirmed until the in-game probe.
- Per-character data goes in `GoblinFlipCharDB` (`## SavedVariablesPerCharacter`). `GoblinFlipDB` gets additive keys only, with no schema bump.

## Review Focus

1. A recipe cycle (A needs B, B needs A) hangs or overflows the stack. Test: cycle case in Task 7 terminates and reports incomplete.
2. Owned materials are double-counted or ignored. Test: owned subtraction case in Task 7.
3. An unsupported or malformed recipe shape crashes the page or is silently dropped. Test: invalid recipe counted as skipped in Task 8; page shows the skipped count in Task 11.
4. A merchant price of 0 is treated as a real price. Test: zero rejected in Task 9.
5. A selected recipe's shopping list is shown for a different recipe after a refresh. Test: selection kept by recipe id in Task 11.

---

### Task 7: CraftEngine (pure)

**Files:**
- Create: `Domain/CraftEngine.lua`
- Modify: `GoblinFlip.toc` (add `Domain\CraftEngine.lua` after `Domain\PriceSource.lua`)
- Test: `Tests/run.lua`

**Interfaces:**
- Consumes: `GF.Domain.PriceSource.SellToAH(unitCopper, ahCutPercent)`.
- Produces:
  - `CE.BuildIndex(recipes) -> {[outputItemId] = {recipeId, ...}}`
  - `CE.Breakdown(itemId, count, ctx, path) -> {cost = copper|nil, complete = bool, buys = {[itemId] = qty}}`. Cheapest route per item: buy (`ctx.ahUnit`, else `ctx.npcBuy`) or craft (through `ctx.index`). `path` is a table of recipe ids in progress and is the cycle guard.
  - `CE.EvaluateRecipe(recipeId, ctx) -> row`, where `row = {recipeId, cost, complete, ahValue, npcValue, route, value, profit, roi, buys}`.
  - `ctx = {recipes, index, ahUnit(itemId) -> copper|nil, npcBuy(itemId) -> copper|nil, npcSell(itemId) -> copper|nil, owned(itemId) -> n, ahCutPercent}`.
- Rules: `need = max(0, count - owned(itemId))`. If `need == 0`, cost 0. Craft route: `crafts = ceil(need / outputQty)`, each reagent needs `r.count * crafts`. `ahValue = outputQty * SellToAH(ahUnit(out), cut)`. `npcValue = outputQty * npcSell(out)`. `route` is `"AH"` or `"NPC"`, whichever is larger; nil when neither exists. `profit = value - cost`. `roi = profit * 100 / cost` when cost > 0, otherwise nil.

- [ ] **Step 1: Write the failing tests** (wrap in `test("...", function() ... end)` before `no swallowed startup or UI errors`)

```lua
test("craft engine: profit, owned, craft-vs-buy, cycle, missing price, NPC route", function()
    local CE = GF.Domain.CraftEngine
    local function ctxFor(recipes, prices, opts)
        opts = opts or {}
        return {
            recipes = recipes, index = CE.BuildIndex(recipes),
            ahUnit = function(id) return prices[id] end,
            npcBuy = function() return nil end,
            npcSell = opts.npcSell or function() return nil end,
            owned = function(id) return (opts.owned or {})[id] or 0 end,
            ahCutPercent = 5,
        }
    end
    -- profit: 2 output at 950 net each, 3 reagents at 100 each
    local r1 = {[1] = {outputItemId = 10, outputQty = 2, reagents = {{itemId = 20, count = 3}}}}
    local row = CE.EvaluateRecipe(1, ctxFor(r1, {[20] = 100, [10] = 1000}))
    eq(row.cost, 300); eq(row.value, 1900); eq(row.profit, 1600); eq(row.route, "AH")
    -- owned materials cost nothing
    eq(CE.EvaluateRecipe(1, ctxFor(r1, {[20] = 100, [10] = 1000}, {owned = {[20] = 3}})).cost, 0)
    -- craft is cheaper than buying the intermediate
    local r2 = {[1] = {outputItemId = 10, outputQty = 1, reagents = {{itemId = 20, count = 1}}},
                [2] = {outputItemId = 20, outputQty = 1, reagents = {{itemId = 30, count = 1}}}}
    eq(CE.Breakdown(20, 1, ctxFor(r2, {[20] = 500, [30] = 100}), {}).cost, 100)
    -- cycle terminates and is incomplete
    local r3 = {[1] = {outputItemId = 40, outputQty = 1, reagents = {{itemId = 41, count = 1}}},
                [2] = {outputItemId = 41, outputQty = 1, reagents = {{itemId = 40, count = 1}}}}
    local cyc = CE.EvaluateRecipe(1, ctxFor(r3, {}))
    eq(cyc.complete, false); eq(cyc.cost, nil)
    -- a reagent with no price makes the recipe incomplete, never zero cost
    local r4 = {[1] = {outputItemId = 10, outputQty = 1, reagents = {{itemId = 50, count = 1}}}}
    local miss = CE.EvaluateRecipe(1, ctxFor(r4, {[10] = 1000}))
    eq(miss.complete, false); eq(miss.cost, nil)
    -- NPC route when there is no AH price for the output
    local npc = CE.EvaluateRecipe(1, ctxFor(r4, {[50] = 10}, {npcSell = function() return 900 end}))
    eq(npc.route, "NPC")
end)
```
Note on the NPC case: in `r4` the reagent item 50 has an AH price 10 and output 10 has no AH price, so route is NPC with the npcSell 900 for output 10. Adjust the `npcSell` closure to return 900 only for item 10 if needed; the test asserts only `route`.

- [ ] **Step 2: Run to verify failure**: `lua Tests/run.lua` → FAIL, `CraftEngine` is nil.

- [ ] **Step 3: Implement `Domain/CraftEngine.lua`** with the interfaces above, following the Domain module style of `Domain/PriceSource.lua` (`local _, GF = ...`, one local module table, `GF.Domain.CraftEngine = CE`). `ceil` via `math.ceil`. Recursion carries `path` copies (`path` with the current recipe id added), so siblings do not see each other's entries.

- [ ] **Step 4: TOC line; run**: `lua Tests/run.lua` → PASS (enUS and `GF_TEST_LOCALE=deDE`).

---

### Task 8: RecipeStore (pure) and the profession reader

**Files:**
- Create: `Domain/RecipeStore.lua`, `Adapters/Professions.lua`
- Modify: `GoblinFlip.toc` (`## SavedVariablesPerCharacter: GoblinFlipCharDB`; `Domain\RecipeStore.lua` after `Domain\CraftEngine.lua`; `Adapters\Professions.lua` after `Adapters\Probe.lua`)
- Test: `Tests/run.lua`

**Interfaces:**
- Produces:
  - `RS.IsValid(recipe) -> bool`: `outputItemId` positive integer, `outputQty` integer >= 1, `reagents` non-empty list of `{itemId >0, count >= 1}`.
  - `RS.Save(charDB, characterKey, recipes, now) -> saved, skipped`. Merges valid recipes into `charDB.characters[key].recipes`, keyed by recipe id. Sets `updatedAt = now`.
  - `RS.Recipes(charDB, characterKey) -> {[recipeId] = recipe}` (empty table if absent).
  - `GF.Professions.status`: a string set by the reader: `"no_api"`, `"ok"`, or `"read"` with counts. `GF.Professions.Read() -> saved, skipped, status`. Guarded: returns `"no_api"` when `C_TradeSkillUI.GetAllRecipeIDs` or `GetRecipeSchematic` is missing.
  - `GF.CharDB`: set on `ADDON_LOADED` to `_G.GoblinFlipCharDB` (created when absent).

- [ ] **Step 1: Write the failing tests**

```lua
test("recipe store keeps valid recipes per character and counts skipped ones", function()
    local RS = GF.Domain.RecipeStore
    local db = {}
    local saved, skipped = RS.Save(db, "A-R", {
        [1] = {outputItemId = 10, outputQty = 2, reagents = {{itemId = 20, count = 3}}},
        [2] = {outputItemId = nil, outputQty = 1, reagents = {{itemId = 20, count = 1}}},
    }, 100)
    eq(saved, 1); eq(skipped, 1)
    eq(RS.Recipes(db, "A-R")[1].outputQty, 2)
    eq(RS.Recipes(db, "B-R")[1], nil)
end)
```

- [ ] **Step 2: Run to verify failure** → FAIL, `RecipeStore` is nil.

- [ ] **Step 3: Implement `Domain/RecipeStore.lua`** (pure, no WoW calls).

- [ ] **Step 4: Implement `Adapters/Professions.lua`**: `GF.Professions.Read()` checks presence of `C_TradeSkillUI.GetAllRecipeIDs` and `C_TradeSkillUI.GetRecipeSchematic`. For each recipe id, `pcall` the schematic call and build `{outputItemId = s.outputItemID, outputQty = s.quantityMin or 1, reagents = ...}` from `s.reagentSlotSchematics` using `slot.quantityRequired` and `slot.reagents[1].itemID`, skipping slots without a reagent item. Call `RS.Save(GF.CharDB, GF.Settings.GetCharacterKey(), recipes, now)`. A frame registers `TRADE_SKILL_SHOW` and `TRADE_SKILL_LIST_UPDATE` and calls `Read()` (wrap in `pcall`). Set `GF.Professions.status`.

- [ ] **Step 5: TOC lines; run**: `lua Tests/run.lua` → PASS.

Verification (owner, in-game): open a profession window, then `/run print(GoblinFlipCharDB and next(GoblinFlipCharDB.characters or {}))`.

---

### Task 9: Merchant buy-price cache (pure helpers plus the merchant hook)

**Files:**
- Modify: `Domain/PriceSource.lua` (`PS.RecordMerchant`, `PS.MerchantPrice`), `Adapters/Merchant.lua` (read prices on `MERCHANT_SHOW`), `Tests/run.lua`

**Interfaces:**
- Produces: `PS.RecordMerchant(store, itemId, copper, now) -> bool` (rejects non-positive or non-integer copper), `PS.MerchantPrice(store, itemId) -> copper|nil, seenAt`. Store shape: `GoblinFlipDB.merchantPrices = {[itemId] = {copper, seenAt}}`.
- The merchant hook reads `GetMerchantNumItems()`, `GetMerchantItemID(i)` and the price return of `GetMerchantItemInfo(i)`, each guarded by a presence check and `pcall`. It writes to `GF.Settings.db.merchantPrices`. It never buys or sells.

- [ ] **Step 1: Write the failing test**

```lua
test("merchant prices: zero and fractional copper are rejected, lookups report age", function()
    local PS = GF.Domain.PriceSource
    local store = {}
    eq(PS.RecordMerchant(store, 2589, 0, 100), false)
    eq(PS.RecordMerchant(store, 2589, 12.5, 100), false)
    eq(PS.RecordMerchant(store, 2589, 45, 100), true)
    local price, seenAt = PS.MerchantPrice(store, 2589)
    eq(price, 45); eq(seenAt, 100)
    eq(PS.MerchantPrice(store, 999), nil)
end)
```

- [ ] **Step 2: Run to verify failure** → FAIL, `RecordMerchant` is nil.

- [ ] **Step 3: Implement** the two helpers in `Domain/PriceSource.lua`, then the merchant hook in `Adapters/Merchant.lua`, reading the existing `MERCHANT_SHOW` handler first to add the read after its snapshot.

- [ ] **Step 4: Run** → PASS, both locales.

---

### Task 10: App wiring: craft rows, shopping list, vendor sell price

**Files:**
- Modify: `Events.lua` (new methods next to `App:GetItemPrice`)
- Test: `Tests/run.lua`

**Interfaces:**
- Produces:
  - `App:GetCraftContext() -> ctx` (the `ctx` from Task 7). `ahUnit` and `npcBuy` return the first value only. `owned` uses `GetItemCount(id, true)` guarded by a presence check. `npcSell` reads the cached vendor sell price (find the existing accessor in `Adapters/ItemInfo.lua` / `Domain/ItemCache.lua` at execution; if none is cached, return nil).
  - `App:GetCraftRows() -> rows` sorted by profit descending, with incomplete rows last. Each row is the `EvaluateRecipe` result plus `name`.
  - `App:GetCraftShopping(recipeId) -> list` of `{itemId, qty, unit, cost}` built from the row's `buys`, sorted by cost descending.

- [ ] **Step 1: Write the failing test**: stub `GF.Professions`'s stored recipes via `GF.CharDB`, set `GF.App.identity = {key = "m"}`, a price snapshot with one item, and assert `GetCraftRows()` returns one row with `profit` and that `GetCraftShopping(id)` lists the reagent with the right quantity. Restore all state afterward.

- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Run** → PASS, both locales.

---

### Task 11: Crafting page, shopping pane, Search in AH

**Files:**
- Create: `UI/CraftingView.lua`
- Modify: `UI/Controller.lua` (register the `crafting` page and its nav entry, add it to `UI.Notify`), `GoblinFlip.toc` (`UI\CraftingView.lua` after `UI\LedgerView.lua`), `Localization_deDE.lua` (labels)
- Test: `Tests/run.lua`

**Interfaces:**
- Produces: `GF.UI.CraftingView.Create(parent) -> frame`, `GF.UI.CraftingView.Refresh()`, `GF.UI.CraftingView.selectedRecipeId`.
- Layout: header line with `GF.Professions.status` and the skipped count; a scroll list of rows (recipe name, cost, AH value, NPC value, route, profit, ROI, status). Clicking a row selects it by recipe id and refreshes the shopping pane. Shopping pane: the selected recipe's list (item, qty, unit, cost) and a "Search in AH" button. Empty state text: "Open each profession once to index it."
- "Search in AH": if `AuctionHouseFrame` and its `SearchBar` exist, set the search text to the item name and call `StartSearch`. Otherwise print "Open the auction house to search."
- Mounted through the existing `UI.Mount` path, so it appears in the AH tab and the standalone window.

- [ ] **Step 1: Write the failing test**: `GF.UI.CraftingView.Refresh()` with one stored craft row shows the recipe name in the list; with no recipes shows the empty-state text; selecting the row sets `selectedRecipeId`.

- [ ] **Step 2: Run** → FAIL. **Step 3: Implement** using `UI/Widgets.lua` helpers (`CreateFontString`, `CreateButton`, `CreateScrollFrame`) and the page pattern in `UI/Controller.lua`. **Step 4: Run** → PASS, both locales.

---

### Task 12: Onboarding step: open each profession once

**Files:**
- Modify: `UI/Onboarding.lua` (add a page and its render branch), `Settings.lua` (`saved.onboarding.step` clamp from 7 to 8), `Tests/run.lua` (the "all setup pages render" test loops `1..8`)

- [ ] **Step 1: Update the failing test**: the setup test loops over 8 pages and asserts the new step's text contains "profession".
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement** the page using `GF.L`. **Step 4: Run** → PASS, both locales.

---

### Task 13: Price-source ordering control

**Files:**
- Modify: `Domain/PriceSource.lua` (`PS.MoveSource(order, name, delta) -> order`), `UI/Options.lua` (a row per source with Up and Down buttons, calling `GF.UI.SetSetting("priceSources", ...)`), `Tests/run.lua`

- [ ] **Step 1: Write the failing test**

```lua
test("price source order moves a source up or down and stays a list", function()
    local PS = GF.Domain.PriceSource
    local moved = PS.MoveSource({"a", "b", "c"}, "b", -1)
    eq(moved[1], "b"); eq(moved[2], "a"); eq(moved[3], "c")
    eq(PS.MoveSource({"a", "b"}, "a", -1)[1], "a")
    eq(#PS.MoveSource({"a", "b"}, "b", 1), 2)
end)
```

- [ ] **Step 2: Run** → FAIL. **Step 3: Implement** `MoveSource` (no-op at the ends) and the Options rows. **Step 4: Run** → PASS, both locales.

---

## Final verification

- `lua Tests/run.lua` and `GF_TEST_LOCALE=deDE lua Tests/run.lua`, all passing.
- Parse check of every TOC Lua file under the local interpreter.
- In-game checks for the owner: open a profession (recipes stored), the Crafting page rows and shopping list, "Search in AH" with the auction house open, the onboarding step, and the Up/Down buttons.
