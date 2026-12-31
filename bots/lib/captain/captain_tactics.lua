-- The caller supplies the same assignment interface for real and virtual heroes.
local root=GetScriptDirectory()
local function name(u) return (u:GetUnitName():gsub("^npc_dota_hero_","")) end
return function(calls)
    local objectives=require(root.."/lib/captain/captain_objectives")(calls)
    local T={update=objectives.update,smokeParty=objectives.smokeParty}
    function T.quiet(role,u)
        local _,_,safe,_,hard=calls.active(role,u)
        return safe and hard~=false
    end

    function T.contact(u)
        return u:WasRecentlyDamagedByAnyHero(2) or #(u:GetNearbyHeroes(1200,true,BOT_MODE_NONE) or {})>0
    end

    -- Skip combat callbacks before they select targets or queue travel.
    -- Assemble also drives the team dispatcher, so its score still runs.
    local combat={attack=true,team_roam=true,assemble_with_humans=true,outpost=true,roshan=true}
    local function combatMode(mode)
        return combat[mode] or mode:match("^defend_tower_") or mode:match("^push_tower_")
    end

    function T.blocked(role,u,mode)
        return combatMode(mode) and T.quiet(role,u)
    end

    function T.moving(role,u)
        local p=calls.active(role,u)
        if not p then return end
        if p.building then
            if p.building:IsNull() or not p.building:IsAlive() then return end
            local id=u:GetPlayerID()
            local why
            if p.strict==false and u:GetHealth()<u:GetMaxHealth()*0.22 then why="low HP"
            elseif p.building:CanBeSeen() and (p.building:IsInvulnerable() or p.building:IsAttackImmune()) then
                why="building protected"
            end
            if p.pause[id]~=why then
                p.pause[id]=why
                calls.reply(role,name(u)..": "..(why or "resuming siege"))
            end
            if why=="low HP" then return end
        end
        if p.strict==false and p.kind=="back" and not T.contact(u) then return end
        if p.kind=="back" or p.point or p.kind=="group" or p.goal or p.building then return p end
    end

    -- Choose a short passable step away from visible threats. Re-evaluate as
    -- pursuers move. A retreat without contact should not send the team home.
    local function escape(p,u,actions,fu)
        local id=u:GetPlayerID()
        p.escape=p.escape or {}
        local state=p.escape[id] or {}
        p.escape[id]=state
        local now,here,home=DotaTime(),u:GetLocation(),fu.GetTeamFountain()
        local enemies=u:GetNearbyHeroes(1500,true,BOT_MODE_NONE) or {}
        local towers=u:GetNearbyTowers(1500,true) or {}
        local threats={}
        for _,list in ipairs({enemies,towers}) do
            for _,v in ipairs(list) do threats[#threats+1]=v:GetLocation() end
        end
        if #threats>0 or u:WasRecentlyDamagedByAnyHero(1) or u:WasRecentlyDamagedByTower(1) then
            state.danger=now
        end
        if state.tp and now-state.tp<0.6 then return end
        if state.danger and now-state.danger>=1 and not state.tp and u:DistanceFromFountain()>4000
            and u:GetHealth()<0.45*u:GetMaxHealth() and not u:IsMuted() and not u:IsRooted() then
            local tp=u:GetItemInSlot(15)
            if tp and tp:GetName()=="item_tpscroll" and tp:IsFullyCastable() then
                state.tp=now
                actions:Action_UseAbilityOnLocation(tp,home)
                return
            end
        end
        if state.dest and (#threats==0 or now<state.next) then return state.dest end
        local dx,dy=home.x-here.x,home.y-here.y
        local len=math.max(1,math.sqrt(dx*dx+dy*dy))
        local best,score
        for i=0,11 do
            local angle=(i+(id%5-2)*0.25)*math.pi/6
            local x,y=math.cos(angle),math.sin(angle)
            local step=math.min(850,len)
            local pos=Vector(here.x+x*step,here.y+y*step,here.z or 0)
            if IsLocationPassable(pos) then
                local clearance=3000
                for _,enemy in ipairs(threats) do
                    clearance=math.min(clearance,math.sqrt((enemy.x-pos.x)^2+(enemy.y-pos.y)^2))
                end
                local value=clearance+180*(dx*x+dy*y)/len
                if not score or value>score then best,score=pos,value end
            end
        end
        state.dest,state.next=best or home,now+0.35
        return state.dest
    end

    -- The native hero acts through its own mode. The virtual hero supplies
    -- adapter actions, including ISELF for an item and MOVE for a walk.
    function T.act(role,u,actions,fu)
        local p=T.moving(role,u)
        if not p then return false end
        if u:IsChanneling() or u:IsUsingAbility() or u:IsCastingAbility() or u:IsStunned()
            or u:IsInvulnerable() then return true end
        local id=u:GetPlayerID()
        local dest=p.point
        if p.building or p.goal then
            local target=p.building or p.phase=="hit" and p.target
            dest=p.goal or p.loc
            if target and not target:IsNull() and target:IsAlive() and target:CanBeSeen()
                and not target:IsInvulnerable() and not target:IsAttackImmune() then
                if p.sent then p.sent[id]=nil end
                if u:GetAttackTarget()~=target then actions:Action_AttackUnit(target,false) end
                return true
            end
            if p.building and p.pause[id] then
                if p.sent[id]~="hold" then actions:Action_ClearActions(true) p.sent[id]="hold" end
                return true
            end
        elseif p.kind=="group" then
            local owner=p.owner
            if owner:IsNull() or not owner:IsAlive() then calls.complete(role,p,"Leader unavailable.") return true end
            if owner==u then return false end
            dest=owner:GetLocation()
        elseif p.kind=="back" then
            dest=escape(p,u,actions,fu)
            if not dest then return true end
        elseif p.phase~="walk" then
            dest=p.start
            if p.phase=="wait" and id==p.holder then return true end
            if p.phase=="join" and id==p.holder then
                if objectives.castSmoke(role,p,u,actions) then return true end
            end
        end
        if not p.sent then p.sent={} end
        local at=GetUnitToLocationDistance(u,dest)<=300
        local step=at and "wait" or "move"
        local key=(p.phase or p.kind).."/"..step
        if p.sent[id]~=key then
            print(string.format("[B1] CALL id=%d %s to=%.0f,%.0f",id,key,dest.x,dest.y))
            p.sent[id]=key
            if at then actions:Action_ClearActions(true) end
        end
        if not at then actions:Action_MoveToLocation(dest) end
        return true
    end

    -- Preserve Valve's native attack/retreat Think when SOHAI defines no callback.
    -- A stance changes priorities. Existing safety checks still choose viable farm.
    function T.desire(role,u,mode,d,context)
        local p,carry,safe,hardFarm,hardSafe=calls.active(role,u)
        if not p or type(d)~="number" then return d end
        if p.strict==false and (p.building or p.kind=="back" or p.point or p.goal or p.kind=="group") then
            if mode=="assemble" and u:GetActiveMode()~=BOT_MODE_EVASIVE_MANEUVERS and T.moving(role,u) then return math.max(d,0.72) end
            return d
        end
        if p.point or p.kind=="back" or p.kind=="group" or p.goal or p.building then
            if mode=="assemble" then
                if u:GetActiveMode()==BOT_MODE_EVASIVE_MANEUVERS then return 0 end
                return 0.99
            end
            if p.strict or p.building then return math.min(d,0.9) end
            return mode=="retreat" and d or math.min(d,0.9)
        end
        if p.lane then
            local requested=(p.kind=="push" and "push" or "defend").."_tower_"..p.lane
            if p.strict==false then
                return mode==requested and d>0 and math.max(d,0.75) or d
            end
            if mode==requested then return math.max(d,0.97) end
            return math.min(d,0.9)
        end
        if safe and hardSafe==false then
            if mode=="assemble" or combatMode(mode) then return d*0.5 end
            safe=false
        end
        if safe and (mode=="farm" or mode=="laning") and T.contact(u) then return 0 end
        if carry and (mode=="farm" or mode=="laning") then
            if d>0.1 and (mode=="farm" or context.isInLanePhase)
                and u:GetHealth()>=0.5*u:GetMaxHealth() and not u:WasRecentlyDamagedByAnyHero(2) then
                p.boosted=p.boosted or {}
                if not p.boosted[u:GetPlayerID()] then
                    print("[B1] CALL farm priority id="..u:GetPlayerID().." mode="..mode)
                    p.boosted[u:GetPlayerID()]=true
                end
                return math.max(d,hardFarm==false and 0.7 or 0.9)
            end
            return d
        end
        if safe then
            if mode=="assemble" or combatMode(mode) then return 0 end
            if mode=="retreat" and T.contact(u) then
                return math.max(d,1)
            end
        elseif carry and hardFarm~=false and (mode=="roshan"
            or mode=="assemble_with_humans" or mode:match("^push_tower_")) then
            -- Leave local and distant combat evaluations to SOHAI.
            if #(u:GetNearbyHeroes(1500,true,BOT_MODE_NONE) or {})==0 then return math.min(d,0.65) end
        end
        return d
    end

    return T
end
