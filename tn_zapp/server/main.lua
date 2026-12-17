local ready, busy, service, tips = false, false, nil, nil
local rateLimits, profiles, cached, departing = {}, {}, {}, {}
local frameworkId, frameworkResource

local function user(src)
    return ZappFramework.adapter.user(src)
end
local function sourceFor(id)
    return ZappFramework.adapter.source(id)
end
local function position(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or not DoesEntityExist(ped) then return nil end
    local coords = GetEntityCoords(ped)
    return { x = coords.x, y = coords.y, z = coords.z, bucket = GetPlayerRoutingBucket(src) }
end
local function vehicle(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return nil end
    local car = GetVehiclePedIsIn(ped, false)
    if car == 0 or not DoesEntityExist(car) or GetPedInVehicleSeat(car, -1) ~= ped or GetVehicleType(car) ~= 'automobile' then return nil end
    return { netId = NetworkGetNetworkIdFromEntity(car), plate = GetVehicleNumberPlateText(car),
        model = GetEntityModel(car) }
end
local function changed(id, message)
    local src = sourceFor(id)
    if not src then return end
    TriggerClientEvent('tn_zapp:changed', src)
    if not message then return end
    pcall(function()
        exports['17mov_Phone']:SendNotificationToSrc(src, {
            app = 'zapp', title = 'Zapp', message = message,
            data = { href = '/zapp', alwaysShow = true },
        })
    end)
end
local function cache(id)
    local entry = cached[id]
    if entry and entry.expires > os.time() then return entry end
    local rows = MySQL.query.await([[
        SELECT id, passenger, driver, status, fare, refunded, paid, rating, tip, tip_state, data, created_at
        FROM tn_zapp_rides WHERE passenger = ? OR driver = ? ORDER BY id DESC LIMIT 25
    ]], { id, id }) or {}
    local history = {}
    for _, row in ipairs(rows) do
        local ok, data = pcall(json.decode, row.data)
        if ok and type(data) == 'table' then
            history[#history+1] = { id = row.id, role = row.passenger == id and 'passenger' or 'driver', status = row.status,
                fare = row.fare, paid = row.paid, refunded = row.refunded, rating = row.rating or false, tip = tonumber(row.tip) or 0, tipState = row.tip_state,
                name = row.passenger == id and data.driverName or data.passengerName,
                pickupLabel = data.pickupLabel, destinationLabel = data.destinationLabel,
                category = data.category, distance = data.distance, created = row.created_at }
        end
    end
    local stats = MySQL.single.await([[
        SELECT COALESCE(SUM(status='completed'),0) AS trips, COALESCE(SUM(paid + IF(tip_state='paid',tip,0)),0) AS earnings, AVG(rating) AS rating, COUNT(rating) AS ratings
        FROM tn_zapp_rides WHERE driver = ? AND status IN ('completed','cancelled')
    ]], { id }) or {}
    entry = { history = history, stats = { trips = tonumber(stats.trips) or 0, earnings = tonumber(stats.earnings) or 0,
        rating = tonumber(stats.rating) or false, ratings = tonumber(stats.ratings) or 0 }, expires = os.time() + 15 }
    cached[id] = entry
    return entry
end
local function profile(who)
    if not profiles[who.id] then
        MySQL.insert.await('INSERT INTO tn_zapp_profiles (citizenid, name) VALUES (?, ?) ON DUPLICATE KEY UPDATE name=VALUES(name)', {who.id,who.name})
        profiles[who.id] = MySQL.single.await('SELECT name, bio, avatar, rate FROM tn_zapp_profiles WHERE citizenid = ?', {who.id})
    end
    return profiles[who.id]
end
local function save(ride)
    MySQL.update.await([[
        UPDATE tn_zapp_rides SET driver=NULLIF(?, ''), status=?, held=?, refunded=?, paid=?, data=? WHERE id=?
    ]], {ride.driver or '',ride.status,ride.held,ride.refunded,ride.paid,json.encode(ride),ride.id})
end
local function serialized(fn)
    local deadline = GetGameTimer() + 10000
    while busy and GetGameTimer() < deadline do Wait(10) end
    if busy then return {ok=false,error=ZappText('busy')} end
    busy = true
    local ok, response = xpcall(fn, function(err)
        if type(err) == 'table' and err.userMessage then return err.userMessage end
        return ZappText('request_failed')
    end)
    busy = false
    return ok and response or {ok=false,error=response}
end

local function migrateLegacyTables()
    local renames = {}
    for _, suffix in ipairs({ 'profiles', 'rides' }) do
        local old, new = 'frp_zapp_' .. suffix, 'tn_zapp_' .. suffix
        local rows = MySQL.query.await([[
            SELECT TABLE_NAME AS name FROM information_schema.TABLES
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN (?, ?)
        ]], { old, new })
        local existing = {}
        for _, row in ipairs(rows) do existing[row.name] = true end
        if existing[old] then
            if existing[new] then
                error(('[tn_zapp] Migration blocked: both %s and %s exist.'):format(old, new))
            end
            renames[#renames + 1] = ('%s TO %s'):format(old, new)
        end
    end
    if #renames > 0 then
        MySQL.query.await('RENAME TABLE ' .. table.concat(renames, ', '))
    end
end

local function extendCharacterIds()
    local columns = MySQL.query.await([[
        SELECT TABLE_NAME AS tableName, COLUMN_NAME AS columnName, CHARACTER_MAXIMUM_LENGTH AS maxLength
        FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE()
        AND ((TABLE_NAME = 'tn_zapp_profiles' AND COLUMN_NAME = 'citizenid')
          OR (TABLE_NAME = 'tn_zapp_rides' AND COLUMN_NAME IN ('passenger', 'driver')))
    ]])
    local schema = {
        tn_zapp_profiles = { citizenid = 'NOT NULL' },
        tn_zapp_rides = { passenger = 'NOT NULL', driver = 'DEFAULT NULL' },
    }
    for _, column in ipairs(columns) do
        local fields = schema[column.tableName]
        local constraint = fields and fields[column.columnName]
        if constraint and (tonumber(column.maxLength) or 0) < 100 then
            MySQL.query.await(('ALTER TABLE %s MODIFY COLUMN %s VARCHAR(100) %s'):format(
                column.tableName, column.columnName, constraint))
        end
    end
end

local function balance(id)
    return ZappFramework.adapter.balance(id)
end

local function credit(id, amount, reason)
    if frameworkId ~= 'qbx' then
        local src = tonumber(sourceFor(id))
        if not src or departing[src] or not GetPlayerName(src) then return false, 'offline' end
    end
    return ZappFramework.adapter.credit(id, amount, 'zapp-' .. reason)
end

MySQL.ready(function()
    frameworkId, frameworkResource = ZappFramework.start()
    migrateLegacyTables()
    local sql = LoadResourceFile(GetCurrentResourceName(), 'install.sql')
    for statement in sql:gmatch('CREATE TABLE.-;') do MySQL.query.await(statement) end
    extendCharacterIds()
    if not MySQL.single.await("SHOW COLUMNS FROM tn_zapp_profiles LIKE 'avatar'") then
        MySQL.query.await("ALTER TABLE tn_zapp_profiles ADD COLUMN avatar varchar(2048) NOT NULL DEFAULT ''")
    end
    if not MySQL.single.await("SHOW COLUMNS FROM tn_zapp_profiles LIKE 'rate'") then
        MySQL.query.await("ALTER TABLE tn_zapp_profiles ADD COLUMN rate decimal(8,2) DEFAULT NULL")
    end
    MySQL.update.await('UPDATE tn_zapp_profiles SET rate=LEAST(?,GREATEST(?,ROUND(rate))) WHERE rate IS NOT NULL',{Config.Pricing.MaxDriverRate,Config.Pricing.MinDriverRate})
    if not MySQL.single.await("SHOW COLUMNS FROM tn_zapp_rides LIKE 'tip'") then
        MySQL.query.await("ALTER TABLE tn_zapp_rides ADD COLUMN tip int unsigned NOT NULL DEFAULT 0")
    end
    if not MySQL.single.await("SHOW COLUMNS FROM tn_zapp_rides LIKE 'tip_state'") then
        MySQL.query.await("ALTER TABLE tn_zapp_rides ADD COLUMN tip_state varchar(16) NOT NULL DEFAULT 'none'")
    end
    tips = ZappTips.new({
        load = function(id,passenger) return MySQL.single.await('SELECT id,passenger,driver,status,tip,tip_state FROM tn_zapp_rides WHERE id=? AND passenger=?',{id,passenger}) end,
        balance = balance,
        claim = function(id,amount) return MySQL.update.await("UPDATE tn_zapp_rides SET tip=?,tip_state='charging' WHERE id=? AND status='completed' AND tip=0 AND tip_state='none'",{amount,id})==1 end,
        release = function(id) MySQL.update.await("UPDATE tn_zapp_rides SET tip=0,tip_state='none' WHERE id=? AND tip_state='charging'",{id}) end,
        state = function(id,state)
            local count=MySQL.update.await('UPDATE tn_zapp_rides SET tip_state=? WHERE id=?',{state,id})
            if count~=1 then error('Trinkgeldstatus konnte nicht gespeichert werden: '..tostring(id)) end
        end,
        charge = function(id,amount) return ZappFramework.adapter.charge(id, amount, 'zapp-tip') end,
        credit = function(id,amount) return credit(id, amount, 'tip') end,
        changed = function(row)
            cached[row.passenger],cached[row.driver]=nil,nil
            changed(row.driver,ZappText('tip_received', row.tip, Config.Appearance.Currency))
            changed(row.passenger)
        end,
    },Config)
    for _, row in ipairs(MySQL.query.await("SELECT id,passenger,driver,tip FROM tn_zapp_rides WHERE tip_state='paying'") or {}) do tips.recover(row) end
    service = ZappService.new({
        identity = user, position = position, vehicle = vehicle, now = os.time,
        vehicleLabel = ZappVehicleLabels.get,
        passengerPosition = function(id)
            local src = sourceFor(id)
            return src and position(src)
        end,
        together = function(id, netId)
            local src = sourceFor(id)
            if not src then return false end
            local ped = GetPlayerPed(src)
            local car = GetVehiclePedIsIn(ped, false)
            return car ~= 0 and NetworkGetNetworkIdFromEntity(car) == netId and GetPedInVehicleSeat(car,-1) ~= ped
        end,
        balance = balance,
        charge = function(id, amount) return ZappFramework.adapter.charge(id, amount, 'zapp-reservation') end,
        credit = credit,
        create = function(ride)
            return MySQL.insert.await('INSERT INTO tn_zapp_rides (passenger,status,fare,data,created_at) VALUES (?,?,?,?,?)',
                {ride.passenger,ride.status,ride.fare,json.encode(ride),ride.created})
        end,
        save = save, changed = changed, profile = profile,
        invalidate = function(id) cached[id] = nil end,
        history = function(id) return cache(id).history end,
        stats = function(id) return cache(id).stats end,
    }, Config)
    local unfinished = MySQL.query.await("SELECT * FROM tn_zapp_rides WHERE status NOT IN ('completed','cancelled','expired')") or {}
    for _, row in ipairs(unfinished) do
        local ok, ride = pcall(json.decode, row.data)
        if not ok or type(ride) ~= 'table' then ride = {} end
        ride.id, ride.passenger, ride.driver, ride.status = row.id,row.passenger,row.driver,row.status
        ride.held,ride.refunded,ride.paid = tonumber(row.held) or 0,tonumber(row.refunded) or 0,tonumber(row.paid) or 0
        pcall(service.recover, ride)
    end
    ready = true
end)

AddEventHandler('onResourceStart', function(name)
    if name == frameworkResource then ZappFramework.start(frameworkId) end
end)

local rideActions = { request=true,online=true,accept=true,arrive=true,start=true,finish=true,cancel=true }
local appActions = { snapshot=true,quote=true,tip=true,call=true,gallery=true,profile=true,price=true,rate=true }

lib.callback.register('tn_zapp:rpc', function(src, action, data)
    if not ready or GetResourceState(frameworkResource) ~= 'started' then return {ok=false,error=ZappText('starting')} end
    if type(action) ~= 'string' or type(data) ~= 'table' then return {ok=false,error=ZappText('invalid_request')} end
    if not rideActions[action] and not appActions[action] then return {ok=false,error=ZappText('action_unavailable')} end
    rateLimits[src] = rateLimits[src] or {}
    local previous = rateLimits[src][action] or -10000
    local minimumInterval = action=='snapshot' and 1000 or action=='request' and 10000 or action=='call' and 3000 or 300
    if GetGameTimer()-previous < minimumInterval then return {ok=false,error=ZappText('wait')} end
    rateLimits[src][action] = GetGameTimer()
    return serialized(function()
        local who = user(src)
        if not who then return {ok=false,error=ZappText('character_missing')} end
        if action ~= 'cancel' and not ZappInventory.hasPhone(src) then
            return {ok=false,error=ZappText('phone_required')}
        end
        local result
        if action == 'snapshot' then return {ok=true,state=service.snapshot(src)}
        elseif action == 'quote' then return {ok=true,quote=service.quote(src,data)}
        elseif action == 'tip' then
            result = tips.give(who.id,data)
            cached[who.id]=nil
        elseif action == 'call' then
            ZappCalls.start(src, sourceFor(service.callTarget(src)))
            return { ok = true }
        elseif action == 'gallery' then
            return {ok=true,photos=ZappGallery.list(src)}
        elseif action == 'profile' then
            local bio = ZappService.cleanText(data.bio,160)
            local current = profile(who)
            if data.avatar ~= nil then return {ok=false,error=ZappText('photo_required')} end
            local avatar = current.avatar or ''
            if data.avatarId ~= nil then avatar = ZappGallery.select(src,data.avatarId) end
            MySQL.update.await('UPDATE tn_zapp_profiles SET bio=?, avatar=? WHERE citizenid=?',{bio,avatar,who.id})
            current.bio, current.avatar = bio, avatar
        elseif action == 'price' then
            local current = profile(who)
            if data.reset == true then
                MySQL.update.await('UPDATE tn_zapp_profiles SET rate=NULL WHERE citizenid=?',{who.id})
                current.rate = nil
            else
                local rate = ZappService.price(data.rate, Config)
                if not rate then return {ok=false,error=ZappText('rate_invalid')} end
                MySQL.update.await('UPDATE tn_zapp_profiles SET rate=? WHERE citizenid=?',{rate,who.id})
                current.rate = rate
            end
        elseif action == 'rate' then
            local id, stars = tonumber(data.id), tonumber(data.stars)
            if not id or not stars or stars%1~=0 or stars<1 or stars>5 then return {ok=false,error=ZappText('stars_invalid')} end
            local target = MySQL.single.await("SELECT driver FROM tn_zapp_rides WHERE id=? AND passenger=? AND status='completed'",{id,who.id})
            if not target then return {ok=false,error=ZappText('rating_unavailable')} end
            local count = MySQL.update.await('UPDATE tn_zapp_rides SET rating=? WHERE id=? AND passenger=? AND rating IS NULL',{stars,id,who.id})
            if count~=1 then return {ok=false,error=ZappText('rating_duplicate')} end
            cached[who.id],cached[target.driver] = nil,nil
        elseif rideActions[action] then
            result = service[action](src,data)
        else return {ok=false,error=ZappText('action_unavailable')} end
        return {ok=true,state=service.snapshot(src),result=result}
    end)
end)

AddEventHandler('playerJoining', function()
    departing[tonumber(source)] = nil
end)

AddEventHandler('playerDropped', function()
    local src = tonumber(source)
    departing[src] = true
    if ready and GetResourceState(frameworkResource) == 'started' then
        serialized(function()service.disconnect(src);return true end)
    end
    rateLimits[src] = nil
end)
CreateThread(function()
    while true do
        Wait(5000)
        if ready and GetResourceState(frameworkResource) == 'started' then
            serialized(function()service.tick();tips.tick();return true end)
        end
    end
end)
