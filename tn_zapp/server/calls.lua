ZappCalls = {}
function ZappCalls.start(src, target)
    local function fail(message) error({userMessage=message},0) end
    if not target or target == src then fail(ZappText('call_target')) end
    local phone = exports['17mov_Phone']
    local from, to = phone:GetNumberFromPlayer(src), phone:GetNumberFromPlayer(target)
    if not from then fail(ZappText('call_no_number')) end
    if not to then fail(ZappText('call_target_no_number')) end
    if phone:PhoneApp_IsInCallBySrc(src) then fail(ZappText('call_busy')) end
    if phone:PhoneApp_IsInCallBySrc(target) then fail(ZappText('call_target_busy')) end
    local call = phone:PhoneApp_StartCall(tostring(from),tostring(to),'phone')
    if type(call) ~= 'table' then fail(ZappText('call_failed')) end
    TriggerClientEvent('17mov_Phone:Phone:Client:UpdateCall',src,call)
    return true
end
