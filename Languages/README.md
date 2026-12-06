# Languages / Idiomas

Each folder is one language of the interface. / Cada carpeta es un idioma de la interfaz.

| Folder | Language | Translator |
| --- | --- | --- |
| `enUS` | English (default) | Claude (Anthropic) |
| `esES` | Español (España) | Claude (Anthropic) |
| `esMX` | Español (Latinoamérica) | Claude (Anthropic) |

Each folder contains: / Cada carpeta contiene:

- `Strings.lua`: the translations and the credits (`name`, `translator`).
- `flag.tga`: the flag shown in the language menu, 64×32 px, 32-bit TGA.

## How the keys work

The code uses the Latin American Spanish text as the key: `L["Comprar materiales"]`. A translation maps that key to the new text:

```lua
["Comprar materiales · %s"] = "Buy materials · %s",
```

Keep the placeholders (`%s`, `%d`, `%%`), the colour codes (`|cffRRGGBB` … `|r`) and any leading or trailing spaces exactly as in the key. A missing key falls back to the Spanish text, so a partial translation still works. `esES` and `esMX` only list the lines that differ from the neutral Spanish keys.

## Add a language

1. Copy `enUS` to a new folder named after the WoW locale code, for example `ptBR`.
2. In `Strings.lua`, change the first argument of `addon.RegisterLanguage` to the new code, set `name` (in that language) and `translator`, and translate the right-hand side of every line.
3. Replace `flag.tga` with the new flag (64×32, 32-bit TGA). `scripts/make-art.py` shows how the current flags are drawn.
4. Add `Languages\ptBR\Strings.lua` to `Profit-Alchemy.toc`, after the other languages.
5. Run `scripts/build.ps1`: it lists keys that are missing or have different placeholders.

---

## Cómo funcionan las claves

El código usa el texto en español latino como clave: `L["Comprar materiales"]`. Una traducción asigna a esa clave el texto nuevo. Conserva los marcadores (`%s`, `%d`, `%%`), los códigos de color y los espacios del principio o del final. Si falta una clave se muestra el texto en español.

## Añadir un idioma

1. Copia `enUS` a una carpeta nueva con el código de idioma de WoW, por ejemplo `ptBR`.
2. En `Strings.lua` cambia el código en `addon.RegisterLanguage`, pon `name` (en ese idioma) y `translator`, y traduce la parte derecha de cada línea.
3. Cambia `flag.tga` por la bandera nueva (64×32, TGA de 32 bits).
4. Añade `Languages\ptBR\Strings.lua` a `Profit-Alchemy.toc`, después de los otros idiomas.
5. Ejecuta `scripts/build.ps1`: avisa de claves que faltan o con marcadores distintos.
