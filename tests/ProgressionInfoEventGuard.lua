local function assertEqual(actual, expected, message)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", message, tostring(expected), tostring(actual)))
	end
end

local function assertTrue(value, message)
	if not value then
		error(message)
	end
end

unpack = unpack or table.unpack
table.wipe = table.wipe or function(tbl)
	for key in pairs(tbl) do
		tbl[key] = nil
	end
	return tbl
end

local PI = {
	events = {},
	hooks = {},
}

function PI:GetName()
	return "Enhanced_ProgressionInfo"
end

function PI:RegisterEvent(event)
	self.events[event] = true
end

function PI:UnregisterEvent(event)
	self.events[event] = nil
end

function PI:UnregisterAllEvents()
	self.events = {}
end

function PI:IsHooked(frame, script)
	return self.hooks[frame] and self.hooks[frame][script] ~= nil
end

function PI:RawHookScript(frame, script, handler)
	self.hooks[frame] = self.hooks[frame] or {}
	self.hooks[frame][script] = frame:GetScript(script)
	frame:SetScript(script, function(...)
		return self[handler](self, ...)
	end)
end

function PI:UnhookAll()
	for frame, scripts in pairs(self.hooks) do
		for script, original in pairs(scripts) do
			frame:SetScript(script, original)
		end
	end
	self.hooks = {}
end

function PI:SecureHook(_, _, handler)
	self.tooltipHandler = handler
end
function PI:HookScript() end

local tooltipModule = {}
local initialize

local E = {
	db = {
		enhanced = {
			tooltip = {
				progressInfo = {
					enable = true,
					modifier = "ALL",
					checkAchievements = true,
					checkPlayer = true,
					tiers = {RS = true, ICC = true, ToC = true, Ulduar = true},
				},
			},
		},
	},
	private = {tooltip = {enabled = true}},
	myguid = "player-guid",
}

function E:NewModule()
	return PI
end

function E:GetModule()
	return tooltipModule
end

function E:RegisterModule(_, callback)
	initialize = callback
end

ElvUI = {E, {}, {}, {}, {}}
MAX_PLAYER_LEVEL = 80

local clearCalls = 0
local operations = {}
local mouseoverExists = false
local mouseoverGUID
local tooltipSetCalls = 0
CanInspect = function() return true end
ClearAchievementComparisonUnit = function()
	clearCalls = clearCalls + 1
	operations[#operations + 1] = "clear"
end
GetAchievementComparisonInfo = function() return false end
GetAchievementInfo = function() return nil, nil, nil, false end
GetComparisonStatistic = function() return 0 end
GetStatistic = function() return 0 end
GetTime = function() return 100 end
InCombatLockdown = function() return false end
IsAltKeyDown = function() return false end
IsControlKeyDown = function() return false end
IsShiftKeyDown = function() return false end
SetAchievementComparisonUnit = function(unit)
	operations[#operations + 1] = "set:" .. unit
end
UnitExists = function(unit) return unit == "mouseover" and mouseoverExists end
UnitGUID = function(unit) return unit == "mouseover" and mouseoverGUID or unit .. "-guid" end
UnitIsPlayer = function() return true end
UnitLevel = function() return MAX_PLAYER_LEVEL end
GameTooltip = {SetUnit = function() tooltipSetCalls = tooltipSetCalls + 1 end}
AchievementFrame = nil
AchievementFrameComparison = nil

local function newFrame(visible, onEvent)
	local frame = {
		visible = visible,
		scripts = {OnEvent = onEvent},
	}

	function frame:IsVisible()
		return self.visible
	end

	function frame:GetScript(script)
		return self.scripts[script]
	end

	function frame:SetScript(script, handler)
		self.scripts[script] = handler
	end

	return frame
end

dofile("ElvUI_Enhanced/Modules/Tooltip/ProgressionInfo.lua")
initialize()

assertTrue(PI.events.ADDON_LOADED, "load-on-demand hook should wait for Blizzard_AchievementUI")
PI:ADDON_LOADED("ADDON_LOADED", "Unrelated_AddOn")
assertTrue(PI.events.ADDON_LOADED, "unrelated addon loads should not consume the listener")

E.db.enhanced.tooltip.progressInfo.enable = false
PI.compareGUID = "pre-load-cancelled"
local clearsBeforePreLoadDisable = clearCalls
PI:ToggleState()
assertEqual(PI.compareGUID, nil, "disabling before Blizzard UI loads should clear pending state")
assertEqual(clearCalls, clearsBeforePreLoadDisable, "disabling should not clear another addon's comparison data")
assertTrue(PI.events.ADDON_LOADED, "disabling before Blizzard UI loads should retain the deferred crash guard")

E.db.enhanced.tooltip.progressInfo.enable = true
PI:ToggleState()
assertTrue(PI.events.ADDON_LOADED, "re-enabling before Blizzard UI loads should restore the load listener")

local originalCalls = {}
local originalOnEvent = function(_, event, payload)
	originalCalls[#originalCalls + 1] = {event, payload}
end

AchievementFrameComparison = newFrame(false, originalOnEvent)
PI:ADDON_LOADED("ADDON_LOADED", "Blizzard_AchievementUI")

assertTrue(PI:IsHooked(AchievementFrameComparison, "OnEvent"), "comparison OnEvent should be hooked once loaded")
assertTrue(not PI.events.ADDON_LOADED, "load listener should be removed after hooking")

local wrappedOnEvent = AchievementFrameComparison:GetScript("OnEvent")
wrappedOnEvent(AchievementFrameComparison, "INSPECT_ACHIEVEMENT_READY", "hidden")
assertEqual(#originalCalls, 0, "hidden inspect completions must not reach Blizzard's handler")

wrappedOnEvent(AchievementFrameComparison, "UNIT_PORTRAIT_UPDATE", "target")
assertEqual(#originalCalls, 1, "non-inspect events must still reach Blizzard's handler")
assertEqual(originalCalls[1][2], "target", "forwarded event arguments must be preserved")

AchievementFrameComparison.visible = true
wrappedOnEvent(AchievementFrameComparison, "INSPECT_ACHIEVEMENT_READY", "visible")
assertEqual(#originalCalls, 2, "visible comparison inspect completions must reach Blizzard's handler")
assertEqual(originalCalls[2][2], "visible", "visible inspect arguments must be preserved")

PI:HookAchievementFrameComparison()
assertEqual(AchievementFrameComparison:GetScript("OnEvent"), wrappedOnEvent, "repeated setup must not stack wrappers")

operations = {}
local inspectedUnit = "target"
local tooltip = {
	GetUnit = function() return nil, inspectedUnit end,
}
PI.tooltipHandler(tooltip)
assertEqual(PI.compareGUID, "target-guid", "tooltip request should retain the inspected GUID")
assertTrue(PI.events.INSPECT_ACHIEVEMENT_READY, "tooltip request should register its completion event")
assertEqual(operations[1], "clear", "tooltip request should clear stale comparison data first")
assertEqual(operations[2], "set:target", "tooltip request should start the requested comparison second")
PI.compareGUID = nil
PI:UnregisterEvent("INSPECT_ACHIEVEMENT_READY")

PI.compareGUID = "tooltip-visible"
PI:RegisterEvent("INSPECT_ACHIEVEMENT_READY")
local clearsBeforeVisibleCompletion = clearCalls
PI:INSPECT_ACHIEVEMENT_READY("INSPECT_ACHIEVEMENT_READY", "tooltip-visible")
assertEqual(PI.compareGUID, nil, "visible comparison should cancel pending tooltip ownership")
assertTrue(not PI.events.INSPECT_ACHIEVEMENT_READY, "tooltip event should be released after yielding")
assertEqual(clearCalls, clearsBeforeVisibleCompletion, "yielding must not clear the visible comparison data")

AchievementFrameComparison.visible = false
PI.compareGUID = "tooltip-hidden"
PI:RegisterEvent("INSPECT_ACHIEVEMENT_READY")
local clearsBeforeMismatchedCompletion = clearCalls
PI:INSPECT_ACHIEVEMENT_READY("INSPECT_ACHIEVEMENT_READY", "different-player")
assertEqual(PI.compareGUID, "tooltip-hidden", "mismatched completion should leave the pending GUID intact")
assertTrue(PI.events.INSPECT_ACHIEVEMENT_READY, "mismatched completion should keep the listener registered")
assertEqual(clearCalls, clearsBeforeMismatchedCompletion, "mismatched completion should not clear comparison data")
assertTrue(PI.progressCache["tooltip-hidden"] == nil, "mismatched completion should not populate the wrong cache entry")

PI:INSPECT_ACHIEVEMENT_READY("INSPECT_ACHIEVEMENT_READY")
assertEqual(PI.compareGUID, "tooltip-hidden", "missing GUID should not claim the pending request")
assertTrue(PI.events.INSPECT_ACHIEVEMENT_READY, "missing GUID should keep the listener registered")
assertEqual(clearCalls, clearsBeforeMismatchedCompletion, "missing GUID should not clear comparison data")

PI:INSPECT_ACHIEVEMENT_READY("INSPECT_ACHIEVEMENT_READY", "tooltip-hidden")
assertEqual(PI.compareGUID, nil, "hidden tooltip completion should clear pending state")
assertTrue(PI.progressCache["tooltip-hidden"] ~= nil, "hidden tooltip completion should populate the cache")
assertEqual(clearCalls, clearsBeforeVisibleCompletion + 1, "hidden tooltip completion should clear its comparison data")

mouseoverExists = true
mouseoverGUID = "tooltip-mouseover"
PI.compareGUID = "tooltip-mouseover"
PI:RegisterEvent("INSPECT_ACHIEVEMENT_READY")
PI:INSPECT_ACHIEVEMENT_READY("INSPECT_ACHIEVEMENT_READY", "tooltip-mouseover")
assertEqual(tooltipSetCalls, 1, "matching mouseover GUID should refresh the tooltip")

mouseoverGUID = "different-player"
PI.compareGUID = "tooltip-no-refresh"
PI:RegisterEvent("INSPECT_ACHIEVEMENT_READY")
PI:INSPECT_ACHIEVEMENT_READY("INSPECT_ACHIEVEMENT_READY", "tooltip-no-refresh")
assertEqual(tooltipSetCalls, 1, "mismatched mouseover GUID should not refresh the tooltip")
mouseoverExists = false

PI.compareGUID = nil
PI:RegisterEvent("INSPECT_ACHIEVEMENT_READY")
local clearsBeforeStrayCompletion = clearCalls
PI:INSPECT_ACHIEVEMENT_READY("INSPECT_ACHIEVEMENT_READY", "unexpected-player")
assertEqual(clearCalls, clearsBeforeStrayCompletion, "a completion without a pending tooltip must not clear comparison data")
assertTrue(not PI.events.INSPECT_ACHIEVEMENT_READY, "a completion without a pending tooltip should release a stray listener")

for tier in pairs(E.db.enhanced.tooltip.progressInfo.tiers) do
	E.db.enhanced.tooltip.progressInfo.tiers[tier] = false
end
PI.compareGUID = "cancelled-by-settings"
PI:RegisterEvent("INSPECT_ACHIEVEMENT_READY")
local clearsBeforeSettingsDisable = clearCalls
PI:UpdateSettings()
assertEqual(PI.compareGUID, nil, "disabling all tiers should clear pending tooltip state")
assertTrue(not PI.events.INSPECT_ACHIEVEMENT_READY, "disabling all tiers should release the tooltip event")
assertEqual(clearCalls, clearsBeforeSettingsDisable, "disabling all tiers should not clear another addon's comparison data")
assertTrue(PI:IsHooked(AchievementFrameComparison, "OnEvent"), "disabling all tiers should retain the crash guard")

E.db.enhanced.tooltip.progressInfo.tiers.ICC = true
PI:UpdateSettings()
assertTrue(PI:IsHooked(AchievementFrameComparison, "OnEvent"), "re-enabling a tier should restore the comparison guard")

AchievementFrameComparison.visible = true
E.db.enhanced.tooltip.progressInfo.enable = false
PI.compareGUID = "cancelled"
local clearsBeforeMasterDisable = clearCalls
PI:ToggleState()
assertEqual(PI.compareGUID, nil, "disabling should clear pending tooltip state")
assertEqual(clearCalls, clearsBeforeMasterDisable, "disabling with visible comparison should preserve global comparison data")
assertTrue(PI:IsHooked(AchievementFrameComparison, "OnEvent"), "disabling should retain the crash guard")

E.db.enhanced.tooltip.progressInfo.enable = true
PI:ToggleState()
assertTrue(PI:IsHooked(AchievementFrameComparison, "OnEvent"), "re-enabling the module should restore the comparison guard")

AchievementFrameComparison.visible = false
E.db.enhanced.tooltip.progressInfo.enable = false
PI.compareGUID = nil
local clearsBeforeIdleDisable = clearCalls
PI:ToggleState()
assertEqual(clearCalls, clearsBeforeIdleDisable, "disabling without a pending request should not clear comparison data")
assertTrue(PI:IsHooked(AchievementFrameComparison, "OnEvent"), "idle disable should retain the crash guard")

print("ProgressionInfo event guard tests: PASS")
