# Build & Sell plan — what was built

Follow-up to the plan in the PR description. Goal: from *what the character has* → *what to build* → *buy missing materials in the AH* → *build* → *sell*, all tracked.

## Stage 0 — preconditions (done)

- Removed dead `UI/Dashboard.lua` (not in the tab set; read fields the engines never return).
- Mail auto-match: `Ledger:MarkReceived` now runs on matched inbox items (dedupe via the status transition + per-match event id). Found and fixed two latent bugs: mail items use `.link` (not `.itemLink`), and `AutoMatchMail` passed `status =` instead of `statuses =` so it silently matched every transaction.
- Merchant vendor sale: `RecordVendorSale` now links the sale to the oldest matching received transaction (`AddProceeds`), or stays in observations (crafted item / alt sale).
- Slash command help lists `de` and `market`.
- `dist/GoblinFlip.zip` rebuilt via `scripts/package.py`.

## Stage 1 — Build & Sell planner (done)

- New pure module `Domain/MaterialPlan.lua`: per-recipe build plans and aggregate totals. A shared owned-stock budget is threaded through every recipe so owned stock is never counted twice; missing reagents are summed into one shopping list.
- New pure strategy `Domain/MaterialStrategy.lua`: a reagent purchase is not a flip — no profit requirement. Registered in `Domain/ProfitEngine.lua`; the ledger accepts `"material"` transactions; `Domain/PurchaseManager.lua` skips the flip qualification and profit check for material quotes.
- New tab **Build & Sell** (`UI/PlanView.lua`): per-recipe rows (name, crafter, cost, route, value, profit), aggregate shopping list with a per-item **Buy** button, totals strip (cost / proceeds / profit / after mats / budget), copies cycle, and an AH purchase card (quote → review → confirm → cancel).
- New `App:GetBuildPlan(copies)`, `App:GetRemainingBudget()`, `App:RequestMaterialPurchase(listing)` in `Events.lua`.
- Companion addon detection (`Adapters/CompanionAddons.lua`): OneForAll / MasterCrafter presence in the Health tab. Detection only — no dependency on their internals.

## Stage 2 — AH material purchase (done)

The Buy button requests a live quote through the existing purchase flow (`LiveMarket` → `PurchaseManager`): quote → review → explicit confirm → submit → ledger transaction. Budget, per-purchase limit, freshness, recovery blocks and uncertain-outcome handling are shared with vendor flips. Nothing is bought without the confirm click. Commodity purchases remain disabled.

## Stage 3 — Build (guided, not automated, pre-selected)

Not automated: crafting is a UI action in this client. The plan page links each recipe to the profession window with the recipe pre-selected via `C_TradeSkillUI.OpenRecipe(recipeID)` (Forever 1.60.1), with a fallback to `OpenTradeSkill` + `GetTradeSkillLineForRecipe`. Clicking a row or the Build button does this; a recipe not learned by this character prints who learns it instead.

## Stage 4 — Sell (guided, pre-selected in the AH)

The AH button on each recipe row opens the auction house with the output item pre-selected in the search box (`SearchInAH`), so the live price is one glance away. Vendor sales flow into the ledger (Stage 0). AH listing has no reliable native API; the sell step stays a guided action (Auctionator / manual), tracked through the ledger.

## Stage 5 — Companion addons (done)

Detection only: OneForAll and MasterCrafter are reported in the Health tab. Their CurseForge pages and GitHub repos are not documented as public APIs, so GoblinFlip never calls into them.

## Known limits

- AH prices move; the quote is always re-validated at confirm time.
- Recipes are only known for characters that have been indexed; bank/mail need one open.
- Intermediate recipes may belong to another alt (known ponytail).
- OneForAll / MasterCrafter data can change while WoW Forever is in development.
