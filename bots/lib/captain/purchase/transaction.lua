return function(services,recipes)
    local root=GetScriptDirectory()
    local catalog=services.catalog
    local includes,copies=recipes.includes,recipes.copies
    local supplies=require(root.."/lib/captain/captain_inventory").supplies
    local wait=services.wait
    local Payment={}

    -- The normal purchase think runs only once a second. Sample the balance
    -- before that gate, so passive gold does not mask a next-frame debit.
    function Payment.observe(bot,role)
        local s=role.aiabBuys[bot:GetPlayerID()]
        local current=s and s.build and s.build.current
        local p=current and current.pending or s and s.active and s.active.pending
        if p and not p.debit and DotaTime()-p.time<=2 and services.ally(s.id)==bot then
            p.debit=bot:GetGold()==p.gold-p.cost
        end
    end

    function Payment.location(o,item,owned,places)
        local where=places[o.item]
        local pending=o.pending
        local supply=supplies[o.item]
        if supply then
            -- Each fresh request replenishes one pack. Already paid cargo
            -- counts as delivery. Moving a stack between slots is not a receipt.
            if pending then
                if (owned[o.item] or 0)<=pending.before then where=nil end
            elseif where=="on hero" then
                where=nil
            end
        elseif pending and not where then
            -- A requested component or recipe may immediately combine.
            for name,n in pairs(owned) do
                if n>(pending.before[name] or 0) and includes(item,name,o.item) then
                    where="part of "..catalog[name].title.." ("..places[name]..")"
                    break
                end
            end
        end
        return where
    end

    -- Return true while the coordinator must wait or has ended the order.
    function Payment.settle(bot,s,o,parts,where,stop)
        local pending,b=o.pending,s.build
        -- A component may have combined immediately. Its outstanding
        -- multiplicity must fall even when the new item is on the courier.
        local age=DotaTime()-pending.time
        if not pending.debit or copies(parts,pending.name)>=pending.count then
            if age>=12 then
                if s.change then
                    services.reply(s,s.change,"Declined. Check the previous payment for "..pending.name..".",true)
                    s.change=nil
                end
                -- A waiting order may need the same part. Do not retry
                -- through a different order when the receipt is uncertain.
                if s.active and s.active~=o then
                    services.reply(s,s.active,"Declined. Check the previous payment for "..pending.name..".",true)
                end
                if b and not where then b.paused=true end
                local prefix=o.cancel and "Purchase canceled. " or ""
                local suffix=b and b.paused and not o.version and " Build paused." or ""
                return stop(prefix.."Could not confirm "..pending.name..". No retry."..suffix,where)
            end
            if age>=5 then
                wait(s,o,pending.debit and "Waiting for delivery of "..pending.name or "Waiting for payment confirmation.")
            end
            bot.SecretShop=false
            return true
        end
        o.spent=o.spent+pending.cost
        print(string.format("[B1] BUY id=%d #%s confirmed %s cost=%d pay=%d version=%d",
            s.id,o.number,pending.name,pending.cost,pending.payment,o.version or 0))
        bot.SecretShop=false
        o.pending=nil
        o.wait=nil
        return false
    end

    function Payment.issue(bot,s,o,parts,owned,buy,stop)
        local supply=supplies[o.item]
        buy(function(buyer)
            local name=bot.currBuyingBasicItem
            local p={name=name,cost=GetItemCost(name),gold=bot:GetGold(),count=copies(parts,name),time=DotaTime()}
            p.before=supply and (owned[name] or 0) or owned
            s.payment=(s.payment or 0)+1
            p.payment=s.payment
            o.pending=p
            if buyer~=bot and buyer:GetPlayerID()~=s.id then
                return stop("Declined. Cannot identify my courier.")
            end
            local result=buyer:ActionImmediate_PurchaseItem(name)
            local after=bot:GetGold()
            p.debit=p.cost==0 or after==p.gold-p.cost
            print(string.format("[B1] BUY id=%d #%s order=%s gold=%d->%d result=%s pay=%d version=%d",
                s.id,o.number,name,p.gold,after,tostring(result),p.payment,o.version or 0))
            if result~=PURCHASE_ITEM_SUCCESS then
                local reason="code "..tostring(result)
                if result==nil then reason="no response"
                elseif result==PURCHASE_ITEM_OUT_OF_STOCK then reason="out of stock"
                elseif result==PURCHASE_ITEM_DISALLOWED_ITEM then reason="purchase not allowed"
                elseif result==PURCHASE_ITEM_INVALID_ITEM_NAME then reason="unknown item" end
                stop("Shop rejected "..name.." ("..reason..").")
            end
        end)
        return true
    end
    return Payment
end
