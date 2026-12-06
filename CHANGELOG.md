# Changelog

## [1.2.0] - 2026-12-06

- Renamed to **Profit-Alchemy** (previously *Alquimia Rentable* / *Alquimia Ganancias*). Saved data can be moved with `scripts/migrate-saved-variables.ps1`.
- Interface in English (default), Spanish (Spain) and Spanish (Latin America), switchable live from the minimap button menu, with flags and translator credits. Translations live in `Languages/`.
- New logo, used as the addon icon, on the minimap button and in the windows.
- Minimap button: left-click opens the purchase and sales log, right-click opens a menu (catalog, log, language, hide). Default position moved to 155° so it no longer sits under other addons' buttons at 200°.
- Purchase and sales log for alchemy items: auction purchases, postings, auction sales (collected from the mail) and vendor purchases and sales, with filters and totals.
- Removed the Craft and Sell buttons.
- Packaging: `.pkgmeta`, GitHub release workflow and `scripts/build.ps1`.

## [1.1.0] - 2026-12-06

- The catalog lives inside an **Alchemy** tab of the auction house window (shares tabs with Auctionator through LibAHTab).
- **Buy materials** buys everything missing for N crafts, after subtracting what is in your bags. It takes the cheapest listings first and moves to the next price when there are not enough; it never pays more than a vendor would.
- Materials that are cheaper at a vendor are highlighted in orange and left for you to buy there.
- Category filter with several choices, which also limits the scan to those categories.
- Sorting: highest profit, best return (%), cheapest to craft and highest sale price.
- Product effect shown in the recipe tooltip.
- Faster scan: items with no listings no longer wait 12 seconds each.

## [1.0.0]

- First version (*Alquimia Ganancias*): recipe catalog, auction scan and profit per craft.
