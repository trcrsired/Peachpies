-- CurseForge release build trigger
local Peachpies = LibStub("AceAddon-3.0"):NewAddon("Peachpies","AceEvent-3.0","AceConsole-3.0")
local issecretvalue = issecretvalue or function() return false end
local issecrettable = issecrettable or function() return false end
local function is_secret(value)
	return issecretvalue(value)
end
local function is_secret_table(value)
	return type(value) == "table" and issecrettable(value)
end
Peachpies.is_secret = is_secret
local cvar_width,cvar_height

if GetCurrentScaledResolution then
	cvar_width,cvar_height=GetCurrentScaledResolution()
else
	cvar_width,cvar_height = string.match(GetScreenResolutions(), "(%d+)x(%d+)")
	cvar_width = tonumber(cvar_width)
	cvar_height = tonumber(cvar_height)
end
Peachpies.cvar_width = cvar_width
Peachpies.cvar_height = cvar_height
Peachpies.cvar_min = min(cvar_width,cvar_height)

local C_AddOns = C_AddOns
if C_AddOns == nil then
	C_AddOns = _G
end

local LoadAddOn = C_AddOns.LoadAddOn
local GetNumAddOns = C_AddOns.GetNumAddOns
local GetAddOnMetadata = C_AddOns.GetAddOnMetadata
local IsAddOnLoaded = C_AddOns.IsAddOnLoaded
local GetAddOnInfo = C_AddOns.GetAddOnInfo

function Peachpies:OnInitialize()
	local LibStub = LibStub
	self.db = LibStub("AceDB-3.0"):New("PeachpiesDB",{},true)
	local LibDualSpec = LibStub('LibDualSpec-1.0',true)
	if LibDualSpec then
		LibDualSpec:EnhanceDatabase(self.db, "Peachpies")
	end
	self:RegisterChatCommand("Peachpies", "ChatCommand")
	local _,_,classId = UnitClass("player")
	local classidstr = tostring(classId)
	local GetAddOnMetadata = GetAddOnMetadata
	local gmatch = gmatch
	local LoadAddOn = LoadAddOn
	for i = 1, GetNumAddOns() do
		if GetAddOnMetadata(i,"X-Peachpies-CLASS") == classidstr then
			LoadAddOn(i)
		end
		local event = GetAddOnMetadata(i, "X-Peachpies-EVENT")
		if event then
			self:RegisterEvent(event,"loadevent",i)
		end
		local messages = GetAddOnMetadata(i,"X-Peachpies-MESSAGE")
		if messages then
			for message in gmatch(messages, "([^,]+)") do
				self:RegisterMessage(message,"loadevent",i)
			end
		end
	end
end

function Peachpies:ChatCommand(input)
	self:SendMessage("Peachpies_ChatCommand",input)
end

function Peachpies:loadevent(p,event,...)
	Peachpies:UnregisterEvent(event)
	Peachpies:UnregisterMessage(event)
	if IsAddOnLoaded(p) then
		self:SendMessage(event,...)
		return true
	end
	LoadAddOn(p)
	if IsAddOnLoaded(p) then
		local addon = GetAddOnInfo(p)
		local a = LibStub("AceAddon-3.0"):GetAddon(addon)
		a[event](a,event,...)
		return true
	end
end


local C_Secrets_ShouldCooldownsBeSecret = C_Secrets and C_Secrets.ShouldCooldownsBeSecret
local C_Secrets_ShouldSpellCooldownBeSecret = C_Secrets and C_Secrets.ShouldSpellCooldownBeSecret
local function cooldowns_are_secret(spellIdentifier)
	-- Per-spell secrecy flags take priority over the global restriction state.
	-- The GCD spell 61304 is whitelisted and must stay readable in combat.
	if spellIdentifier ~= nil and C_Secrets_ShouldSpellCooldownBeSecret then
		local ok, secret = pcall(C_Secrets_ShouldSpellCooldownBeSecret, spellIdentifier)
		if ok then
			return not not secret
		end
	end
	if C_Secrets_ShouldCooldownsBeSecret and C_Secrets_ShouldCooldownsBeSecret() then
		return true
	end
	return false
end

local C_Spell_GetSpellCooldown = C_Spell and C_Spell.GetSpellCooldown
local legacy_GetSpellCooldown = GetSpellCooldown
local function get_charge_cooldown(spellIdentifier)
	local chargeCurrent, chargeMax, chargeStart, chargeDuration, chargeModRate = Peachpies.GetSpellCharges(spellIdentifier)
	if chargeMax and chargeMax > 0 and chargeCurrent and chargeCurrent < chargeMax
		and chargeStart and chargeDuration and chargeDuration > 0 and chargeStart > 0 then
		return chargeStart, chargeDuration, true, chargeModRate or 0
	end
end

function Peachpies.GetSpellCooldown(spellIdentifier)
	local startTime, duration, isEnabled, modRate
	if cooldowns_are_secret(spellIdentifier) then
		return 0, 0, false, 0
	end
	local valid = false
	if C_Spell_GetSpellCooldown then
		local info = C_Spell_GetSpellCooldown(spellIdentifier)
		if info and not is_secret_table(info) then
			startTime, duration, isEnabled, modRate = info.startTime, info.duration, info.isEnabled, info.modRate
			valid = true
		end
	elseif legacy_GetSpellCooldown then
		startTime, duration, isEnabled, modRate = legacy_GetSpellCooldown(spellIdentifier)
		valid = true
	end
	if valid and (is_secret(startTime) or is_secret(duration) or is_secret(isEnabled) or is_secret(modRate)) then
		valid = false
	end
	-- Charge-based abilities (e.g. Arcane Orb) expose their recharge through
	-- C_Spell.GetSpellCharges; C_Spell.GetSpellCooldown may report 0/GCD while
	-- a charge is still recharging. Surface the active recharge as the cooldown.
	local chargeStart, chargeDuration, chargeEnabled, chargeModRate = get_charge_cooldown(spellIdentifier)
	if chargeStart then
		return chargeStart, chargeDuration, chargeEnabled, chargeModRate
	end
	if not valid then
		return 0, 0, false, 0
	end
	return startTime or 0, duration or 0, isEnabled, modRate or 0
end

local C_Spell_IsSpellUsable = C_Spell and C_Spell.IsSpellUsable
local legacy_IsUsableSpell = IsUsableSpell
function Peachpies.IsUsableSpell(...)
	local usable, insufficientPower
	if C_Spell_IsSpellUsable then
		usable, insufficientPower = C_Spell_IsSpellUsable(...)
	elseif legacy_IsUsableSpell then
		usable, insufficientPower = legacy_IsUsableSpell(...)
	else
		return false, true
	end
	if is_secret(usable) or is_secret(insufficientPower) then
		return false, true
	end
	return usable, insufficientPower
end

local C_Spell_GetSpellCharges = C_Spell and C_Spell.GetSpellCharges
local legacy_GetSpellCharges = GetSpellCharges
function Peachpies.GetSpellCharges(spellIdentifier)
	local currentCharges, maxCharges, cooldownStartTime, cooldownDuration, chargeModRate
	if cooldowns_are_secret(spellIdentifier) then
		return 0, 0, 0, 0, 0
	end
	if C_Spell_GetSpellCharges then
		local info = C_Spell_GetSpellCharges(spellIdentifier)
		if not info or is_secret_table(info) then
			return 0, 0, 0, 0, 0
		end
		currentCharges, maxCharges, cooldownStartTime, cooldownDuration, chargeModRate =
			info.currentCharges, info.maxCharges, info.cooldownStartTime, info.cooldownDuration, info.chargeModRate
	elseif legacy_GetSpellCharges then
		currentCharges, maxCharges, cooldownStartTime, cooldownDuration, chargeModRate = legacy_GetSpellCharges(spellIdentifier)
	else
		return 0, 0, 0, 0, 0
	end
	if is_secret(currentCharges) or is_secret(maxCharges) or is_secret(cooldownStartTime) or is_secret(cooldownDuration) or is_secret(chargeModRate) then
		return 0, 0, 0, 0, 0
	end
	return currentCharges or 0, maxCharges or 0, cooldownStartTime or 0, cooldownDuration or 0, chargeModRate or 0
end

local known_charge_spells = {}
local get_spell_cooldown_active_safe

local function get_spell_charge_usable_safe(spellid)
	if not C_Spell_GetSpellCharges then
		return nil
	end
	local ok, info = pcall(C_Spell_GetSpellCharges, spellid)
	if not ok or not info then
		return nil
	end
	known_charge_spells[spellid] = true
	local ok_current, currentCharges = pcall(function() return info.currentCharges end)
	if ok_current and not is_secret(currentCharges) and type(currentCharges) == "number" then
		return currentCharges > 0
	end
	-- currentCharges is hidden in restricted combat. Do NOT use
	-- SpellChargeInfo.isActive here: in 12.2 PTR it can return false while
	-- Arcane Orb is recharging (currentCharges=0). Use SpellCooldownInfo's
	-- NeverSecret isActive/isOnGCD flags instead.
	local active = get_spell_cooldown_active_safe(spellid)
	if active ~= nil then
		return not active
	end
	return nil
end

get_spell_cooldown_active_safe = function(spellid)
	if not C_Spell_GetSpellCooldown then
		return nil
	end
	local ok, info = pcall(C_Spell_GetSpellCooldown, spellid)
	if not ok or not info then
		return nil
	end
	local ok_active, active = pcall(function() return info.isActive end)
	if not ok_active or is_secret(active) or type(active) ~= "boolean" then
		return nil
	end
	if not active then
		return false
	end
	local ok_gcd, onGCD = pcall(function() return info.isOnGCD end)
	if ok_gcd and not is_secret(onGCD) and onGCD == true then
		return false
	end
	return true
end

local C_ActionBar_FindSpellActionButtons = C_ActionBar and C_ActionBar.FindSpellActionButtons
local C_ActionBar_GetActionCooldown = C_ActionBar and C_ActionBar.GetActionCooldown

local function get_action_bar_cooldown_active_safe(spellid)
	if not C_ActionBar_FindSpellActionButtons or not C_ActionBar_GetActionCooldown then
		return nil
	end
	local ok, slots = pcall(C_ActionBar_FindSpellActionButtons, spellid)
	if not ok or type(slots) ~= "table" then
		return nil
	end
	local ok_len, count = pcall(function() return #slots end)
	if not ok_len or is_secret(count) or type(count) ~= "number" or count <= 0 or count > 20 then
		return nil
	end
	for i = 1, count do
		local ok_slot, slot = pcall(function() return slots[i] end)
		if ok_slot and not is_secret(slot) and type(slot) == "number" then
			local ok_info, info = pcall(C_ActionBar_GetActionCooldown, slot)
			if ok_info and info then
				local ok_active, active = pcall(function() return info.isActive end)
				if ok_active and not is_secret(active) and type(active) == "boolean" then
					if not active then
						return false
					end
					local ok_gcd, onGCD = pcall(function() return info.isOnGCD end)
					if ok_gcd and not is_secret(onGCD) and onGCD == true then
						return false
					end
					return true
				end
			end
		end
	end
	return nil
end

local C_UnitAuras_GetAuraDataByIndex = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
local legacy_UnitAura = UnitAura
local C_Secrets_ShouldAurasBeSecret = C_Secrets and C_Secrets.ShouldAurasBeSecret
local C_Secrets_ShouldUnitAuraIndexBeSecret = C_Secrets and C_Secrets.ShouldUnitAuraIndexBeSecret
function Peachpies.UnitAura(unit, index, filter)
	local name, icon, count, debuffType, duration, expirationTime, source, isStealable, nameplateShowPersonal, spellId
	if C_UnitAuras_GetAuraDataByIndex then
		if C_Secrets_ShouldAurasBeSecret and C_Secrets_ShouldAurasBeSecret() then
			return nil
		end
		if C_Secrets_ShouldUnitAuraIndexBeSecret then
			local ok, secretIndex = pcall(C_Secrets_ShouldUnitAuraIndexBeSecret, unit, index, filter)
			if not ok or secretIndex then
				return nil
			end
		end
		local ok, aura = pcall(C_UnitAuras_GetAuraDataByIndex, unit, index, filter)
		if not ok then
			return nil
		end
		if not aura or is_secret_table(aura) then
			return nil
		end
		name = aura.name
		icon = aura.icon
		count = aura.applications
		debuffType = aura.dispelName
		duration = aura.duration
		expirationTime = aura.expirationTime
		source = aura.sourceUnit
		isStealable = aura.isStealable
		nameplateShowPersonal = aura.nameplateShowPersonal
		spellId = aura.spellId
	elseif legacy_UnitAura then
		name, icon, count, debuffType, duration, expirationTime, source, isStealable, nameplateShowPersonal, spellId = legacy_UnitAura(unit, index, filter)
	else
		return nil
	end
	if is_secret(name) or is_secret(icon) or is_secret(count) or is_secret(debuffType) or is_secret(duration) or is_secret(expirationTime) or is_secret(source) or is_secret(isStealable) or is_secret(nameplateShowPersonal) or is_secret(spellId) then
		return nil
	end
	return name, icon, count or 0, debuffType, duration or 0, expirationTime or 0, source, isStealable or false, nameplateShowPersonal or false, spellId or 0
end

-- Per-spell aura lookup for auras Blizzard flags as non-secret (e.g. the
-- temporary healer buff/HoT list). GetAuraDataByIndex cannot be used while
-- auras are restricted, so use the by-spell-ID APIs where available.
local C_UnitAuras_GetUnitAuraBySpellID = C_UnitAuras and C_UnitAuras.GetUnitAuraBySpellID
local C_UnitAuras_GetPlayerAuraBySpellID = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
local C_UnitAuras_GetAuraDataBySpellName = C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName

local function spell_aura_presence(fallback_spellid)
	-- The API returned a truthy aura but its contents are secret/unreadable.
	-- Existence itself is still sufficient for counting tracked auras.
	return {
		present = true,
		name = nil,
		icon = nil,
		applications = 0,
		dispelName = nil,
		duration = 0,
		expirationTime = 0,
		sourceUnit = nil,
		isStealable = false,
		nameplateShowPersonal = false,
		spellId = fallback_spellid,
		auraInstanceID = nil,
		timing_secret = true,
		name_secret = true,
		icon_secret = true,
	}
end

local function sanitize_spell_aura(aura, fallback_spellid)
	if not aura then return nil end
	if is_secret(aura) then return spell_aura_presence(fallback_spellid) end
	local raw = {}
	local ok = pcall(function()
		raw.name = aura.name
		raw.icon = aura.icon
		raw.applications = aura.applications
		raw.dispelName = aura.dispelName
		raw.duration = aura.duration
		raw.expirationTime = aura.expirationTime
		raw.sourceUnit = aura.sourceUnit
		raw.isStealable = aura.isStealable
		raw.nameplateShowPersonal = aura.nameplateShowPersonal
		raw.spellId = aura.spellId
		raw.auraInstanceID = aura.auraInstanceID
	end)
	if not ok then return spell_aura_presence(fallback_spellid) end
	local function read(key, fallback)
		local v = raw[key]
		if is_secret(v) then return fallback, true end
		if v == nil then return fallback, false end
		return v, false
	end
	local name, name_secret = read("name", nil)
	local icon, icon_secret = read("icon", nil)
	local spellId, spell_secret = read("spellId", fallback_spellid)
	local applications = read("applications", 0)
	local dispelName = read("dispelName", nil)
	local duration, duration_secret = read("duration", 0)
	local expirationTime, expiration_secret = read("expirationTime", 0)
	local sourceUnit = read("sourceUnit", nil)
	local isStealable = read("isStealable", false)
	local nameplateShowPersonal = read("nameplateShowPersonal", false)
	local auraInstanceID = read("auraInstanceID", nil)
	return {
		present = true,
		name = name,
		icon = icon,
		applications = applications or 0,
		dispelName = dispelName,
		duration = duration or 0,
		expirationTime = expirationTime or 0,
		sourceUnit = sourceUnit,
		isStealable = isStealable or false,
		nameplateShowPersonal = nameplateShowPersonal or false,
		spellId = spellId or fallback_spellid,
		auraInstanceID = auraInstanceID,
		timing_secret = duration_secret or expiration_secret,
		name_secret = name_secret,
		icon_secret = icon_secret,
	}
end

local spell_name_cache = {}

local function get_spell_name_by_id(spellid)
	local name = spell_name_cache[spellid]
	if name ~= nil then return name ~= false and name or nil end
	local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(spellid)
	if info and not is_secret(info) then
		local n = info.name
		if not is_secret(n) and type(n) == "string" and n ~= "" then
			spell_name_cache[spellid] = n
			return n
		end
	end
	spell_name_cache[spellid] = false
	return nil
end

function Peachpies.GetUnitAuraBySpellID(unit, spellid)
	if not unit or not spellid then return nil end
	local get_unit_aura = (C_UnitAuras and C_UnitAuras.GetUnitAuraBySpellID) or C_UnitAuras_GetUnitAuraBySpellID
	local get_player_aura = (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) or C_UnitAuras_GetPlayerAuraBySpellID
	if get_unit_aura then
		local ok, aura = pcall(get_unit_aura, unit, spellid)
		if ok and aura then
			return sanitize_spell_aura(aura, spellid)
		end
		if ok and unit == "player" and get_player_aura then
			local ok_player, player_aura = pcall(get_player_aura, spellid)
			if ok_player and player_aura then
				return sanitize_spell_aura(player_aura, spellid)
			end
		end
	elseif get_player_aura and unit == "player" then
		local ok, aura = pcall(get_player_aura, spellid)
		if ok and aura then
			return sanitize_spell_aura(aura, spellid)
		end
	end
	local get_by_name = (C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName) or C_UnitAuras_GetAuraDataBySpellName
	if get_by_name then
		local spell_name = get_spell_name_by_id(spellid)
		if spell_name then
			local ok, aura = pcall(get_by_name, unit, spell_name, "HELPFUL")
			if ok and aura then
				return sanitize_spell_aura(aura, spellid)
			end
			ok, aura = pcall(get_by_name, unit, spell_name, "HARMFUL")
			if ok and aura then
				return sanitize_spell_aura(aura, spellid)
			end
		end
	end
	if get_unit_aura or get_player_aura then
		return nil
	end
	-- Legacy client fallback (no C_UnitAuras by-spell lookup).
	for i=1,100 do
		local name, icon, count, debuffType, duration, expirationTime, source, isStealable,
		nameplateShowPersonal, spellId = Peachpies.UnitAura(unit, i, nil)
		if name == nil then break end
		if spellId == spellid then
			return {
				name = name,
				icon = icon,
				applications = count or 0,
				dispelName = debuffType,
				duration = duration or 0,
				expirationTime = expirationTime or 0,
				sourceUnit = source,
				isStealable = isStealable or false,
				nameplateShowPersonal = nameplateShowPersonal or false,
				spellId = spellId,
			}
		end
	end
	return nil
end

function Peachpies.UnitAuraBySpellID(unit, spellid)
	local aura = Peachpies.GetUnitAuraBySpellID(unit, spellid)
	if not aura then return nil end
	return aura.name, aura.icon, aura.applications, aura.dispelName,
		aura.duration, aura.expirationTime, aura.sourceUnit, aura.isStealable,
		aura.nameplateShowPersonal, aura.spellId
end

local group_units_temp = {}

function Peachpies.GetGroupUnits(tb)
	tb = tb or {}
	wipe(tb)
	local in_raid = IsInRaid and IsInRaid()
	if in_raid then
		local n = GetNumGroupMembers and GetNumGroupMembers() or 0
		if n <= 0 and GetNumRaidMembers then n = GetNumRaidMembers() or 0 end
		for i=1,n do
			local unit = "raid"..i
			local exists = UnitExists(unit)
			if is_secret(exists) then exists = true end
			if exists then
				tb[#tb+1] = unit
			end
		end
	elseif IsInGroup and IsInGroup() then
		tb[#tb+1] = "player"
		for i=1,4 do
			local unit = "party"..i
			local exists = UnitExists(unit)
			if is_secret(exists) then exists = true end
			if exists then
				tb[#tb+1] = unit
			end
		end
	else
		tb[#tb+1] = "player"
	end
	return tb
end

function Peachpies.GetGroupAurasBySpellID(spellid, tb)
	tb = tb or {}
	wipe(tb)
	local count = 0
	local units = Peachpies.GetGroupUnits(group_units_temp)
	for i=1,#units do
		local unit = units[i]
		local aura = Peachpies.GetUnitAuraBySpellID(unit, spellid)
		if aura then
			count = count + 1
			tb[#tb+1] = { unit = unit, aura = aura }
		end
	end
	return count, tb
end

function Peachpies.CountGroupAurasBySpellID(spellid)
	local count = Peachpies.GetGroupAurasBySpellID(spellid)
	return count
end

local C_Spell_GetSpellInfo = C_Spell and C_Spell.GetSpellInfo
local legacy_GetSpellInfo = GetSpellInfo
function Peachpies.GetSpellInfo(...)
	if C_Spell_GetSpellInfo then
		local spellInfo = C_Spell_GetSpellInfo(...)
		if not spellInfo or is_secret_table(spellInfo) then
			return
		end
		local name = spellInfo.name
		if is_secret(name) then
			return
		end
		return name, nil, spellInfo.iconID, spellInfo.castTime, spellInfo.minRange, spellInfo.maxRange, spellInfo.spellID, spellInfo.originalIconID
	elseif legacy_GetSpellInfo then
		local name, rank, icon, castTime, minRange, maxRange, spellID, originalIcon = legacy_GetSpellInfo(...)
		return name, rank, icon, castTime, minRange, maxRange, spellID, originalIcon
	end
end

local C_Spell_GetSpellTexture = C_Spell and C_Spell.GetSpellTexture
local legacy_GetSpellTexture = GetSpellTexture
function Peachpies.GetSpellTexture(spellIdentifier)
	if spellIdentifier == nil then
		return nil
	end
	local iconID, originalIconID, conditionalIconID
	if C_Spell_GetSpellTexture then
		iconID, originalIconID, conditionalIconID = C_Spell_GetSpellTexture(spellIdentifier)
	elseif legacy_GetSpellTexture then
		iconID = legacy_GetSpellTexture(spellIdentifier)
		originalIconID = iconID
	else
		return nil
	end
	if is_secret(iconID) or is_secret(originalIconID) or is_secret(conditionalIconID) then
		return nil
	end
	return iconID or originalIconID
end

-- Safe wrappers for unit APIs that may return secret values in 12.x restricted contexts.
local raw_UnitHealth = UnitHealth
function Peachpies.UnitHealth(unit, usePredicted)
	if not raw_UnitHealth then return 0 end
	local value = raw_UnitHealth(unit, usePredicted)
	if is_secret(value) then return 0 end
	return value or 0
end

local raw_UnitHealthMax = UnitHealthMax
function Peachpies.UnitHealthMax(unit)
	if not raw_UnitHealthMax then return 0 end
	local value = raw_UnitHealthMax(unit)
	if is_secret(value) then return 0 end
	return value or 0
end

local raw_UnitPower = UnitPower
function Peachpies.UnitPower(unit, powerType, unmodified)
	if not raw_UnitPower then return 0 end
	local value = raw_UnitPower(unit, powerType, unmodified)
	if is_secret(value) then return 0 end
	return value or 0
end

local raw_UnitPowerMax = UnitPowerMax
function Peachpies.UnitPowerMax(unit, powerType, unmodified)
	if not raw_UnitPowerMax then return 0 end
	local value = raw_UnitPowerMax(unit, powerType, unmodified)
	if is_secret(value) then return 0 end
	return value or 0
end

local raw_UnitLevel = UnitLevel
function Peachpies.UnitLevel(unit)
	if not raw_UnitLevel then return 0 end
	local value = raw_UnitLevel(unit)
	if is_secret(value) then return 0 end
	return value or 0
end

local raw_UnitGetTotalHealAbsorbs = UnitGetTotalHealAbsorbs
function Peachpies.UnitGetTotalHealAbsorbs(unit)
	if not raw_UnitGetTotalHealAbsorbs then return 0 end
	local value = raw_UnitGetTotalHealAbsorbs(unit)
	if is_secret(value) then return 0 end
	return value or 0
end

local raw_UnitCastingInfo = UnitCastingInfo
function Peachpies.UnitCastingInfo(unit)
	if not raw_UnitCastingInfo then
		return nil, nil, nil, 0, 0, nil, nil, nil, 0
	end
	local name, displayName, texture, startMs, endMs, isTradeskill, castID, notInterruptible, spellId = raw_UnitCastingInfo(unit)
	if is_secret(name) or is_secret(displayName) or is_secret(texture) or is_secret(startMs) or is_secret(endMs) or is_secret(isTradeskill) or is_secret(castID) or is_secret(notInterruptible) or is_secret(spellId) then
		return nil, nil, nil, 0, 0, nil, nil, nil, 0
	end
	return name, displayName, texture, startMs or 0, endMs or 0, isTradeskill, castID, notInterruptible, spellId or 0
end

local raw_UnitIsUnit = UnitIsUnit
function Peachpies.UnitIsUnit(unit1, unit2)
	if not raw_UnitIsUnit then return false end
	local value = raw_UnitIsUnit(unit1, unit2)
	if is_secret(value) then return false end
	return value
end

local raw_UnitIsVisible = UnitIsVisible
function Peachpies.UnitIsVisible(unit)
	if not raw_UnitIsVisible then return true end
	local value = raw_UnitIsVisible(unit)
	if is_secret(value) then return false end
	return value
end

local raw_UnitInRange = UnitInRange
function Peachpies.UnitInRange(unit)
	if not raw_UnitInRange then return false, false end
	local inRange, checkedRange = raw_UnitInRange(unit)
	if is_secret(inRange) or is_secret(checkedRange) then return false, false end
	return inRange, checkedRange
end

local raw_CheckInteractDistance = CheckInteractDistance
function Peachpies.CheckInteractDistance(unit, distIndex)
	if not raw_CheckInteractDistance then return false end
	local value = raw_CheckInteractDistance(unit, distIndex)
	if is_secret(value) then return false end
	return value
end

local raw_UnitInRaid = UnitInRaid
function Peachpies.UnitInRaid(unit)
	if not raw_UnitInRaid then return nil end
	local value = raw_UnitInRaid(unit)
	if is_secret(value) then return nil end
	return value
end

local raw_UnitInParty = UnitInParty
function Peachpies.UnitInParty(unit)
	if not raw_UnitInParty then return false end
	local value = raw_UnitInParty(unit)
	if is_secret(value) then return false end
	return value
end

local raw_UnitCanAttack = UnitCanAttack
function Peachpies.UnitCanAttack(unit1, unit2)
	if not raw_UnitCanAttack then return false end
	local value = raw_UnitCanAttack(unit1, unit2)
	if is_secret(value) then return false end
	return value
end

local raw_UnitIsDeadOrGhost = UnitIsDeadOrGhost
function Peachpies.UnitIsDeadOrGhost(unit)
	if not raw_UnitIsDeadOrGhost then return false end
	local value = raw_UnitIsDeadOrGhost(unit)
	if is_secret(value) then return false end
	return value
end

local raw_UnitIsFriend = UnitIsFriend
function Peachpies.UnitIsFriend(unit1, unit2)
	if not raw_UnitIsFriend then return false end
	local value = raw_UnitIsFriend(unit1, unit2)
	if is_secret(value) then return false end
	return value
end

local C_Item_IsItemInRange = C_Item and C_Item.IsItemInRange
function Peachpies.IsItemInRange(itemID, unit)
	if not C_Item_IsItemInRange then return false end
	local ok, value = pcall(C_Item_IsItemInRange, itemID, unit)
	if not ok or is_secret(value) then return false end
	return value
end

local raw_GetHaste = GetHaste
function Peachpies.GetHaste()
	if not raw_GetHaste then return 0 end
	local value = raw_GetHaste()
	if is_secret(value) then return 0 end
	return value or 0
end

local raw_GetCritChance = GetCritChance
function Peachpies.GetCritChance()
	if not raw_GetCritChance then return 0 end
	local value = raw_GetCritChance()
	if is_secret(value) then return 0 end
	return value or 0
end

local raw_GetSpellBonusHealing = GetSpellBonusHealing
function Peachpies.GetSpellBonusHealing()
	if not raw_GetSpellBonusHealing then return 0 end
	local value = raw_GetSpellBonusHealing()
	if is_secret(value) then return 0 end
	return value or 0
end

local raw_GetMasteryEffect = GetMasteryEffect
function Peachpies.GetMasteryEffect()
	if not raw_GetMasteryEffect then return 0 end
	local value = raw_GetMasteryEffect()
	if is_secret(value) then return 0 end
	return value or 0
end

local C_SpecializationInfo_GetSpecialization = C_SpecializationInfo and C_SpecializationInfo.GetSpecialization
local raw_GetSpecialization = GetSpecialization
function Peachpies.GetSpecialization(...)
	local value
	if C_SpecializationInfo_GetSpecialization then
		value = C_SpecializationInfo_GetSpecialization(...)
	elseif raw_GetSpecialization then
		value = raw_GetSpecialization(...)
	end
	if is_secret(value) then return 0 end
	return value or 0
end

local coroutines = {}
Peachpies.coroutines = coroutines

local modulesdefaultmetatable = {}
Peachpies.modulesdefaultmetatable = modulesdefaultmetatable

function Peachpies.AddCoroutine(co)
	coroutines[#coroutines+1]=co
end

function Peachpies.GetProfile(key)
	if key == nil then
		key = "default"
	end
	local profile = Peachpies.db.profile
	local t = profile[key]
	if t == nil then
		t = {}
		profile[key] = t
	end
	return t
end

function Peachpies.AddComponentNameinfo(key,component_meta,nameinfo)
	local component = Peachpies[key]
	if nameinfo then
		component_meta.nameinfo = nameinfo
		component[nameinfo.key] = component_meta
	else
		component.default = component_meta
	end
end

local function cofunc()
	local current = coroutine.running()
	local coresume = coroutine.resume
	local coyield = coroutine.yield
	local function resume(...)
		coresume(current,...)
	end
	local ticker
	Peachpies:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED",resume,0)
	Peachpies:RegisterEvent("PLAYER_TALENT_UPDATE",resume,0)
	Peachpies:RegisterMessage("Peachpies_OnProfileChanged",resume,0)
	local UnitIsUnit = Peachpies.UnitIsUnit
	local function functionresume(tag,s,unit,...)
		if unit == "player" or UnitIsUnit(unit,"player") then
			coresume(current,tag,s,unit,...)
		end
	end
	local runnings = {}
	local yd,p1,p2,p3,p4,p5,p6,p7 = 0
	local running_level
	while true do
		if yd == 0 then
			running_level = nil
			for i=1,#coroutines do
				local status,yval = coresume(coroutines[i],0)
				if status then
					if yval then
						if running_level == nil then
							running_level = 0
						end
						if running_level < yval then
							running_level = yval
						end
						runnings[i] = yval
					else
						runnings[i] = false
					end
				else
					Peachpies:Print(status,yval)
				end
			end
			if running_level then
				if 1 < running_level then
					Peachpies:RegisterEvent("ACTIONBAR_UPDATE_STATE",resume,2)
					Peachpies:RegisterEvent("ACTIONBAR_UPDATE_USABLE",resume,2)
					Peachpies:RegisterEvent("SPELL_UPDATE_CHARGES",resume,2)
					Peachpies:RegisterEvent("PLAYER_TARGET_CHANGED",resume,2)
				end
				if 2 < running_level then
					Peachpies:RegisterEvent("UNIT_SPELLCAST_SENT",functionresume,3)
					Peachpies:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED",functionresume,3)
				end
				if 3 < running_level then
					Peachpies:RegisterEvent("UNIT_HEALTH",resume,4)
				end
				if 4 < running_level then
					Peachpies:RegisterEvent("UNIT_AURA",resume,5)
				end
				if ticker == nil then
					ticker = C_Timer.NewTicker(0.05,function()
						coroutine.resume(current,1)
					end)
				end
			else
				Peachpies:UnregisterEvent("ACTIONBAR_UPDATE_STATE")
				Peachpies:UnregisterEvent("ACTIONBAR_UPDATE_USABLE")
				Peachpies:UnregisterEvent("SPELL_UPDATE_CHARGES")
				Peachpies:UnregisterEvent("PLAYER_TARGET_CHANGED")
				Peachpies:UnregisterEvent("UNIT_SPELLCAST_SENT")
				Peachpies:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
				Peachpies:UnregisterEvent("UNIT_HEALTH")
				Peachpies:UnregisterEvent("UNIT_AURA")
				if ticker then
					ticker:Cancel()
					ticker = nil
				end
			end
			yd = 1
		end
		if running_level then
			for i=1,#coroutines do
				local running_val = runnings[i]
				if running_val and yd <= running_val then
					local status,yval = coresume(coroutines[i],yd,p1,p2,p3,p4,p5,p6,p7)
					if not status then
						Peachpies:Print(status,i,yval)
						runnings[i]=false
					end
				end
			end
		end
		yd,p1,p2,p3,p4,p5,p6,p7 = coyield()
	end
end

function Peachpies:OnEnable()
	if #coroutines ~= 0 then
		coroutine.wrap(cofunc)()
	end
end
local IsItemInRange = Peachpies.IsItemInRange
local CheckInteractDistance = Peachpies.CheckInteractDistance
local UnitInRange = Peachpies.UnitInRange
local InCombatLockdown = InCombatLockdown
local UnitIsVisible = Peachpies.UnitIsVisible
local UnitIsUnit = Peachpies.UnitIsUnit
local UnitCanAttack = Peachpies.UnitCanAttack
local isRetail = WOW_PROJECT_ID == WOW_PROJECT_MAINLINE
local isClassic = WOW_PROJECT_ID == (WOW_PROJECT_CLASSIC or 2)
Peachpies.isRetail = isRetail
Peachpies.isClassic = isClassic

function Peachpies.unit_range(uId)
	if UnitIsUnit("player", uId) then
		return 0
	end
	if InCombatLockdown() then
		return
	end
	if not isRetail and IsItemInRange(90175, uId) then return 4
	elseif not isClassic and IsItemInRange(16114, uId) then return 6
	elseif IsItemInRange(8149, uId) then return 8
	elseif CheckInteractDistance(uId, 3) then return 10
	elseif CheckInteractDistance(uId, 2) then return 11
	elseif IsItemInRange(isClassic and 17626 or 32321, uId) then return 13
	elseif IsItemInRange(6450, uId) then return 18
	elseif IsItemInRange(21519, uId) then return 23
	elseif IsItemInRange(13289, uId) then return 28
	elseif CheckInteractDistance(uId, 1) then return 30
	elseif IsItemInRange(1180, uId) then return 33
	elseif UnitInRange(uId) then return 43
	elseif not isClassic and IsItemInRange(32698, uId) then return 48
	elseif not isClassic and IsItemInRange(116139, uId) then return 53
	elseif not isClassic and IsItemInRange(32825, uId) then return 60
	elseif not isClassic and IsItemInRange(35278, uId) then return 80
	end
end

if WOW_PROJECT_ID == WOW_PROJECT_MAINLINE and C_PvP and C_PvP.IsPVPMap then

local C_PvP_IsPVPMap = C_PvP.IsPVPMap

function Peachpies.player_in_pvp()
	return C_PvP_IsPVPMap()
end

else

Peachpies.player_in_pvp = nop

end

local C_SpellBook_IsSpellKnown = C_SpellBook and C_SpellBook.IsSpellKnown
local C_SpellBook_IsSpellKnownOrInSpellBook = C_SpellBook and C_SpellBook.IsSpellKnownOrInSpellBook
local legacy_IsSpellKnown = IsSpellKnown
function Peachpies.is_spell_known(spellid)
	local value
	if C_SpellBook_IsSpellKnown then
		value = C_SpellBook_IsSpellKnown(spellid)
	elseif C_SpellBook_IsSpellKnownOrInSpellBook then
		value = C_SpellBook_IsSpellKnownOrInSpellBook(spellid, nil, true)
	elseif legacy_IsSpellKnown then
		value = legacy_IsSpellKnown(spellid)
	else
		return true
	end
	if is_secret(value) then return false end
	return not not value
end

local is_spell_known = Peachpies.is_spell_known

local GetSpellCooldown = Peachpies.GetSpellCooldown

local function spell_charge_usable(spellid)
	local currentCharges, maxCharges = Peachpies.GetSpellCharges(spellid)
	if maxCharges and maxCharges > 0 then
		known_charge_spells[spellid] = true
		return currentCharges > 0
	end
	return get_spell_charge_usable_safe(spellid)
end

local function spell_readiness_state(spellid, require_known)
	if require_known and not is_spell_known(spellid) then
		return nil
	end
	local charge_usable = spell_charge_usable(spellid)
	if charge_usable ~= nil then
		return charge_usable
	end
	if known_charge_spells[spellid] then
		-- Charge-based spell with unreadable/ambiguous charge count: use the
		-- regular cooldown NeverSecret flags, then the action bar as fallback.
		local active = get_spell_cooldown_active_safe(spellid)
		if active ~= nil then
			return not active
		end
		active = get_action_bar_cooldown_active_safe(spellid)
		if active ~= nil then
			return not active
		end
		return nil
	end
	if cooldowns_are_secret(spellid) then
		local active = get_spell_cooldown_active_safe(spellid)
		if active ~= nil then
			return not active
		end
		return nil
	end
	local start, duration, enabled, modRate = GetSpellCooldown(spellid)

	local _, gcd_duration = GetSpellCooldown(61304)
	if duration == gcd_duration or duration == 0 then
		return true
	end
	return false
end

local function spell_core_ready(spellid)
	return spell_readiness_state(spellid, false) == true
end

local function is_spell_not_cooldown(spellid)
	return spell_core_ready(spellid)
end

Peachpies.is_spell_not_cooldown = is_spell_not_cooldown

local legacy_IsSpellKnownOrOverridesKnown = IsSpellKnownOrOverridesKnown
function Peachpies.IsSpellKnownOrOverridesKnown(spellid)
	local value
	if C_SpellBook_IsSpellKnownOrInSpellBook then
		value = C_SpellBook_IsSpellKnownOrInSpellBook(spellid, nil, true)
	elseif legacy_IsSpellKnownOrOverridesKnown then
		value = legacy_IsSpellKnownOrOverridesKnown(spellid)
	else
		value = Peachpies.is_spell_known(spellid)
	end
	if is_secret(value) then return false end
	return not not value
end

local function is_spell_known_not_cooldown(spellid)
	if not is_spell_known(spellid) then
		return nil
	end
	return spell_readiness_state(spellid, false) == true
end

Peachpies.is_spell_known_not_cooldown = is_spell_known_not_cooldown

function Peachpies.GetSpellReadinessState(spellid)
	return spell_readiness_state(spellid, true)
end

function Peachpies.monitor_spells_maximum(tb)
	local maximum_count = 0
	for i=1,#tb do
		local tbi = tb[i]
		if maximum_count < #tbi then
			maximum_count = #tbi
		end
	end
	return maximum_count,tb
end

local UnitCanAttack = Peachpies.UnitCanAttack
local C_NamePlate_GetNamePlates = (C_NamePlate and C_NamePlate.GetNamePlates) or function() return nil end

local unit_range = Peachpies.unit_range

function Peachpies.enemies_in_range_count(range)
	local count = 0
	local nameplates = C_NamePlate_GetNamePlates()
	if nameplates then
		for i=1,#nameplates do
			local utoken = nameplates[i].namePlateUnitToken
			if utoken then
				if UnitCanAttack("player",utoken) then
					local rg = unit_range(utoken)
					if rg and rg <= range then
						count = count + 1
					end
				end
			end
		end
	end
	return count
end

local UnitAura = Peachpies.UnitAura

function Peachpies.AurasList(tb,auras,unit,filter)
	if tb == nil then
		tb = {}
	end
	wipe(tb)
	local gtime = GetTime()
	for i=1,100 do
		local name, icon, count, debuffType, duration, expirationTime, source, isStealable,
		nameplateShowPersonal, spellId = UnitAura(unit,i,filter)
		if name == nil then
			break
		end
		if (expirationTime == 0 or gtime <= expirationTime) and (auras == nil or auras[spellId]) then
			tb[spellId] = i
		end
	end
	return tb
end
