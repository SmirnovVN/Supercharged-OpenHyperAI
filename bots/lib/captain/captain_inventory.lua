-- Read paid copies across backpack, stash, courier and consumed upgrades.
local supplies={
    item_tango=true,item_clarity=true,item_flask=true,item_faerie_fire=true,item_enchanted_mango=true,
    item_blood_grenade=true,item_dust=true,item_smoke_of_deceit=true,item_ward_sentry=true,
    item_ward_observer=true,item_tpscroll=true,
}

local function inventory(bot)
    local counts,places={},{}
    local unknownSentries=false
    local function add(name,n,place)
        if n and n>0 then
            counts[name]=(counts[name] or 0)+n
            if not places[name] or place~="on hero" then places[name]=place end
        end
    end
    local function scan(unit,last,place)
        for i=0,last do
            local it=unit:GetItemInSlot(i)
            if it and not it:IsNull() then
                local name=it:GetName()
                local location=place or (i>=9 and i<=14 and "in stash" or "on hero")
                if name=="item_ward_dispenser" then
                    add("item_ward_observer",it:GetCurrentCharges(),location)
                    if it.GetSecondaryCharges then
                        add("item_ward_sentry",it:GetSecondaryCharges(),location)
                    else
                        unknownSentries=true
                    end
                else
                    local n=supplies[name] and it:GetCurrentCharges() or 1
                    add(name,math.max(1,n),location)
                end
            end
        end
    end
    scan(bot,15) -- includes the dedicated TP slot
    local courier=bot.theCourier
    if courier and not courier:IsNull() and courier:GetPlayerID()==bot:GetPlayerID() then
        scan(courier,8,"on courier")
    elseif bot:GetCourierValue()>0 then
        return nil
    end
    if bot:HasModifier("modifier_item_aghanims_shard") then add("item_aghanims_shard",1,"on hero") end
    if bot:HasModifier("modifier_item_moon_shard_consumed") then add("item_moon_shard",1,"on hero") end
    if bot:HasScepter() and not counts.item_ultimate_scepter then
        add("item_ultimate_scepter",1,"on hero")
        add("item_ultimate_scepter_2",1,"on hero")
    end
    return counts,places,unknownSentries
end

-- Keep a slot for deliveries. Only inexpensive, obsolete starters may go.
local starters={"item_branches","item_slippers","item_mantle","item_gauntlets","item_circlet",
    "item_quelling_blade","item_wind_lace","item_magic_stick","item_wraith_band","item_bracer","item_null_talisman"}
local function clean(bot,s,item,includes)
    if bot:GetLevel()<7 or not bot:IsAlive()
        or (bot:DistanceFromFountain()>200 and bot:DistanceFromSecretShop()>200) then return end
    if DotaTime()<(s.nextSale or 0) then return end
    local slots,count={},0
    for i=0,8 do
        local it=bot:GetItemInSlot(i)
        if it then slots[it:GetName()]=it count=count+1 end
    end
    if count<8 then return end
    for _,name in ipairs(starters) do
        if slots[name] and not (s.requested and s.requested[name]) then
            local needed=false
            for _,goal in ipairs(s.build.queue) do
                if includes(item,goal,name) then needed=true break end
            end
            if not needed then
                s.nextSale=DotaTime()+1
                print("[B1] SELL id="..s.id.." order="..name)
                bot:ActionImmediate_SellItem(slots[name])
                return true
            end
        end
    end
end

return {scan=inventory,supplies=supplies,clean=clean}
