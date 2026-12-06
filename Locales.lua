local addonName, addon = ...

-- Idiomas de la interfaz.
-- El código usa el texto en español latino como clave: L["Comprar materiales"]. Cada idioma vive en
-- su carpeta Languages\<código>\ con un Strings.lua (las traducciones y quién las hizo) y un
-- flag.tga (la bandera del menú). Ver Languages\README.md para añadir uno nuevo.
-- Si falta una traducción se muestra la clave. El idioma elegido se guarda en ProfitAlchemyDB.language.
local defaultLanguage = "enUS"
local languages, order = {}, {}
local current = defaultLanguage

addon.L = setmetatable({}, {
    __index = function(_, key)
        local language = languages[current]
        local text = language and language.strings[key]
        return text or key
    end,
})
local L = addon.L

-- Lo llama cada Languages\<código>\Strings.lua. `strings` puede ser vacío (español latino: son las claves).
function addon.RegisterLanguage(code, info, strings)
    if not languages[code] then order[#order + 1] = code end
    languages[code] = {
        code = code,
        name = info.name or code,
        translator = info.translator,
        flag = ("Interface\\AddOns\\%s\\Languages\\%s\\flag"):format(addonName, code),
        strings = strings or {},
    }
end

-- Idiomas registrados en el orden del .toc: { code, name, translator, flag }.
function addon.Languages()
    local list = {}
    for _, code in ipairs(order) do list[#list + 1] = languages[code] end
    return list
end

function addon.Language()
    return current
end

local fixed, listeners = {}, {}

-- Texto fijo de un control que se vuelve a poner al cambiar de idioma.
function addon.Localize(widget, key, method)
    method = method or "SetText"
    fixed[#fixed + 1] = { widget, key, method }
    widget[method](widget, L[key])
    return widget
end

-- Función que se ejecuta cada vez que cambia el idioma (para redibujar textos dinámicos).
function addon.OnLanguageChanged(callback)
    listeners[#listeners + 1] = callback
end

local function apply()
    for _, entry in ipairs(fixed) do
        entry[1][entry[3]](entry[1], L[entry[2]])
    end
    for _, callback in ipairs(listeners) do
        local ok, problem = pcall(callback)
        if not ok then geterrorhandler()(problem) end
    end
end

function addon.SetLanguage(code)
    if not languages[code] then return end
    ProfitAlchemyDB = ProfitAlchemyDB or {}
    ProfitAlchemyDB.language = code
    current = code
    apply()
end

-- Hasta que cargan las variables guardadas se usa el idioma por defecto (inglés).
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, _, loaded)
    if loaded ~= addonName then return end
    self:UnregisterEvent("ADDON_LOADED")
    local saved = type(ProfitAlchemyDB) == "table" and ProfitAlchemyDB.language
    current = languages[saved] and saved or defaultLanguage
    apply()
end)
