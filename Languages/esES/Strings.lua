local _, addon = ...

-- Español de España. Los textos base del addon son un español neutro (las claves); aquí solo van los
-- que cambian en España. Lo que no aparece se muestra como en la clave.
addon.RegisterLanguage("esES", { name = "Español (España)", translator = "Claude (Anthropic)" }, {
    ["Cerraste la casa de subastas."] = "Has cerrado la casa de subastas.",
    ["El juego rechazó el inicio del escaneo."] = "El juego ha rechazado el inicio del escaneo.",
    ["Listo: compraste %d materiales por %s. Llegan por correo."] = "Listo: has comprado %d materiales por %s. Llegan por correo.",
    ["No se compró nada."] = "No se ha comprado nada.",
    ["No se compró %s: %s. "] = "No se ha comprado %s: %s. ",
    ["no se compró"] = "no se ha comprado",
    ["el servidor no respondió"] = "el servidor no ha respondido",
    ["el lote cambió"] = "el lote ha cambiado",
    ["|cffff6a70El precio subió.|r Confirma la compra"] = "|cffff6a70El precio ha subido.|r Confirma la compra",
    ["la cotización venció"] = "la cotización ha caducado",
    ["la compra falló"] = "la compra ha fallado",
    ["la subasta rechazó el lote"] = "la subasta ha rechazado el lote",
    ["No se recibió respuesta de la subasta."] = "No se ha recibido respuesta de la subasta.",
    ["No se cargó el panel de compras. Reinicia el juego."] = "No se ha cargado el panel de compras. Reinicia el juego.",
    ["Vendida. El importe se anota al cobrarla en el correo."] = "Vendida. El importe se apunta al cobrarla en el correo.",
})
