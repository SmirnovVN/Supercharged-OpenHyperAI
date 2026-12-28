return function(services,recipes)
    local root=GetScriptDirectory()
    local catalog=services.catalog
    local builds=services.builds
    local stock=require(root.."/lib/captain/captain_inventory")
    local includes,remaining,reverse=recipes.includes,recipes.remaining,recipes.reverse
    local inventory,supplies=stock.scan,stock.supplies
    local Plan={}
    local wait=services.wait

    -- A normal SOHAI purchase can succeed just before the chat callback.
    -- Keep its pre-payment inventory until we can see the part or its upgrade.
    function Plan.native(bot,buyer)
        local name=bot.currBuyingBasicItem
        local watch=builds[bot:GetUnitName()] and not supplies[name]
        local before=watch and inventory(bot)
        local result=buyer:ActionImmediate_PurchaseItem(name)
        if before and result==PURCHASE_ITEM_SUCCESS then
            bot.pendingDelivery={name=name,before=before,time=DotaTime()}
        end
        return result
    end

    local function skipReason(item,goal,owned,places,profile)
        if owned[goal] then return "already "..places[goal] end
        for name in pairs(owned) do
            if includes(item,name,goal) then
                return "part of "..catalog[name].title.." "..places[name]
            end
        end
        if includes(item,goal,"item_boots") then
            for name in pairs(owned) do
                if includes(item,name,"item_boots") and not includes(item,goal,name) then
                    return "keeping "..catalog[name].title.." "..places[name]
                end
            end
        end
        for _,pair in ipairs(profile.alternatives or {}) do
            local other=goal==pair[1] and pair[2] or goal==pair[2] and pair[1]
            if other and owned[other] then
                return "armor covered by "..catalog[other].title.." "..places[other]
            end
        end
    end

    local function clearGoal(bot,reset)
        reset()
        bot.lastItemToBuy=nil
        bot.SecretShop=false
        bot.bPurchaseFromSecret=false
        bot:SetNextItemPurchaseValue(0)
    end

    -- Keep the actual remainder of SOHAI's plan, including a half-finished
    -- opening bundle, through any number of changes. Never replay the opener.
    local function saveNative(bot)
        local resume=bot._resumeBuy or {}
        local goal=bot.currBuyingItemInPurchaseList
        if goal and not catalog[goal] then
            resume[goal]={list=bot.currBuyingBasicItemList,ref=bot.currBuyingBasicItemRefList,
                target=bot._recipeTarget}
        end
        return {queue=bot.purchaseListInReverseOrder,resume=resume,shard=bot.hasBuyShard}
    end

    local function restoreNative(bot,s,item,reset,owned,places)
        local b=s.build
        local saved=b.saved
        for i=#saved.queue,1,-1 do
            local name=saved.queue[i]
            if catalog[name] and not supplies[name] then
                saved.resume[name]=nil
                if skipReason(item,name,owned,places,b.profile) then table.remove(saved.queue,i) end
            end
        end
        clearGoal(bot,reset)
        bot.purchaseListInReverseOrder=saved.queue
        bot._resumeBuy=saved.resume
        bot.hasBuyShard=saved.shard or owned.item_aghanims_shard~=nil
        bot.customBuildActive=nil
        bot.resumedNativeBuild=true
        bot.rebuildCount=0
        s.build=nil
        local nextItem=saved.queue[#saved.queue]
        local nextName=catalog[nextItem] and catalog[nextItem].title or nextItem or "no queued items"
        services.reply(s,{number=b.number,code=b.code},"Build canceled. SOHAI resumed. Next up: "..nextName..".")
    end

    -- Re-check each goal when SOHAI actually starts it. An ingredient on the
    -- courier at cancellation can be consumed before a later goal is reached.
    function Plan.nativeParts(bot,item)
        local name=bot.currBuyingItemInPurchaseList
        if bot.resumedNativeBuild and catalog[name] and not supplies[name] then
            local owned=inventory(bot)
            if not owned then return end
            return remaining(item,name,owned)
        end
        return item.GetBasicItems({name})
    end

    local function switch(bot,s,item,position,owned)
        local b=s.change
        local profile=builds[bot:GetUnitName()]
        local goals=profile and profile.plans[b.code]
        if not goals then
            local choices={}
            if profile then
                for code in pairs(profile.plans) do choices[#choices+1]=code end
                table.sort(choices)
            end
            local reason=profile and "Available builds: "..table.concat(choices,", ")
                or "No builds for this hero"
            services.reply(s,b,"Declined. "..reason..".",true)
            s.change=nil
            return
        end
        local last=bot.pendingDelivery
        if last then
            for name,n in pairs(owned) do
                if n>(last.before[name] or 0) and includes(item,name,last.name) then
                    bot.pendingDelivery=nil
                    break
                end
            end
            if bot.pendingDelivery and (b.waitingSince or DotaTime()-last.time<12) then
                b.waitingSince=b.waitingSince or DotaTime()
                if DotaTime()-b.waitingSince<12 then
                    wait(s,b,"Waiting for "..last.name.." from my previous build.")
                else
                    services.reply(s,b,"Declined. Missing "..last.name..". Check delivery.",true)
                    s.change=nil
                    bot.pendingDelivery=nil
                end
                return
            end
            bot.pendingDelivery=nil
        end
        -- Replace only the addressed bot's equipment queue. Never set
        -- needPurchaseRebuild: the role path may sell an existing pair of boots.
        s.change=nil
        b.saved=s.build and s.build.saved or saveNative(bot)
        s.version=(s.version or 0)+1
        b.version=s.version
        b.profile=profile
        b.queue=reverse(goals)
        s.build=b
        bot.customBuildActive=true
        bot.purchaseListInReverseOrder=b.queue
        bot._resumeBuy=nil
        bot.rebuildCount=0
        bot.hasBuyShard=true
        print(string.format("[B1] BUILD id=%d #%s version=%d plan=%s pos=%s gold=%d",
            s.id,b.number,b.version,b.code,tostring(position(bot)),bot:GetGold()))
    end

    -- Reconcile after switching, after every goal and after a one-off order.
    -- Do not allocate a single shared ingredient to multiple future recipes.
    local function nextGoal(bot,s,item,reset,owned,places)
        local b=s.build
        if b.paused or b.complete then return end
        if b.current then return b.current end
        local queue=b.queue
        local notes={}
        for i=#queue,1,-1 do
            local goal=queue[i]
            local why=skipReason(item,goal,owned,places,b.profile)
            if why then
                table.remove(queue,i)
                notes[#notes+1]="Skipping "..catalog[goal].title..", "..why
            end
        end
        clearGoal(bot,reset)
        local goal=queue[#queue]
        if not goal then
            b.complete=true
            b.notes=notes
            services.reply(s,b,"Build complete.")
            return
        end
        bot.currBuyingItemInPurchaseList=goal
        b.current={item=goal,title=catalog[goal].title,queue=queue,
            number=b.number,code=b.code,version=b.version,notes=notes}
        return b.current
    end

    local function finishGoal(bot,s,o,reset,text,received)
        local b=s.build
        if b.current~=o or b.version~=o.version then return end
        b.current=nil
        clearGoal(bot,reset)
        if received then
            table.remove(b.queue)
        else
            b.paused=true
            text=text.." Build paused."
        end
        services.reply(s,o,text)
    end

    Plan.switch=switch
    Plan.nextGoal=nextGoal
    Plan.finishGoal=finishGoal
    Plan.restoreNative=restoreNative
    return Plan
end
