# GoblinFlip UI upgrade: settings category, overview window, crafting redesign

Target: WoW Forever / Classic only (Interface 16001). Retail is out of scope.

## Audit (2026-11-30)

| Question | Answer |
|---|---|
| Standalone window (`/gf`) | Exists, 1080x700, `BasicFrameTemplateWithInset`, 6 text tabs |
| AH tab | Exists (`MainTab` via LibAHTab); same pages mounted into it |
| Crafting UI | Exists: plain button rows (one long text string each), hard-coded pixel offsets |
| ESC > Options > AddOns entry | **Missing.** Nothing calls `Settings.RegisterCanvasLayoutCategory` or `InterfaceOptions_AddCategory`. Settings only reachable through `/gf settings` or the Settings tab |
| Overview window | **Missing.** `UI/Dashboard.lua` exists for the Opportunities page only; nothing shows crafts, inventory and flips together |
| In-game verified | **No.** Mock tests only. Layout, fonts and container APIs are unverified |

MasterCraft (CurseForge 1711528) is "All Rights Reserved", has no public source and no screenshots. Nothing can be copied and its layout is unknown. Use it only as a feature idea list: per-character cooldowns, a "best to craft now" view, a Codex of materials, alts overview, price tooltips.

## Phase 0: Settings entry in ESC > Options > AddOns (small, do first)

- `UI/SettingsCategory.lua`: canvas panel registered with `Settings.RegisterCanvasLayoutCategory(panel, "GoblinFlip")` and `Settings.RegisterAddOnCategory`. Fall back to `InterfaceOptions_AddCategory` when the `Settings` API is missing. All guarded with `pcall`.
- Panel content: version, an **Open GoblinFlip** button, an **Open settings** button, 4 key toggles (minimap icon, price source order link, AH cut, tooltips). Do not duplicate the whole Options page.
- `/gf config` opens the category via `Settings.OpenToCategory(id)`.
- Also add `AddonCompartmentFrame` registration if the TOC field `IconTexture` / `AddonCompartmentFunc` is supported on this client (probe first).
- Test: mock `Settings` table; assert the category is registered once.

## Phase 1: Overview window (new default page, "Overview")

One screen answering "what should I do now". Cards, top to bottom:
1. **Best AH flip now** (from last scan): item, buy, profit, ROI, "Open" button.
2. **Best vendor flip** (AH price below NPC sell).
3. **Best craft now**: recipe, crafter alt, profit, "vs selling mats", "Shopping list" button.
4. **Sell from my account**: top 5 owned items by value, character holding them, total account sell value.
5. **Alts**: table of characters: professions, recipes indexed, inventory age ("bank seen 3d ago"), gold if known.
6. **Data health**: last scan age, price snapshot age, unindexed professions, stale inventory warnings.

Rule: pure `App:GetOverview()` in Events.lua returns plain data; the view only renders it. Tab bar becomes 7 items; move Scan/Current/Cancel buttons into a header strip so tabs stop colliding (known issue from the earlier plan).

## Phase 2: Crafting page redesign

- Replace single-string rows with a real column grid: icon, name, crafter, cost, AH value, NPC value, profit, ROI, vs-mats. Sortable column headers.
- Money rendered with coin textures (`GetCoinTextureString`), profit green/red, incomplete rows greyed.
- Item tooltips on hover (`GameTooltip:SetItemByID`), shift-click links.
- Filters: profession, crafter character, route (AH/NPC), hide incomplete, min profit.
- Right panel for the selected recipe: reagent table with columns Need / Have (per char) / Action (use, send, buy), and a total line (buy cost, expected sale, net).
- Virtualised rows (reuse `ResultsTable` scroll pattern) instead of 40 fixed buttons.

## Phase 3: Inventory / sell page

- Table of owned items: icon, name, qty, per-character split on hover, best route, value. Filters: character, source (bags/bank/mail), route.
- "Stale" badge when a source snapshot is older than a setting (default 7 days).
- Row action: search in AH.

## Phase 4: Visual polish

- One small theme module (`UI/Theme.lua`): 3 fonts, 5 colours, spacing constants. No per-file magic numbers.
- Scale handling: the existing scale-to-fit logic stays; verify at 1366x768 and 4K.
- Empty states with next-step text on every page.
- German strings for every new label (`Localization_deDE.lua`), keep `GF_TEST_LOCALE=deDE` green.

## Verification

Mock tests cover data and wiring only. For each phase, the owner must check in game and report a screenshot:
1. `/gf probe` output (still outstanding; unlocks container, bank and mail certainty).
2. ESC > Options > AddOns shows GoblinFlip, buttons work.
3. Overview, Crafting and Inventory pages with 2+ characters indexed.
4. Lua 5.1 and 5.4 CI run (not installed locally).

## Added 2026-11-30: Goblinomics-style wealth dashboard

Reference: Goblinomics (CurseForge 1713049, github.com/xLN1995/goblinomics, MPL-2.0, Forever supported, Interface 16001).
It tracks gold per character, bags and auctions as "wealth", a ledger of income and expense by category, a dashboard
(wealth over 1 to 365 days, net income per day, top source and top spend, gold per character, calendar heatmap,
records and streaks, AH figures), a workshop, flips and a gatherer. It is a large multi-module suite.

**Licence decision:** MPL-2.0 is file-level copyleft. Copying its files means those files stay MPL-2.0 with notices and
source available, and must be listed in `THIRD_PARTY.md`. We do not copy. We build our own smaller version of the same
ideas (a wealth tracker and dashboard) in our own files, so GoblinFlip keeps a single licence and no copied code.
We have not seen its screenshots or source (only file names and captions), so the layout is our own design.
Their screenshot to compare against: https://media.forgecdn.net/attachments/1979/63/dashboard-png.png

### Phase W (after P1, shares the Overview page)

- `Domain/Wealth.lua` (pure): daily snapshot per character `{gold, bagsValue, bankValue, mailValue, auctionsValue, at}`,
  stored in `GoblinFlipDB.characters[key].wealth` (ring buffer, 365 days, one point per day to keep SavedVariables small).
  Functions: `Record`, `Series(days)`, `NetIncomePerDay`, `PerCharacter`, `Records` (best and worst day, streaks).
- `Adapters/Wealth.lua`: `GetMoney()` on `PLAYER_LOGIN`, `PLAYER_MONEY` (throttled), `PLAYER_LOGOUT`; item value from the
  inventory snapshot x price source (already built); active auctions from the AH owned-auctions read (probe first).
- Income and expense categories: extend our existing `Ledger` (AH sales/purchases) with `vendor`, `repairs`, `mail`,
  `crafting`, `other` using the money delta since the last event and the open window (merchant, mail, AH, trainer).
  Gold sent between own characters is not income (mail recipient is an own character).
- Dashboard widgets: wealth line chart (range 7/30/90/365), net income per day bars, gold per character bars,
  top source and top spend, calendar heatmap, records and streaks, AH sales figures.
- `UI/Charts.lua`: line, bar, heatmap on plain textures (no library), tested through a pure layout function.
- Out of scope for now: farm sessions and HUD, lockouts, TSM/Journalator import, account link, retail.

## Added 2026-11-30 (2): farm sessions, HUD, character link, price sources

**Price sources (decision):** we already own the price pipeline: our own AH scan snapshot is the default source and
`PriceSource` takes an ordered list. Auctionator has an adapter (read-only). TSM (`TSM_API`) is only probed, and the
Auctioneer addon is not assumed to exist on Forever. Decision: keep our own scan as the base, keep Auctionator as an
optional source, and add a TSM source only after `/gf probe` confirms `TSM_API` and its price-string calls on this client
(unconfirmed APIs are not coded blind). No new dependency is required for anything in this plan.

### Phase F: farm sessions and HUD
- `Domain/Farm.lua` (pure): session = {name, startedAt, endedAt, gold delta, items gained {itemId -> qty}}.
  `Value(session, ctx)` values every item at its best use: sell raw (AH after cut or vendor) **or** feed a recipe
  (uses `CraftEngine`: value of the finished product minus the other reagents it still needs, per unit of the looted item).
  Output per session: gold per hour, items value per hour, and per item "sell" vs "craft into X" with the extra profit.
- `Adapters/Farm.lua`: items gained = bag diff against the start snapshot (reuses the bag scan; no chat parsing), gold
  delta from `GetMoney`. `/gf farm start [name]`, `/gf farm stop`, `/gf farm hud`.
- `UI/FarmHUD.lua`: small movable frame: elapsed, gold/hour, items value/hour, best use of the top loot item.
- Farm ranking: `Farm.Rank(sessions)` over saved sessions, so "farm XYZ" shows which named farm earned the most per hour
  including crafting upside, not just raw gold.
- Not in v1: node routes (GatherMate2), radar HUD.

### Phase L: character overview and link
- Character page: per character professions, recipes indexed, inventory ages, gold, last seen (data already stored).
- Account link: an export string of the wealth and inventory snapshot (serialised, compressed with a bundled lib or plain
  text) that a second WoW account pastes in, merged without duplicates. Only after Phase W is verified in game.

## Out of scope (ask if wanted)

Leveling guides, cooldown tracking, finding online crafters, fishing tools, data sharing, warband bank (not in Classic/Forever).

## Order and size

P0 (about 1 file) > P1 (data + view) > P2 (largest) > P3 > P4. Ship each phase as its own commit on a branch off `account-inventory-crafting`.
