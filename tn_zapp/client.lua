local resource = GetCurrentResourceName()
local loaded, registered, routeBlip = false, false, nil

local function register()
    if GetResourceState('17mov_Phone') ~= 'started' then return end
    exports['17mov_Phone']:AddApplication({
        name = 'zapp', label = 'Zapp',
        ui = ('https://cfx-nui-%s/web/index.html'):format(resource),
        icon = ('https://cfx-nui-%s/web/icon.png'):format(resource),
        iconBackground = '#17191E', default = true, preInstalled = true, resourceName = resource, rating = 4.8,
    })
    registered = true
end
CreateThread(function() Wait(1000); register() end)
RegisterNetEvent('17mov_Phone:Client:Ready', register)
AddEventHandler('onClientResourceStart',function(name)if name=='17mov_Phone' then Wait(1000);register()end end)

RegisterNUICallback('Core:NuiLoaded',function(_,cb)
    loaded = true
    cb({ok = true, locale = ZappLocale, places = Config.Places})
end)
RegisterNUICallback('Zapp:Action',function(data,cb)
    if type(data)~='table' then cb({ok=false,error=ZappText('invalid_request')});return end
    local action, payload = data.action, data.data or {}
    if type(payload)~='table' then cb({ok=false,error=ZappText('invalid_request')});return end
    if action=='request' then
        local at=GetEntityCoords(PlayerPedId())
        local hash=GetStreetNameAtCoord(at.x,at.y,at.z)
        payload.pickupLabel=GetStreetNameFromHashKey(hash)
    end
    if action=='online' and payload.online==true then
        local ped, car = PlayerPedId(), GetVehiclePedIsIn(PlayerPedId(),false)
        local category
        for _,entry in ipairs(Config.Categories)do if entry.id==payload.category then category=entry end end
        if car==0 or GetPedInVehicleSeat(car,-1)~=ped or not IsThisModelACar(GetEntityModel(car)) then
            cb({ok=false,error=ZappText('driver_seat')});return
        end
        if not category or GetVehicleMaxNumberOfPassengers(car)+1 < category.seats then
            cb({ok=false,error=ZappText('vehicle_seats')});return
        end
        local model = GetEntityModel(car)
        local displayName = GetDisplayNameFromVehicleModel(model)
        local label = displayName and GetLabelText(displayName)
        local function validName(name)
            return type(name) == 'string' and name ~= '' and name ~= 'NULL' and name ~= 'CARNOTFOUND'
        end
        payload.vehicleModel = model
        payload.vehicle = validName(label) and label or (validName(displayName) and displayName or nil)
    end
    local ok,response=pcall(lib.callback.await,'tn_zapp:rpc',false,action,payload)
    if ok and response and response.state and not response.state.active and routeBlip then RemoveBlip(routeBlip);routeBlip=nil end
    cb(ok and response or {ok=false,error=ZappText('unavailable')})
end)
RegisterNUICallback('Zapp:Waypoint',function(_,cb)
    local blip=GetFirstBlipInfoId(8)
    if not DoesBlipExist(blip)then cb({ok=false,error=ZappText('waypoint_missing')});return end
    local at=GetBlipInfoIdCoord(blip)
    local found,z=GetGroundZFor_3dCoord(at.x,at.y,1000.0,false)
    local streetHash=GetStreetNameAtCoord(at.x,at.y,at.z)
    local street=GetStreetNameFromHashKey(streetHash)
    cb({ok=true,destination={x=at.x,y=at.y,z=found and z or at.z},label=street~='' and street or ZappText('gps_destination')})
end)
RegisterNUICallback('Zapp:Navigate',function(data,cb)
    local x,y=tonumber(data.x),tonumber(data.y)
    if not x or not y or math.abs(x)>15000 or math.abs(y)>15000 then cb({ok=false});return end
    SetNewWaypoint(x,y)
    if routeBlip then RemoveBlip(routeBlip)end
    routeBlip=AddBlipForCoord(x,y,tonumber(data.z)or 0)
    SetBlipSprite(routeBlip,280);SetBlipColour(routeBlip,5);SetBlipRoute(routeBlip,true);SetBlipRouteColour(routeBlip,5)
    cb({ok=true})
end)
RegisterNetEvent('tn_zapp:changed',function()
    if loaded then pcall(function()exports['17mov_Phone']:SendAppMessage('zapp',{action='Zapp:Refresh',payload={}})end)end
end)
AddEventHandler('onResourceStop',function(name)
    if name~=resource then return end
    if routeBlip then RemoveBlip(routeBlip)end
    if registered and GetResourceState('17mov_Phone')=='started' then pcall(function()exports['17mov_Phone']:RemoveApplication('zapp',resource)end)end
end)
