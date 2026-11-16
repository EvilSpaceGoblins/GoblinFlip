# GoblinFlip: crafting profit, per-character professions, switchable prices

Status: design approved 2026-11-16, with corrections 1 to 3 confirmed as recommended (store the
latest scan's prices; exclude the AH deposit in v1). Not committed (commit only on request).
Source plan: `~/.claude/plans/check-on-what-the-velvety-beaver.md`.

## Intent

The owner plays several characters with different professions. GoblinFlip today only finds
AH-buy to NPC-sell flips. The owner wants, for the **logged-in character**:

1. Which recipes they can craft, and whether crafting beats selling the reagents or buying the
   finished item.
2. The raw-material cost of a recipe, minus materials already in bags and bank.
3. A shopping list with a "search in AH" action (no automatic buying).
4. A price source they can choose, so the numbers can come from their own scan or from an installed
   price addon.

Success: on any character, opening each profession once is enough to list its craftable recipes with
profit, and the numbers are traceable to a named price source and its age.

## Goals

- G1. Per-character recipe cache, filled when a profession window is opened.
- G2. Craft profit per recipe for two routes: sell output to AH, or sell output to an NPC.
- G3. Raw-material breakdown: reagents that are craftable by this character are expanded; owned
  materials are subtracted before cost is counted.
- G4. Shopping list: missing reagents with quantities and a "search in AH" button.
- G5. A price resolver with an ordered fallback list, configured in settings.
- G6. The existing AH-buy to NPC-sell flips keep working unchanged.

## Non-goals (v1)

- Commodity purchasing. It stays disabled (`Settings.lua` `allowCommodityPurchase`, `Events.lua` ~1064).
- Auto-posting, auto-crafting, or any new money-spending path.
- Showing other characters' profit lists. The per-character store makes this possible later.
- Refreshing the disenchant tables in `Domain/DisenchantData.lua`.
- TSM, Undermine, or Oribos adapters beyond what `/gf probe` detects. Each is one function behind
  the resolver, built only when present.

## Anti-goals

- A missing price must never show as zero. Unknown cost marks the row "incomplete" and keeps it out
  of profit sorting.
- No copied code from Reverse Engineering or other addons. Their licenses are unknown and they are
  tested only on other clients. The concepts are reimplemented.
- No schema bump on `GoblinFlipDB`. A newer schema makes the addon read-only
  (`Settings.lua:250-271`), so new data goes into additive keys or a new per-character SavedVariable.

## Constraints

- Target: WoW Forever 1.60.1, `## Interface: 16001`. Nothing has run in the real client yet, so
  exact profession and bank APIs are settled by the `/gf probe` output before P2 is built.
- Lua as used by WoW (5.1 syntax, no `goto`, no integer division).
- Pure logic lives in `Domain/` and is tested with `Tests/run.lua` plus `Tests/WowMock.lua`. CI runs
  it (`.github/workflows/test.yml`).

## Corrections to the approved plan

These were found while reading the code. The plan's direction holds, but three details change.

1. **There is no existing fee-rate setting.** The 5% AH cut is hard-coded as
   `saleFeeRate = 0.05` with the comment "5% AH fee assumption" at `Domain/DisenchantData.lua:503`.
   Call: add a setting `ahCutPercent` (default 5, range 0 to 100), validated in `Settings.lua`
   next to the existing `RANGE_KEYS`. The disenchant data keeps its own value for now.
2. **Scan prices are not stored.** `Domain/OpportunityIndex.lua:1-2` says raw scan payloads are never
   persisted, and `Events.lua:404` stores only `lastMarket`, which is a market key. Call: after each
   scan, store one compact map for that market, `GoblinFlipDB.priceSnapshot = {marketKey, observedAt,
   items = {[itemId] = minUnitBuyoutCopper}}`. It holds the latest scan only, so it stays small. It
   is a summary, not a payload, which matches the file's intent.
3. **Deposit is excluded in v1.** Nothing in the code models the AH deposit, and it depends on
   vendor price and listing duration. Call: the AH route is `unit x (1 - ahCut)` and the UI says
   "excludes deposit". An estimate would be invented data. The approved plan said "minus deposit"; if
   you want an estimate, say so.

## Approaches considered

- **A. Separate `Domain/CraftEngine.lua` and a Crafting page (chosen).** Recipes are not per-listing
  buys, so they do not fit the `STRATEGIES` table (`Domain/ProfitEngine.lua:11`) or `Ledger`
  `VALID_STRATEGIES` (`Domain/Ledger.lua:66`). Vendor and disenchant wiring stays as it is.
- **B. Add crafting as a third strategy in the existing table.** Rejected. It would push
  recipe rows through purchase and ledger semantics that do not apply, and it touches the five
  places that hard-code the two current strategies.
- **C. A separate crafting addon.** Rejected. It would duplicate the scan, market, UI and settings
  plumbing that already works.

Per-character storage:
- **A. A new `SavedVariablesPerCharacter: GoblinFlipCharDB` (chosen).** Recipes and professions
  per character. No change to `GoblinFlipDB`'s schema.
- **B. Schema 3 inside `GoblinFlipDB`.** Rejected. A bad migration would make the addon read-only.

Price source:
- **A. Ordered fallback list in one resolver (chosen).** `PriceSource.GetPrice(itemId)` returns
  `copper, ageSeconds, sourceName`, tries the sources in the user's order, and returns nil when none
  has a price.
- **B. One selected source.** Rejected. It would give no fallback when an addon is missing.

## Data

`GoblinFlipCharDB` (new, per character):
```
schemaVersion = 1
characters[<characterKey>] = {
  updatedAt = <time>,
  professions = { [skillLineId] = {name, rank, maxRank} },
  recipes = { [recipeId] = {name, outputItemId, outputQty, reagents = {{itemId, count}}, skillLineId, updatedAt} },
}
```
`characterKey` comes from `GF.Settings.GetCharacterKey()` (`Settings.lua:365`).

`GoblinFlipDB` (additive keys only):
```
priceSnapshot = {marketKey, observedAt, items = {[itemId] = unitCopper}}   -- latest scan
merchantPrices = {[itemId] = {copper, seenAt}}                              -- vendor buy prices
```
`priceSnapshot` is absent until the first non-empty scan, and readers treat nil as no prices. No
schema bump.

## Price resolver (`Domain/PriceSource.lua`)

- `GetPrice(itemId) -> copper, ageSeconds, sourceName`, walking the list in setting `priceSources`
  (default `{"scan"}`). Validated in `Settings.lua`.
- `scan`: reads `priceSnapshot.items[itemId]`. Age is `now - observedAt`.
- `auctionator`: only if `Adapters/Auctionator.lua` detects it, and only through a call the probe
  confirms. Until then this source does not exist.
- Sell to AH: `unit x (1 - ahCutPercent/100)`, no deposit.
- Sell to NPC: `GetItemInfo` return #11 through `Domain/ItemCache.lua`.

## CraftEngine (`Domain/CraftEngine.lua`)

- Input: the character's recipes, the resolver, owned counts (`GetItemCount(id, true)` if the probe
  confirms bank counts), and the merchant buy prices.
- Build an output itemId to recipe index for craftability.
- Reagent cost, per reagent:
  `needed = max(0, required - owned)`. If `needed > 0`, cost = min of the available buy routes:
  AH unit price, merchant price, and this character's own craft cost if the reagent is craftable.
  Recursion carries a visited set, so a cycle counts as unknown.
- If a reagent has no known price on any route, the recipe is "incomplete".
- Output value = `outputQty x` the better of the AH and NPC routes. Profit = value - cost,
  ROI = profit / cost.

## UI

- `UI/CraftingView.lua`: a new page in `UI/Controller.lua`, mounted in both the AH tab and the
  standalone window through `UI.Mount`. Columns: recipe, cost, AH value, NPC value, best route,
  profit, ROI, status.
- Shopping list pane: missing reagents with quantity, unit price and source, plus a "search in AH"
  button that runs the existing search path. It does not buy.
- Empty state: "open each profession once to index it". Added as an onboarding step in
  `UI/Onboarding.lua`.
- Options: `priceSources` ordering and `ahCutPercent` in `UI/Options.lua`. Strings in
  `Localization.lua` and `Localization_deDE.lua`.

## Builder check (done in place, since a subagent was not requested)

Questions a builder would ask, and the answer:

- *Where does the per-character store get created?* In `Adapters/Professions.lua` on ADDON_LOADED.
  Add the SavedVariablesPerCharacter line to the TOC.
- *Which profession API?* Unknown until `/gf probe` runs. The probe reports the `C_TradeSkillUI`
  shape, whether profession data works without a window, and bank counts. P2 is blocked on it.
- *What does a merchant price read use?* Unknown until the probe. Merchant reading is
  observation-only (`Adapters/Merchant.lua` is read-only); this stays true.
- *What's the scan listing's unit field?* Read it from `Domain/ScanNormalizer.lua` at build time.
- *Does the deposit get modelled?* No (correction 3 above).

## Phases

- **P0 `/gf probe`**: report profession and tradeskill API shape, bank counts, and price-addon
  globals. Pure reporting; no data written. Run in the real client by the owner.
- **P1 price resolver**: `Domain/PriceSource.lua`, `priceSnapshot` written after each scan, the
  `ahCutPercent` and `priceSources` settings, `/gf price`, and the AH-cut options field. The
  `priceSources` ordering UI moves to P4, since P1 has only one source to order.
- **Implementation plan**: `docs/superpowers/plans/2026-11-16-crafting-profit-p0-p1.md` covers P0
  and P1.
- **P2 recipe cache and Crafting page**: `Adapters/Professions.lua`, `CraftEngine` (single-level),
  `UI/CraftingView.lua`. Gated on P0.
- **P3 breakdown, shopping list, merchant prices**: recursive breakdown with cycle guard,
  owned subtraction, shopping list, `merchantPrices` read in `Adapters/Merchant.lua`.
- **P4 other price adapters**: only those P0 detects.

## Verification

- `Tests/run.lua` (pure, via `WowMock`):
  - craft profit math, including the AH cut
  - recursive breakdown: cycle guard, owned subtraction, craft-versus-buy choice
  - resolver fallback order and the "no price, not zero" rule
  - `priceSnapshot` age calculation
- In the real client, one check per phase:
  - P0: `/gf probe` output
  - P1: switching `priceSources` changes the numbers shown
  - P2: open each profession, then see recipes listed for this character. Log in on another
    character and see that one's list.
  - P3: shopping list totals match a hand calculation for one recipe

## What's left to the builder

Exact field names of the scan listing, the layout of the Crafting page, and the wording of the
strings. These follow the existing `ResultsTable` and `Widgets` patterns.
