-- Keep the engine's normal skill and item callbacks. Reject identifiable combat
-- commitments at submission, including delayed actions from a previous mode.
local policy={}
-- Suppress unambiguous engagements before SkillsComplement can spend a tick
-- or record a cast that never happened. Keep mobility with multiple uses.
local commits={spectre_haunt="ConsiderHaunt",spectre_shadow_step="ConsiderShadowStep",
    dawnbreaker_solar_guardian="ConsiderSolarGuardian"}
function policy.bind(build,restricted)
    if not build or build._captainIntent then return end
    build._captainIntent=true
    for _,key in pairs(commits) do
        local evaluate=build[key]
        if evaluate then
            build[key]=function(...)
                if restricted() then return BOT_ACTION_DESIRE_NONE,nil end
                return evaluate(...)
            end
        end
    end
end

local function near(a,b,r)
    return (a.x-b.x)^2+(a.y-b.y)^2<=r*r
end

function policy.allows(u,method,a,target)
    if method=="AttackUnit" then
        return not a or not a:IsHero() or a:GetTeam()==u:GetTeam()
    end
    if not a then return true end
    local name=a:GetName()
    if commits[name] then return false end
    if method=="UseAbilityOnEntity" then
        if not target or target==u or not target:IsHero() then return true end
        if name=="spirit_breaker_charge_of_darkness" then return false end
        if target:GetTeam()==u:GetTeam() then
            return not target:WasRecentlyDamagedByAnyHero(3)
                and #(target:GetNearbyHeroes(1200,true,BOT_MODE_NONE) or {})==0
        end
        -- A disable on a pursuer can be the best way out.
        return (u:WasRecentlyDamagedByAnyHero(2) or target:GetAttackTarget()==u)
            and near(u:GetLocation(),target:GetLocation(),1200)
    end
    if method~="UseAbilityOnLocation" or not target then return true end
    -- TP intent was checked before choosing a destination. A defensive TP
    -- may land near an enemy in the fountain.
    if name=="item_tpscroll" then return true end
    local here=u:GetLocation()
    for _,enemy in ipairs(GetUnitList(UNIT_LIST_ENEMY_HEROES) or {}) do
        if enemy:CanBeSeen() and enemy:IsAlive() and near(enemy:GetLocation(),target,550) then
            local localCast=near(here,target,1200)
            if name:find("blink",1,true) or name=="spectre_reality" or not localCast then
                return localCast and near(enemy:GetLocation(),here,350) and not near(enemy:GetLocation(),target,350)
            end
            if u:WasRecentlyDamagedByAnyHero(2) or enemy:GetAttackTarget()==u then return true end
            for _,creep in ipairs(u:GetNearbyCreeps(1600,true) or {}) do
                if near(creep:GetLocation(),target,350) then return true end
            end
            return false
        end
    end
    return true
end

function policy.install(actions,restricted)
    if not actions or actions._captainIntent then return end
    actions._captainIntent=true
    for _,prefix in ipairs({"Action_","ActionQueue_","ActionPush_"}) do
        for _,method in ipairs({"AttackUnit","UseAbility","UseAbilityOnEntity","UseAbilityOnLocation"}) do
            local key=prefix..method
            local original=actions[key]
            if original then
                actions[key]=function(self,...)
                    local hero=restricted(self)
                    if not hero or policy.allows(hero,method,...) then return original(self,...) end
                end
            end
        end
    end
end
return policy
