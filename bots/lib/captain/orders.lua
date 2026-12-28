local CaptainOrders = {}

function CaptainOrders.trace(state, Short, enabled)
	local function TraceOrderInput(fmt, ...)
		if enabled then
			print(string.format("[SHy-PING] t=%.2f " .. fmt, DotaTime(), ...))
		end
	end

	local attackSamples = {}
	local function TraceOrderAttack(bot, now)
		if not bot.GetLastAttackTime or not bot.GetAttackTarget
			or bot:IsIllusion() then
			return
		end
		local id = bot:GetPlayerID()
		local sample = attackSamples[id]
		if sample == nil or sample.bot ~= bot then
			sample = { bot = bot }
			attackSamples[id] = sample
		end
		if sample.at and now >= sample.at and now - sample.at < 0.1 then return end

		local attackAt = bot:GetLastAttackTime()
		local target = bot:GetAttackTarget()
		if target and (target:IsNull() or target:GetTeam() ~= GetOpposingTeam()) then target = nil end
		-- An advancing engine timestamp is evidence of an attack. Attribute it only
		-- when the attack target was the same in both samples.
		local advanced = bot:IsAlive() and attackAt and sample.attackAt and attackAt > sample.attackAt
		local stable = advanced and target and target == sample.target
			and sample.at and now >= sample.at and now - sample.at <= 0.35
		sample.at, sample.attackAt, sample.target = now, attackAt, target
		if not advanced then return end

		local order = state.order
		if order == nil and not (stable and (target:IsHero() or target:IsTower())) then return end
		local orderId = order and order.id or "-"
		local entry = order and order.bots[id]
		local assignment = entry and entry.state or "-"
		local expected = order and Short(order.target or order.building) or "-"
		local actual = stable and target or nil
		if sample.loggedAt and now - sample.loggedAt < 4 and sample.loggedTarget == actual
			and sample.loggedOrder == orderId and sample.loggedAssignment == assignment then
			return
		end
		sample.loggedAt, sample.loggedTarget = now, actual
		sample.loggedOrder, sample.loggedAssignment = orderId, assignment
		TraceOrderInput("attack bot=%s player=%d id=%s assigned=%s expected=%s target=%s sample=%s",
			Short(bot), id, tostring(orderId), assignment, expected, Short(actual), stable and "stable" or "uncertain")
	end
	return TraceOrderInput, TraceOrderAttack
end

-- Captain calls supersede the corresponding part of a previous order.
function CaptainOrders.replace(id, state, LeaveOrder, EndOrder, Finish)
	state.prevPing = nil
	if not id then state.chat=nil end
	state.assignmentSince = GameTime()
	local order = state.order
	if id then
		if order and order.bots[id] then LeaveOrder(order, order.bots[id], "captain-call") end
		if state.danger and state.danger.bots[id] then LeaveOrder(state.danger,state.danger.bots[id],"captain-call") end
	else
		EndOrder("captain-call")
		Finish("danger", "captain-call")
	end
	for i = #state.replies, 1, -1 do
		if not id or state.replies[i].speakerId == id then table.remove(state.replies, i) end
	end
end

function CaptainOrders.blocked(calls, role, chatEvent, command, state, TraceOrderInput)
	local senderId = chatEvent.player_id
	if calls.hasOrders(role) then
		if not chatEvent.team_only or not calls.captain(senderId) then return true end
		if command.kind=="stop" then
			calls.clear(role,"stop")
			calls.reply(role,"Call canceled. Back to normal.")
		end
	end
	TraceOrderInput("chat-input player=%d kind=%s lane=%s all=%s replaced=%s",
		senderId, command.kind, command.lane or "-", tostring(command.all == true),
		state.chat and state.chat.kind or "-")
	return false
end

return CaptainOrders
