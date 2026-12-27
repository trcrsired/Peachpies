-- Embedded localization tables for World of Warcraft.
-- English is the fallback; only existing translations from this addon are embedded.
local LOCALE = GetLocale()

local enUS = {
	["default_desc_str"] = "Default settings",
}

local zhCN = {
	["default_desc_str"] = "这些选项与配置游戏中的伤害轮换的用户界面设置相关。UI设置允许玩家自定义与其伤害轮换相关的重要信息的显示，例如冷却计时器、优先列表和资源管理策略。通过调整这些设置，玩家可以优化他们的游戏体验，减少屏幕上的杂乱信息，并提高他们对游戏内事件的反应能力。根据游戏的不同，可能会提供各种UI设置和选项，以微调玩家的伤害轮换信息的显示。",
}

local tables = {
	enUS = enUS, enGB = enUS,
	zhCN = zhCN,
}
setmetatable(enUS, { __index = function(_, key) return key end })
local L = tables[LOCALE] or enUS
if L ~= enUS then
	setmetatable(L, { __index = enUS })
end
Peachpies_Locale = L
