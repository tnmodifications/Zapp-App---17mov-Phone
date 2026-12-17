ZappInventory = {}

local providers = {
    { id = 'ox', resource = 'ox_inventory', count = function(src, item)
        return exports.ox_inventory:Search(src, 'count', item)
    end },
    { id = 'qs', resource = 'qs-inventory', count = function(src, item)
        return exports['qs-inventory']:GetItemTotalAmount(src, item)
    end },
    { id = 'qb', resource = 'qb-inventory', count = function(src, item)
        return exports['qb-inventory']:HasItem(src, item, 1) and 1 or 0
    end },
}

function ZappInventory.hasPhone(src)
    local item = Config.Integrations.PhoneItem
    if item == false then return true end
    local selection = Config.Integrations.Inventory
    for _, provider in ipairs(providers) do
        if (selection == 'auto' or selection == provider.id) and GetResourceState(provider.resource) == 'started' then
            return (tonumber(provider.count(src, item)) or 0) > 0
        end
    end
    if selection == 'auto' or selection == 'framework' then
        return (tonumber(ZappFramework.adapter.itemCount(src, item)) or 0) > 0
    end
    return false
end
