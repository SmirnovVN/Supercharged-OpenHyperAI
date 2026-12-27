-- SOHAI owns its purchase queue and interprets delivery and consumption.
local P={}
local function snapshot(o)
    local counts={}
    local function scan(unit,last)
        if not unit then return end
        for slot=0,last do
            local it=unit:GetItemInSlot(slot)
            if it and not it:IsNull() then
                local name=it:GetName()
                local charges=it.GetCurrentCharges and it:GetCurrentCharges() or 0
                if name=="item_ward_dispenser" then
                    counts.item_ward_observer=(counts.item_ward_observer or 0)+charges
                    counts.item_ward_sentry=(counts.item_ward_sentry or 0)+(it.GetSecondaryCharges and it:GetSecondaryCharges() or 0)
                else
                    counts[name]=(counts[name] or 0)+math.max(1,charges)
                end
            end
        end
    end
    scan(o.hero,16)
    scan(o:Live(o.theCourier),5)
    return counts
end

local blessing="item_recipe_ultimate_scepter_2"
local function absorbed(hero)
    return hero:HasModifier("modifier_item_ultimate_scepter_consumed")
        or hero:HasScepter() and hero:FindItemSlot("item_ultimate_scepter")<0
end

function P.received(o,p)
    if p.name==blessing and absorbed(o.hero) then return true end
    local after=snapshot(o)
    if (after[p.name] or 0)>(p.before[p.name] or 0) then return true end
    if p.name=="item_aghanims_shard" and o.hero:HasModifier("modifier_item_aghanims_shard") then return true end
    if p.cost>0 then
        for name,count in pairs(after) do
            if count>(p.before[name] or 0) then
                -- A recipe can combine on delivery after passive gold has offset the debit.
                for _,parts in ipairs(GetItemComponents(name) or {}) do
                    for _,part in ipairs(parts) do
                        if part==p.name then return true end
                    end
                end
            end
        end
    end
end

function P.alreadyOwned(o,name,finish)
    if name~=blessing or not absorbed(o.hero) then return false end
    if finish then finish() end
    o.lateBlessing=nil
    return true
end

function P.delivered(o,p)
    if p.name==blessing then o.lateBlessing=nil end
    if p.finish then p.finish() o.SecretShop=false end
end

function P.timeout(o,p)
    if p.name==blessing then o.lateBlessing=p end
end

function P.reconcile(o)
    -- The recipe can vanish into the buff after the receipt timeout, even
    -- when the remaining balance is too low to enter Purchase again.
    local p=o.pending
    if o.lateBlessing and absorbed(o.hero) then
        local late=o.lateBlessing
        o.lateBlessing=nil
        if not (p and p.name==blessing) and o.currBuyingBasicItem==blessing and late.finish then
            late.finish()
            o.SecretShop=false
            print("[B1] SHOP absorbed late "..blessing)
        end
        return blessing
    end
end

function P.think(s,now)
    local o=s.orders
    if not s.purchase then s.purchase=s.load(GetScriptDirectory().."/item_purchase_generic") end
    s.purchase()
    local p=o.pending
    local h=o.hero
    if now>=(o.reportAt or 0) and (p or h:GetGold()>=(o.nextCost or 0)) then
        local c=o:Live(o.theCourier)
        print(string.format("[B1] SHOP t=%.0f gold=%d build=%s next=%s cost=%s pending=%s courier=%s",
            now,h:GetGold(),tostring(o.currBuyingItemInPurchaseList),tostring(o.currBuyingBasicItem),
            tostring(o.nextCost),p and p.name or "-",c and tostring(GetCourierState(c)) or "-"))
        o.reportAt=now+30
    end
end

P.snapshot=snapshot
return P
