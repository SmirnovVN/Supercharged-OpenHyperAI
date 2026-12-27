local Draft = {}

function Draft.assign(Role, PosRules, ApplyLanesFromRoles)
	if GetTeam()==TEAM_RADIANT then
		local ok,done=pcall(function()
			local assign=require(GetScriptDirectory().."/aiab_position")
			return assign(Role,PosRules,ApplyLanesFromRoles)
		end)
		if not ok then print("[B1] POSITION error "..tostring(done)) end
		return ok and done
	end
end

function Draft.log(senderId, teamPlayers, ShortHeroName, roles)
	if GetTeam()==TEAM_RADIANT and GetTeamForPlayer(senderId)==GetTeam() then
		local roster={}
		for i=1,5 do
			roster[i]=ShortHeroName(teamPlayers[i]).."="..tostring(roles[i])
		end
		print("[B1] POS "..table.concat(roster," "))
	end
end

function Draft.chat(Role, senderId, text, teamOnly)
	if GetGameState()==GAME_STATE_PRE_GAME and GetTeam()==TEAM_RADIANT and teamOnly
		and senderId~=nil and not IsPlayerBot(senderId) and GetTeamForPlayer(senderId)==GetTeam() then
		if text=="-ready" then
			if not Role.aiabReady then
				Role.aiabReady=true
				Role.aiabShopUntil=DotaTime()+5
				print("[B1] READY positions locked")
			end
			return true
		end
		if Role.aiabReady and text:sub(1,1)=="-" and require(GetScriptDirectory().."/aiab_calls").parse(text) then
			return true, require(GetScriptDirectory().."/aiab_tactics").chat({player_id=senderId,string=text,team_only=true},Role)
		end
		if text=="-off" or text=="-auto" or text:match("^%-auto [1-9]%d?%d?$") then
			Role.aiabChat={string=text,player_id=senderId,team_only=true}
			return true
		end
	end
end

return Draft
