local Peachpies = LibStub("AceAddon-3.0"):GetAddon("Peachpies")

local unit_range = Peachpies.unit_range
local Peachpies_GridsSpellMinitoring = Peachpies.GridsSpellMonitoring
local coyield = coroutine.yield
local raw_UnitPower = UnitPower
local raw_UnitPowerMax = UnitPowerMax
local UnitPower = Peachpies.UnitPower
local UnitPowerMax = Peachpies.UnitPowerMax
local UnitCastingInfo = Peachpies.UnitCastingInfo
local Peachpies_GridCenter = Peachpies.GridCenter
local UnitIsUnit = Peachpies.UnitIsUnit
local UnitAffectingCombat = UnitAffectingCombat
local UnitIsVisible = Peachpies.UnitIsVisible
local UnitAura = Peachpies.UnitAura
local GridsQueueSpells = Peachpies.GridsQueueSpells
local wipe = wipe
local is_spell_not_cooldown = Peachpies.is_spell_not_cooldown
local is_spell_known_not_cooldown = Peachpies.is_spell_known_not_cooldown
local enemies_in_range_count = Peachpies.enemies_in_range_count
local IsUsableSpell = Peachpies.IsUsableSpell
local GetSpellCharges = Peachpies.GetSpellCharges
local UnitLevel = Peachpies.UnitLevel
local IsSpellKnownOrOverridesKnown = Peachpies.IsSpellKnownOrOverridesKnown
local GetSpellReadinessState = Peachpies.GetSpellReadinessState
local is_spell_known = Peachpies.is_spell_known

local monitored_spells =
{
{},
{
116680,
197908,
123988,
325197
},
{
1249625, -- Zenith
443028, -- Celestial Conduit
123904, -- Invoke Xuen
152175, -- Whirling Dragon Punch
392983, -- Strike of the Windlord
322109, -- Touch of Death
1217413, -- Slicing Winds
122470, -- Touch of Karma
}
}

local to_monitors_buffs = Peachpies.monitor_spells_maximum(monitored_spells)

local C_Secrets = C_Secrets
local GameTooltip = GameTooltip
local math_min = math.min
local math_max = math.max

local WW_TIGER_PALM = 100780
local WW_BLACKOUT_KICK = 100784
local WW_RISING_SUN_KICK = 107428
local WW_FISTS_OF_FURY = 113656
local WW_TOUCH_OF_DEATH = 322109
local WW_WHIRLING_DRAGON_PUNCH = 152175
local WW_STRIKE_OF_THE_WINDLORD = 392983
local WW_ZENITH = 1249625
local WW_ZENITH_STOMP = 1272696
local WW_CELESTIAL_CONDUIT = 443028
local WW_INVOKE_XUEN = 123904
local WW_RUSHING_WIND_KICK = 467307
local WW_RUSHING_WIND_KICK_PASSIVE = 1250566
local WW_SPINNING_CRANE_KICK = 101546
local WW_SLICING_WINDS = 1217413
local WW_COMBO_BREAKER = 116768
local WW_DANCE_OF_CHIJI = 325202
local WW_UNBROKEN_RHYTHM = 1296624
local WW_RUSHING_WIND_BUFF = 1250554
local WW_HEART_OF_THE_JADE_SERPENT = 443294
local WW_OBSIDIAN_SPIRAL = 1249832
local WW_AIRBORNE_RHYTHM = 1248833

local MONK_WW_TIPS = {
	[1249625] = "Zenith: use on cooldown/burst. Resets Rising Sun Kick, reduces Chi costs by 1 and makes Blackout Kick free for 15s. Has 2 charges (cooldown varies by talents).",
	[443028] = "Celestial Conduit: use on cooldown/burst. Avoid overlapping Heart of the Jade Serpent from Strike of the Windlord / Whirling Dragon Punch.",
	[123904] = "Invoke Xuen, the White Tiger: use on cooldown/burst.",
	[152175] = "Whirling Dragon Punch: use on cooldown when both Fists of Fury and Rising Sun Kick are actually on cooldown.",
	[392983] = "Strike of the Windlord: use on cooldown / before Zenith expires; costs 2 Chi.",
	[322109] = "Touch of Death: cooldown monitor only (not auto-suggested in the rotation because it only works on eligible units); use manually when your target is valid.",
	[1217413] = "Slicing Winds: use on cooldown (Airborne Rhythm generates Chi).",
	[122470] = "Touch of Karma: defensive / reflect; use as needed.",
}

local function monk_auras_are_secret()
	if C_Secrets and C_Secrets.ShouldAurasBeSecret then
		local ok, secret = pcall(C_Secrets.ShouldAurasBeSecret)
		if ok then return not not secret end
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

local function read_monk_resource(power_type)
	if C_Secrets and C_Secrets.ShouldUnitPowerBeSecret then
		local ok, secret = pcall(C_Secrets.ShouldUnitPowerBeSecret, "player", power_type)
		if ok and secret then return nil, true, nil end
	end
	if not raw_UnitPower then return 0, false, 0 end
	local ok, value = pcall(raw_UnitPower, "player", power_type)
	if not ok or Peachpies.is_secret(value) then return nil, true, nil end
	local max_value = nil
	if raw_UnitPowerMax then
		local ok_max, result = pcall(raw_UnitPowerMax, "player", power_type)
		if ok_max and not Peachpies.is_secret(result) then max_value = result end
	end
	return value, false, max_value
end

local function monk_resources_protected()
	local chi_secret = false
	local energy_secret = false
	if C_Secrets and C_Secrets.ShouldUnitPowerBeSecret then
		local ok1, secret1 = pcall(C_Secrets.ShouldUnitPowerBeSecret, "player", 12)
		if ok1 and secret1 then chi_secret = true end
		local ok2, secret2 = pcall(C_Secrets.ShouldUnitPowerBeSecret, "player", 3)
		if ok2 and secret2 then energy_secret = true end
	end
	if not chi_secret and raw_UnitPower then
		local ok, value = pcall(raw_UnitPower, "player", 12)
		if not ok or Peachpies.is_secret(value) then chi_secret = true end
	end
	if not energy_secret and raw_UnitPower then
		local ok, value = pcall(raw_UnitPower, "player", 3)
		if not ok or Peachpies.is_secret(value) then energy_secret = true end
	end
	return chi_secret, energy_secret
end

local function set_ww_rotation_frames_visible(grids_meta, visible)
	local buffregions = grids_meta.buffregions or 0
	local count = (grids_meta.n or 0) - buffregions
	for i = 1, count do
		local frame = grids_meta.frames[i]
		if frame then
			if visible then frame:Show() else frame:Hide() end
		end
	end
end

local function show_monk_cooldown_tooltip(owner, spellid)
	local name = Peachpies.GetSpellInfo(spellid)
	GameTooltip:SetOwner(owner, "ANCHOR_TOP")
	GameTooltip:SetText(name or tostring(spellid), 1, 1, 1)
	local tip = MONK_WW_TIPS[spellid]
	if tip then GameTooltip:AddLine(tip, 1, 0.82, 0, true) end
	if Peachpies.GetSpecialization() == 3 then
		GameTooltip:AddLine(" ", 0, 0, 0)
		local chi_protected, energy_protected = monk_resources_protected()
		if chi_protected then
			local missing = "Chi"
			if energy_protected then missing = "Chi and Energy" end
			GameTooltip:AddLine("RESOURCE PROTECTED: Blizzard hides your " .. missing .. " in this context. Windwalker rotation cannot determine Chi, so rotation suggestions are disabled; watch your resource bar and use abilities manually. Cooldown monitors remain active.", 1, 0.2, 0.2, true)
		elseif energy_protected then
			GameTooltip:AddLine("Energy hidden: Blizzard marks Energy as secret, but Chi is readable. Windwalker rotation keeps running from Chi. Tiger Palm suggestions cannot verify Energy, so watch your Energy bar and make sure you are in melee range before pressing.", 1, 0.82, 0.35, true)
		end
		if monk_auras_are_secret() then
			GameTooltip:AddLine("Restricted now: Blizzard hides player auras in combat (Combo Breaker, Dance of Chi-Ji, Unbroken Rhythm, Rushing Wind Kick proc, Zenith/Heart of the Jade Serpent). The grid probes proc glow where available; watch your HUD manually.", 1, 0.35, 0.35, true)
		else
			GameTooltip:AddLine("In restricted combat Blizzard hides player auras (Combo Breaker, Dance of Chi-Ji, Unbroken Rhythm, Rushing Wind Kick proc, Zenith/Heart). The grid cannot read them then; watch your HUD manually.", 0.75, 0.75, 0.75, true)
		end
		GameTooltip:AddLine("Windwalker: never repeat the same ability twice in a row (Mastery: Combo Strikes). Do not clip Fists of Fury. Keep Strike of the Windlord / Whirling Dragon Punch, Fists of Fury, Rising Sun Kick and Zenith moving. WDP only works while both Fists of Fury and Rising Sun Kick are on cooldown. Consume Unbroken Rhythm with Spinning Crane Kick after Fists of Fury on 2+ targets; on one target use Rising Sun Kick. Use Spinning Crane Kick with Dance of Chi-Ji or during Zenith. Use Touch of Death manually on eligible targets (monitor-only).", 0.75, 0.75, 0.75, true)
		GameTooltip:AddLine("Leveling: Tiger Palm builds Chi, Blackout Kick spends spare Chi, Rising Sun Kick and Fists of Fury on cooldown. Only learned abilities are suggested. Touch of Death is monitor-only; use it manually.", 0.75, 0.75, 0.75, true)
	end
	GameTooltip:Show()
end

local function attach_monk_cooldown_tooltips(grids_meta)
	local buffregions = grids_meta.buffregions
	if not buffregions or buffregions <= 0 then return end
	local first = grids_meta.n - buffregions + 1
	for j = 1, buffregions do
		local frame = grids_meta.frames[first + j - 1]
		if frame then
			frame:EnableMouse(true)
			frame:SetScript("OnEnter", function(self)
				local list = monitored_spells[Peachpies.GetSpecialization()]
				local id = list and list[j]
				if id then show_monk_cooldown_tooltip(self, id) end
			end)
			frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
			frame:SetScript("OnHide", function(self)
				if GameTooltip.GetOwner and GameTooltip:GetOwner() == self then GameTooltip:Hide() end
			end)
		end
	end
end

local function ww_chi_cost(st, spell)
	local zen = st.zenith and 1 or 0
	if spell == WW_TIGER_PALM or spell == WW_WHIRLING_DRAGON_PUNCH or spell == WW_ZENITH
		or spell == WW_ZENITH_STOMP or spell == WW_TOUCH_OF_DEATH or spell == WW_RUSHING_WIND_KICK then
		return 0
	end
	if spell == WW_BLACKOUT_KICK then
		if st.combo_breaker > 0 or st.zenith then return 0 end
		return 1
	end
	if spell == WW_RISING_SUN_KICK then return math_max(0, 2 - zen) end
	if spell == WW_FISTS_OF_FURY then return math_max(0, 3 - zen) end
	if spell == WW_STRIKE_OF_THE_WINDLORD then return math_max(0, 2 - zen) end
	if spell == WW_SPINNING_CRANE_KICK then
		if st.dance > 0 then return 0 end
		return math_max(0, 2 - zen)
	end
	if spell == WW_SLICING_WINDS then return math_max(0, 2 - zen) end
	return 0
end

local function ww_can_cast(st, spell)
	if not st.known[spell] then return false end
	if spell == WW_TIGER_PALM then
		if st.chi >= st.max_chi then return false end
		return (not st.energy_known) or st.energy >= 50
	end
	if spell == WW_WHIRLING_DRAGON_PUNCH then
		return st.ready[spell] and not st.ready[WW_FISTS_OF_FURY] and not st.ready[WW_RISING_SUN_KICK]
	end
	if spell == WW_ZENITH then
		return st.ready[spell] and not st.zenith
	end
	if spell == WW_ZENITH_STOMP then
		return st.zenith and st.ready[spell] and (st.stomp_charges or 0) > 0
	end
	if spell == WW_RUSHING_WIND_KICK then
		return st.rushing_wind and st.ready[spell]
	end
	if spell == WW_BLACKOUT_KICK then
		if st.last_spell == WW_BLACKOUT_KICK then return false end
	end
	if spell == WW_RISING_SUN_KICK or spell == WW_FISTS_OF_FURY or spell == WW_STRIKE_OF_THE_WINDLORD
		or spell == WW_SLICING_WINDS then
		if not st.ready[spell] then return false end
	end
	return st.chi >= ww_chi_cost(st, spell)
end

local function choose_ww_spell(st, aoe)
	local target_count = st.target_count or 1
	if ww_can_cast(st, WW_ZENITH) then return WW_ZENITH end
	if ww_can_cast(st, WW_WHIRLING_DRAGON_PUNCH) then return WW_WHIRLING_DRAGON_PUNCH end
	if ww_can_cast(st, WW_STRIKE_OF_THE_WINDLORD) then return WW_STRIKE_OF_THE_WINDLORD end
	if ww_can_cast(st, WW_ZENITH_STOMP) then return WW_ZENITH_STOMP end
	if ww_can_cast(st, WW_TIGER_PALM) then
		local fof_cost = ww_chi_cost(st, WW_FISTS_OF_FURY)
		if st.known[WW_FISTS_OF_FURY] and st.ready[WW_FISTS_OF_FURY] and st.chi < fof_cost then
			return WW_TIGER_PALM
		end
	end
	if ww_can_cast(st, WW_FISTS_OF_FURY) then return WW_FISTS_OF_FURY end
	local sck_cost = ww_chi_cost(st, WW_SPINNING_CRANE_KICK)
	if st.known[WW_SPINNING_CRANE_KICK] and st.chi >= sck_cost then
		if st.unbroken > 0 or (st.after_fof and target_count >= 2) then
			return WW_SPINNING_CRANE_KICK
		end
	end
	if ww_can_cast(st, WW_RUSHING_WIND_KICK) then return WW_RUSHING_WIND_KICK end
	if st.energy_known and ww_can_cast(st, WW_TIGER_PALM) and st.energy >= st.max_energy - 30 and not st.zenith then
		return WW_TIGER_PALM
	end
	if st.known[WW_SPINNING_CRANE_KICK] and st.chi >= sck_cost then
		if st.dance > 0 then
			return WW_SPINNING_CRANE_KICK
		elseif st.zenith and st.chi >= 5 then
			return WW_SPINNING_CRANE_KICK
		elseif aoe and target_count >= 2 then
			return WW_SPINNING_CRANE_KICK
		end
	end
	if ww_can_cast(st, WW_RISING_SUN_KICK) then return WW_RISING_SUN_KICK end
	if ww_can_cast(st, WW_BLACKOUT_KICK) then
		if st.combo_breaker > 0 or st.zenith or st.last_spell == WW_TIGER_PALM
			or st.chi >= math_min(3, st.max_chi) or not st.energy_known or st.energy < 50 then
			return WW_BLACKOUT_KICK
		end
	end
	if ww_can_cast(st, WW_TIGER_PALM) then
		return WW_TIGER_PALM
	end
	if st.known[WW_SPINNING_CRANE_KICK] and st.chi >= sck_cost and st.dance > 0 then
		return WW_SPINNING_CRANE_KICK
	end
	if ww_can_cast(st, WW_SLICING_WINDS) then return WW_SLICING_WINDS end
	if ww_can_cast(st, WW_BLACKOUT_KICK) then return WW_BLACKOUT_KICK end
	if st.known[WW_TIGER_PALM] then return WW_TIGER_PALM end
	if st.known[WW_BLACKOUT_KICK] then return WW_BLACKOUT_KICK end
	return WW_TIGER_PALM
end

local function apply_ww_prediction(st, spell)
	local cost = ww_chi_cost(st, spell)
	st.chi = math_max(0, st.chi - cost)
	if spell == WW_TIGER_PALM then
		if st.energy_known then
			st.energy = math_max(0, st.energy - 50)
		end
		st.chi = math_min(st.max_chi, st.chi + 2)
	elseif spell == WW_BLACKOUT_KICK then
		if st.combo_breaker > 0 then st.combo_breaker = st.combo_breaker - 1 end
		if st.zenith and st.has_obsidian then st.chi = math_min(st.max_chi, st.chi + 1) end
	elseif spell == WW_FISTS_OF_FURY then
		st.ready[spell] = false
		st.after_fof = true
	elseif spell == WW_RISING_SUN_KICK then
		st.ready[spell] = false
		st.after_fof = false
	elseif spell == WW_STRIKE_OF_THE_WINDLORD then
		st.ready[spell] = false
		st.after_fof = false
	elseif spell == WW_WHIRLING_DRAGON_PUNCH then
		st.ready[spell] = false
		st.after_fof = false
	elseif spell == WW_ZENITH then
		st.ready[spell] = false
		st.zenith = true
		st.ready[WW_RISING_SUN_KICK] = true
		st.stomp_charges = 2
		st.after_fof = false
	elseif spell == WW_ZENITH_STOMP then
		st.stomp_charges = math_max(0, (st.stomp_charges or 1) - 1)
		st.chi = math_min(st.max_chi, st.chi + 2)
		st.ready[spell] = false
		st.after_fof = false
	elseif spell == WW_RUSHING_WIND_KICK then
		st.rushing_wind = false
		st.ready[spell] = false
		st.after_fof = false
	elseif spell == WW_SPINNING_CRANE_KICK then
		if st.dance > 0 then st.dance = st.dance - 1 end
		st.unbroken = 0
		st.after_fof = false
	elseif spell == WW_SLICING_WINDS then
		st.ready[spell] = false
		st.after_fof = false
	end
	if st.energy_known and spell ~= WW_ZENITH and spell ~= WW_ZENITH_STOMP and spell ~= WW_FISTS_OF_FURY then
		st.energy = math_min(st.max_energy, st.energy + 10)
	end
	st.last_spell = spell
end

local function build_ww_queue(base_state, aoe, count)
	local queue = {}
	local st = {}
	for k, v in pairs(base_state) do
		if type(v) == "table" then
			local copy = {}
			for k2, v2 in pairs(v) do copy[k2] = v2 end
			st[k] = copy
		else
			st[k] = v
		end
	end
	for i = 1, count do
		local spell = choose_ww_spell(st, aoe)
		queue[i] = spell
		apply_ww_prediction(st, spell)
	end
	return queue
end

local function cofunc(yd)
	local single_target_grids_count = 5
	local aoe_grids_count = 5
	local grids_meta = Peachpies.CreateGrids(nil,single_target_grids_count,aoe_grids_count,to_monitors_buffs)
	attach_monk_cooldown_tooltips(grids_meta)
	local globalframe = grids_meta.globalframe
	local backgrounds = grids_meta.backgrounds
	local center_texts = grids_meta.center_texts
--	local bottom_texts = grids_meta.bottom_texts
	local cooldowns = grids_meta.cooldowns
	local grids_profile
	local center_text1 = center_texts[1]
--	local bottom_text1 = bottom_texts[1]
	local center_text5 = center_texts[5]
	local specialization
	local spell_queue = {}
	local monitored
	while true do
		repeat
		if yd == 0 then
			specialization = Peachpies.GetSpecialization()
			monitored = monitored_spells[specialization]
			grids_profile = Peachpies.GridsConfig(Peachpies.GetProfile(),grids_meta)
			if grids_profile.Enable then
				yd=coyield(2)
			else
				yd=coyield()
			end
		else
			local player_self = UnitIsUnit("player","target")
			if UnitAffectingCombat("player") or (not player_self and UnitIsVisible("target")) then
				local t = unit_range("target")
				Peachpies_GridCenter(grids_profile,t,10,43,center_text1)
				Peachpies_GridsSpellMinitoring(grids_profile,grids_meta,monitored)
				local castname, casttext, casttexture, caststartTimeMS, castendTimeMS, castisTradeSkill, castcastID, castnotInterruptible, castspellId = UnitCastingInfo("player")
				local charges = UnitPower("player", 12)
				local max_charges = UnitPowerMax("player", 12)

				local energy = UnitPower("player", 3)
				local max_energy = UnitPowerMax("player", 3)

				local charges_free = specialization == 2 -- Mistweaver monk does not use Chi since Legion
				local strike_of_the_windlord_usable = is_spell_known_not_cooldown(392983)
				local aoe_strike_of_the_windlord_usable = strike_of_the_windlord_usable
				local fists_of_fury_usable = is_spell_known_not_cooldown(113656)
				local aoe_fists_of_fury_usable = fists_of_fury_usable
				local blackout_kick_usable = is_spell_known_not_cooldown(100784)
				local rushing_wind_kick_known = IsSpellKnownOrOverridesKnown(467307)
				local rising_sun_kick_usable
				if rushing_wind_kick_known then
					rising_sun_kick_usable = is_spell_not_cooldown(467307)
				else
					rising_sun_kick_usable = is_spell_known_not_cooldown(107428)
				end
				local touch_of_death_usable = is_spell_known_not_cooldown(322109) and IsUsableSpell(322109)
				local breath_of_fire_usable = is_spell_known_not_cooldown(115181)
				local spinning_crane_kick_usable = is_spell_known_not_cooldown(101546)

				local keg_smash_charges
				if is_spell_known_not_cooldown(121253) then
					keg_smash_charges = GetSpellCharges(121253)
				end
				local aoe_keg_smash_charges = keg_smash_charges

				local blackout_kick_charges
				if blackout_kick_usable then
					blackout_kick_charges = GetSpellCharges(205523)
				end
				local aoe_blackout_kick_charges = blackout_kick_charges
				local aoe_rising_sun_kick_usable = rising_sun_kick_usable
				local aoe_breath_of_fire_usable = breath_of_fire_usable

				local power_strikes_buff
				for i=1,40 do
					local name, icon, count, debuffType, duration, expirationTime, source, isStealable, 
					nameplateShowPersonal, spellId = UnitAura("PLAYER",i,"PLAYER|HELPFUL")
					if name == nil then
						break
					end
					if spellId == 129914 then	--arcane harmony
						power_strikes_buff = 129914
					end
				end

				local rjw_usable = is_spell_known_not_cooldown(116847)
				local single_charges = charges
				local single_energy = energy
				wipe(spell_queue)

				local faelinestomp_usable = is_spell_known_not_cooldown(388193)
				if specialization == 3 then
					local chi_value, chi_protected, chi_max = read_monk_resource(12)
					local en_value, en_protected, en_max = read_monk_resource(3)
					if chi_protected then
						set_ww_rotation_frames_visible(grids_meta, false)
						grids_meta.globalframe:Show()
					else
					set_ww_rotation_frames_visible(grids_meta, true)
					local target_count = enemies_in_range_count(10)
					local auras_secret = monk_auras_are_secret()
					local combo_breaker = 0
					local dance = 0
					local unbroken = 0
					local zenith = false
					local rushing_wind = false
					local heart_active = false
					if not auras_secret then
						for i=1,100 do
							local name, icon, count, debuffType, duration, expirationTime, source, isStealable,
							nameplateShowPersonal, spellId = UnitAura("PLAYER", i, "PLAYER|HELPFUL")
							if name == nil then break end
							if spellId == WW_COMBO_BREAKER then
								combo_breaker = count or 1
							elseif spellId == WW_DANCE_OF_CHIJI then
								dance = count or 1
							elseif spellId == WW_UNBROKEN_RHYTHM then
								unbroken = count or 1
							elseif spellId == WW_ZENITH then
								zenith = true
							elseif spellId == WW_RUSHING_WIND_BUFF then
								rushing_wind = true
							elseif spellId == WW_HEART_OF_THE_JADE_SERPENT then
								heart_active = true
							end
						end
					else
						if is_spell_overlayed(WW_BLACKOUT_KICK) or is_spell_overlayed(WW_COMBO_BREAKER) then
							combo_breaker = 1
						end
						if is_spell_overlayed(WW_SPINNING_CRANE_KICK) or is_spell_overlayed(WW_DANCE_OF_CHIJI) then
							dance = 1
						end
						if is_spell_overlayed(WW_RUSHING_WIND_KICK) or is_spell_overlayed(WW_RUSHING_WIND_BUFF) then
							rushing_wind = true
						end
						if is_spell_overlayed(WW_ZENITH_STOMP) or is_spell_overlayed(WW_ZENITH) then
							zenith = true
						end
					end
					local max_chi = chi_max or max_charges or 5
					if type(max_chi) ~= "number" or max_chi <= 0 then max_chi = 5 end
					local cur_chi = chi_value or charges or 0
					if type(cur_chi) ~= "number" then cur_chi = 0 end
					if cur_chi < 0 then cur_chi = 0 elseif cur_chi > max_chi then cur_chi = max_chi end
					local max_en = en_max or max_energy or 100
					if type(max_en) ~= "number" or max_en <= 0 then max_en = 100 end
					local cur_en = 0
					if not en_protected then
						cur_en = en_value or energy or 0
						if type(cur_en) ~= "number" then cur_en = 0 end
					end
					if cur_en < 0 then cur_en = 0 elseif cur_en > max_en then cur_en = max_en end
					local function known(id)
						return is_spell_known(id) == true
					end
					local function ready(id)
						return GetSpellReadinessState(id) == true
					end
					local base_state = {
						chi = cur_chi,
						max_chi = max_chi,
						energy = cur_en,
						max_energy = max_en,
						energy_known = (not en_protected) and en_value ~= nil,
						target_count = target_count,
						combo_breaker = combo_breaker,
						dance = dance,
						unbroken = unbroken,
						zenith = zenith,
						rushing_wind = rushing_wind,
						heart = heart_active,
						has_obsidian = known(WW_OBSIDIAN_SPIRAL),
						last_spell = castspellId,
						after_fof = false,
						stomp_charges = 2,
						known = {
							[WW_TIGER_PALM] = known(WW_TIGER_PALM),
							[WW_BLACKOUT_KICK] = known(WW_BLACKOUT_KICK),
							[WW_RISING_SUN_KICK] = known(WW_RISING_SUN_KICK),
							[WW_FISTS_OF_FURY] = known(WW_FISTS_OF_FURY),
							[WW_WHIRLING_DRAGON_PUNCH] = known(WW_WHIRLING_DRAGON_PUNCH),
							[WW_STRIKE_OF_THE_WINDLORD] = known(WW_STRIKE_OF_THE_WINDLORD),
							[WW_ZENITH] = known(WW_ZENITH),
							[WW_ZENITH_STOMP] = known(WW_ZENITH_STOMP) or IsSpellKnownOrOverridesKnown(WW_ZENITH_STOMP) == true,
							[WW_RUSHING_WIND_KICK] = known(WW_RUSHING_WIND_KICK) or IsSpellKnownOrOverridesKnown(WW_RUSHING_WIND_KICK) == true or known(WW_RUSHING_WIND_KICK_PASSIVE),
							[WW_SPINNING_CRANE_KICK] = known(WW_SPINNING_CRANE_KICK),
							[WW_SLICING_WINDS] = known(WW_SLICING_WINDS),
						},
						ready = {
							[WW_WHIRLING_DRAGON_PUNCH] = ready(WW_WHIRLING_DRAGON_PUNCH),
							[WW_STRIKE_OF_THE_WINDLORD] = ready(WW_STRIKE_OF_THE_WINDLORD),
							[WW_ZENITH] = ready(WW_ZENITH),
							[WW_ZENITH_STOMP] = is_spell_not_cooldown(WW_ZENITH_STOMP) == true,
							[WW_FISTS_OF_FURY] = ready(WW_FISTS_OF_FURY),
							[WW_RISING_SUN_KICK] = ready(WW_RISING_SUN_KICK),
							[WW_RUSHING_WIND_KICK] = is_spell_not_cooldown(WW_RUSHING_WIND_KICK) == true,
							[WW_SLICING_WINDS] = ready(WW_SLICING_WINDS),
						},
					}
					local single_queue = build_ww_queue(base_state, false, single_target_grids_count)
					local aoe_queue = build_ww_queue(base_state, true, aoe_grids_count)
					GridsQueueSpells(castspellId,castendTimeMS,single_queue,backgrounds,cooldowns,1,single_target_grids_count-1)
					GridsQueueSpells(castspellId,castendTimeMS,aoe_queue,backgrounds,cooldowns,single_target_grids_count,single_target_grids_count+aoe_grids_count-2)
					Peachpies_GridCenter(grids_profile,target_count,3,10,center_text5,"%d")
					globalframe:Show()
					end
				else
				if specialization == 1 then
					local single_rjw_usable = rjw_usable
					for i=1,single_target_grids_count do
						local queue_spell = 100780
						if touch_of_death_usable then
							queue_spell = 322109
							touch_of_death_usable = false
						elseif single_rjw_usable then
							queue_spell = 116847
							single_rjw_usable = false
						elseif keg_smash_charges and 0 < keg_smash_charges then
							queue_spell = 121253
							keg_smash_charges = keg_smash_charges - 1
						elseif blackout_kick_charges and 0 < blackout_kick_charges then
							queue_spell = 205523
							blackout_kick_charges = blackout_kick_charges - 1
						elseif rising_sun_kick_usable then
							queue_spell = 107428
							rising_sun_kick_usable = false
						elseif breath_of_fire_usable then
							queue_spell = 115181
							breath_of_fire_usable = false
						end
						spell_queue[#spell_queue+1] = queue_spell
					end
				elseif specialization == 2 then
					local single_faelinestomp_usable = faelinestomp_usable
					for i=1,single_target_grids_count do
						local queue_spell = 100780
						if touch_of_death_usable then
							queue_spell = 322109
							touch_of_death_usable = false
						elseif single_faelinestomp_usable then
							queue_spell = 388193
							single_faelinestomp_usable = false
						elseif rising_sun_kick_usable then
							queue_spell = 107428
							rising_sun_kick_usable = false
						elseif blackout_kick_usable then
							queue_spell = 100784
							blackout_kick_usable = false
						else
							blackout_kick_usable = true
						end
						spell_queue[#spell_queue+1] = queue_spell
					end
				end
				GridsQueueSpells(castspellId,castendTimeMS,spell_queue,backgrounds,cooldowns,1,single_target_grids_count-1)
				wipe(spell_queue)
				local aoe_charges = charges
				local aoe_energy = energy
				local chiburst_usable = is_spell_known_not_cooldown(123986)
				if specialization == 1 then
					local aoe_rjw_usable = rjw_usable
					for i=1,aoe_grids_count do
						local queue_spell = 100780
						if chiburst_usable then
							queue_spell = 123986
							chiburst_usable = false
						elseif aoe_rjw_usable then
							queue_spell = 116847
							aoe_rjw_usable = false
						elseif aoe_keg_smash_charges and 0 < aoe_keg_smash_charges then
							queue_spell = 121253
							aoe_keg_smash_charges = aoe_keg_smash_charges - 1
						elseif aoe_blackout_kick_charges and 0 < aoe_blackout_kick_charges then
							queue_spell = 205523
							aoe_blackout_kick_charges = aoe_blackout_kick_charges - 1
						elseif aoe_rising_sun_kick_usable then
							queue_spell = 107428
							aoe_rising_sun_kick_usable = false
						elseif aoe_breath_of_fire_usable then
							queue_spell = 115181
							aoe_breath_of_fire_usable = false
						elseif spinning_crane_kick_usable then
							queue_spell = 322729
						end
						spell_queue[#spell_queue+1] = queue_spell
					end
				elseif specialization == 2 then
					local aoe_faelinestomp_usable = faelinestomp_usable
					for i=1,aoe_grids_count do
						local queue_spell = 100780
						if aoe_faelinestomp_usable then
							queue_spell = 388193
							aoe_faelinestomp_usable = false
						elseif chiburst_usable then
							queue_spell = 123986
							chiburst_usable = false
						elseif spinning_crane_kick_usable then
							queue_spell = 101546
						end
						spell_queue[#spell_queue+1] = queue_spell
					end
				end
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
