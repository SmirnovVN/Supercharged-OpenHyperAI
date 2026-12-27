return function(services,recipes)
    -- Suspend the native shopping queue and restore it after one captain request.
    local root=GetScriptDirectory()
    local catalog=services.catalog
    local stock=require(root.."/lib/captain/captain_inventory")
    local includes,remaining,reverse=recipes.includes,recipes.remaining,recipes.reverse
    local inventory=stock.scan
    local function removeOne(queue,name)
        for i=#queue,1,-1 do
            if queue[i]==name then table.remove(queue,i) return i end
        end
    end

    -- Keep the original queue untouched until receipt. In particular a refusal
    -- must not lose a later copy, or restart a partly bought SOHAI outfit.
    local function interrupt(bot,o,reset)
        o.original=bot.purchaseListInReverseOrder
        o.build=bot.currBuyingItemInPurchaseList
        o.rest=bot.currBuyingBasicItemList
        o.ref=bot.currBuyingBasicItemRefList
        o.target=bot._recipeTarget
        o.queue={unpack(o.original)}
        removeOne(o.queue,o.item)
        table.insert(o.queue,o.item)
        bot.purchaseListInReverseOrder=o.queue
        reset()
        bot.currBuyingItemInPurchaseList=o.item
        bot.lastItemToBuy=nil
        bot.SecretShop=false
    end

    -- A plan can list multiple stages of an upgrade, with unrelated purchases
    -- between them. Only credit as many parts as the completed recipe contains.
    local function credit(bot,item,name,reset)
        local queue=bot.purchaseListInReverseOrder
        local planned=removeOne(queue,name)
        local function clear(goal)
            if bot.currBuyingItemInPurchaseList==goal then reset() end
            if bot._resumeBuy then bot._resumeBuy[goal]=nil end
        end
        clear(name)
        if not catalog[name].composite then return end
        local parts={}
        local function count(parent)
            for _,child in ipairs(item[parent] or {}) do
                parts[child]=(parts[child] or 0)+1
                if catalog[child] and catalog[child].composite then count(child) end
            end
        end
        count(name)
        -- In the reverse list, larger indices are earlier. Without a planned
        -- upgrade only the immediate goal can be assumed to belong to it.
        for i=#queue,planned or math.max(1,#queue),-1 do
            local goal=queue[i]
            if (parts[goal] or 0)>0 then
                parts[goal]=parts[goal]-1
                table.remove(queue,i)
                clear(goal)
            end
        end
    end

    local function finish(bot,s,o,item,reset,text,received)
        if received then
            s.requested=s.requested or {}
            s.requested[o.item]=true
        end
        -- A role change can replace the entire list while we wait for a receipt.
        -- Never pop an entry in the new list on behalf of the old one.
        local interrupted=bot.purchaseListInReverseOrder==o.queue
        if interrupted then
            bot.purchaseListInReverseOrder=o.original
            reset()
            bot.lastItemToBuy=nil
            bot.SecretShop=false
            bot:SetNextItemPurchaseValue(0)
        end
        if s.build then
            -- The active build will reconcile all its remaining goals, including
            -- this purchase, against the new inventory on its next tick.
            s.build.current=nil
            services.reply(s,o,text,true)
            return
        end
        local queue=bot.purchaseListInReverseOrder
        if received then
            if o.item=="item_aghanims_shard" then bot.hasBuyShard=true end
            credit(bot,item,o.item,reset)
            -- SOHAI would otherwise sell the requested boots for its planned
            -- pair. Retain only compatible upgrades of this pair.
            if includes(item,o.item,"item_boots") then
                for i=#queue,1,-1 do
                    local nextItem=queue[i]
                    if includes(item,nextItem,"item_boots") and not includes(item,nextItem,o.item) then
                        if bot.currBuyingItemInPurchaseList==nextItem then reset() end
                        table.remove(queue,i)
                        print("[B1] BUY id="..s.id.." skip boots="..nextItem)
                    end
                end
            end
        end
        local goal=queue[#queue]
        local resume=interrupted and goal and goal==o.build and (not received or goal~=o.item)
        local component=received and goal and goal~=o.item and includes(item,goal,o.item)
        if resume or component then
            -- The native planner does not count most stash or courier cargo
            -- when starting a build. Seed its normal resume path with the balance.
            local rest=resume and o.rest
            if catalog[goal] and catalog[goal].composite then
                local owned=inventory(bot)
                if owned then rest=reverse(remaining(item,goal,owned)) end
            end
            if rest then
                if bot.currBuyingItemInPurchaseList==goal then reset() end
                bot._resumeBuy=bot._resumeBuy or {}
                bot._resumeBuy[goal]={list=rest,ref=resume and o.ref or {unpack(rest)},target=resume and o.target or nil}
            end
        end
        print(string.format("[B1] BUY id=%d #%s spent=%d resume=%s",s.id,o.number,o.spent or 0,
            tostring(queue[#queue] or "-")))
        services.reply(s,o,text,true)
    end

    return {interrupt=interrupt,finish=finish}
end
