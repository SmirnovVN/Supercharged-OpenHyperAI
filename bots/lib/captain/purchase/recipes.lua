return function(catalog)
    -- Only traverse actual shop recipes, never SOHAI outfits or synthetic bundles.
    local function includes(item,name,part)
        if name==part then return true end
        if name=="item_power_treads" and (part=="item_robe" or part=="item_boots_of_elves") then return true end
        if catalog[name] and catalog[name].composite then
            for _,child in ipairs(item[name] or {}) do
                if includes(item,child,part) then return true end
            end
        end
        return false
    end

    local function remaining(item,name,owned)
        local counts={}
        for k,n in pairs(owned) do counts[k]=n end
        -- Choose a Treads variant that uses an existing stat component.
        if name=="item_power_treads" and not owned[name] and not owned.item_belt_of_strength then
            if owned.item_robe then name="item_power_treads_int"
            elseif owned.item_boots_of_elves then name="item_power_treads_agi" end
        end
        local parts=item.GetBasicItems({name},counts)
        return parts,counts
    end

    local function reverse(list)
        local result={}
        for i=#list,1,-1 do result[#result+1]=list[i] end
        return result
    end

    local function copies(list,name)
        local n=0
        for _,v in ipairs(list) do if v==name then n=n+1 end end
        return n
    end

    return {includes=includes,remaining=remaining,reverse=reverse,copies=copies}
end
