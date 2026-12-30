local root=GetScriptDirectory()
local modes=require(root.."/lib/captain/virtual/modes")

-- Preserve the callback order of a native bot within one pilot tick.
return function(s,queue,shop,tactics)
    local h,o,load=s.hero,s.orders,s.load
    local errors={}
    local function call(key,fn,...)
        if not fn then return end
        local ok,value=pcall(fn,...)
        if ok then return value,true end
        if not errors[key] then print("[B1] AI "..key.." error "..tostring(value)) errors[key]=true end
    end
    local controller=modes(s,call,tactics)
    local usage=call("usage",load,root.."/ability_item_usage_generic") or {}
    local timing=call("timing",load,root.."/lib/systems/last_hit_timing")
    print("[B1] AI modes="..controller.count.."/"..#s.factories.modes.." items="..tostring(usage.items~=nil))
    local function directCall()
        local role=s.fu.Role
        return role and tactics.moving(role,h)
    end
    -- SOHAI watches the attack animation each frame, independently of mode scoring.
    if timing then
        s.watchHit=function()
            if o._lhTiming and h:IsAlive() and not directCall() then
                if tactics.quiet(s.fu.Role,h) and tactics.contact(h) then o._lhTiming=nil return end
                o.next=nil
                if call("timing.tick",timing.Tick,h) then return o.next end
            end
        end
    end
    return function(now,blocked)
        o.next=nil
        if not h:IsAlive() then
            if not s.dead then
                s.dead=true
                o.queue,o._lhTiming=nil,nil
                controller.clear()
            end
            if now>=(s.buybackAt or 0) then
                s.buybackAt=now+2
                call("buyback",usage.buyback)
                if o.next then return o.next end
            end
        elseif s.dead then
            s.dead=false
            call("buyback",usage.buyback)
        end
        local direct=directCall()
        local quiet=tactics.quiet(s.fu.Role,h)
        if quiet and not s.quiet then
            o.queue,o._lhTiming,o.target=nil,nil,nil
            controller.clear()
        end
        s.quiet=quiet
        if direct then
            -- Supersede queued movement even when a cast is still settling.
            o.queue,o._lhTiming,o.target=nil,nil,nil
        end
        if now>=(s.courierAt or -999) then
            s.courierAt=now+0.5
            if o.theCourier and not o:Live(o.theCourier) then o.theCourier=nil end
            call("courier",usage.courier)
            if o.next then return o.next,nil,"courier" end
        end
        if not h:IsAlive() or blocked then return nil,nil,blocked or "dead" end
        local waiting,command=queue.tick(o,now)
        if waiting then return command,nil,"queued-action" end
        local purchase=call("shop",shop.tick,s,now,not not direct)
        if purchase then return purchase,nil,"inventory-"..purchase[1] end
        o.next=nil
        if h:IsInvulnerable() then
            if quiet then return nil,nil,"invulnerable" end
            if call("idle",s.idle,h) and o.next then return o.next,"idle-recovery","invulnerable" end
            if s.ai.bThinkWhileInvulnerable then call("skills",s.ai.SkillsComplement) return o.next end
            return nil,nil,"invulnerable"
        end
        local best,order
        if not direct then best,order=controller.choose() end
        o.next=nil
        if h:GetAbilityPoints()>0 and now>=(s.trainAt or -999) then
            s.trainAt=now+1
            call("train",usage.train)
        end
        if direct then
            -- Service actions consume their own tick. A direct order owns movement
            -- and combat so automatic casts cannot break Smoke or start a chase.
            if o.next then return o.next,nil,"train" end
            tactics.act(s.fu.Role,h,o,s.fu)
            return o.next,"assemble","captain-call"
        end
        if quiet then
            if not o.next and timing and not tactics.contact(h) then call("timing.tick",timing.Tick,h) end
            if not o.next and now>=(s.itemAt or -999) then call("items",usage.items,true) end
        else
            local priority
            if not o.next then
                if call("lock",usage.lock) then priority="rune-lock"
                elseif call("dust",usage.dust) then priority="dust"
                elseif call("glyph",usage.glyph) then priority="glyph"
                elseif timing and call("timing.tick",timing.Tick,h) then priority="last-hit"
                elseif call("tower",usage.tower) then priority="tower-aggro"
                elseif call("kite",usage.kite,h) then priority="kite" end
                if priority then return o.next or order,best and best.name,priority end
                call("overlay",usage.overlay,h)
                order=o.next or order
                o.next=nil
            end
            if not o.next and now>=(s.itemAt or -999) then call("items",usage.items) end
            if not o.next and not h:IsSilenced() then call("skills",s.ai.SkillsComplement) end
            -- AbilityUsageThink is a separate callback in SOHAI. Its nudge must
            -- not suppress an order the mode or an ability just produced.
            if not o.next and not order and call("idle",s.idle,h) and o.next then
                return o.next,"idle-recovery"
            end
        end
        -- SOHAI supplies only GetDesire for the native retreat mode.
        if not order and best and best.name=="retreat" then
            local p=call("fountain",s.fu.GetTeamFountain)
            if p then order={"MOVE",p.x,p.y} end
        end
        return o.next or order,best and best.name
    end
end
