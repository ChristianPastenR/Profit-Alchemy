# Profit-Alchemy

Addon Lua para **WoW Forever 1.60.1**, interfaz **16001** (tipo de juego `camelot`, familia `mainline`). Calcula el margen de fabricación de las recetas de Alquimia, compra sus materiales y lleva un registro de compras y ventas. Antes se llamó **Alquimia Rentable** (`AlquimiaRentable`) y **Alquimia Ganancias** (`AlquimiaGanancias`).

- **Proyecto (se trabaja aquí):** `C:\Users\C_EIC\Documents\Profit-Alchemy`, repositorio git preparado para GitHub.
- **Instalado en el juego:** `C:\World of Warcraft\_forever_\Interface\AddOns\Profit-Alchemy`, una copia que genera `scripts\build.ps1 -Install`. No editar allí: cada instalación la reemplaza.
- Desarrollado con Claude (Anthropic) mediante Kiro.

## Idiomas

El código usa el texto en español latino como clave (`L["…"]`). `Locales.lua` define `addon.L`, `addon.RegisterLanguage`, `addon.Languages()`, `addon.Language()`, `addon.SetLanguage(código)`, `addon.Localize(control, clave)` para textos fijos y `addon.OnLanguageChanged(función)` para redibujar. Cada idioma está en `Languages\<código>\Strings.lua` (nombre del idioma y traducciones) con su `flag.tga` de 64×32. Idiomas: `enUS` (por defecto), `esES` y `esMX`. Los dos españoles solo listan las diferencias con las claves. El idioma se guarda en `ProfitAlchemyDB.language` y se aplica al cargar las variables (`ADDON_LOADED`) y al cambiarlo desde el menú, sin recargar. `scripts\build.ps1` falla si al inglés le falta una clave, si una traducción tiene marcadores distintos o si sobra una clave. Los textos que se guardan como dato (motivos de `recipe.unavailable`, etiquetas de tablas) se traducen al mostrarlos con `L[valor]`.

## Flujo en el juego

1. Abrir la profesión **Alquimia** del personaje para cargar el catálogo de recetas aprendidas y sin aprender. Si el cliente usa el catálogo filtrado, la captura necesita la búsqueda y los filtros de profesión limpios.
2. Abrir la casa de subastas y pulsar la pestaña **Alquimia**. La vista queda dentro de la ventana de la subasta, como las pestañas de Auctionator. `/alqui` y el botón «Catálogo» del registro llevan a esa pestaña con la subasta abierta; sin ella abren o cierran una ventana flotante con la misma vista. El botón del minimapa abre el registro (ver más abajo).
3. Marcar las categorías en el desplegable (Frascos, Elixires, Pociones, Transmutaciones, Otros). La lista y el escaneo usan solo las marcadas. Cambiarlas durante un escaneo reinicia la vuelta con las nuevas. La primera vez se marcan todas menos Transmutaciones; se guarda en `ProfitAlchemyDB.categories`.
4. Elegir el orden en **Ordenar**: Mayor ganancia (por defecto), Más rentables (%) (ganancia dividida por el coste de materiales), Más baratos de hacer (menor coste de materiales) o Se venden más caro (mayor venta neta). Las recetas sin ese dato quedan al final. Se guarda en `ProfitAlchemyDB.sortMode`. La segunda línea de cada receta muestra «gana N %» o «pierde N %».
5. Pulsar **Escanear subasta**. El listado se ordena por ganancia a medida que llegan los precios. El escaneo repite rondas hasta **Detener escaneo** o hasta cerrar la subasta.
6. Pulsar una receta para abrir **Compras** a la derecha (440 px). La lista se estrecha a receta y ganancia. En **Fabricaciones** (botones − y +, Mayús de 10 en 10) se elige cuántas veces se fabricará. La tabla muestra cada material con lo que necesitas, lo que tienes en las bolsas, lo ya comprado en esta sesión y lo que falta. El resumen da el coste total de materiales, lo que hay que gastar, la venta neta y la ganancia (total y por fabricación). **Comprar materiales** compra lo que falta de todos los materiales: toma el precio más bajo y, si no alcanza, los siguientes, pero solo las unidades más baratas que en el comerciante; la diferencia queda para el comerciante y no se compra en la subasta; para lotes indivisibles elige la combinación más barata que cubre la cantidad. WoW exige un clic por cada compra (`StartCommoditiesPurchase` y `PlaceBid` tienen restricción de hardware), así que el botón pasa a **Continuar (2/3)…** entre materiales. El precio final se confirma solo si no subió; si subió aparece **Confirmar / Saltar / Cancelar todo**. Si el cliente bloquea la confirmación automática (`ADDON_ACTION_BLOCKED`), se pide confirmar con un clic durante el resto de la sesión. Mientras compras, el escaneo general queda en pausa (**Reanudar escaneo**). Los materiales que conviene comprar al comerciante (su precio no supera la oferta más barata) se marcan en naranja: nombre, fondo de la fila, «comerciante · Nc c/u», o en la mezcla «5 subasta · 3 comerciante» con solo la parte del comerciante en naranja, y el recordatorio final «Al comerciante: …». Si la subasta es más barata que el comerciante aparece «subasta (más barato)» en verde. El tooltip de la lista principal marca esos materiales con «(comerciante)».

**Registro**: el clic izquierdo en el botón del minimapa (o `/alqui registro`) abre el «Registro de Alquimia»; el clic derecho abre el menú del botón. Anota, solo para objetos del catálogo (productos, materiales y fórmulas), las compras en la subasta (por cantidad y por lote), las publicaciones (con depósito, precio y duración), las ventas en la subasta (al aviso del chat `ERR_AUCTION_SOLD_S` queda «en el correo» y al cobrar con `TakeInboxMoney` se completa con lo recibido) y las compras y ventas con comerciantes (`BuyMerchantItem`, `C_Container.UseContainerItem` con el comerciante abierto). Todo se observa con `hooksecurefunc`, así que cuenta igual desde este addon, la interfaz de Blizzard o Auctionator. Se guarda en `ProfitAlchemyDB.log` (máximo 1000 líneas) y la ventana filtra por tipo y periodo y muestra gastado, ingresado y balance.

Fabricar y Vender se quitaron a pedido del usuario (copia en la carpeta temporal `kiro-lua\eliminados-*`).

El tooltip de cada receta muestra, debajo de «Aprendida», el efecto del producto (la línea «Uso:» de su tooltip o la descripción de su hechizo).

## Archivos y puntos de entrada

| Archivo | Responsabilidad |
| --- | --- |
| `Profit-Alchemy.toc` | Interfaz, variables por personaje y orden de carga. `## Version: @project-version@` se reemplaza al empaquetar. |
| `Locales.lua` y `Languages\` | Idiomas (ver arriba). |
| `Recetas.lua` | Captura la profesión con `C_TradeSkillUI` y conserva el catálogo. `addon.GetRecipes()`. |
| `Subastas.lua` | Cola de consultas de `C_AuctionHouse`. `addon.ScanPrices(itemIDs, onProgress, onDone)`, `addon.CancelScan()`, `addon.IsAuctionOpen()`, `addon.ListenEvents(frame, ...)`. |
| `Principal.lua` | La vista (`addon.View`): barra de controles, categorías, lista, tooltip, precios, margen y rondas. Expone `addon.Preferences()`, `addon.Money()`, `addon.PurchaseCost()`, `addon.VendorPrice()`, `addon.Commission()`, `addon.SetCompact()` `addon.PauseForPurchase()` y `addon.LogoTexture`. |
| `Compras.lua` | Panel derecho (`addon.ShoppingPanel`): fabricaciones, materiales con inventario (`C_Item.GetItemCount`), resumen y compra de todos los materiales con `StartCommoditiesPurchase` / `ConfirmCommoditiesPurchase` y `PlaceBid`. Expone `addon.ShowShopping(recipe, itemID)`, `addon.IsShoppingBusy()`, `addon.CloseShopping()` y `addon.RefreshShopping()`. |
| `Registro.lua` | Captura de compras, publicaciones y ventas de alquimia y ventana del registro. `addon.ToggleLog()`. |
| `Pestana.lua` | Pestaña dentro de la subasta y ventana flotante. Usa LibAHTab si Auctionator la cargó y, si no, un mecanismo propio equivalente (`SetDisplayMode({})`). Expone `addon.OpenAuctionTab()`, `addon.IsAuctionTabOpen()`, `addon.Toggle()` y `addon.FindAtAuction(recipe, itemID)`. |
| `Minimapa.lua` | Botón del minimapa con el logo. Clic izquierdo: registro. Clic derecho: menú (`MenuUtil.CreateContextMenu`) con registro e idioma (bandera y nombre). Ángulo por defecto 155°, porque GearQuest, OpenMap y UndermineRealsTracker usan 200° y el clic llegaba al botón de encima. Guarda ángulo y visibilidad en `ProfitAlchemyDB.minimap`. `addon.ShowMinimapMenu()`, `addon.ToggleMinimapButton()`. |
| `Media\logo.tga`, `logo.png` | Logo del juego (64×64) y de CurseForge/GitHub (512×512). Los genera `scripts\make-art.py`. |
| `scripts\build.ps1` | Revisa .toc, codificación, sintaxis (si hay `luac`) y traducciones; arma `dist\Profit-Alchemy\`, el zip `dist\Profit-Alchemy-<versión>.zip` y, con `-Install`, la copia del juego. |
| `scripts\migrate-saved-variables.ps1` | Copia los datos guardados de `AlquimiaRentable.lua` o `AlquimiaGanancias.lua` a `Profit-Alchemy.lua`. |
| `.pkgmeta`, `.github\workflows\release.yml` | Empaquetado con el BigWigs packager al subir una etiqueta `v*`: release en GitHub y, con `## X-Curse-Project-ID` y el secreto `CF_API_KEY`, subida a CurseForge. |

Variables guardadas por personaje: `ProfitAlchemyRecipes` (catálogo) y `ProfitAlchemyDB` (preferencias, categorías, fabricaciones, precios de comerciantes y botón del minimapa). Las cotizaciones de subasta son de sesión. La columna Mercado y el conteo de bajas se quitaron a pedido del usuario.

## Cómo interpretar los valores

- **Ganancia** es la venta estimada al menor precio publicado por el rendimiento mínimo, menos la comisión y el coste de materiales. El coste respeta los lotes indivisibles. **Precio receta** es un coste aparte.
- En Compras, el gasto recorre las ofertas de menor a mayor precio para la cantidad pedida, y la venta neta usa el menor precio publicado del producto para todas las unidades, así que es optimista con cantidades grandes.
- En el callback del escáner, `{}` indica consulta completada sin ofertas y `nil` consulta sin confirmar.

## Escáner y objetos sin ofertas

En Forever, un objeto sin ofertas puede recibir respuesta del servidor (`AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED`) sin evento de resultados. Si el servidor responde dos veces sin resultados, el objeto queda como `{}`. Una consulta descartada se repite sin contar como intento, y un objeto cuya ficha no carga en 5 s queda sin confirmar.

## Estado de verificación

Lua 5.1 sin errores de sintaxis ni globales accidentales. Una simulación de la API de WoW (con las variables guardadas reales y, aparte, con la LibAHTab de Auctionator) cubrió: ventana flotante, tooltip con efecto, categorías y escaneo limitado (120 objetos con solo Elixires, 139 con Elixires y Frascos), cambio de categoría a mitad de vuelta, pestaña dentro de la subasta y salida por pestaña nativa, Compras con 5 fabricaciones, compra por cantidad con confirmación, compra de lote, falta de oro, cancelación y cierre.

Pendiente de confirmar en el cliente real: las medidas de la vista dentro de la ventana de la subasta (800×538) y que el servidor de Forever responda a `StartCommoditiesPurchase` con `COMMODITY_PRICE_UPDATED` como en retail. Tras cambiar el `.toc` o añadir archivos hay que reiniciar WoW; `/reload` basta para cambios dentro de los `.lua`. Flujo de trabajo: editar en el proyecto, ejecutar `scripts\build.ps1 -Install` y hacer `/reload`.
