ZappService = {}
local minTripMetres, maxTripMetres = 75, 40000
local pickupMetres, dropoffMetres = 25, 35
local maxRideSeconds = 7200

function ZappService.cleanText(value, maxLength)
    local text = tostring(value or ''):gsub('[%c]', '')
    if not utf8.len(text) then return '' end
    local cutoff = utf8.offset(text, maxLength + 1)
    return cutoff and text:sub(1, cutoff - 1) or text
end

function ZappService.imageUrl(value)
    if type(value) ~= 'string' then return nil end
    local url = value:match('^%s*(.-)%s*$')
    if url == '' then return '' end
    if #url > 2048 or url:find('[%s%c<>"\\]') then return nil end
    local host = url:match('^https://([^/?#]+)')
    if not host or not host:match('^[%w%.%-]+:?%d*$') or not host:match('^%w') then return nil end
    return url
end

function ZappService.price(value, config)
    local rate = tonumber(value)
    if not rate or rate ~= rate or rate < config.Pricing.MinDriverRate or rate > config.Pricing.MaxDriverRate then return nil end
    if rate % 1 ~= 0 then return nil end
    return rate
end

function ZappService.new(deps, config)
    local self = { rides = {}, active = {}, drivers = {}, sessions = {} }
    local categories, categoryList = {}, {}
    for i, entry in ipairs(config.Categories) do
        local category = { id = entry.id, rate = entry.rate, seats = entry.seats,
            label = entry.label or ZappText('category_' .. entry.id) }
        categories[category.id], categoryList[i] = category, category
    end
    local function fail(message) error({ userMessage = message }, 0) end
    local function clean(value, maxLength)
        return ZappService.cleanText(value, maxLength)
    end
    local function point(value)
        if type(value) ~= 'table' then fail(ZappText('destination_required')) end
        local result = {}
        for _, k in ipairs({ 'x', 'y', 'z' }) do
            local v = tonumber(value[k])
            if not v or v ~= v or math.abs(v) > (k == 'z' and 2500 or 15000) then fail(ZappText('destination_invalid')) end
            result[k] = v
        end
        return result
    end
    local function distance(a, b)
        return math.sqrt((a.x-b.x)^2 + (a.y-b.y)^2 + (a.z-b.z)^2)
    end
    local function groundDistance(a, b)
        return math.sqrt((a.x-b.x)^2 + (a.y-b.y)^2)
    end
    local function identity(src)
        local user = deps.identity(src)
        if not user then fail(ZappText('character_loading')) end
        if self.sessions[src] and self.sessions[src] ~= user.id then self.disconnect(src) end
        self.sessions[src] = user.id
        return user
    end
    local function currentRide(user)
        return self.rides[self.active[user.id]]
    end
    local function save(ride) deps.save(ride) end
    local function changed(ride, message)
        deps.invalidate(ride.passenger)
        if ride.driver then deps.invalidate(ride.driver) end
        deps.changed(ride.passenger, message)
        if ride.driver then deps.changed(ride.driver, message) end
    end
    local function public(ride, user)
        return {
            id = ride.id, status = ride.status, category = ride.category,
            pickup = ride.pickup, destination = ride.destination,
            pickupLabel = ride.pickupLabel, destinationLabel = ride.destinationLabel,
            passengerName = ride.passengerName, driverName = ride.driverName,
            passengerAvatar = deps.profile({id=ride.passenger,name=ride.passengerName}).avatar,
            driverAvatar = ride.driver and deps.profile({id=ride.driver,name=ride.driverName}).avatar or '',
            vehicle = ride.vehicle, plate = ride.plate, fare = ride.fare, distance = ride.distance, rate = ride.rate,
            role = ride.passenger == user.id and 'passenger' or 'driver',
            created = ride.created, reason = ride.reason,
        }
    end
    function self.quote(src, data)
        local user = identity(src)
        local category = categories[data.category]
        if not category then fail(ZappText('category_required')) end
        local origin = deps.position(src)
        if not origin then fail(ZappText('position_unavailable')) end
        local destination = point(data.destination)
        local meters = groundDistance(origin, destination)
        if meters < minTripMetres then fail(ZappText('destination_near')) end
        if meters > maxTripMetres then fail(ZappText('destination_far')) end
        local rate, target = category.rate, nil
        if data.driverId ~= nil then
            for id, driver in pairs(self.drivers) do
                if driver.source == tonumber(data.driverId) then
                    local at, car = deps.position(driver.source), deps.vehicle(driver.source)
                    if id == user.id or self.active[id] or driver.category ~= category.id or not at or at.bucket ~= origin.bucket
                        or distance(at, origin) > config.Dispatch.DriverRadius or not car or car.netId ~= driver.netId then
                        fail(ZappText('driver_unavailable'))
                    end
                    target = id
                    rate = ZappService.price(deps.profile({id=id,name=driver.name}).rate, config) or category.rate
                    break
                end
            end
            if not target then fail(ZappText('driver_unavailable')) end
        end
        local km = meters * config.Pricing.RouteFactor / 1000
        return { fare = math.max(1, math.ceil(km * rate)), distance = km,
            pickup = point(origin), bucket = origin.bucket, destination = destination, category = category.id,
            destinationLabel = clean(data.destinationLabel, 80), rate = rate, targetDriver = target }
    end
    function self.request(src, data)
        local user = identity(src)
        if currentRide(user) then fail(ZappText('ride_active')) end
        if self.drivers[user.id] then fail(ZappText('offline_required')) end
        local quote = self.quote(src, data)
        if deps.balance(user.id) < quote.fare then fail(ZappText('fare_balance')) end
        if data.maxFare ~= nil then
            local maximum = tonumber(data.maxFare)
            if not maximum or maximum ~= maximum or quote.fare > maximum then fail(ZappText('fare_changed')) end
        end
        local ride = {
            passenger = user.id, passengerName = user.name, category = quote.category,
            rate = quote.rate, targetDriver = quote.targetDriver,
            pickup = quote.pickup, destination = quote.destination, bucket = quote.bucket,
            pickupLabel = clean(data.pickupLabel, 80), destinationLabel = quote.destinationLabel,
            fare = quote.fare, distance = quote.distance, status = 'requested', created = deps.now(),
            held = 0, refunded = 0, paid = 0,
        }
        ride.id = deps.create(ride)
        self.rides[ride.id], self.active[user.id] = ride, ride.id
        for id, driver in pairs(self.drivers) do
            local pos = deps.position(driver.source)
            if (not ride.targetDriver or ride.targetDriver == id) and driver.category == ride.category and not self.active[id] and pos and pos.bucket == ride.bucket
                and distance(pos, ride.pickup) <= config.Dispatch.DriverRadius then
                deps.changed(id, ZappText('ride_requested', user.name, ride.pickupLabel ~= '' and ride.pickupLabel or ZappText('nearby_pickup')))
            end
        end
        changed(ride)
        return public(ride, user)
    end
    function self.online(src, data)
        local user = identity(src)
        if currentRide(user) then fail(ZappText('ride_finish_first')) end
        if data.online ~= true then self.drivers[user.id] = nil; deps.changed(user.id); return end
        local vehicle = deps.vehicle(src)
        if not vehicle then fail(ZappText('driver_seat')) end
        if not categories[data.category] then fail(ZappText('category_required')) end
        local label = deps.vehicleLabel(vehicle.model)
        if not label and type(data.vehicleModel) == 'number' and data.vehicleModel % 4294967296 == vehicle.model % 4294967296
            and type(data.vehicle) == 'string' then
            label = data.vehicle
        end
        label = clean(label, 80):match('^%s*(.-)%s*$')
        self.drivers[user.id] = { source = src, name = user.name, category = data.category,
            vehicle = label ~= '' and label or ZappText('vehicle_generic'),
            plate = clean(vehicle.plate, 16), netId = vehicle.netId }
        deps.changed(user.id)
    end
    local function ownedRide(src, role)
        local user = identity(src)
        local ride = currentRide(user)
        if not ride or (role == 'driver' and ride.driver ~= user.id) then fail(ZappText('ride_unavailable')) end
        return user, ride
    end
    function self.callTarget(src)
        local user, ride = ownedRide(src)
        if not ride.driver or not ({accepted=true,arrived=true,riding=true})[ride.status] then
            fail(ZappText('call_too_early'))
        end
        return ride.passenger == user.id and ride.driver or ride.passenger
    end
    function self.accept(src, data)
        local user = identity(src)
        local driver = self.drivers[user.id]
        local ride = self.rides[tonumber(data.id)]
        if not driver or currentRide(user) or not ride or ride.status ~= 'requested' or ride.passenger == user.id then
            fail(ZappText('ride_unavailable'))
        end
        local pos, vehicle = deps.position(src), deps.vehicle(src)
        if (ride.targetDriver and ride.targetDriver ~= user.id) or driver.category ~= ride.category or not pos or pos.bucket ~= ride.bucket or distance(pos, ride.pickup) > config.Dispatch.DriverRadius
            or not vehicle or vehicle.netId ~= driver.netId then fail(ZappText('accept_mismatch')) end
        if deps.now() - ride.created >= config.Dispatch.RequestSeconds then fail(ZappText('request_expired')) end
        ride.driver, ride.driverName, ride.vehicle, ride.plate = user.id, user.name, driver.vehicle, driver.plate
        ride.status = 'reserving'
        self.active[user.id] = ride.id
        save(ride)
        if deps.balance(ride.passenger) < ride.fare or not deps.charge(ride.passenger, ride.fare) then
            self.active[user.id] = nil
            ride.driver, ride.driverName, ride.vehicle, ride.plate = nil, nil, nil, nil
            ride.status = 'requested'; save(ride)
            fail(ZappText('passenger_balance'))
        end
        ride.held, ride.status, ride.accepted = ride.fare, 'accepted', deps.now()
        save(ride); changed(ride, ZappText('ride_accepted'))
    end
    local function driverPosition(src, ride)
        local pos, vehicle = deps.position(src), deps.vehicle(src)
        local driver = self.drivers[ride.driver]
        if not pos or pos.bucket ~= ride.bucket or not vehicle or not driver or vehicle.netId ~= driver.netId then
            fail(ZappText('ride_vehicle_required'))
        end
        return pos, vehicle
    end
    function self.arrive(src)
        local _, ride = ownedRide(src, 'driver')
        if ride.status ~= 'accepted' then fail(ZappText('pickup_not_active')) end
        local pos = driverPosition(src, ride)
        if distance(pos, ride.pickup) > pickupMetres then fail(ZappText('pickup_too_far')) end
        ride.status = 'arrived'; save(ride); changed(ride, ZappText('driver_arrived'))
    end
    function self.start(src)
        local _, ride = ownedRide(src, 'driver')
        if ride.status ~= 'arrived' then fail(ZappText('arrival_required')) end
        local pos, vehicle = driverPosition(src, ride)
        if distance(pos, ride.pickup) > pickupMetres or not deps.together(ride.passenger, vehicle.netId) then
            fail(ZappText('passenger_at_pickup'))
        end
        ride.status, ride.started = 'riding', deps.now(); save(ride); changed(ride, ZappText('ride_started'))
    end
    local function releaseParticipants(ride)
        local released = false
        if self.active[ride.passenger] == ride.id then
            self.active[ride.passenger] = nil
            released = true
        end
        if ride.driver and self.active[ride.driver] == ride.id then
            self.active[ride.driver] = nil
            released = true
        end
        return released
    end
    local function tryCredit(ride, id, amount, reason)
        local credited, failure = deps.credit(id, amount, reason)
        if not credited and failure == 'offline' and releaseParticipants(ride) then
            changed(ride, ZappText('payment_pending'))
        end
        return credited
    end
    function self.settle(ride, outcome, reason, passengerCancelled)
        if ride.status ~= 'settling' then
            local compensation = 0
            if outcome == 'completed' then compensation = ride.held
            elseif passengerCancelled and ride.held > 0 then compensation = math.ceil(ride.fare * config.Pricing.CancellationPercent / 100) end
            ride.driverDue, ride.refundDue = compensation, ride.held - compensation
            ride.outcome, ride.reason, ride.status = outcome, reason, 'settling'
            save(ride)
        end
        local refund = ride.refundDue - ride.refunded
        if refund > 0 and tryCredit(ride, ride.passenger, refund, 'refund') then
            ride.refunded = ride.refunded + refund; save(ride)
        end
        local pay = ride.driverDue - ride.paid
        if pay > 0 and tryCredit(ride, ride.driver, pay, 'fare') then
            ride.paid = ride.paid + pay; save(ride)
        end
        if ride.refunded < ride.refundDue or ride.paid < ride.driverDue then return false end
        ride.status, ride.finished = ride.outcome, deps.now(); save(ride)
        releaseParticipants(ride)
        self.rides[ride.id] = nil
        changed(ride, ride.status == 'completed' and ZappText('ride_completed') or ZappText('ride_ended'))
        return true
    end
    function self.finish(src)
        local _, ride = ownedRide(src, 'driver')
        if ride.status ~= 'riding' then fail(ZappText('ride_not_started')) end
        local pos, vehicle = driverPosition(src, ride)
        local passenger = deps.passengerPosition and deps.passengerPosition(ride.passenger)
        local passengerAtGoal = passenger and passenger.bucket == ride.bucket and groundDistance(passenger,ride.destination) <= dropoffMetres
        if groundDistance(pos, ride.destination) > dropoffMetres or not (deps.together(ride.passenger, vehicle.netId) or passengerAtGoal) then
            fail(ZappText('dropoff_required'))
        end
        self.settle(ride, 'completed', 'completed', false)
    end
    function self.cancel(src)
        local user, ride = ownedRide(src)
        if ride.status == 'settling' or ride.status == 'reserving' then fail(ZappText('settlement_active')) end
        self.settle(ride, 'cancelled', user.id == ride.passenger and 'passenger_cancelled' or 'driver_cancelled', user.id == ride.passenger)
    end
    function self.snapshot(src)
        local user = identity(src)
        local pos = deps.position(src)
        local result = { profile = deps.profile(user), categories = categoryList, drivers = {}, requests = {},
            online = self.drivers[user.id] ~= nil, currency = config.Appearance.Currency, accent = config.Appearance.Accent,
            maxTip = config.Pricing.MaxTip, minDriverRate = config.Pricing.MinDriverRate, maxDriverRate = config.Pricing.MaxDriverRate,
            cancellationPercent = config.Pricing.CancellationPercent, history = deps.history(user.id), stats = deps.stats(user.id),
            active = currentRide(user) and public(currentRide(user), user) or false, driver = self.drivers[user.id] }
        if not pos then return result end
        for id, driver in pairs(self.drivers) do
            local at = deps.position(driver.source)
            local vehicle = deps.vehicle(driver.source)
            if id ~= user.id and not self.active[id] and at and at.bucket == pos.bucket and vehicle and vehicle.netId == driver.netId then
                local meters = distance(pos, at)
                if meters <= config.Dispatch.DriverRadius then
                    local stats = deps.stats(id)
                    result.drivers[#result.drivers+1] = { id = driver.source, rate = ZappService.price(deps.profile({id=id,name=driver.name}).rate, config) or categories[driver.category].rate, name = driver.name, vehicle = driver.vehicle, category = driver.category,
                        avatar = deps.profile({id=id,name=driver.name}).avatar,
                        distance = meters, minutes = math.max(1, math.ceil(meters / 500)), rating = stats.rating, ratings = stats.ratings }
                end
            end
        end
        table.sort(result.drivers, function(a,b) return a.distance < b.distance end)
        local driver = self.drivers[user.id]
        if driver and not currentRide(user) then
            for _, ride in pairs(self.rides) do
                if ride.status == 'requested' and (not ride.targetDriver or ride.targetDriver == user.id) and ride.passenger ~= user.id and ride.category == driver.category and ride.bucket == pos.bucket
                    and distance(pos, ride.pickup) <= config.Dispatch.DriverRadius then result.requests[#result.requests+1] = public(ride, user) end
            end
            table.sort(result.requests, function(a,b) return a.created < b.created end)
        end
        return result
    end
    function self.disconnect(src)
        local id = self.sessions[src]
        if not id then return end
        local ride = self.rides[self.active[id]]
        if ride and ride.status ~= 'settling' then self.settle(ride, 'cancelled', 'disconnected', false) end
        self.drivers[id], self.sessions[src] = nil, nil
    end
    function self.tick()
        local now = deps.now()
        local expired = {}
        for _, ride in pairs(self.rides) do
            if ride.status == 'settling' then self.settle(ride)
            elseif ride.status == 'requested' and now - ride.created >= config.Dispatch.RequestSeconds then expired[#expired+1] = {ride,'expired','expired'}
            elseif (ride.status == 'accepted' or ride.status == 'arrived') and now - (ride.accepted or now) >= config.Dispatch.PickupSeconds then expired[#expired+1] = {ride,'cancelled','pickup_timeout'}
            elseif ride.status == 'riding' and now - (ride.started or now) >= maxRideSeconds then expired[#expired+1] = {ride,'cancelled','ride_timeout'} end
        end
        for _, entry in ipairs(expired) do self.settle(entry[1],entry[2],entry[3],false) end
        local gone = {}
        for src, id in pairs(self.sessions) do
            local user = deps.identity(src)
            if not user or user.id ~= id then gone[#gone+1] = src end
        end
        for _, src in ipairs(gone) do self.disconnect(src) end
        for id, driver in pairs(self.drivers) do
            if not self.active[id] then
                local vehicle = deps.vehicle(driver.source)
                if not vehicle or vehicle.netId ~= driver.netId then self.drivers[id] = nil; deps.changed(id, ZappText('driver_went_offline')) end
            end
        end
    end
    function self.recover(ride)
        self.rides[ride.id] = ride
        if ride.status == 'settling' then self.settle(ride)
        else self.settle(ride, 'cancelled', 'server_restart', false) end
    end
    return self
end
