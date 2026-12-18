local Peachpies = LibStub("AceAddon-3.0"):GetAddon("Peachpies")

local unit_range = Peachpies.unit_range
local Peachpies_GridsSpellMinitoring = Peachpies.GridsSpellMonitoring
local coyield = coroutine.yield
local is_spell_known = Peachpies.is_spell_known
local raw_UnitPower = UnitPower
local raw_UnitPowerMax = UnitPowerMax
local UnitPower = Peachpies.UnitPower
local UnitPowerMax = Peachpies.UnitPowerMax
local GetTime = GetTime
local GetHaste = Peachpies.GetHaste
local player_in_pvp = Peachpies.player_in_pvp
local UnitCastingInfo = Peachpies.UnitCastingInfo
local Peachpies_GridCenter = Peachpies.GridCenter
local UnitIsUnit = Peachpies.UnitIsUnit
local UnitAffectingCombat = UnitAffectingCombat
local UnitIsVisible = Peachpies.UnitIsVisible
local GetSpellCooldown = Peachpies.GetSpellCooldown
local UnitAura = Peachpies.UnitAura
local GridsQueueSpells = Peachpies.GridsQueueSpells
local wipe = wipe
local math_floor = math.floor
local enemies_in_range_count = Peachpies.enemies_in_range_count
local GetMasteryEffect = Peachpies.GetMasteryEffect
local UnitHealthMax = Peachpies.UnitHealthMax
local UnitExists = UnitExists
local UnitHealth = Peachpies.UnitHealth
--local UnitIsPlayer = UnitIsPlayer

local monitored_spells =
{
--Arcane
{
365350, -- Arcane Surge
321507, -- Touch of the Magi
55342, -- Mirror Image
80353, -- Time Warp
12051, -- Evocation (optional talent)
1241462, -- Arcane Pulse (optional talent)
205025, -- Presence of Mind (optional choice)
},
--Fire
{
80353
},
--Frost
{
84714,
382440,
12472,
116011,
55342,
80353
}
}

local to_monitored_buffs = Peachpies.monitor_spells_maximum(monitored_spells)

local C_Secrets = C_Secrets
local GameTooltip = GameTooltip
local math_min = math.min
local math_max = math.max

local ARCANE_BLAST = 30451
local ARCANE_BARRAGE = 44425
local ARCANE_MISSILES = 5143
local ARCANE_ORB = 153626
local ARCANE_PULSE = 1241462
local ARCANE_PRISMATIC_BOLT = 1295924
local ARCANE_SURGE = 365350
local ARCANE_TOUCH_OF_MAGI = 321507
local ARCANE_EVOCATION = 12051
local ARCANE_PRESENCE_OF_MIND = 205025
local ARCANE_CLEARCASTING = 263725
local ARCANE_CUMULATIVE_POWER = 1296930
local ARCANE_SALVO_IDS = {
	[1242974] = true,
	[384452] = true,
}
local ARCANE_SOUL_IDS = {
	[451038] = true,
	[1223522] = true,
}
local ARCANE_PRISMATIC_BOLT_PROC_IDS = {
	[1295942] = true,
	[1295923] = true,
}

local function get_player_mana_pct()
	if not raw_UnitPower or not raw_UnitPowerMax then
		return nil
	end
	local ok1, mana = pcall(raw_UnitPower, "player", 0)
	local ok2, max_mana = pcall(raw_UnitPowerMax, "player", 0)
	if not ok1 or not ok2 then
		return nil
	end
	if Peachpies.is_secret(mana) or Peachpies.is_secret(max_mana) then
		return nil
	end
	if type(mana) ~= "number" or type(max_mana) ~= "number" or max_mana <= 0 then
		return nil
	end
	return mana / max_mana
end

local ARCANE_COOLDOWN_TIPS = {
	[365350] = "Arcane Surge: use on cooldown (90s), ideally with 2+ Lustrous Gleam stacks or none, and not right before group Lust/Time Warp. +35% spell damage and huge mana regen for 15s.",
	[321507] = "Touch of the Magi: use every 45s, ideally right after Arcane Barrage or Prismatic Bolt. Grants 4 Arcane Charges and accumulates damage for 12s.",
	[55342] = "Mirror Image: defensive / threat drop. Use as needed (2 min cooldown).",
	[80353] = "Time Warp: group haste cooldown (5 min; 10 min debuff). Use when the group agrees.",
	[12051] = "Evocation: use below 10% mana, outside Arcane Surge and Touch of the Magi. 45s cooldown; restores mana over 3s.",
	[1241462] = "Arcane Pulse: use when below 4 Arcane Charges, or 4+ targets as Sunfury. Generates 1 Arcane Charge per enemy hit. 15s cooldown in 12.1.7, 10s in 12.2.",
	[205025] = "Presence of Mind: next 2 Arcane Blasts are instant. Use after Arcane Barrage when Orb/Pulse/Clearcasting are unavailable, or for movement.",
}

local function auras_are_secret()
	if C_Secrets and C_Secrets.ShouldAurasBeSecret then
		local ok, secret = pcall(C_Secrets.ShouldAurasBeSecret)
		if ok then
			return not not secret
		end
	end
	return false
end

local function spell_cooldown_is_secret(spellid)
	if C_Secrets and C_Secrets.ShouldSpellCooldownBeSecret then
		local ok, secret = pcall(C_Secrets.ShouldSpellCooldownBeSecret, spellid)
		if ok then
			return not not secret
		end
	end
	if C_Secrets and C_Secrets.ShouldCooldownsBeSecret then
		local ok, secret = pcall(C_Secrets.ShouldCooldownsBeSecret)
		if ok then
			return not not secret
		end
	end
	return false
end

local function is_12_2_version()
	local version, build, date, toc = GetBuildInfo()
	if toc and toc >= 120200 then
		return true
	end
	if version and string.match(version, "^12%.2") then
		return true
	end
	return false
end

local function is_spell_overlayed(spellid)
	if not C_SpellActivationOverlay or not C_SpellActivationOverlay.IsSpellOverlayed then
		return false
	end
	local ok, value = pcall(C_SpellActivationOverlay.IsSpellOverlayed, spellid)
	if not ok or Peachpies.is_secret(value) or type(value) ~= "boolean" then
		return false
	end
	return value
end

local function show_mage_cooldown_tooltip(owner, spellid)
	local name = Peachpies.GetSpellInfo(spellid)
	GameTooltip:SetOwner(owner, "ANCHOR_TOP")
	GameTooltip:SetText(name or tostring(spellid), 1, 1, 1)
	local tip = ARCANE_COOLDOWN_TIPS[spellid]
	if tip then
		GameTooltip:AddLine(tip, 1, 0.82, 0, true)
	end
	if Peachpies.GetSpecialization() == 1 then
		if spell_cooldown_is_secret(spellid) then
			GameTooltip:AddLine("Blizzard hides this cooldown's remaining time/charges in combat. The grid can still read ready vs on-cooldown protected flags, but exact timers/charges are hidden; track the sweep/timer manually.", 1, 0.35, 0.35, true)
		end
		GameTooltip:AddLine(" ", 0, 0, 0)
		if auras_are_secret() then
			GameTooltip:AddLine("Restricted now: Blizzard hides player auras in combat. The grid estimates Arcane Salvo (~N), mana, Orb charge recharge, Arcane Soul timing and guaranteed Clearcasting from your cast history, and probes proc glow where available. Watch the real buffs/HUD if anything drifts.", 1, 0.35, 0.35, true)
		else
			GameTooltip:AddLine("In restricted combat Blizzard hides player auras (Arcane Salvo, Clearcasting, Arcane Soul, Cumulative Power, Prismatic Bolt). The grid estimates Arcane Salvo, mana, Orb recharge and Arcane Soul timing from cast history then; watch your HUD manually.", 0.75, 0.75, 0.75, true)
		end
		GameTooltip:AddLine("Manual rules: Arcane Barrage at max Arcane Salvo (20 Spellslinger / 25 Sunfury; +5 with 12.2 Season 3 2pc) with 4 Arcane Charges. Arcane Missiles with Clearcasting below 12 (Sunfury) / 15 (Spellslinger) Salvo. Press Prismatic Bolt when it procs (hold to 6+ Cumulative Power if using the 4pc set). Spam Arcane Barrage during Arcane Soul. Do not Barrage at 1 charge unless the target is about to die.", 0.75, 0.75, 0.75, true)
		GameTooltip:AddLine("Mana note: Arcane should rarely run out of mana in a correct rotation. When mana is hidden, the grid estimates it from cast costs and regen; watch your mana bar and use Evocation/Barrage manually only if actually dry.", 0.75, 0.75, 0.75, true)
		GameTooltip:AddLine("Leveling: Arcane Blast is the filler; use Arcane Orb / Arcane Pulse to regain Arcane Charges, Arcane Missiles on Clearcasting, and Arcane Barrage when out of mana or to finish.", 0.75, 0.75, 0.75, true)
	end
	GameTooltip:Show()
end

local function attach_mage_cooldown_tooltips(grids_meta)
	local buffregions = grids_meta.buffregions
	if not buffregions or buffregions <= 0 then
		return
	end
	local first = grids_meta.n - buffregions + 1
	for j = 1, buffregions do
		local frame = grids_meta.frames[first + j - 1]
		if frame then
			frame:EnableMouse(true)
			frame:SetScript("OnEnter", function(self)
				local spec = Peachpies.GetSpecialization()
				local list = monitored_spells[spec]
				local spellid = list and list[j]
				if spellid then
					show_mage_cooldown_tooltip(self, spellid)
				end
			end)
			frame:SetScript("OnLeave", function(self)
				GameTooltip:Hide()
			end)
			frame:SetScript("OnHide", function(self)
				if GameTooltip.GetOwner and GameTooltip:GetOwner() == self then
					GameTooltip:Hide()
				end
			end)
		end
	end
end

local function choose_arcane_spell(st, aoe)
	-- While Arcane Soul is active, Arcane Barrage is free of Salvo consumption
	-- and generates charges + Clearcasting: just spam it.
	if st.arcane_soul and st.known_barrage then
		return ARCANE_BARRAGE
	end

	-- Prismatic Bolt is the biggest priority, but with the 4pc set bonus hold it
	-- briefly until 6+ Cumulative Power stacks when that buff is readable.
	if st.prismatic_bolt then
		if st.cumulative_power == 0 or st.cumulative_power >= 6 then
			return ARCANE_PRISMATIC_BOLT
		end
	end

	-- Spend Clearcasting on Arcane Missiles while below the Salvo threshold.
	local missiles_threshold = st.has_sunfury and 12 or 15
	if st.clearcasting > 0 and st.known_missiles then
		if not st.salvo_talent or not st.salvo_readable or st.salvo < missiles_threshold then
			return ARCANE_MISSILES
		end
	end

	-- Arcane Barrage at 4 charges and max/acceptable Arcane Salvo.
	if st.known_barrage and st.charges >= st.max_charges and st.max_charges > 0 then
		local should_barrage = false
		if st.salvo_talent and (st.salvo_readable or st.salvo_estimated) then
			if st.salvo >= st.max_salvo then
				should_barrage = true
			elseif aoe and st.salvo >= 12 and (st.clearcasting > 0 or st.orb_ready or st.pulse_ready) then
				should_barrage = true
			elseif st.has_sunfury and st.salvo >= 12 and st.clearcasting > 0 then
				should_barrage = true
			end
		end
		if should_barrage then
			return ARCANE_BARRAGE
		end
	end

	-- Prismatic Bolt fallback (e.g. holding for Cumulative Power stacks).
	if st.prismatic_bolt then
		return ARCANE_PRISMATIC_BOLT
	end

	-- Recover mana with Evocation when it is talented, ready, and mana is readable.
	if st.mana_pct and st.mana_pct <= 0.10 and st.known_evocation and st.evocation_ready then
		return ARCANE_EVOCATION
	end

	-- Out of mana or finishing a low-health target. Require at least one
	-- Arcane Charge so the grid moves back to Arcane Blast after the reset.
	-- If mana is secret/unreadable, do not treat it as zero.
	if st.known_barrage and st.charges > 0 and ((st.mana_pct and st.mana_pct <= 0.04) or st.target_low) then
		return ARCANE_BARRAGE
	end

	-- Arcane Orb: charge generator. AoE with Orb Mastery uses it on cooldown;
	-- single target holds it while already at 4 charges.
	if st.known_orb and st.orb_ready then
		if aoe then
			if st.has_orb_mastery or st.charges < st.max_charges then
				return ARCANE_ORB
			end
		else
			if st.charges < st.max_charges then
				return ARCANE_ORB
			end
		end
	end

	-- Arcane Pulse: charge generator / AoE nuke.
	if st.known_pulse and st.pulse_ready then
		if st.charges < st.max_charges then
			return ARCANE_PULSE
		end
		if aoe and st.has_sunfury and (st.target_count or 0) >= 4 then
			return ARCANE_PULSE
		end
	end

	if st.known_blast then
		return ARCANE_BLAST
	end
	if st.known_barrage then
		return ARCANE_BARRAGE
	end
	return ARCANE_BLAST
end

local function apply_arcane_prediction(st, spell, aoe)
	if spell == ARCANE_BARRAGE then
		if st.arcane_soul then
			st.charges = st.max_charges
			st.clearcasting = st.clearcasting + 1
			st.salvo = math_min(st.max_salvo, st.salvo + 5)
		else
			st.charges = 0
			st.salvo = 0
		end
	elseif spell == ARCANE_BLAST then
		st.charges = math_min(st.max_charges, st.charges + 1)
		if st.has_expanded_mind then
			st.salvo = math_min(st.max_salvo, st.salvo + 2)
		end
	elseif spell == ARCANE_MISSILES then
		st.clearcasting = math_max(0, st.clearcasting - 1)
		st.salvo = math_min(st.max_salvo, st.salvo + 5)
	elseif spell == ARCANE_ORB then
		st.orb_ready = false
		st.charges = math_min(st.max_charges, st.charges + (aoe and 2 or 1))
		if st.has_expanded_mind then
			local salvo_gain = 1
			if st.is_12_2 then
				salvo_gain = aoe and math_min(3, math_max(1, st.target_count or 1)) or 1
			end
			st.salvo = math_min(st.max_salvo, st.salvo + salvo_gain)
		end
	elseif spell == ARCANE_PULSE then
		st.pulse_ready = false
		local targets = math_max(1, st.target_count or 1)
		local charge_gain = aoe and math_min(st.max_charges, targets) or 1
		st.charges = math_min(st.max_charges, st.charges + charge_gain)
		if st.has_expanded_mind then
			local salvo_gain = 2
			if st.is_12_2 then
				salvo_gain = aoe and math_min(5, targets) or 1
			end
			st.salvo = math_min(st.max_salvo, st.salvo + salvo_gain)
		end
	elseif spell == ARCANE_PRISMATIC_BOLT then
		st.prismatic_bolt = false
		st.charges = st.max_charges
		if st.has_expanded_mind then
			st.salvo = math_min(st.max_salvo, st.salvo + 4)
		end
	elseif spell == ARCANE_EVOCATION then
		st.evocation_ready = false
		st.mana_pct = 1
	end
end

local function build_arcane_queue(base_state, aoe, count)
	local queue = {}
	local st = {}
	for k, v in pairs(base_state) do
		st[k] = v
	end
	for i = 1, count do
		local spell = choose_arcane_spell(st, aoe)
		queue[i] = spell
		apply_arcane_prediction(st, spell, aoe)
	end
	return queue
end

local is_spell_known_not_cooldown = Peachpies.is_spell_known_not_cooldown

local fallback_salvo = 0
local last_missiles_time = 0
local fallback_clearcasting_expiries = {}
local fallback_orb_charges = nil
local fallback_orb_max = 1
local fallback_orb_next = nil
local fallback_pulse_ready_at = 0
local fallback_mana_pct = 1
local last_mana_update = 0
local fallback_surge_time = nil
local fallback_soul_start = 0
local fallback_soul_end = 0
local fallback_pet_seen = false
local fallback_evocation_end = 0

local function add_fallback_salvo(amount, max_salvo)
	if not amount or amount <= 0 then
		return
	end
	fallback_salvo = math_min(max_salvo, math_max(0, fallback_salvo + amount))
end

local function prune_fallback_clearcasting(now)
	for i = #fallback_clearcasting_expiries, 1, -1 do
		if fallback_clearcasting_expiries[i] <= now then
			table.remove(fallback_clearcasting_expiries, i)
		end
	end
	return #fallback_clearcasting_expiries
end

local function get_fallback_clearcasting(now)
	return prune_fallback_clearcasting(now)
end

local function add_fallback_clearcasting(now, count)
	prune_fallback_clearcasting(now)
	count = count or 1
	for i = 1, count do
		if #fallback_clearcasting_expiries < 3 then
			fallback_clearcasting_expiries[#fallback_clearcasting_expiries + 1] = now + 15
		end
	end
end

local function consume_fallback_clearcasting(now)
	prune_fallback_clearcasting(now)
	if #fallback_clearcasting_expiries > 0 then
		table.remove(fallback_clearcasting_expiries, 1)
	end
end

local function update_fallback_orb(now)
	if not fallback_orb_charges then
		return
	end
	while fallback_orb_charges < fallback_orb_max and fallback_orb_next and now >= fallback_orb_next do
		fallback_orb_charges = fallback_orb_charges + 1
		if fallback_orb_charges < fallback_orb_max then
			fallback_orb_next = fallback_orb_next + 20
		else
			fallback_orb_next = nil
		end
	end
end

local function sync_fallback_orb(now)
	local cur, maxc, start, dur = Peachpies.GetSpellCharges(ARCANE_ORB)
	if maxc and maxc > 0 then
		fallback_orb_max = maxc
		fallback_orb_charges = cur
		if cur < maxc and start and dur and start > 0 and dur > 0 then
			fallback_orb_next = start + dur
		else
			fallback_orb_next = nil
		end
		return
	end
	if C_Spell and C_Spell.GetSpellCharges then
		local ok, info = pcall(C_Spell.GetSpellCharges, ARCANE_ORB)
		if ok and info then
			local okmax, max_charges = pcall(function() return info.maxCharges end)
			if okmax and not Peachpies.is_secret(max_charges) and type(max_charges) == "number" and max_charges > 0 then
				fallback_orb_max = max_charges
			end
			local okactive, active = pcall(function() return info.isActive end)
			if okactive and not Peachpies.is_secret(active) and type(active) == "boolean" then
				if not active then
					fallback_orb_charges = fallback_orb_max
					fallback_orb_next = nil
				elseif fallback_orb_charges == nil then
					fallback_orb_charges = 0
				end
			end
		end
	end
end

local function cast_fallback_orb(now)
	update_fallback_orb(now)
	if fallback_orb_charges == nil then
		fallback_orb_max = is_spell_known(384651) and 2 or 1
		fallback_orb_charges = fallback_orb_max
	end
	if fallback_orb_charges > 0 then
		fallback_orb_charges = fallback_orb_charges - 1
		if not fallback_orb_next then
			fallback_orb_next = now + 20
		end
	end
end

local function update_fallback_soul(now)
	if not fallback_surge_time then
		return
	end
	if now > fallback_surge_time + 30 then
		fallback_surge_time = nil
		fallback_pet_seen = false
		return
	end
	local pet_exists = UnitExists and UnitExists("pet")
	if pet_exists then
		fallback_pet_seen = true
	elseif fallback_pet_seen then
		fallback_pet_seen = false
		fallback_soul_start = now
		fallback_soul_end = now + 4
	end
end

local function in_fallback_soul(now)
	return fallback_soul_start > 0 and now >= fallback_soul_start and now <= fallback_soul_end
end

local function update_mana_estimate(now)
	if last_mana_update == 0 or now < last_mana_update then
		last_mana_update = now
		return
	end
	local dt = now - last_mana_update
	if dt <= 0 then
		return
	end
	if dt > 2 then
		dt = 2
	end
	local rate = 0.004
	if fallback_surge_time and now <= fallback_surge_time + 15 then
		rate = rate + 0.07
	end
	if now < fallback_evocation_end then
		rate = rate + 0.35
	end
	fallback_mana_pct = math_min(1, math_max(0, fallback_mana_pct + rate * dt))
	last_mana_update = now
end

local function use_mana_estimate(now, cost)
	update_mana_estimate(now)
	fallback_mana_pct = math_max(0, fallback_mana_pct - cost)
end

local function reset_arcane_estimates(now)
	fallback_salvo = 0
	fallback_clearcasting_expiries = {}
	fallback_surge_time = nil
	fallback_soul_start = 0
	fallback_soul_end = 0
	fallback_pet_seen = false
	fallback_evocation_end = 0
	fallback_mana_pct = 1
	last_mana_update = now
end

local function arcane_cast_tracker_on_event(self, event, unit, castGUID, spellID)
	local now = GetTime()
	if event == "PLAYER_REGEN_ENABLED" then
		reset_arcane_estimates(now)
		return
	end
	if Peachpies.is_secret(unit) or Peachpies.is_secret(spellID) then
		return
	end
	if unit ~= "player" or type(spellID) ~= "number" then
		return
	end
	if Peachpies.GetSpecialization() ~= 1 then
		return
	end
	if event == "UNIT_SPELLCAST_CHANNEL_STOP" then
		if spellID == ARCANE_EVOCATION then
			update_mana_estimate(now)
			fallback_evocation_end = math_min(fallback_evocation_end, now)
		end
		return
	end
	if event == "UNIT_SPELLCAST_CHANNEL_START" then
		if spellID == ARCANE_MISSILES then
			if now - last_missiles_time < 0.25 then
				return
			end
			last_missiles_time = now
			consume_fallback_clearcasting(now)
			local max_salvo = 20 + (is_spell_known(1260616) and 5 or 0)
			add_fallback_salvo(5, max_salvo)
		elseif spellID == ARCANE_EVOCATION then
			update_mana_estimate(now)
			fallback_evocation_end = now + 3
		end
		return
	end
	local max_salvo = 20 + (is_spell_known(1260616) and 5 or 0)
	local expanded_mind = is_spell_known(1243557)
	local targets = enemies_in_range_count(10)
	if not targets or targets < 1 then
		targets = 1
	end
	if spellID == ARCANE_MISSILES then
		return
	elseif spellID == ARCANE_BARRAGE then
		local in_soul = in_fallback_soul(now) or is_spell_overlayed(ARCANE_BARRAGE) or is_spell_overlayed(451038) or is_spell_overlayed(1223522)
		if in_soul then
			add_fallback_salvo(5, max_salvo)
			add_fallback_clearcasting(now, 1)
		else
			fallback_salvo = 0
		end
		use_mana_estimate(now, 0.01)
	elseif spellID == ARCANE_SURGE then
		update_mana_estimate(now)
		fallback_mana_pct = 0
		last_mana_update = now
		fallback_surge_time = now
		fallback_soul_start = now + 15
		fallback_soul_end = now + 19
		fallback_pet_seen = false
		add_fallback_clearcasting(now, 1)
	elseif spellID == ARCANE_TOUCH_OF_MAGI then
		if is_spell_known(1243507) then
			add_fallback_clearcasting(now, 1)
		end
	elseif spellID == ARCANE_BLAST then
		if expanded_mind then
			add_fallback_salvo(2, max_salvo)
		end
		local ch = 0
		if UnitPower then
			local value = UnitPower("player", 16)
			if type(value) == "number" then
				ch = math_max(0, math_min(4, value))
			end
		end
		use_mana_estimate(now, 0.012 + 0.006 * ch)
	elseif spellID == ARCANE_ORB then
		if expanded_mind then
			add_fallback_salvo(is_12_2_version() and math_min(3, targets) or 1, max_salvo)
		end
		cast_fallback_orb(now)
		use_mana_estimate(now, 0.01)
	elseif spellID == ARCANE_PULSE then
		if expanded_mind then
			add_fallback_salvo(is_12_2_version() and math_min(5, targets) or 2, max_salvo)
		end
		update_mana_estimate(now)
		fallback_pulse_ready_at = now - 2 + (is_12_2_version() and 10 or 15)
		use_mana_estimate(now, 0.06)
	elseif spellID == ARCANE_PRISMATIC_BOLT then
		if expanded_mind then
			add_fallback_salvo(4, max_salvo)
		end
		use_mana_estimate(now, 0.025)
	elseif spellID == 1449 then
		consume_fallback_clearcasting(now)
	end
end

local cast_tracker = CreateFrame("Frame")
cast_tracker:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
cast_tracker:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
cast_tracker:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
cast_tracker:RegisterEvent("PLAYER_REGEN_ENABLED")
cast_tracker:SetScript("OnEvent", arcane_cast_tracker_on_event)

local function cofunc(yd)
	local monitor_spells
	local single_target_grids_count = 5
	local aoe_grids_count = 5
	local grids_meta = Peachpies.CreateGrids(nil,single_target_grids_count,aoe_grids_count,to_monitored_buffs)
	attach_mage_cooldown_tooltips(grids_meta)
	local globalframe = grids_meta.globalframe
	local backgrounds = grids_meta.backgrounds
	local center_texts = grids_meta.center_texts
	local bottom_texts = grids_meta.bottom_texts
	local cooldowns = grids_meta.cooldowns
	local grids_profile
	local center_text1 = center_texts[1]
	local bottom_text1 = bottom_texts[1]
	local center_text5 = center_texts[5]
	local specialization
	local spell_queue = {}
	local salvo_aura_seen = false
	while true do
		repeat
		if yd == 0 then
			specialization = Peachpies.GetSpecialization()
			if specialization ~= 2 then
				monitor_spells = monitored_spells[specialization]
				grids_profile = Peachpies.GridsConfig(Peachpies.GetProfile(),grids_meta)
				if grids_profile.Enable then
					yd=coyield(2)
				else
					yd=coyield()
				end
			else
				globalframe:Hide()
				yd=coyield()
			end
			break
		else
			local player_self = UnitIsUnit("player","target")
			if UnitAffectingCombat("player") or (not player_self and UnitIsVisible("target")) then
				Peachpies_GridCenter(grids_profile,unit_range("target"),10,43,center_text1)
				Peachpies_GridsSpellMinitoring(grids_profile,grids_meta,monitor_spells)
				local castname, casttext, casttexture, caststartTimeMS, castendTimeMS, castisTradeSkill, castcastID, castnotInterruptible, castspellId = UnitCastingInfo("player")
				local charges = UnitPower("player", 16)
				local max_charges = UnitPowerMax("player", 16)
				local has_nether_tempest
				local has_brain_freeze = false
				local arcane_barrage_usable = is_spell_known(44425)
				local ice_lance_known = is_spell_known(30455)
				local flurry_known = is_spell_known(44614)
				if specialization == 1 then
					local now = GetTime()
					update_mana_estimate(now)
					sync_fallback_orb(now)
					update_fallback_orb(now)
					update_fallback_soul(now)
					local actual_mana_pct = get_player_mana_pct()
					if actual_mana_pct then
						fallback_mana_pct = actual_mana_pct
						last_mana_update = now
					end
					local mana_pct = actual_mana_pct or fallback_mana_pct
					if not max_charges or max_charges <= 0 then
						max_charges = 4
					end
					if not charges or charges < 0 then
						charges = 0
					elseif charges > max_charges then
						charges = max_charges
					end
					local auras_secret = auras_are_secret()
					local clearcasting_stacks = 0
					local arcane_salvo_stacks = 0
					local arcane_soul_active = false
					local prismatic_bolt_ready = false
					local cumulative_power_stacks = 0
					if not auras_secret then
						for i=1,100 do
							local name, icon, count, debuffType, duration, expirationTime, source, isStealable,
							nameplateShowPersonal, spellId = UnitAura("PLAYER", i, "PLAYER|HELPFUL")
							if name == nil then
								break
							end
							if spellId == ARCANE_CLEARCASTING then
								clearcasting_stacks = count or 1
							elseif ARCANE_SALVO_IDS[spellId] then
								arcane_salvo_stacks = count or 0
								salvo_aura_seen = true
							elseif ARCANE_SOUL_IDS[spellId] then
								arcane_soul_active = true
							elseif ARCANE_PRISMATIC_BOLT_PROC_IDS[spellId] then
								prismatic_bolt_ready = true
							elseif spellId == ARCANE_CUMULATIVE_POWER then
								cumulative_power_stacks = count or 0
							end
						end
					end
					if auras_secret then
						arcane_salvo_stacks = fallback_salvo
						local fallback_cc = get_fallback_clearcasting(now)
						if is_spell_overlayed(ARCANE_MISSILES) or is_spell_overlayed(1449) then
							fallback_cc = math_max(fallback_cc, 1)
						end
						if fallback_cc > clearcasting_stacks then
							clearcasting_stacks = fallback_cc
						end
						if is_spell_overlayed(ARCANE_PRISMATIC_BOLT) or is_spell_overlayed(1295942) or is_spell_overlayed(1295923) or is_spell_overlayed(ARCANE_BLAST) then
							prismatic_bolt_ready = true
						end
						if is_spell_overlayed(ARCANE_BARRAGE) or is_spell_overlayed(451038) or is_spell_overlayed(1223522) or in_fallback_soul(now) then
							arcane_soul_active = true
						end
					else
						fallback_salvo = arcane_salvo_stacks
						fallback_clearcasting_expiries = {}
						for i = 1, math_min(3, clearcasting_stacks) do
							fallback_clearcasting_expiries[#fallback_clearcasting_expiries + 1] = now + 15
						end
					end
					local salvo_talent = salvo_aura_seen or is_spell_known(384452) or is_spell_known(1243557) or is_spell_known(1260616)
					local has_spellfire_salvo = is_spell_known(1260616)
					local has_sunfury = has_spellfire_salvo or is_spell_known(448601) or is_spell_known(449619)
					local max_arcane_salvo = 20 + (has_spellfire_salvo and 5 or 0)
					local target_count = enemies_in_range_count(10)
					local target_low = false
					if UnitExists and UnitExists("target") then
						local target_health = UnitHealth("target")
						local target_health_max = UnitHealthMax("target")
						if target_health and target_health_max and target_health > 0 and target_health_max > 0 and target_health / target_health_max < 0.2 then
							target_low = true
						end
					end
					local base_state = {
						charges = charges,
						max_charges = max_charges,
						mana_pct = mana_pct,
						salvo = arcane_salvo_stacks,
						max_salvo = max_arcane_salvo,
						salvo_talent = salvo_talent,
						salvo_readable = not auras_secret,
						salvo_estimated = auras_secret,
						auras_secret = auras_secret,
						clearcasting = clearcasting_stacks,
						arcane_soul = arcane_soul_active,
						prismatic_bolt = prismatic_bolt_ready,
						cumulative_power = cumulative_power_stacks,
						target_count = target_count,
						target_low = target_low,
						has_sunfury = has_sunfury,
						has_orb_mastery = is_spell_known(1243435),
						has_expanded_mind = is_spell_known(1243557),
						has_high_voltage = is_spell_known(461248),
						known_blast = is_spell_known(30451),
						known_barrage = is_spell_known(44425),
						known_missiles = is_spell_known(5143),
						known_orb = is_spell_known(153626),
						known_pulse = is_spell_known(1241462),
						known_evocation = is_spell_known(12051),
						orb_ready = (function()
							local state = Peachpies.GetSpellReadinessState(153626)
							if state ~= nil then
								return state
							end
							return spell_cooldown_is_secret(153626) and fallback_orb_charges and fallback_orb_charges > 0 or false
						end)(),
						pulse_ready = (function()
							local state = Peachpies.GetSpellReadinessState(1241462)
							if state ~= nil then
								return state
							end
							return spell_cooldown_is_secret(1241462) and fallback_pulse_ready_at > 0 and now >= fallback_pulse_ready_at or false
						end)(),
						evocation_ready = Peachpies.GetSpellReadinessState(12051) == true,
						is_12_2 = is_12_2_version(),
					}
					local single_queue = build_arcane_queue(base_state, false, single_target_grids_count)
					local aoe_queue = build_arcane_queue(base_state, true, aoe_grids_count)
					if salvo_talent then
						if auras_secret then
							Peachpies_GridCenter(grids_profile, arcane_salvo_stacks, 12, max_arcane_salvo, bottom_text1, "~%d")
							bottom_text1:Show()
						elseif arcane_salvo_stacks > 0 then
							Peachpies_GridCenter(grids_profile, arcane_salvo_stacks, 12, max_arcane_salvo, bottom_text1, "%d")
							bottom_text1:Show()
						else
							bottom_text1:Hide()
						end
					else
						bottom_text1:Hide()
					end
					GridsQueueSpells(castspellId, castendTimeMS, single_queue, backgrounds, cooldowns, 1, single_target_grids_count - 1)
					GridsQueueSpells(castspellId, castendTimeMS, aoe_queue, backgrounds, cooldowns, single_target_grids_count, single_target_grids_count + aoe_grids_count - 2)
					Peachpies_GridCenter(grids_profile, target_count, 3, 10, center_text5, "%d")
					globalframe:Show()
				elseif specialization == 3 then
					local gcd_start, gcd_duration, gcd_enabled, gcd_modRate = GetSpellCooldown(61304)
					local realgcd_duration = 1.5/(1+GetHaste()/100)
					local target_winterschillcharges_counts
					for i=1,100 do
						local name, icon, count, debuffType, duration, expirationTime, source, isStealable, 
						nameplateShowPersonal, spellId = UnitAura("TARGET",i,"PLAYER|HARMFUL")
						if name == nil then
							break
						end
						local gtime = GetTime()
						if spellId == 228358 and gtime <= expirationTime then
							local expiration_count = math_floor((expirationTime - gtime)/realgcd_duration)
							target_winterschillcharges_counts = count
							if expiration_count < count then
								expiration_count = target_winterschillcharges_counts
							end
							break
						end
					end
					local fof_count
					for i=1,100 do
						local name, icon, count, debuffType, duration, expirationTime, source, isStealable, 
						nameplateShowPersonal, spellId = UnitAura("PLAYER",i,"PLAYER|HELPFUL")
						if name == nil then
							break
						end
						if spellId == 190446 then
							has_brain_freeze = true
						elseif spellId == 44544 then
							fof_count = count
						end
					end
					wipe(spell_queue)
					local single_has_brain_freeze = has_brain_freeze
					for i=1,single_target_grids_count do
						local thisroundspell = 116
						if single_has_brain_freeze then
							if flurry_known then
								thisroundspell = 44614
								single_has_brain_freeze = false
							end
						else
							if target_winterschillcharges_counts then
								if ice_lance_known then
									if not fof_count or fof_count < target_winterschillcharges_counts then
										fof_count = target_winterschillcharges_counts
										thisroundspell = 30455
										fof_count = fof_count + 1
									end
								end
							end
						end
						spell_queue[#spell_queue+1] = thisroundspell
					end
--					Peachpies_GridCenter(grids_profile,arcane_explosion_count,3,10,center_text5,"%d")
					GridsQueueSpells(castspellId,castendTimeMS,spell_queue,backgrounds,cooldowns,1,single_target_grids_count-1)
				end
				if specialization == 3 then
					local arcane_explosion_count = enemies_in_range_count(10)
					wipe(spell_queue)
					local nether_tempest_usable = is_spell_known(114923)
					local blizzard_usable = is_spell_known_not_cooldown(190356)
					local orb_usable
					if is_spell_known_not_cooldown(153626) then
						orb_usable = 153626
					elseif is_spell_known_not_cooldown(84714) then
						orb_usable = 84714
					end
					local aoe_charges = charges
					for i=1,aoe_grids_count do
						local thisroundspell = 1449
						if max_charges == aoe_charges and arcane_barrage_usable then
							thisroundspell = 44425
						elseif orb_usable then
							thisroundspell = orb_usable
							orb_usable = nil
						elseif not has_nether_tempest and nether_tempest_usable then
							thisroundspell = 114923
							has_nether_tempest = true
						elseif blizzard_usable then
							thisroundspell = 190356
							blizzard_usable = false
						else
	--[[
							if has_brain_freeze then
								if flurry_known then
									thisroundspell = 44614
									has_brain_freeze = false
								end
							end
	]]
							if ice_lance_known and thisroundspell ~= 44614 then
								thisroundspell = 30455
							end
						end
						if thisroundspell == 1449 then
							if 0 < arcane_explosion_count then
								aoe_charges = aoe_charges + 1
							end
						elseif thisroundspell == 153626 then
							aoe_charges = aoe_charges + 2
						elseif thisroundspell == 44425 then
							aoe_charges = 0
						end
						if max_charges < aoe_charges then
							aoe_charges = max_charges
						end
						spell_queue[#spell_queue + 1] = thisroundspell
					end
					Peachpies_GridCenter(grids_profile,arcane_explosion_count,3,10,center_text5,"%d")
					GridsQueueSpells(castspellId,castendTimeMS,spell_queue,backgrounds,cooldowns,single_target_grids_count,single_target_grids_count+aoe_grids_count-2)
					globalframe:Show()
				end
			else
				globalframe:Hide()
			end
		end
		yd=coyield()
		until true
	end
end

Peachpies.AddCoroutine(coroutine.create(cofunc))
