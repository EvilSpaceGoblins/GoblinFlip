# Goonberg Terminal and Data: what they do, and what we have

Sources: the CurseForge pages of Goonberg Terminal (GPLv2) and Goonberg Data ("All Rights Reserved"),
read 2026-12. We take ideas only. No code and none of their data is copied, and we did not read their
Lua. Their price pack is built from Blizzard's API by the maintainer; it is not ours to redistribute.

## Status

| Goonberg feature | GoblinFlip | Notes |
|---|---|---|
| Price history (daily, per item) | **done** | `Domain/PriceHistory.lua`; a scan adds one price per item (quantity-weighted lower quartile), a day is the median of its scans, 30 days kept |
| Market value, usual price, 7-day change | **done** | Market page, item profile, tooltip |
| Deals: Flip (below 14-day market value) | **done** | after the AH cut, 15% at the neutral house; margin setting |
| Deals: Rare finds (far below usual price) | **done** | percent setting |
| Deals: Vendor, Disenchant | had | Opportunities page |
| Tooltip: market value, cheapest, usual, 7-day, vendor beats AH | **done** | own switch, default on |
| Price alerts (below / above), watchlist | **done** | once per crossing; `/gf alert`, `/gf watch` |
| Auto-scan on AH open, every 15 minutes | **done, off by default** | native provider only |
| Price chart per item | **done** | bars per day on the item profile |
| Crafting profit with cheaper of vendor or AH per reagent | had | Crafting, Build & Sell |
| Gold in and out by source | had | `Flow`, Dashboard |
| Bags and bank worth | had | Characters, Overview |
| Vendor prices and recipes learned in game | had | |
| TSM / Auctionator prices | had | used first only if they return prices |
| Market overview: index, top gainers and losers | next | needs history of many items (done) |
| Resets (thin markets to buy out and relist) | next | "sold per day" is an estimate from quantity changes |
| P&L from AH mail invoices (today, 7d, 30d, all) | next | probe `GetInboxInvoiceInfo` on Forever first |
| Your auctions and bids list | next | |
| Quick sell (saved prices, post on click) | later | |
| Quick buy with a price cap | later | commodity buying is off in this release |
| Price ladder on commodities | later | same |
| Lab (backtests on past prices) | later | needs weeks of history |
| Loot tables (29 dungeons) | ask | the data is not ours; needs our own source |
| Shipped daily price data (Goonberg Data) | ask | needs our own collector and Blizzard API credentials |
| Guild price sync, partner ledger, leaderboard | ask | accepts data from other players: validation and rate limits first |
| Auctionator history import | later | |

## Size and speed of the history store

Measured on a synthetic full auction house (15,000 items, 50,000 listings, 30 days of history):
scan to per-item prices 0.015 s, recording a scan 0.005 s, first scan of a new day 0.22 s (it closes
yesterday for every item), deals over all items 0.17 s (cached per scan). Saved size is about 8.5 MB in
this worst case; a real market has fewer items and fewer full days.
