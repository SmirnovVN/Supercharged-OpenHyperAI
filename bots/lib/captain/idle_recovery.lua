local function recover(bot, actions)
	actions = actions or bot
	if not bot:IsHero() or not bot:IsAlive() or bot:IsIllusion() then
		return false
	end
	if actions._idleCheck == nil then
		actions._idleCheck = { lastTime = DotaTime(), lastPos = bot:GetLocation(), idleSince = 0 }
	end
	local idleCheck = actions._idleCheck
	local now = DotaTime()
	local hold = actions._holdStill
	if (hold and hold.untilAt and now < hold.untilAt) or (actions._castHoldUntil and now < actions._castHoldUntil) then
		idleCheck.idleSince = 0
		return false
	end
	if now - idleCheck.lastTime < 1.0 then
		return false
	end
	idleCheck.lastTime = now
	local location = bot:GetLocation()
	if not location then
		return false
	end
	local movedDistance = GetUnitToLocationDistance(bot, idleCheck.lastPos)
	idleCheck.lastPos = location
	if movedDistance < 50 and bot:GetCurrentActionType() == BOT_ACTION_TYPE_IDLE then
		if idleCheck.idleSince == 0 then
			idleCheck.idleSince = now
		end
		local idleTime = now - idleCheck.idleSince
		if bot:IsInvulnerable() and bot:DistanceFromFountain() < 500 and idleTime > 3 then
			local lane = actions:GetAssignedLane() or LANE_MID
			local laneFront = GetLaneFrontLocation(GetTeam(), lane, 0)
			actions:Action_MoveToLocation(laneFront)
			idleCheck.idleSince = 0
			return true
		end
		if idleTime > 5 and not bot:IsInvulnerable() then
			local lane = actions:GetAssignedLane() or LANE_MID
			local laneFront = GetLaneFrontLocation(GetTeam(), lane, 0)
			actions:Action_MoveToLocation(laneFront)
			idleCheck.idleSince = 0
			local traceOk, trace = pcall(require, GetScriptDirectory() .. "/lib/systems/match_trace")
			if traceOk and trace.Event then
				trace.Event(bot, "idle", string.format("nudged after standing idle for %.0fs", idleTime))
			end
			return true
		end
	else
		idleCheck.idleSince = 0
	end
	return false
end

return function(bot, actions)
	local ok, result = pcall(recover, bot, actions)
	return ok and result or false
end
