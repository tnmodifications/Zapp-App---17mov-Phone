ZappTips = {}
function ZappTips.new(deps, config)
    local self = {pending={}}
    local function fail(message) error({userMessage=message},0) end
    local function pay(row)
        if not row.credited then
            if not deps.credit(row.driver,row.tip) then return false end
            row.credited = true
        end
        deps.state(row.id,'paid')
        self.pending[row.id] = nil
        deps.changed(row)
        return true
    end
    function self.give(passenger, data)
        local id, amount = tonumber(data.id), tonumber(data.amount)
        if not id or not amount or amount ~= amount or amount%1~=0 or amount<1 or amount>config.Pricing.MaxTip then
            fail(ZappText('tip_invalid'))
        end
        local row = deps.load(id,passenger)
        if not row or row.status~='completed' or not row.driver or row.driver==passenger or row.passenger~=passenger then
            fail(ZappText('tip_unavailable'))
        end
        if row.tip_state~='none' or tonumber(row.tip or 0)>0 then fail(ZappText('tip_duplicate')) end
        if deps.balance(passenger)<amount then fail(ZappText('tip_balance')) end
        if not deps.claim(id,amount) then fail(ZappText('tip_duplicate')) end
        if not deps.charge(passenger,amount) then
            deps.release(id)
            fail(ZappText('tip_charge_failed'))
        end
        row.tip = amount
        deps.state(id,'paying')
        self.pending[id] = row
        return pay(row)
    end
    function self.recover(row) self.pending[row.id]=row end
    function self.tick()
        for _, row in pairs(self.pending) do pay(row) end
    end
    return self
end
