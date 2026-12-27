local Siege={}
-- Bot API pings expose a point. Preserve a siege on repeated ambiguous
-- points, but let a clear hero ping away from the structure replace it.
function Siege.classify(facts,found,loc,locked)
    local building=found.enemyBuilding
    if not building or not facts.enemyBuildingDist then return end
    local distance=facts.enemyBuildingDist
    if distance> (locked and 420 or 270) then return end
    if found.target and distance>140 and GetUnitToLocationDistance(found.target,loc)+
        (locked and 250 or 90)<distance then return end
    found.target,found.targetId=nil,nil
    return "push"
end

function Siege.inRange(hero,building)
    return GetUnitToUnitDistance(hero,building)<=4000
end

return Siege
