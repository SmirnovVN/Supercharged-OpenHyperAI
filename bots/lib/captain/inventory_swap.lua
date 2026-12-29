-- Both callers supply a swap operation. A pilot keeps timers off the player's hero.
return function(issue, log, control)
	-- Gap between two swaps of the same pair of items: the game puts an item moved out of the
	-- backpack on a 6s cooldown, plus 5s, so two routines that want opposite slots for the same
	-- items cannot ping-pong them and keep both on cooldown.
	local swapPairGap = 6 + 5
	-- Backpack items allowed into the main inventory during a fight (names without "item_").
	local SWAP_IN_DURING_FIGHT = {
		dust = true,
		cheese = true,
		famango = true,
		great_famango = true,
		greater_famango = true,
		roshans_banner = true,
		refresher_shard = true,
		blood_grenade = true,
		foragers_health = true,
		foragers_stats = true,
		foragers_mana = true,
		gem = true,
	}
	local function SwapMovesBranchToBackpack(self, fromSlot, toSlot)
		if toSlot < 6 or toSlot > 8 then
			return false
		end
		local item = self:GetItemInSlot(fromSlot)
		if item == nil or item:GetName() ~= "item_branches" then
			return false
		end
		local other = self:GetItemInSlot(toSlot)
		-- The grenade is only throwable from the main inventory. A branch can sit in the backpack for it.
		if other ~= nil and other:GetName() == "item_blood_grenade" then
			return false
		end
		return true
	end
	local function SlotName(unit, slot)
		local item = unit:GetItemInSlot(slot)
		return item ~= nil and (string.gsub(item:GetName(), "^item_", "")) or "-"
	end
	-- [SHy-ITEM]: every swap that touches the blood grenade, and why a blocked one was refused.
	-- Swaps logged: the grenade, and (game 031: the banner never left the backpack in 24 tries, with
	-- nothing in the log) the banner, Dust and Forager mushrooms.
	local SWAP_WATCH = {
		blood_grenade = true,
		roshans_banner = true,
		dust = true,
		foragers_health = true,
		foragers_stats = true,
		foragers_mana = true,
		cheese = true,
		famango = true,
		great_famango = true,
		greater_famango = true,
		refresher_shard = true,
		gem = true,
	}
	local function LogGrenadeSwap(self, slotA, slotB, result)
		local state = control or self
		local nameA, nameB = SlotName(self, slotA), SlotName(self, slotB)
		if not SWAP_WATCH[nameA] and not SWAP_WATCH[nameB] then
			return
		end
		if result ~= "ok" then
			local key = result .. slotA .. ":" .. slotB
			if state._grenadeSwapLogKey == key and DotaTime() < (state._grenadeSwapLogAt or -999) then
				return
			end
			state._grenadeSwapLogKey = key
			state._grenadeSwapLogAt = DotaTime() + 5
		end
		pcall(
			log,
			string.format(
				"[SHy-ITEM] t=%.0f %s swap %d(%s)<->%d(%s) %s",
				DotaTime(),
				(string.gsub(self:GetUnitName(), "npc_dota_hero_", "")),
				slotA,
				nameA,
				slotB,
				nameB,
				result
			)
		)
	end
	-- Checks the last swap half a second later: did the two items actually trade places?
	-- Logged for every swap that touched the grenade, and for the first 6 other swaps per bot,
	-- to show whether backpack swaps work at all. Call once per think.
	local function verify(self)
		local state = control or self
		local check = state._swapCheck
		if check == nil or DotaTime() < check.at + 0.5 then
			return
		end
		state._swapCheck = nil
		if check.nameA == "-" and check.nameB == "-" then
			return
		end
		local done = SlotName(self, check.a) == check.nameB and SlotName(self, check.b) == check.nameA
		local grenade = check.nameA == "blood_grenade" or check.nameB == "blood_grenade"
		if not done and grenade and not check.reversed then
			state._swapTryReverse = true
		end
		state._swapChecksLogged = state._swapChecksLogged or 0
		if not grenade then
			if state._swapChecksLogged >= 6 then
				return
			end
			state._swapChecksLogged = state._swapChecksLogged + 1
		end
		pcall(
			log,
			string.format(
				"[SHy-ITEM] t=%.0f %s %s %d(%s)<->%d(%s)%s now=%s,%s",
				DotaTime(),
				(string.gsub(self:GetUnitName(), "npc_dota_hero_", "")),
				done and "swap-done" or "swap-noop",
				check.a,
				check.nameA,
				check.b,
				check.nameB,
				check.reversed and " reversed" or "",
				SlotName(self, check.a),
				SlotName(self, check.b)
			)
		)
	end
	local function request(self, slotA, slotB)
		local state = control or self
		state._swapCalls = (state._swapCalls or 0) + 1
		local forced = state._swapDespiteEnemies
		state._swapDespiteEnemies = nil
		-- A swap that must not wait for the 11s gap (the banner at the enemy base).
		local urgent = state._swapDespiteCooldown
		state._swapDespiteCooldown = nil
		-- A branch parked for any other item gets pulled straight back, and that round trip
		-- leaves it on cooldown. The grenade is the exception: it has to stay throwable.
		if SwapMovesBranchToBackpack(self, slotA, slotB) or SwapMovesBranchToBackpack(self, slotB, slotA) then
			LogGrenadeSwap(self, slotA, slotB, "blocked-branch-rule")
			return nil
		end
		-- The gap is per pair of items. It used to be one timer for every swap, so a routine that kept
		-- retrying one pair held up all the others (game 033: a Clarity/Dust swap that never took
		-- effect restarted it every 6-13s for 26 minutes). A pair that has not swapped yet starts in
		-- the past, so the pregame swap of a grenade bought into a full bag goes through at once.
		local nameA, nameB = SlotName(self, slotA), SlotName(self, slotB)
		local pairKey = nameA < nameB and (nameA .. "|" .. nameB) or (nameB .. "|" .. nameA)
		state._swapPairTime = state._swapPairTime or {}
		-- Hold swaps only during a fight. An item that comes out of the backpack cannot be used for 6s
		-- and the one sent in cannot be used at all, so a fight is the wrong moment to reshuffle. Any
		-- enemy hero within 1000 used to block every swap, which meant almost none in the laning stage
		-- (game 032: 67 logged swaps refused for enemies).
		local enemies = #(self:GetNearbyHeroes(700, true, BOT_MODE_NONE) or {})
		local mode = state:GetActiveMode()
		local fighting = self:WasRecentlyDamagedByAnyHero(3.0)
			or enemies > 0
				and (mode == BOT_MODE_ATTACK or mode == BOT_MODE_RETREAT or mode == BOT_MODE_TEAM_ROAM or mode == BOT_MODE_DEFEND_ALLY)
		-- Items that are worth bringing in mid-fight: used once and soon, and never moved back out
		-- (they are all in sCanNotSwitchItems, so no other routine picks them to make room).
		local incoming = (slotA >= 6 and slotA <= 8 and slotB <= 5) and nameA
			or ((slotB >= 6 and slotB <= 8 and slotA <= 5) and nameB or nil)
		local fightOk = fighting and incoming ~= nil and SWAP_IN_DURING_FIGHT[incoming] == true
		local cooldown = swapPairGap - (DotaTime() - (state._swapPairTime[pairKey] or -1000))
		if (forced or not fighting or fightOk) and (cooldown < 0 or urgent) then
			state._swapPairTime[pairKey] = DotaTime()
			-- After a swap the engine ignored, try the slots the other way round once.
			local reversed = state._swapTryReverse == true
			state._swapTryReverse = nil
			LogGrenadeSwap(
				self,
				slotA,
				slotB,
				(forced and "ok-forced" or (fighting and "ok-fight" or "ok")) .. (reversed and "-reversed" or "")
			)
			state._swapCheck = { a = slotA, b = slotB, nameA = nameA, nameB = nameB, at = DotaTime(), reversed = reversed }
			if reversed then
				return issue(self, slotB, slotA)
			end
			return issue(self, slotA, slotB)
		end
		if cooldown >= 0 then
			LogGrenadeSwap(self, slotA, slotB, string.format("blocked-cooldown(%.0fs)", cooldown))
		else
			LogGrenadeSwap(self, slotA, slotB, string.format("blocked-fight(enemies=%d)", enemies))
		end
		return nil
	end
	return { request = request, verify = verify }
end
