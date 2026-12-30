local root=GetScriptDirectory()

-- Each pilot keeps its own current mode and candidate targets.
return function(s,call,tactics)
    local h,o,load=s.hero,s.orders,s.load
    local modes={}
    for i,name in ipairs(s.factories.modes) do
        local m=call(name,load,root.."/mode_"..name.."_generic")
        if m and m.GetDesire then
            m.name=name
            m.id=s.factories.ids[name] or 100+i
            modes[#modes+1]=m
        end
    end
    local current
    local function clear()
        if current then call(current.name..".end",current.OnEnd) end
        for _,m in ipairs(modes) do m.target=nil end
        current,o.target,o.active,o.desire,o._idleCheck=nil,nil,nil,0,nil
    end

    local function choose()
        local best,desire,order,target=nil,0
        for _,m in ipairs(modes) do
            o.next,o.target=nil,o:Live(m.target)
            local d
            if not tactics.blocked or not tactics.blocked(s.fu.Role,h,m.name) then
                d=call(m.name..".desire",m.GetDesire)
            end
            if tactics.desire then d=tactics.desire(s.fu.Role,h,m.name,d,o) end
            if type(d)=="number" and (d>desire or d==desire and d>0 and current==m) then
                best,desire,order,target=m,d,o.next,o.target
            end
        end
        if best~=current and current then
            o.target=o:Live(current.target)
            call(current.name..".end",current.OnEnd)
            current.target=nil
        end
        o.active=best and best.id
        o.next,o.target,o.desire=order,target,desire
        if best then
            if best~=current then call(best.name..".start",best.OnStart) end
            if best.name~="assemble" or not tactics.act or not tactics.act(s.fu.Role,h,o,s.fu) then
                call(best.name..".think",best.Think)
            end
            best.target=o:Live(o.target)
        end
        current=best
        return best,o.next
    end
    return {choose=choose,clear=clear,count=#modes}
end
