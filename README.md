<p align="center"><img src="logo.png" width="160" alt="Profit-Alchemy logo"></p>

# Profit-Alchemy

World of Warcraft addon for **WoW Forever** (interface 16001) that shows which alchemy recipes make money at the auction house and buys the materials for you.

*[Leer en español](#español)*

## Features

- **Alchemy tab in the auction house.** The catalog of your alchemy recipes, learned or not, sits inside the auction house window like Auctionator's tabs.
- **Profit per craft.** A scan of the auction house gives, for each recipe, the material cost, the net sale after the auction fee (5 % faction, 15 % neutral) and the profit. Filter by category (flasks, elixirs, potions, transmutations, other) and sort by highest profit, best return, cheapest to craft or highest sale price. Only the selected categories are scanned.
- **Buy materials.** Choose how many crafts you want. The addon subtracts what is already in your bags and buys the rest, cheapest listings first and moving to the next price when there are not enough. Materials that are cheaper at a vendor are marked in orange and left for you to buy there.
- **Purchase and sales log.** Auction purchases, postings and sales (completed when you collect the gold from the mail), and vendor purchases and sales of alchemy items, with totals spent, earned and the balance.
- **Languages.** English (default), Spanish (Spain) and Spanish (Latin America), switched live from the minimap button menu.

## Usage

1. Open your Alchemy profession once so the addon can read your recipes.
2. At the auction house, click the **Alchemy** tab and press **Scan auctions**.
3. Click a recipe to open the shopping panel, set the number of crafts and press **Buy materials**. WoW requires one click per purchase, so the button becomes **Continue (2/3)** between materials.

Minimap button: left-click opens the log; right-click opens the menu with the catalog, the log, the language and an option to hide the button. Drag it to move it.

Commands: `/alqui` or `/profitalchemy` opens the catalog; `/alqui registro` opens the log; `/alqui idioma` opens the language menu; `/alqui boton` hides or shows the minimap button.

## Installation

Download the zip from CurseForge or from the GitHub releases and extract the `Profit-Alchemy` folder into `World of Warcraft\_forever_\Interface\AddOns\`.

## Development

| Path | What it is |
| --- | --- |
| `Profit-Alchemy.toc` | Addon manifest. `@project-version@` is replaced when packaging. |
| `*.lua` | Addon code (comments in Spanish). |
| `Languages/` | One folder per language with `Strings.lua` and `flag.tga`. See [Languages/README.md](Languages/README.md). |
| `Media/logo.tga` | In-game logo. |
| `logo.png` | Logo for CurseForge and GitHub. |
| `scripts/build.ps1` | Checks the code and translations, builds `dist/Profit-Alchemy-<version>.zip` and, with `-Install`, copies the addon into WoW. |
| `scripts/make-art.py` | Draws the logo and flags (needs Pillow). |
| `scripts/migrate-saved-variables.ps1` | Copies saved data from the old names (*AlquimiaRentable*, *AlquimiaGanancias*). |
| `docs/` | Development notes and the CurseForge description. |

Build and install locally:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build.ps1 -Install
```

Then `/reload` in game (restart WoW if the `.toc` changed).

### Releasing

- **GitHub + CurseForge:** push a tag such as `v1.2.0`. The workflow in `.github/workflows/release.yml` builds the package with the BigWigs packager and creates a GitHub release. To upload to CurseForge as well, add `## X-Curse-Project-ID: <id>` to the `.toc` and the `CF_API_KEY` secret to the repository.
- **Manual:** run `scripts\build.ps1` and upload `dist\Profit-Alchemy-<version>.zip` on CurseForge, choosing the WoW Forever game version.

## Credits

Created by ChristianPastenR. Developed with the help of **Claude** (Anthropic), using Kiro. English and Spanish translations by Claude.

License: [MIT](LICENSE).

---

## Español

Addon de World of Warcraft para **WoW Forever** (interfaz 16001) que muestra qué recetas de alquimia dejan ganancia en la casa de subastas y compra los materiales por ti.

- **Pestaña Alquimia en la subasta** con el catálogo de tus recetas, aprendidas o no.
- **Ganancia por fabricación:** coste de materiales, venta neta tras la comisión y ganancia, con filtros por categoría y varios órdenes. Solo se escanean las categorías marcadas.
- **Comprar materiales:** eliges cuántas fabricaciones, el addon descuenta lo que tienes en las bolsas y compra el resto del precio más bajo al siguiente. Lo que conviene comprar al comerciante sale en naranja.
- **Registro de compras y ventas** de objetos de alquimia, en la subasta y con comerciantes, con lo gastado, lo ingresado y el balance.
- **Idiomas:** inglés (por defecto), español de España y español latino, desde el menú del botón del minimapa.

Botón del minimapa: clic izquierdo abre el registro; clic derecho abre el menú (catálogo, registro, idioma y ocultar el botón).

Para compilar e instalar en el juego: `powershell -ExecutionPolicy Bypass -File scripts\build.ps1 -Install`. Para traducir a otro idioma, sigue [Languages/README.md](Languages/README.md).

Creado por ChristianPastenR. Desarrollado con la ayuda de **Claude** (Anthropic), usando Kiro.
