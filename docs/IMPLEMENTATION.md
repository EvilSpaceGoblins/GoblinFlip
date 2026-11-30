# What is built and how to check it in the game

The automated tests run against a mock client. Everything below still needs one pass in the real
Forever client. Run `/gf status` first: it prints which data sources have data.

## Checklist

1. **Window**: `/gf` opens the window. With the auction house open it opens as a tab there instead (never both).
2. **Tabs**: Overview, Opportunities, Crafting, Farm, Characters, Ledger, History, Settings, Health. None may be blank.
3. **Minimap**: an icon is visible. If not, `/gf minimap` prints why; `/gf minimap reset` brings it back.
4. **Setup** (`/gf setup`): seven pages. The disenchant page says whether Enchanting was found on this character.
5. **Gold history**: log in, open the Overview. Gold, the wealth bar and today's change show. After a few days the charts and heatmap fill.
6. **Gold flow**: sell something to a vendor, repair, collect mail. The Overview shows a top source and top spending.
7. **Inventory**: bags are read at login. Open the bank and the mailbox once. `/gf status` shows their age.
8. **Recipes**: about 10 seconds after login each profession opens and closes by itself. If your client cannot do that, open each profession once. `/gf status` shows the recipe count.
9. **Crafting**: recipe list with profit, detail pane with numbers and reagents (use / send / buy). "What I can sell" lists owned items across characters.
10. **Scan**: open the auction house. The Scan button in the banner and the "GoblinFlip scan" button on the AH frame are enabled. Opportunities fill after a scan.
11. **Farm**: `/gf farm start Test`, loot something, `/gf farm stop`. The HUD shows gold per hour and the best use of the top drop.
12. **Characters**: every logged-in character with gold, item value and data age. Export and Import move data to a second account.
13. **Prices**: `/gf pricecheck` shows the sources. Auctionator and TSM are used if installed. `/gf pricecheck <itemId>` shows where one price comes from.
14. **Settings**: the switches change and survive `/reload`. ESC > Options > AddOns has a GoblinFlip entry (`/gf config`).

## What to send back when something is wrong

`/gf probe`, `/gf status`, `/gf minimap`, and a screenshot of the tab.

## Known limits

- Commodity purchases are disabled.
- Disenchant numbers are estimates; the built-in material prices are not reliable enough to buy on.
- The TSM price call is unverified on this client until `/gf pricecheck` shows a TSM reading.
- Opening professions by itself needs `C_TradeSkillUI.OpenTradeSkill`; without it recipes are read when you open a profession.
- If a purchase cannot be confirmed it is marked uncertain; resolve it in the Ledger.
