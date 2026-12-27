-- Keep the retry window private to this hero and farm mode.
return function(bot, Fu)
	local emptyWave
	local function skip(best, to)
		return emptyWave and emptyWave.key==best.key and DotaTime()<emptyWave.retry
			and #(bot:GetNearbyLaneCreeps(1600,true) or {})==0
			and bot:GetLastHits()==emptyWave.lh and Fu.GetDistance(to,emptyWave.to)<700
	end
	local function expired(keep, now, camps, creep)
		if creep or bot:GetLastHits()>keep.lastHits then
			emptyWave=nil
		elseif GetUnitToLocationDistance(bot,keep.to)<450 then
			if not emptyWave or emptyWave.key~=keep.key or Fu.GetDistance(emptyWave.to,keep.to)>700
				or emptyWave.lh~=keep.lastHits or now>=emptyWave.retry then
				emptyWave={key=keep.key,to=keep.to,lh=keep.lastHits,since=now,retry=now+20}
			end
			local wait=now-emptyWave.since
			-- Estimate the incoming wave from the lane front, without looking up hidden units.
			local wave=GetLaneFrontLocation(GetOpposingTeam(),keep.lane,0)
			local eta=wave and Fu.GetDistance(wave,keep.to)/325 or math.huge
			if wait>=8 or wait>=4 and (eta>4 or Fu.Site.GetClosestNeutralSpwan(bot,camps or {})~=nil) then
				return true
			end
		end
	end
	return {skip=skip, expired=expired}
end
