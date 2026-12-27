return function(services)
    local root=GetScriptDirectory()
    local catalog=services.catalog
    local recipes=require(root.."/lib/captain/purchase/recipes")(catalog)
    local stock=require(root.."/lib/captain/captain_inventory")
    local includes,remaining,reverse=recipes.includes,recipes.remaining,recipes.reverse
    local inventory,supplies=stock.scan,stock.supplies
    local limited={
        item_ward_observer=true,item_ward_sentry=true,item_smoke_of_deceit=true,
        item_flask=true,item_infused_raindrop=true,item_aghanims_shard=true,
    }

    local build=require(root.."/lib/captain/purchase/build")(services,recipes)
    local oneoff=require(root.."/lib/captain/purchase/oneoff")(services,recipes)
    local payment=require(root.."/lib/captain/purchase/transaction")(services,recipes)
    local wait,copies=services.wait,recipes.copies
    local Plan={native=build.native,nativeParts=build.nativeParts,observe=payment.observe}

    -- Leave ward, TP and other supply decisions with SOHAI. Avoid an unrelated
    -- debit during a payment, or it could obscure the exact change in gold.
    function Plan.restock(bot,role)
        local s=role.aiabBuys[bot:GetPlayerID()]
        local b=s and s.build
        return b and not b.cancel and not s.active and not s.change and not (b.current and b.current.pending)
    end

    function Plan.clean(bot,role,item)
        if Plan.restock(bot,role) then
            return stock.clean(bot,role.aiabBuys[bot:GetPlayerID()],item,includes)
        end
    end

    -- Called inside the native think after SOHAI's frame, clone and role checks.
    -- buy() keeps the AI's gold, space and shop checks. The callback replaces
    -- its synchronous finish/retry path only for this one component.
    function Plan.tick(bot,role,item,buy,reset,position)
        local s=role.aiabBuys[bot:GetPlayerID()]
        if not s or not (s.active or s.change or s.build) then return false end
        if services.ally(s.id)~=bot or bot:GetTeam()~=TEAM_RADIANT then return false end
        if not bot:IsAlive() then return true end
        local b=s.build
        if b and not b.cancel and (b.complete or b.paused) and not s.change and not s.active then return true end
        local current=b and b.current
        local settling=current and current.pending
        local owned,places,unknownSentries=inventory(bot)
        if not owned then
            wait(s,settling and current or s.active or s.change or b,"Waiting for courier inventory.")
            return true
        end
        -- A receipt always belongs to the order that issued the payment.
        -- A one-off order takes precedence over changing the standing plan.
        if b and b.cancel and not s.active and not settling then
            build.restoreNative(bot,s,item,reset,owned,places)
            return true
        end
        if s.change and not s.active and not settling then
            build.switch(bot,s,item,position,owned)
            if s.change then return true end
            b=s.build
        end
        local o=settling and current or s.active
        if not o then
            if not b then return false end
            o=build.nextGoal(bot,s,item,reset,owned,places)
            if not o then return true end
        end
        local function stop(reason,received)
            if o.version then
                build.finishGoal(bot,s,o,reset,reason,received)
            else
                oneoff.finish(bot,s,o,item,reset,reason,received)
            end
            return true
        end
        if unknownSentries and o.item=="item_ward_sentry" then
            return stop("Cannot verify Sentry Ward charges.")
        end
        local where=payment.location(o,item,owned,places)
        local pending=o.pending
        local supply=supplies[o.item]
        local function cancelPurchase()
            bot.aiabResumed=true
            local result=where and (o.title.." already "..where..".") or "Keeping paid parts."
            return stop("Purchase canceled. "..result.." Spent "..(o.spent or 0).." gold.",where)
        end
        if o.cancel and not pending then return cancelPurchase() end
        if not where and catalog[o.item].composite and not (item[o.item] and item[o.item][1]) then
            return stop("Declined. No recipe for "..o.title..".")
        end
        local parts,unused
        if where then parts={}
        elseif supply then parts={o.item}
        else parts,unused=remaining(item,o.item,owned) end
        if pending then
            if payment.settle(bot,s,o,parts,where,stop) then return true end
            if o.cancel then return cancelPurchase() end
            if o.version and b.cancel then
                if not s.active then build.restoreNative(bot,s,item,reset,owned,places) end
                return true
            end
            if o.version and (s.change or s.active) and not where then
                -- Do not start another component of the old plan on this tick.
                return true
            end
        end
        if where then
            local result=o.spent and ("Done. Spent "..o.spent..". ") or "Already owned. "
            return stop(result..o.title.." "..where..".",true)
        end

        if includes(item,o.item,"item_boots") then
            for name in pairs(owned) do
                if includes(item,name,"item_boots") and not includes(item,o.item,name) then
                    return stop("Declined. I already have "..catalog[name].title..". Skipping a second pair of boots.")
                end
            end
        end

        -- Never expand an accepted shopping list on a transient inventory gap
        -- (e.g. moving a paid part from the courier to the hero).
        local total=0
        for _,name in ipairs(parts) do
            if o.parts and copies(parts,name)>copies(o.parts,name) then
                o.missingSince=o.missingSince or DotaTime()
                if DotaTime()-o.missingSince>=12 then
                    return stop("Missing component "..name..". Check inventory.")
                end
                wait(s,o,"Checking delivery of "..name)
                return true
            end
            if not catalog[name] or catalog[name].composite then
                return stop("Declined. Cannot resolve recipe for "..o.title..".")
            end
            local cost=GetItemCost(name)
            if not cost or cost<0 or (cost==0 and name~="item_ward_observer") then
                return stop("Declined. Missing price for "..name)
            end
            total=total+cost
        end
        if limited[parts[1]] and GetItemStockCount(parts[1])<=0 then
            return stop("Declined. "..catalog[parts[1]].title.." out of stock.")
        end
        o.parts,o.missingSince=parts,nil
        if not o.version and bot.purchaseListInReverseOrder~=o.queue then
            oneoff.interrupt(bot,o,reset)
        end
        bot.currBuyingBasicItemList=reverse(parts)
        bot.currBuyingBasicItemRefList={unpack(bot.currBuyingBasicItemList)}
        bot.currBuyingBasicItem=parts[1]
        bot:SetNextItemPurchaseValue(parts[1] and GetItemCost(parts[1]) or 0)
        if not o.spent then
            o.spent=0
            local need=math.max(0,total-bot:GetGold())
            local funds=need>0 and ("short by "..need.." gold.") or "enough gold."
            if o.version then
                for name,n in pairs(owned) do
                    if unused and unused[name]<n and places[name]~="on hero" then
                        o.notes[#o.notes+1]="Counted "..catalog[name].title.." "..places[name]
                    end
                end
                local nextPart=parts[1] and "Next is "..catalog[parts[1]].title.."." or "Waiting for assembly."
                services.reply(s,o,"Target "..o.title..". "..nextPart.." Remaining cost "..total..", "..funds)
            else
                services.reply(s,o,"Buying "..o.title..". Remaining cost "..total..", "..funds)
            end
            return true
        end
        if #parts==0 then
            bot.SecretShop=false
            wait(s,o,"All parts paid. Waiting for delivery and assembly.")
            return true
        end
        if bot:GetItemInSlot(14) then
            wait(s,o,"Waiting for stash space.")
            return true
        end
        return payment.issue(bot,s,o,parts,owned,buy,stop)
    end
    return Plan
end
