local function loadLocale(language)
    if type(language) ~= 'string' or not language:match('^[a-z][a-z]$') then return nil end
    local raw = LoadResourceFile(GetCurrentResourceName(), ('locales/%s.json'):format(language))
    if not raw then return nil end
    local ok, messages = pcall(json.decode, raw)
    return ok and type(messages) == 'table' and messages or nil
end

ZappLocale = assert(loadLocale('en'), '[tn_zapp] Missing or invalid locales/en.json')
local selected = Config.Locale ~= 'en' and loadLocale(Config.Locale)
if selected then
    for key, message in pairs(selected) do
        if type(message) == 'string' then ZappLocale[key] = message end
    end
end

function ZappText(key, ...)
    local message = ZappLocale[key] or key
    if select('#', ...) == 0 then return message end
    return message:format(...)
end
