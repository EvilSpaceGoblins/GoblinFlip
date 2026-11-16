# Crafting Profit: P0 probe and P1 price sources Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (recommended here) or superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. Commit steps are omitted on purpose: commit only when the owner asks.

**Goal:** Add the `/gf probe` diagnostic that reports which profession and price APIs this client has, and the price resolver (own-scan prices, AH cut, settings, `/gf price`) that the crafting work will depend on.

**Architecture:** Pure price logic lives in a new `Domain/PriceSource.lua` with no WoW calls, so it is testable under `Tests/run.lua`. The WoW-facing pieces are a probe adapter, a hook that saves a compact price snapshot after each complete scan, and a slash command and options field. P2 onward (recipe cache, CraftEngine, Crafting page) waits for the probe output and is not in this plan.

**Tech Stack:** Lua (WoW addon, Lua 5.1 syntax), `Tests/run.lua` with `Tests/WowMock.lua`, Python `scripts/package.py` for the packaging check.

**Spec:** `docs/superpowers/specs/2026-11-16-crafting-profit-design.md`

## Global Constraints

- Target: `## Interface: 16001` (WoW Forever 1.60.1).
- Lua 5.1 syntax only. CI parses with `luac5.1` and `luac5.4` and runs `Tests/run.lua` under `lua5.1` and `lua5.4`, plus `GF_TEST_LOCALE=deDE`.
- No schema bump: `GoblinFlipDB.schemaVersion` stays `2`. New data is additive (`priceSnapshot`, two settings).
- Pure logic in `Domain/` makes no WoW API calls and does not read `GF.Settings`.
- A missing price is never shown as zero.
- Commodity purchasing stays disabled. This plan adds no purchase path.
- The probe prints API presence and item counts only. It prints no character name or realm.

## Review Focus

1. An empty scan overwrites a good snapshot with nothing. Test: `BuildSnapshot({}, ...)` returns nil (Task 2); Task 4 assigns only when non-nil.
2. A fractional unit price (1000 / 3) is stored as non-integer copper. Test: `snap.items[2589] == 333` (Task 2).
3. A price from another AH house or realm is used after a switch. Test: `GetScanPrice(snap, "other", ...)` returns nil (Task 2).
4. A stale price is shown as current. Test: `GetScanPrice` returns the age, 60 in the test (Task 2); Task 5 prints the age.
5. Saved `priceSources` with unknown names, or nothing usable, yields no source at all. Test: `{"bogus"}` becomes `{"scan"}` (Task 3).

---

### Task 1: `/gf probe` diagnostic (P0)

**Files:**
- Create: `Adapters/Probe.lua`
- Modify: `GoblinFlip.toc` (add `Adapters\Probe.lua` after `Adapters\Merchant.lua`)
- Modify: `SlashCommands.lua` (add `COMMANDS.probe`, one help line)
- Modify: `Localization.lua`, `Localization_deDE.lua` (help strings, following each file's pattern)
- Test: `Tests/run.lua`

**Interfaces:**
- Consumes: nothing from earlier tasks.
- Produces: `GF.Probe.Run(itemId?) -> report` where `report = {apis = {[name] = bool}, priceAddons = {[name] = bool}, professions = table|nil, professionsError = string|nil, itemCounts = {noBank = n, withBank = n}|nil, sellPrice = copper|nil}`. `GF.Probe.Print(report)` prints it. Slash form: `/gf probe [itemId]`.

- [ ] **Step 1: Write the failing test** (append to `Tests/run.lua`)

```lua
local probeNames = {}
for _, entry in ipairs(GF.SlashCommands.ListCommands()) do probeNames[entry.cmd] = true end
assert(probeNames.probe, "probe command missing")
local report = GF.Probe.Run(2589)
assert(type(report.apis) == "table")
assert(type(report.priceAddons) == "table")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `lua Tests/run.lua`
Expected: FAIL, `GF.Probe` is nil.

- [ ] **Step 3: Implement `GF.Probe` in `Adapters/Probe.lua`**

- `apis`: for each candidate name, `true` if the global or table field exists. The candidates are names to check, not confirmed APIs: `C_TradeSkillUI`, `C_TradeSkillUI.GetRecipeSchematic`, `C_TradeSkillUI.GetAllRecipeIDs`, `GetProfessions`, `GetProfessionInfo`, `GetItemCount`, `GetItemInfo`, `GetMerchantItemInfo`, `C_AuctionHouse`. Resolve dotted names by walking the table.
- `priceAddons`: presence of the price-addon globals listed in one local table at the top of the file (`Auctionator`, `TSM_API`, `TUJMarketInfo`). Add more names here only when the owner asks.
- `professions`: `pcall(GetProfessions)`, packing the return values into a table. On error, set `professionsError`. Read this with no profession window open; that is the test.
- `itemCounts` and `sellPrice`: only when `itemId` is given. `GetItemCount(itemId, false)` and `GetItemCount(itemId, true)`, and return #11 of `GetItemInfo(itemId)`. Wrap each in `pcall`.
- `Print`: one line per group through `GF.Util.Print`. A missing API prints as "missing", a present one as "present". Nothing is written to SavedVariables.

- [ ] **Step 4: Wire the command**

In `SlashCommands.lua`, add `probe = {func = function(args) GF.Probe.Print(GF.Probe.Run(tonumber(args))) end, help = GF.L["Probe this client's APIs"]}`, and one help line `/gf probe [itemId]`. Add the `Adapters\Probe.lua` line to the TOC.

- [ ] **Step 5: Run test to verify it passes**

Run: `lua Tests/run.lua`
Expected: PASS, exit 0.

**Verification (owner, in-game):** run `/gf probe` with no profession window open, then `/gf probe 2589`. Paste the output back. A missing API is an expected result, not an error. Any Lua error text is a failure to report.

---

### Task 2: PriceSource pure logic (P1)

**Files:**
- Create: `Domain/PriceSource.lua`
- Modify: `GoblinFlip.toc` (add `Domain\PriceSource.lua` after `Domain\Market.lua`)
- Test: `Tests/run.lua`

**Interfaces:**
- Consumes: listing fields `itemId`, `buyoutUnit`, from `Domain/ScanNormalizer.lua`.
- Produces (no WoW calls, no `GF.Settings`):
  - `PriceSource.KNOWN = {scan = true}`
  - `PriceSource.NormalizeOrder(value) -> {string, ...}`: keeps known names in their given order, drops unknown names and duplicates, returns `{"scan"}` when nothing usable remains.
  - `PriceSource.BuildSnapshot(listings, marketKey, observedAt) -> snapshot|nil`, where `snapshot = {marketKey, observedAt, items = {[itemId] = copper}}`. The copper value is `math.floor` of the minimum `buyoutUnit` per item, over listings with a positive number. Returns nil when no listing is usable.
  - `PriceSource.GetScanPrice(snapshot, marketKey, itemId, now) -> copper, ageSeconds | nil`. Returns nil when the snapshot is nil, the market key differs, or the item is absent. `ageSeconds = max(0, now - observedAt)`.
  - `PriceSource.GetPrice(itemId, order, providers, now) -> copper, ageSeconds, sourceName | nil`. Walks `order`. `providers[name]` is `function(itemId, now) -> copper, ageSeconds|nil`. Missing providers are skipped. Returns the first hit.
  - `PriceSource.SellToAH(unitCopper, ahCutPercent) -> copper`, computed as `math.floor(unitCopper * (100 - ahCutPercent) / 100)`. Use the integer form. `unit * (1 - pct/100)` can land one copper low on floating-point error.

- [ ] **Step 1: Write the failing tests** (append to `Tests/run.lua`)

```lua
local PS = GF.Domain.PriceSource
local snap = PS.BuildSnapshot({
  {itemId = 2589, buyoutUnit = 1000.5},
  {itemId = 2589, buyoutUnit = 333.33},
}, "m", 100)
eq(snap.items[2589], 333)
eq(PS.BuildSnapshot({}, "m", 100), nil)
eq(PS.GetScanPrice(snap, "other", 2589, 160), nil)
local price, age = PS.GetScanPrice(snap, "m", 2589, 160)
eq(price, 333); eq(age, 60)
eq(PS.SellToAH(1000, 5), 950)
eq(PS.SellToAH(1000, 0), 1000)
eq(PS.SellToAH(1000, 100), 0)
eq(PS.NormalizeOrder({"bogus", "scan", "scan"})[1], "scan")
eq(#PS.NormalizeOrder({"bogus"}), 1)
local p, _, name = PS.GetPrice(2589, {"scan"}, {scan = function() return 333, 60 end}, 0)
eq(p, 333); eq(name, "scan")
eq(PS.GetPrice(2589, {"scan"}, {}, 0), nil)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `lua Tests/run.lua`
Expected: FAIL, `PriceSource` is nil.

- [ ] **Step 3: Implement `Domain/PriceSource.lua`** with the interfaces above. Follow the module style of `Domain/Market.lua`: `GF.Domain.PriceSource = PS`, one local table, no globals.

- [ ] **Step 4: Add the TOC line and run the test**

Run: `lua Tests/run.lua`
Expected: PASS, exit 0.

---

### Task 3: Settings `ahCutPercent` and `priceSources` (P1)

**Files:**
- Modify: `Settings.lua` (`DEFAULTS`, `RANGE_KEYS`, `validateValue`)
- Test: `Tests/run.lua`

**Interfaces:**
- Consumes: `GF.Domain.PriceSource.NormalizeOrder`, `GF.Domain.PriceSource.KNOWN`.
- Produces: setting `ahCutPercent` (whole number 0 to 100, default 5), setting `priceSources` (list, default `{"scan"}`).

- [ ] **Step 1: Write the failing test** (append to `Tests/run.lua`)

```lua
assert(GF.Settings.Set("ahCutPercent", 5))
assert(not GF.Settings.Set("ahCutPercent", 2.5), "fractional percent rejected")
assert(not GF.Settings.Set("ahCutPercent", 101), "over 100 rejected")
assert(GF.Settings.Set("priceSources", {"bogus"}))
eq(GF.Settings.Get("priceSources")[1], "scan")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `lua Tests/run.lua`
Expected: FAIL, `Set("ahCutPercent", 5)` returns false with "Unknown setting."

- [ ] **Step 3: Implement**

- `DEFAULTS`: `ahCutPercent = 5`, `priceSources = {"scan"}`.
- `RANGE_KEYS`: `ahCutPercent = {min = 0, max = 100}`. The existing integer check rejects 2.5.
- `validateValue`: add a `priceSources` branch before the `MONEY_KEYS` check. Reject non-tables with "Expected a list of price sources.", otherwise return `GF.Domain.PriceSource.NormalizeOrder(value)`.

- [ ] **Step 4: Run test to verify it passes**

Run: `lua Tests/run.lua`
Expected: PASS, exit 0.

---

### Task 4: Save the price snapshot after each scan, and `App:GetItemPrice` (P1)

**Files:**
- Modify: `Events.lua` (`App:FinishNormalize`, around lines 564-580; new method `App:GetItemPrice` next to `App:GetView`, around line 901)

**Interfaces:**
- Consumes: `PriceSource.BuildSnapshot`, `GetScanPrice`, `GetPrice`, `NormalizeOrder`; `batch.context.marketKey`, `batch.context.observedAt`; `self.identity.key`; the file-local helpers `settingValue` and `nowOf`.
- Produces: `GF.Settings.db.priceSnapshot` (nil until the first non-empty scan), and `App:GetItemPrice(itemId) -> copper, ageSeconds, sourceName | nil`.

- [ ] **Step 1: Save the snapshot in `FinishNormalize`.** After the `#listings == 0` early return and before `GF.ItemInfo:ResolveScan`, add:

```lua
local snapshot = GF.Domain.PriceSource.BuildSnapshot(listings, batch.context.marketKey, batch.context.observedAt)
if snapshot then GF.Settings.db.priceSnapshot = snapshot end
```

- [ ] **Step 2: Add `App:GetItemPrice`**

```lua
function App:GetItemPrice(itemId)
    local order = GF.Domain.PriceSource.NormalizeOrder(settingValue("priceSources", {"scan"}))
    local providers = {
        scan = function(id, now)
            local snap = GF.Settings.db and GF.Settings.db.priceSnapshot
            return GF.Domain.PriceSource.GetScanPrice(snap, self.identity and self.identity.key, id, now)
        end,
    }
    return GF.Domain.PriceSource.GetPrice(itemId, order, providers, nowOf())
end
```

- [ ] **Step 3: Run the unit tests**

Run: `lua Tests/run.lua`
Expected: PASS. There is no unit test for this hook, because `FinishNormalize` needs `GF.ItemInfo:ResolveScan` from the client. The logic it calls is covered in Task 2.

**Verification (owner, in-game):** complete one scan, then `/run print(GoblinFlipDB.priceSnapshot and GoblinFlipDB.priceSnapshot.observedAt)`. It should print a timestamp. Then `/reload`, and the value should still be there.

---

### Task 5: `/gf price <itemId>` (P1)

**Files:**
- Modify: `SlashCommands.lua` (`COMMANDS.price`, one help line)
- Modify: `Localization.lua`, `Localization_deDE.lua` (help string)
- Test: `Tests/run.lua`

**Interfaces:**
- Consumes: `GF.App:GetItemPrice(itemId)`, `GF.Util.Print`, and the existing money formatter in `GF.Util` (find its name with a search for "copper" in `Core.lua` or `Compatibility.lua`; do not write a new one).
- Produces: slash form `/gf price <itemId>`.

- [ ] **Step 1: Write the failing test** (append to `Tests/run.lua`)

```lua
local hasPrice = {}
for _, entry in ipairs(GF.SlashCommands.ListCommands()) do hasPrice[entry.cmd] = true end
assert(hasPrice.price, "price command missing")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `lua Tests/run.lua`
Expected: FAIL, "price command missing".

- [ ] **Step 3: Implement** `COMMANDS.price` with `func(args)`. Parse `tonumber(args)`. On a bad argument print the usage line. Call `GF.App:GetItemPrice`. If there is no price, print "No price for <id>". Otherwise print `<id>: <money> from <source>, <age>s old`. Guard `GF.App` the same way the other commands do.

- [ ] **Step 4: Run test to verify it passes**

Run: `lua Tests/run.lua`
Expected: PASS, exit 0.

**Verification (owner, in-game):** before any scan, `/gf price <id>` prints "No price". After a scan, it prints a price and an age.

---

### Task 6: Options field for the AH cut (P1)

**Files:**
- Modify: `UI/Options.lua` (`CreateGeneralTab`: add a field after the quote-freshness block, around lines 108-116; set its text wherever `quoteFreshnessBox` is set)
- Modify: `Localization.lua`, `Localization_deDE.lua` (label)

**Interfaces:**
- Consumes: `GF.UI.SetSetting("ahCutPercent", n)`.
- Produces: an "AH cut (%)" field, `Options.ahCutBox`.

The priceSources ordering control is not in this plan. P1 has one source, so there is nothing to order. It is part of P4, when a second source exists.

- [ ] **Step 1: Implement** by copying the quote-freshness pattern: a `Widgets.CreateFontString` label, a `Widgets.CreateEditBox(frame, 60, 24, 3, true)` stored on `Options.ahCutBox`, and an `OnEnterPressed` handler that calls `GF.UI.SetSetting("ahCutPercent", val)` when `0 <= val <= 100`. Position it below the quote-freshness row and move any row that is anchored below it.

- [ ] **Step 2: Run the tests in both locales**

Run: `lua Tests/run.lua` and `GF_TEST_LOCALE=deDE lua Tests/run.lua`
Expected: PASS in both, exit 0.

**Verification (owner, in-game):** the field shows `5`. Enter `7` and `/reload`: it still shows `7`. `/gf settings ahCutPercent 200` is rejected with a message.

---

## Final verification (after Task 6)

- Parse every file: `find . -name '*.lua' -exec luac5.1 -p {} \;` and the same with `luac5.4`. CI runs both.
- Tests: `lua5.1 Tests/run.lua`, `lua5.4 Tests/run.lua`, `GF_TEST_LOCALE=deDE lua5.1 Tests/run.lua`.
- Packaging: `python3 scripts/package.py`, which confirms the new TOC entries resolve.
- Note: only `lua` (Homebrew) is on this machine. `lua5.1`, `lua5.4`, `luac5.1` and `luac5.4` are missing. Installing them is a change to the machine, so ask the owner before installing. Until then, run `lua Tests/run.lua` and say which interpreter ran.
- In-game, owner: `/gf probe`, `/gf probe 2589`, a scan, `/gf price <id>`, the AH-cut field.

## Self-review notes

- Spec coverage: P0 is Task 1. P1 is Tasks 2 to 6. Anti-goal "missing price is not zero" is covered by Task 2's `GetPrice` nil case and the `"No price"` message in Task 5.
- Names are consistent across tasks: `GetScanPrice(snapshot, marketKey, itemId, now)`, `GetPrice(itemId, order, providers, now)`, `NormalizeOrder`, `BuildSnapshot(listings, marketKey, observedAt)`.
- Known gap by design: the Crafting page, recipe cache and CraftEngine are P2 and wait for the probe output.
