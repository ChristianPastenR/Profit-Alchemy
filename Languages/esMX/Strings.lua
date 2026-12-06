local _, addon = ...

-- Español de Latinoamérica. Los textos base del addon son un español neutro (las claves); aquí solo
-- van los que cambian en Latinoamérica. Lo que no aparece se muestra como en la clave.
addon.RegisterLanguage("esMX", { name = "Español (Latinoamérica)", translator = "Claude (Anthropic)" }, {
    ["%d recetas%s. Abre la subasta y pulsa «Escanear subasta»."] = "%d recetas%s. Abre la subasta y presiona «Escanear subasta».",
    ["Pulsa «Continuar» para %s."] = "Presiona «Continuar» para %s.",
    ["La subasta está ocupada. Pulsa «Continuar» en un momento."] = "La subasta está ocupada. Presiona «Continuar» en un momento.",
    ["Precios actualizados. Vuelve a pulsar «Comprar materiales»."] = "Precios actualizados. Vuelve a presionar «Comprar materiales».",
    ["¿Seguro? Pulsa otra vez"] = "¿Seguro? Presiona otra vez",
    ["Coste de materiales (%d %s)"] = "Costo de materiales (%d %s)",
})
