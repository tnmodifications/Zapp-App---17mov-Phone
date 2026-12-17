ZappVehicleLabels = {}
local overrides = {}

for model, label in pairs(Config.VehicleLabels) do
    local hash = joaat(model) % 4294967296
    overrides[hash] = ZappService.cleanText(label, 80):match('^%s*(.-)%s*$')
end

function ZappVehicleLabels.get(model)
    local override = overrides[model % 4294967296]
    if override and override ~= '' then return override end

    local lookup = ZappFramework.adapter.vehicleLabel
    if not lookup then return nil end
    local unsigned = model % 4294967296
    local signed = unsigned >= 2147483648 and unsigned - 4294967296 or unsigned
    local label = lookup(model, signed, unsigned)
    if type(label) == 'string' and label ~= '' then return label end
end
