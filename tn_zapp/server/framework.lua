ZappFramework = {}
local providers = {
    { id = 'qbx', resource = 'qbx_core' },
    { id = 'qb', resource = 'qb-core' },
    { id = 'esx', resource = 'es_extended' },
}

local function qbIdentity(player)
    if not player then return nil end
    local data = player.PlayerData
    local info = data.charinfo or {}
    local name = ((info.firstname or '') .. ' ' .. (info.lastname or '')):match('^%s*(.-)%s*$')
    return { id = data.citizenid, name = name ~= '' and name or data.name or data.citizenid }
end

local function qbSource(player)
    return player and player.PlayerData.source
end

local function qbItemCount(player, item)
    local count = 0
    for _, entry in pairs(player and player.PlayerData.items or {}) do
        if type(entry) == 'table' and entry.name == item then
            count = count + (tonumber(entry.amount or entry.count) or 0)
        end
    end
    return count
end

local function qbxAdapter()
    local core = exports.qbx_core
    return {
        user = function(src) return qbIdentity(core:GetPlayer(src)) end,
        source = function(id) return qbSource(core:GetPlayerByCitizenId(id)) end,
        balance = function(id) return core:GetMoney(id, 'bank') or 0 end,
        charge = function(id, amount, reason) return core:RemoveMoney(id, 'bank', amount, reason) == true end,
        credit = function(id, amount, reason) return core:AddMoney(id, 'bank', amount, reason) == true end,
        itemCount = function(src, item) return qbItemCount(core:GetPlayer(src), item) end,
        vehicleLabel = function(model, signed, unsigned)
            local vehicles = core:GetVehiclesByHash()
            local vehicle = vehicles[model] or vehicles[signed] or vehicles[unsigned]
            return vehicle and vehicle.name
        end,
    }
end

local function qbAdapter()
    local core = exports['qb-core']:GetCoreObject()
    local find = core.Functions.GetPlayerByCitizenId
    local function money(method, id, amount, reason)
        local player = find(id)
        if not player then return false, 'offline' end
        return player.Functions[method]('bank', amount, reason) == true
    end
    return {
        user = function(src) return qbIdentity(core.Functions.GetPlayer(src)) end,
        source = function(id) return qbSource(find(id)) end,
        balance = function(id)
            local player = find(id)
            return player and player.Functions.GetMoney('bank') or 0
        end,
        charge = function(id, amount, reason) return money('RemoveMoney', id, amount, reason) end,
        credit = function(id, amount, reason) return money('AddMoney', id, amount, reason) end,
        itemCount = function(src, item) return qbItemCount(core.Functions.GetPlayer(src), item) end,
        vehicleLabel = function(model, signed, unsigned)
            local vehicles = core.Shared.VehicleHashes or {}
            local vehicle = vehicles[model] or vehicles[signed] or vehicles[unsigned]
            return vehicle and vehicle.name
        end,
    }
end

local function esxAdapter()
    local core = exports.es_extended:getSharedObject()
    local function find(id)
        local identifier = id:match('^esx:(.+)$')
        return identifier and core.GetPlayerFromIdentifier(identifier)
    end
    local function money(method, id, amount, reason)
        local player = find(id)
        if not player then return false, 'offline' end
        local account = player.getAccount('bank')
        if not account or (method == 'removeAccountMoney' and (tonumber(account.money) or 0) < amount) then return false end
        return player[method]('bank', amount, reason) ~= false
    end
    return {
        user = function(src)
            local player = core.GetPlayerFromId(src)
            if not player then return nil end
            return { id = 'esx:' .. player.getIdentifier(), name = player.getName() or GetPlayerName(src) }
        end,
        source = function(id)
            local player = find(id)
            return player and player.source
        end,
        balance = function(id)
            local player = find(id)
            local account = player and player.getAccount('bank')
            return account and tonumber(account.money) or 0
        end,
        charge = function(id, amount, reason) return money('removeAccountMoney', id, amount, reason) end,
        credit = function(id, amount, reason) return money('addAccountMoney', id, amount, reason) end,
        itemCount = function(src, item)
            local player = core.GetPlayerFromId(src)
            local entry = player and player.getInventoryItem(item)
            return entry and entry.count or 0
        end,
    }
end

local adapters = { qbx = qbxAdapter, qb = qbAdapter, esx = esxAdapter }

function ZappFramework.start(selection)
    selection = selection or Config.Integrations.Framework
    for _, provider in ipairs(providers) do
        if (selection == 'auto' or selection == provider.id) and GetResourceState(provider.resource) == 'started' then
            ZappFramework.adapter = adapters[provider.id]()
            return provider.id, provider.resource
        end
    end
    error(('[tn_zapp] Framework %s unavailable. Start qbx_core, qb-core or es_extended before tn_zapp.'):format(tostring(selection)))
end
