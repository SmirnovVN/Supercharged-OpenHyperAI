local trace={}
local tracedModes={attack=true,retreat=true,laning=true,farm=true,lotus_pool=true,ward=true,team_roam=true}
function trace.decision(s,now,order,reason)
    if not tracedModes[s.mode] or now<(s.decisionLogAt or -math.huge) then return end
    local action,name=order and order[1] or "none",order and order[4] or "-"
    local key=s.mode.."/"..(reason or "-").."/"..action.."/"..name
    if s.decisionKey==key and now<s.repeatDecisionAt then return end
    s.decisionLogAt=now+2
    s.decisionKey,s.repeatDecisionAt=key,now+8
    local h=s.hero
    local p=h:GetLocation()
    print(string.format("[B1] BOT decision t=%.2f run=%d seq=%s mode=%s why=%s action=%s x=%.0f y=%.0f name=%s at=%.0f,%.0f hp=%.0f/%.0f hero_damage=%s creep_damage=%s",
        now,s.run,order and tostring(s.seq+1) or "-",s.mode,reason or "-",action,
        order and order[2] or 0,order and order[3] or 0,name,p.x,p.y,h:GetHealth(),h:GetMaxHealth(),
        tostring(h:WasRecentlyDamagedByAnyHero(2)),tostring(h:WasRecentlyDamagedByCreep(2))))
end

-- Reuse SOHAI's throttled evidence from the private instance only.
function trace.log(line)
    if type(line)~="string" then return end
    if line:find("[SHy-ITEM]",1,true) and (line:find("ward_") or line:find("mango") or line:find(" smoke",1,true))
        or line:find("[SHy-MANA]",1,true) or line:find("[SHy-TRAVEL]",1,true)
        or line:find("[SHy-LOTUS]",1,true) or line:find("[SHy-ERROR]",1,true)
        or line:find("[SHy-TP] diag-fountain",1,true) or line:find("[SHy-BUY]",1,true) and line:find("recipe")
        or line:find("[SHy-WARD]",1,true) or line:find("[SHy-STACK]",1,true) and not line:find(" skip ")
        or line:find("[SHy-LH]",1,true) and (line:find("backup") or line:find("cancel")
            or line:find("walk-skip",1,true) or line:find(" missed ",1,true) or line:find(" got ",1,true))
        or line:find("[SHy-ROAM]",1,true) and line:find("overlay-",1,true)
        or line:find("[SHy-LANE]",1,true) and line:find("took=") then
        print("[B1] "..line)
    end
end

return trace
