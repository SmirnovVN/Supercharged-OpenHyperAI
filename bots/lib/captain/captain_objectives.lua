-- Shared choices for a captain's party. Only allied observations are available.
local root=GetScriptDirectory()
local function name(u) return (u:GetUnitName():gsub("^npc_dota_hero_","")) end
return function(calls)
    local G={}
    local function memory() return require(root.."/lib/systems/team_memory") end
    local smokeName="item_smoke_of_deceit"
    local buff="modifier_smoke_of_deceit"
    local function smoke(u)
        local slot=u:FindItemSlot(smokeName)
        if slot<0 or slot>5 then return end
        local item=u:GetItemInSlot(slot)
        if item and item:GetName()==smokeName and item:IsFullyCastable() then return item end
    end

    local function smokeBlock(plan)
        local last=memory().Get(GetTeam(),"smokeAt")
        if last and DotaTime()-last<60 then return "Smoke attempted in the last 60s.","smoke_cooldown" end
        for _,u in pairs(plan.units) do
            if u:HasModifier(buff) then return "Already smoked.","already_smoked" end
        end
    end

    local function danger(u)
        if u:WasRecentlyDamagedByAnyHero(1.5) or u:WasRecentlyDamagedByTower(1.5) then return "under attack" end
        if #(u:GetNearbyHeroes(1500,true,BOT_MODE_NONE) or {})>0 then return "enemy nearby" end
        if #(u:GetNearbyTowers(1200,true) or {})>0 then return "enemy tower nearby" end
    end

    function G.smokeParty(role,plan,group)
        local units=plan.units
        local blocked
        for id,u in pairs(units) do
            local why=danger(u)
            if group and why then return name(u)..": "..why,"unsafe_member" end
            if smoke(u) then
                if why then blocked=name(u)..": "..why
                elseif not plan.holder or id<plan.holder then plan.holder=id end
            end
        end
        if not plan.holder then return blocked or "No Smoke ready in this group's active slots.",blocked and "unsafe_holder" or "smoke_unavailable" end
        local holder=units[plan.holder]
        if not group then
            local nearby={}
            for id,u in pairs(units) do
                if u~=holder and role.GetPosition(u)~=1 and not danger(u) and not u:HasModifier(buff) then
                    local d=GetUnitToUnitDistance(holder,u)
                    if d<=3500 then nearby[#nearby+1]={id=id,d=d} end
                end
            end
            table.sort(nearby,function(a,b) return a.d<b.d or a.d==b.d and a.id<b.id end)
            if #nearby==0 then return "No safe ally near "..name(holder)..". Try -smoke 2 4." end
            local chosen={[plan.holder]=holder}
            for i=1,math.min(2,#nearby) do chosen[nearby[i].id]=units[nearby[i].id] end
            units=chosen
        end
        plan.units,plan.phase,plan.start=units,"join",holder:GetLocation()
        return smokeBlock(plan)
    end

    local finish=calls.complete

    -- All distances and effects are observations on allied heroes. Never infer a
    -- cast from a request, or issue a second use on a missing acknowledgement.
    function G.updateGroup(role,p)
        local now=DotaTime()
        local goal=p.phase=="walk" and p.point or p.start
        local together,uncovered=true,nil
        for _,u in pairs(p.units) do
            if GetUnitToLocationDistance(u,goal)>350 then together=false end
            if (u:WasRecentlyDamagedByAnyHero(1.5) or u:WasRecentlyDamagedByTower(1.5))
                and (not p.strict or p.kind=="smoke") then
                return finish(role,p,name(u).." under attack. Group canceled.")
            end
            if p.kind=="smoke" then
                if not u:HasModifier(buff) then uncovered=name(u) end
                if p.phase=="join" then
                    local why=danger(u)
                    if why then return finish(role,p,name(u)..": "..why..". Smoke canceled.") end
                end
            end
        end
        if p.phase=="wait" then
            if not uncovered then
                p.phase="walk"
                calls.reply(role,"All smoked. Moving to the ping.")
            elseif now>=p.castAt+3 then
                finish(role,p,"No Smoke effect on "..uncovered..". Call canceled.")
            end
        elseif p.phase=="walk" then
            if uncovered then finish(role,p,"Smoke broke on "..uncovered..". Call ended.")
            elseif together then finish(role,p,"Group reached the ping.") end
        end
    end

    -- Use the same day/night locations and visible neutral checks as SOHAI.
    local function updateBoss(role,p)
        local fu=require(root.."/lib/func_utils")
        local torm=p.kind=="torm"
        local goal
        if torm then goal=fu.GetTormentorLocation(GetTeam()) else goal=fu.GetCurrentRoshanLocation() end
        if not goal then return finish(role,p,p.kind.." location unavailable.") end
        if p.goal and (p.goal.x~=goal.x or p.goal.y~=goal.y) then
            p.target,p.missing,p.phase=nil,nil,"join"
            calls.reply(role,p.kind.." moved. Regrouping.")
        end
        p.goal=goal
        if p.target and (p.target:IsNull() or not p.target:IsAlive()) then
            return finish(role,p,p.kind.." target gone.")
        end
        local n,near,target=0,0,nil
        for _,u in pairs(p.units) do
            n=n+1
            local hp=u:GetHealth()/math.max(1,u:GetMaxHealth())
            if not p.strict and hp<(p.phase=="hit" and 0.35 or 0.55) then
                return finish(role,p,p.kind..": low health on "..name(u)..".")
            end
            if GetUnitToLocationDistance(u,goal)<=850 then
                near=near+1
                for _,v in pairs(u:GetNearbyNeutralCreeps(1600) or {}) do
                    if (torm and fu.IsTormentor(v) or not torm and fu.IsRoshan(v)) and fu.CanBeAttacked(v) then
                        target=v
                        break
                    end
                end
            end
        end
        if n<2 then return finish(role,p,p.kind..": too few heroes.") end
        if near==n and target then
            if p.phase~="hit" then calls.reply(role,"Attacking "..p.kind..".") end
            p.target,p.phase,p.missing=target,"hit",nil
        else
            p.phase="join"
            if near>0 and not target then
                p.missing=p.missing or DotaTime()
                if DotaTime()-p.missing>4 then return finish(role,p,p.kind.." not found.") end
            else p.missing=nil end
        end
    end

    function G.update(role,p)
        if p.point then G.updateGroup(role,p)
        elseif p.kind=="torm" or p.kind=="rosh" then updateBoss(role,p)
        elseif p.building and (p.building:IsNull() or not p.building:IsAlive()) then
            finish(role,p,"Building destroyed.")
        end
    end

    function G.castSmoke(role,p,u,actions)
        local id=u:GetPlayerID()
        local together=true
        for _,ally in pairs(p.units) do
            if not ally:IsAlive() or GetUnitToUnitDistance(u,ally)>650 then together=false end
        end
        if together then
            -- A mode can run before ItemUsageThink in this frame.
            G.updateGroup(role,p)
            if calls.active(role,u)~=p then return true end
            local item=smoke(u)
            if not item or u:IsMuted() or smokeBlock(p) then
                finish(role,p,"Smoke unavailable.")
            else
                p.phase,p.castAt="wait",DotaTime()
                memory().Set(GetTeam(),"smokeAt",p.castAt)
                actions:Action_UseAbility(item)
                print("[B1] CALL smoke issued id="..id)
            end
            return true
        end
    end
    return G
end
