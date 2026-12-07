# GoblinFlip

[![Release](https://img.shields.io/github/v/release/EvilSpaceGoblins/GoblinFlip?color=e6b450&label=release)](https://github.com/EvilSpaceGoblins/GoblinFlip/releases/latest)
[![Checks](https://img.shields.io/github/actions/workflow/status/EvilSpaceGoblins/GoblinFlip/test.yml?branch=main&label=checks)](https://github.com/EvilSpaceGoblins/GoblinFlip/actions/workflows/test.yml)
[![Downloads](https://img.shields.io/github/downloads/EvilSpaceGoblins/GoblinFlip/total?color=679b45&label=downloads)](https://github.com/EvilSpaceGoblins/GoblinFlip/releases)
![Client](https://img.shields.io/badge/client-WoW_Forever-1488cc)
![Interface](https://img.shields.io/badge/interface-16001-555555)
![Lua](https://img.shields.io/badge/Lua-5.1-2c2d72)
![Languages](https://img.shields.io/badge/languages-EN_%7C_DE-679b45)
![Status](https://img.shields.io/badge/in--game_testing-pending-e6a23c)

Auction house flips and gold tracking for WoW Forever (Classic). It finds auctions that sell for more to a vendor than they cost, estimates disenchant value, works out what your recipes earn, and keeps track of your gold across characters.

Status: the tests pass against a mock client, but most of it has not been run in the real game yet. Expect rough edges, and send `/gf probe` output if something doesn't work.

## Install

Download `GoblinFlip.zip` from the [latest release](../../releases/latest) and unzip it into `Interface/AddOns/`, so that `Interface/AddOns/GoblinFlip/GoblinFlip.toc` exists. Log in and type `/gf`.

Nothing else is required. Auctionator, TSM and DisenchantBuddy are used if you have them installed.

## What's in it

- **Overview**: gold over time, income per day, where your gold comes from and goes (vendor, repairs, mail, auction house, quests), gold per character, a 13-week heatmap, best craft, what to sell, and a strip that shows which data is missing.
- **Market**: every scan is kept as price history. Flips (cheaper than the 14-day market value), rare finds (far below the usual price), a watchlist, price alerts and a price chart per item. Item tooltips show market value and the 7-day change.
- **Opportunities**: scan the AH, see which auctions beat the vendor price, review the live price, buy. Every purchase needs a click to confirm and respects your budget limits.
- **Crafting**: profit for every recipe your characters know, with the cheapest way to get the materials. It uses what you already own on any character (bags, bank, mail) and tells you what to send and what to buy. Also lists everything you own that is worth selling.
- **Build & Sell**: the full plan in one place — per-recipe cost, AH/NPC value, profit after materials, the aggregate missing-materials shopping list with a per-item buy button (live AH quote, confirm, then it bids), the total build-and-sell summary, and one-click links: **Build** opens the profession window with the recipe pre-selected (`OpenRecipe`), **AH** pre-fills the auction house search for the output item. Companion addons (OneForAll, MasterCrafter Forever) are detected and reported in Health.
- **Farm**: start a session, and GoblinFlip tracks what you loot. Each item is valued as raw sale or as crafting material, so you see gold per hour including the crafting side. Comes with a small HUD.
- **Characters**: gold, item value and data age per character. Export and import text to link a second account.
- **Ledger and History**: your purchases and sales, and saved scans.
- **Prices**: your own AH scan is the base. Auctionator and TSM are added as fallbacks if installed. `/gf pricecheck` shows where a price comes from and flags old or doubtful data.

The window opens as a tab in the auction house or on its own. There is also an entry in ESC > Options > AddOns.

## Commands

| Command | |
| --- | --- |
| `/gf` | open the window |
| `/gf scan` | scan the AH |
| `/gf farm start [name]`, `stop`, `hud` | farm sessions |
| `/gf pricecheck [itemId]` | check price sources |
| `/gf config` | open the AddOns settings entry |
| `/gf setup` | run the setup guide again |
| `/gf probe [itemId]` | report which game APIs this client has |
| `/gf health` | check optional addons |
| `/gf status` | which data sources have data |
| `/gf index` | read all professions now |
| `/gf minimap` | minimap icon state, `reset` brings it back |

## Things to know

- The crafting and inventory parts only know about characters you have logged in on. Recipes are read automatically a few seconds after login (each profession opens and closes briefly). Open your bank and mailbox once so they are included. `/gf status` shows what has data.
- Commodity purchases are disabled.
- Disenchant numbers are estimates. The built-in material prices are not reliable enough to buy on.
- If a purchase can't be confirmed, it's marked uncertain. Check in game and resolve it in the Ledger.

## Development

```sh
lua Tests/run.lua
GF_TEST_LOCALE=deDE lua Tests/run.lua
lua Tests/layout.lua          # fails on overlapping widgets; GF_SVG=<dir> draws each screen
python3 scripts/package.py   # writes dist/GoblinFlip.zip
```

Releases: run the Release workflow from the Actions tab. It picks the next version (or takes one you type), updates the TOC, tags, builds `GoblinFlip.zip` and publishes it.

Bundled libraries are listed in [THIRD_PARTY.md](THIRD_PARTY.md). Design notes are in `docs/`.
