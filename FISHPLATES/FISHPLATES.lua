--[[
FISHPLATES - Plater-style nameplates for the 5.4.8 (Mists of Pandaria) client.

How it works (this client has no per-nameplate API):
  * Nameplates are NamePlateN frames that are children of WorldFrame.
  * Layout (5.x):  plate -> barFrame, nameFrame
                   barFrame  -> healthbar, castbar (StatusBars)
                   barFrame regions: threat, border, highlight, level, boss, raid, dragon
  * Blizzard pieces are never re-parented (taint). We hide them, read their state,
    and draw our own frames as children of the plate.
  * Auras and exact unit info only exist for target/mouseover. Your debuffs on other
    plates are tracked through the combat log and remembered per GUID.

Single file: engine and profiles first, the settings window at the bottom.
Slash: /fp   /fp dump   /fp show   /fp reset   /fp npc add|remove|list
]]

local ADDON_NAME = ...
if _G.FISHPLATES then
	DEFAULT_CHAT_FRAME:AddMessage("|cffff4040FISHPLATES:|r a second copy is being loaded and was skipped. Keep only one .lua line in FISHPLATES.toc.")
	return
end
local PL = {}
PL.version = "1.21.0"
_G.FISHPLATES = PL

local IMG = "Interface\\AddOns\\FISHPLATES\\images\\"
PL.fishIcon = IMG .. "nemo"
local FALLBACK_ICON = "Interface\\Icons\\INV_Misc_Fish_02"
-- SetTexture returns nil when the file is missing: show a game fish, not a green square.
local function SetIcon(tex, path)
	if not tex:SetTexture(path) then tex:SetTexture(FALLBACK_ICON) end
end
PL.SetIcon = SetIcon

local floor, abs, max, min, format = math.floor, math.abs, math.max, math.min, string.format
local GetTime, UnitExists, UnitName, UnitGUID = GetTime, UnitExists, UnitName, UnitGUID

-- ===================================================================== defaults
local DB_VERSION = 2
local defaults = {
	width = 90, height = 12, nameWidth = 180, castHeight = 11, yOffset = 0,
	combatWidth = 95, combatHeight = 12,
	castOffsetX = 0, castOffsetY = 0,
	texture = "Interface\\Buttons\\WHITE8X8",
	font = "Interface\\AddOns\\FISHPLATES\\fonts\\Numen.ttf", fontSize = 10,
	fontOutline = "OUTLINE", fontShadow = true,
	hideMode = "hide",              -- "hide" or "alpha": how Blizzard's own plate is hidden
	classColors = true,
	showFriendlyPlates = true,
	neutralBars = false,            -- health bar on neutral mobs you are not fighting
	fadeIn = true,                  -- new plates ease in over FADE_TIME (never your target)
	namePos = "below",              -- below | above (enemy plates)
	nameOffsetX = 0, nameOffsetY = 0,
	threat = true, threatMode = "auto",   -- auto | tank | dps
	showHealthText = true, healthTextMode = "precise",
	healthTextInCombat = true, healthTextOutOfCombat = true,
	showName = true,
	interruptFlash = true, castSuccessFlash = true,
	nameAbbrev = "initials", nameAbbrevLength = 14,   -- NPC names, all NPC plate types
	nameSize = 0, hpSize = 0, castTextSize = 9, auraTextSize = 0,   -- 0 = use global size
	healthTextPosition = "center", healthTextDecimals = 1,
	healthTextOffsetX = 0, healthTextOffsetY = 0,
	backgroundAlpha = 0.75, borderSize = 1, barShape = "square",
	showLevel = false,
	showBossIcon = false, showEliteTag = true, showRaidIcon = true,   -- master switches
	levelPos = "inleft",            -- inleft | inright | left | right
	levelColorMode = "difficulty",  -- difficulty | custom
	showAuras = true, auraSize = 18, auraMax = 6,
	auraShape = "square", auraTimers = true, auraKindBadge = false,
	keepAuras = true,               -- best guess when a plate's unit is unknown
	auraGap = 1, auraYOffset = 0,
	buffMode = "all",               -- enemy buffs: off | own | stealable | all
	buffPos = "row",              -- row | above | left | right
	buffBorder = "glow",            -- color | glow | pulse
	buffSize = 0, buffMax = 10, buffOffsetX = 0, buffOffsetY = 0,
	-- Crowd control indicator (to the right of an enemy's health bar)
	showCC = true, ccStun = true, ccDaze = true, ccSilence = true, ccFear = true,
	ccShowType = false, ccShowName = false, ccNameAlpha = 0.65, ccOnlyMine = false, ccNameLength = 9,
	ccFontSize = 8, ccIconSize = 20, ccOffsetX = 0, ccOffsetY = 0,
	ccIncap = true, ccRoot = true, ccDisarm = true, ccSlow = false,
	ccSide = "right", ccMax = 3, ccTimer = true, ccHideFromRow = true, ccTimeSize = 10,
	plateMotion = "0",              -- game = leave alone | 0 overlap | 1 stack | 2 spread
	stackFP = "overlap", stackFN = "overlap",   -- friendly player / NPC: overlap | same as enemies
	ccExtra = {},                   -- [lower-case spell name or id] = "type:text the user typed"
	-- per text element: outline "global" = General page, shadow "global" = General page
	ccOutline = "global", ccTimeOutline = "global", castOutline = "OUTLINE", castShadow = "off",
	nameShadow = "global", levelShadow = "global", castTimeShadow = "global",
	auraShadow = "global", stackShadow = "global", ccShadow = "global", ccTimeShadow = "global",
	nameAlpha = 1, levelAlpha = 1, castAlpha = 1, castTimeAlpha = 1, auraAlpha = 1, stackAlpha = 1,
	ccAlpha = 1, ccTimeAlpha = 1,
	-- Extra entities (totems, pets, summons, manually listed names)
	showTotems = false, showPets = false, showSummons = false,
	extraListMode = "hide",         -- hide | showOnly
	extraNames = {},                -- [unit name] = true
	castSparks = "off", castEdgeSpark = true,
	castAttach = "attached",        -- attached (flush under the health bar) | name (under the name)
	castGap = 1, castNameSpace = "slide",
	castIconOffsetX = 0, castIconOffsetY = 0,
	plateDistance = 0,              -- 0 = leave the game's setting alone
	hideIcons = {},                 -- [unit name] = unit name
	debuffMode = "mine",            -- debuffs: mine | all
	showCast = true, castTimer = true,
	castIcon = true, castIconSide = "left", castExtraWidth = 0,
	raidSize = 22, raidPos = "left",
	nonTargetAlpha = 0.9,
	execute = false, executeAt = 20,
	executeRecolor = true, executeGlow = true, executePulse = true,
	executeMarker = "zone",         -- off | line | ticks | zone | zoneline
	executeMarkerWidth = 2, executeMarkerAlways = true,
	executeParticles = "off",       -- off | sparks | comet | stars | embers
	targetParticles = "off",
	particleCount = 10, particleSize = 9, particleSpeed = 0.4,
	targetGlowOn = false, barGlowOn = false,
	glowShape = "round", glowSides = "both", glowSize = 10, glowAlpha = 0.3, glowLine = 1,
	xOffset = 0, auraXOffset = 0,
	raidOffsetX = 0, raidOffsetY = 0, levelOffsetX = 0, levelOffsetY = 0,
	castTextOffsetX = 0, castTextOffsetY = 0, castTimeOffsetX = 0, castTimeOffsetY = 0,
	levelSize = 0, castTimeSize = 0, stackSize = 0,   -- stackSize 0 = 80% of timer size
	levelOutline = "global", castTimeOutline = "global", stackOutline = "global",
	hpFont = "global", hpShadow = "global", hpShadowDistance = 1, hpAlpha = 1,
	hpColorMode = "custom",         -- custom | bar | health
	hpSeparator = "paren", hpPercentSign = true,
	keepOnScreen = "all", screenMargin = 4,   -- off | target | all
	updateInterval = 0.05,
	nameOutline = "global", hpOutline = "global", auraOutline = "global",
	targetScale = 1.1,
	targetBackground = false,
	targetBrackets = true, bracketStyle = "Pins",
	targetEdgeLight = true, edgeLightAlpha = 0.25,
	targetArrows = false, arrow = "Arrow63",
	arrowSize = 14, arrowGap = 2,
	targetBorderOn = false,
	showBorder = false, hoverBorderOn = false,
	barColorMode = "normal",        -- normal | single | gradient
	barAlpha = 1, bgTint = false, barSpark = false, barShade = false, reverseFill = false,
	enemyClassColors = false,
	units = {
		enemyNPC       = { enabled = true, nameOnly = false, scale = 1, healthText = true, auras = true, cast = true, nameSize = 0, hpSize = 0, nameAlpha = 1, hpAlpha = 0, showName = true, namePos = "below", nameWidth = 180, nameOffsetX = 0, nameOffsetY = 0, nameShadow = "global", nameOutline = "SHADOW", hpOutline = "global", bossIcon = true, eliteTag = true, raidIcon = true, level = true },
		enemyPlayer    = { enabled = true, nameOnly = false, scale = 1, healthText = true, auras = true, cast = true, nameSize = 0, hpSize = 0, nameAlpha = 1, hpAlpha = 0, showName = true, namePos = "below", nameWidth = 180, nameOffsetX = 0, nameOffsetY = 0, nameShadow = "global", nameOutline = "SHADOW", hpOutline = "global", bossIcon = true, eliteTag = true, raidIcon = true, level = true },
		neutralNPC     = { enabled = true, nameOnly = false, scale = 1, healthText = true, auras = true, cast = true, nameSize = 0, hpSize = 0, nameAlpha = 1, hpAlpha = 0, showName = true, namePos = "below", nameWidth = 180, nameOffsetX = 0, nameOffsetY = 0, nameShadow = "global", nameOutline = "SHADOW", hpOutline = "global", bossIcon = true, eliteTag = true, raidIcon = true, level = true },
		friendlyNPC    = { enabled = false, nameOnly = true,  scale = 1, healthText = true, auras = false, cast = true, nameSize = 0, hpSize = 0, nameAlpha = 1, hpAlpha = 0, showName = true, namePos = "below", nameWidth = 180, nameOffsetX = 0, nameOffsetY = 0, nameShadow = "global", nameOutline = "SHADOW", hpOutline = "global", bossIcon = true, eliteTag = true, raidIcon = true, level = true },
		friendlyPlayer = { enabled = true, nameOnly = true,  scale = 1, healthText = true, auras = false, cast = true, nameSize = 0, hpSize = 0, nameAlpha = 1, hpAlpha = 0, showName = true, namePos = "below", nameWidth = 180, nameOffsetX = 0, nameOffsetY = 0, nameShadow = "global", nameOutline = "SHADOW", hpOutline = "global", bossIcon = true, eliteTag = true, raidIcon = true, level = true },
	},
	colors = {
		barBackground = { 0.00, 0.00, 0.00 },
		hostile  = { 0.71, 0.16, 0.11 },
		enemyName = { 1.00, 1.00, 1.00 },
		enemyPlayer = { 0.71, 0.16, 0.11 },
		neutral  = { 1.00, 0.85, 0.10 },
		friendly = { 0.20, 0.80, 0.20 },
		player   = { 0.30, 0.50, 1.00 },
		friendlyBar = { 0.20, 0.80, 0.20 },
		playerBar = { 0.30, 0.50, 1.00 },
		healthText = { 1.00, 1.00, 1.00 },
		targetBackground = { 0.90, 0.20, 0.10 },
		tapped   = { 0.50, 0.50, 0.50 },
		threatGood = { 0.10, 0.80, 0.10 },
		threatMid  = { 1.00, 0.55, 0.00 },
		threatBad  = { 0.85, 0.10, 0.10 },
		threatYellow = { 1.00, 0.90, 0.20 },
		cast = { 0.97, 0.69, 0.01 },
		castChannel = { 0.01, 0.97, 0.01 },
		castNoInterrupt = { 0.97, 0.01, 0.11 },
		castInterrupted = { 1.00, 0.10, 0.10 },
		castSuccess = { 0.00, 1.00, 0.00 },
		castBackground = { 0.15, 0.15, 0.15 },
		border = { 0.00, 0.00, 0.00 },
		targetBorder = { 1.00, 1.00, 1.00 },
		hoverBorder = { 0.90, 0.90, 0.50 },
		execute = { 0.70, 0.20, 0.90 },
		targetGlowColor = { 0.75, 0.95, 1.00 },
		executeLine = { 1.00, 1.00, 1.00 },
		level = { 1.00, 0.82, 0.15 },
		buffBorder = { 0.20, 0.80, 1.00 },
		castSpark = { 1.00, 0.90, 0.40 },
		enemyPlayerName = { 1.00, 1.00, 1.00 },
		neutralName = { 1.00, 1.00, 1.00 },
		singleBar = { 0.25, 0.55, 0.85 },
		ccStun = { 1.00, 0.65, 0.10 },
		ccIncap = { 0.30, 0.90, 0.60 },
		ccRoot = { 0.60, 0.80, 0.25 },
		ccDisarm = { 0.80, 0.80, 0.80 },
		ccSlow = { 0.45, 0.55, 0.75 },
		ccDaze = { 0.85, 0.45, 1.00 },
		ccSilence = { 0.35, 0.75, 1.00 },
		ccFear = { 1.00, 0.35, 0.55 },
	},
	npcColors = {},       -- [unit name] = {r, g, b}
	auraBlacklist = {
		["banner of the alliance"] = "Banner of the Alliance",
		["banner of the horde"] = "Banner of the Horde",
		["alliance flag"] = "Alliance Flag",
		["horde flag"] = "Horde Flag",
		["guild battle standard"] = "Guild Battle Standard",
		["banner of cooperation"] = "Banner of Cooperation",
		["standard of unity"] = "Standard of Unity",
		["battle standard of coordination"] = "Battle Standard of Coordination",
		["honorless target"] = "Honorless Target",
		["spirit heal"] = "Spirit Heal",
		["pvp"] = "PvP",
	},
}
local db
PL.defaults = defaults

local function CopyDefaults(src, dst)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			CopyDefaults(v, dst[k])
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
end

-- ===================================================================== helpers
local function Print(msg) DEFAULT_CHAT_FRAME:AddMessage("|T" .. PL.fishIcon .. ":14|t |cff66ccffFISHPLATES:|r " .. tostring(msg)) end

local function FormatTime(t)
	if t >= 60 then return format("%dm", floor(t / 60 + 0.5)) end
	if t >= 10 then return format("%d", floor(t + 0.5)) end
	return format("%.1f", t)
end

local function Abbrev(n)
	if n >= 1e9 then return format("%.2fB", n / 1e9) end
	if n >= 1e6 then return format("%.2fM", n / 1e6) end
	if n >= 1e3 then return format("%.1fK", n / 1e3) end
	return format("%d", n)
end

local function FormatPercent(value, decimals)
	if decimals <= 0 then return format("%d%%", floor(value + 0.5)) end
	return format("%." .. decimals .. "f%%", value)
end

local LSM
local bundledFonts = {
	{ name = "FISHPLATES - Accidental Presidency", path = "Interface\\AddOns\\FISHPLATES\\fonts\\Accidental Presidency.ttf" },
	{ name = "FISHPLATES - Adventure", path = "Interface\\AddOns\\FISHPLATES\\fonts\\adventure.ttf" },
	{ name = "FISHPLATES - Bazooka", path = "Interface\\AddOns\\FISHPLATES\\fonts\\bazooka.ttf" },
	{ name = "FISHPLATES - Cooline", path = "Interface\\AddOns\\FISHPLATES\\fonts\\cooline.ttf" },
	{ name = "FISHPLATES - Diogenes", path = "Interface\\AddOns\\FISHPLATES\\fonts\\diogenes.ttf" },
	{ name = "FISHPLATES - Expressway", path = "Interface\\AddOns\\FISHPLATES\\fonts\\Expressway.ttf" },
	{ name = "FISHPLATES - FojjiArcade", path = "Interface\\AddOns\\FISHPLATES\\fonts\\FojjiArcade.ttf" },
	{ name = "FISHPLATES - FORCED SQUARE", path = "Interface\\AddOns\\FISHPLATES\\fonts\\FORCED SQUARE.ttf" },
	{ name = "FISHPLATES - Gentium", path = "Interface\\AddOns\\FISHPLATES\\fonts\\Gentium.TTF" },
	{ name = "FISHPLATES - Ginko", path = "Interface\\AddOns\\FISHPLATES\\fonts\\ginko.ttf" },
	{ name = "FISHPLATES - Harry P", path = "Interface\\AddOns\\FISHPLATES\\fonts\\HARRYP__.TTF" },
	{ name = "FISHPLATES - Heroic", path = "Interface\\AddOns\\FISHPLATES\\fonts\\heroic.ttf" },
	{ name = "FISHPLATES - Liberation Sans", path = "Interface\\AddOns\\FISHPLATES\\fonts\\LiberationSans.ttf" },
	{ name = "FISHPLATES - Numen", path = "Interface\\AddOns\\FISHPLATES\\fonts\\Numen.ttf" },
	{ name = "FISHPLATES - Porky", path = "Interface\\AddOns\\FISHPLATES\\fonts\\porky.ttf" },
	{ name = "FISHPLATES - Talisman", path = "Interface\\AddOns\\FISHPLATES\\fonts\\talisman.ttf" },
	{ name = "FISHPLATES - Transformers", path = "Interface\\AddOns\\FISHPLATES\\fonts\\transformers.ttf" },
	{ name = "FISHPLATES - TrashHand", path = "Interface\\AddOns\\FISHPLATES\\fonts\\TrashHand.TTF" },
	{ name = "FISHPLATES - Yellowjacket", path = "Interface\\AddOns\\FISHPLATES\\fonts\\yellowjacket.ttf" },
}

local function RegisterBundledFonts()
	if not LSM or not LSM.Register then return end
	for _, font in ipairs(bundledFonts) do
		LSM:Register("font", font.name, font.path)
	end
end

local function ResolveMedia(kind, value, fallback)
	if LSM and value and not value:find("\\") then
		local path = LSM:Fetch(kind, value, true)
		if path then return path end
	end
	return value or fallback
end

local function SetFont(fs, size, style, font)
	if not font or font == "global" then font = db.font end
	local path = ResolveMedia("font", font, defaults.font)
	if not style or style == "global" then style = db.fontOutline or "OUTLINE" end
	local outline = (style == "NONE" or style == "SHADOW") and "" or style
	if not size or size == 0 then size = db.fontSize end
	if not fs:SetFont(path, size, outline) then
		if not fs:SetFont(defaults.font, size, outline) then
			fs:SetFont("Fonts\\FRIZQT__.TTF", size, outline)
		end
	end
	if db.fontShadow or style == "SHADOW" then
		fs:SetShadowColor(0, 0, 0, 0.9)
		fs:SetShadowOffset(1, -1)
	else
		fs:SetShadowOffset(0, 0)
	end
end

-- One text element: kind picks its <kind>Outline / <kind>Shadow / <kind>Alpha settings.
local function StyleText(fs, size, kind, outline, font, alpha)
	SetFont(fs, size, outline or db[kind .. "Outline"], font)
	local shadow = db[kind .. "Shadow"]
	if shadow == "on" then
		fs:SetShadowColor(0, 0, 0, 0.9)
		fs:SetShadowOffset(1, -1)
	elseif shadow == "off" then
		fs:SetShadowOffset(0, 0)
	end
	fs.fpAlpha = alpha or db[kind .. "Alpha"] or 1
	fs:SetAlpha(fs.fpAlpha)
end
-- SetTextColor resets a FontString's alpha, so always pass the chosen opacity along.
local function TextColor(fs, r, g, b) fs:SetTextColor(r, g, b, fs.fpAlpha or 1) end

-- ===================================================================== role / threat
PL.isTank = false
local function Sized(key) local v = db[key] return (v and v > 0) and v or db.fontSize end
local function RefreshRole()
	if db.threatMode == "tank" then PL.isTank = true return end
	if db.threatMode == "dps" then PL.isTank = false return end
	local role
	if GetSpecialization and GetSpecializationRole then
		local spec = GetSpecialization()
		if spec then role = GetSpecializationRole(spec) end
	end
	if not role and UnitGroupRolesAssigned then
		local r = UnitGroupRolesAssigned("player")
		if r and r ~= "NONE" then role = r end
	end
	PL.isTank = (role == "TANK")
end

-- Blizzard threat glow colours: 1 = yellow, 2 = orange, 3 = red.
local function ThreatStatus(threat)
	if not threat or not threat:IsShown() then return 0 end
	local _, g = threat:GetVertexColor()
	if not g then return 1 end
	if g < 0.3 then return 3 end
	if g < 0.8 then return 2 end
	return 1
end

-- ===================================================================== classification
local function Near(a, b) return abs(a - b) < 0.03 end

local function ClassFromColor(r, g, b)
	if not RAID_CLASS_COLORS or not r or not g or not b then return nil end
	for class, c in pairs(RAID_CLASS_COLORS) do
		if Near(c.r, r) and Near(c.g, g) and Near(c.b, b) then return class end
	end
end

local function GetClassColor(class)
	local default = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
	if default then return default.r, default.g, default.b end
end

local function Classify(r, g, b)
	local class = ClassFromColor(r, g, b)
	if class then return "class", class end
	if Near(r, 0.5) and Near(g, 0.5) and Near(b, 0.5) then return "tapped" end
	if r > 0.9 and g < 0.3 and b < 0.3 then return "hostile" end
	if r > 0.9 and g > 0.75 and b < 0.3 then return "neutral" end
	if r < 0.3 and g > 0.75 and b < 0.3 then return "friendly" end
	if r < 0.3 and g < 0.6 and b > 0.85 then return "player" end
	return "hostile"
end

local function ComputeColor(P, kind, name, status, inCombat, friendly)
	local npc = db.npcColors[name]
	if npc then return npc[1], npc[2], npc[3] end
	if db.threat and inCombat and (kind == "hostile" or kind == "neutral") then
		local c = db.colors
		local col
		if PL.isTank then
			if status == 3 then col = c.threatGood
			elseif status == 2 then col = c.threatMid
			elseif status == 1 then col = c.threatYellow
			else col = c.threatBad end
		else
			if status == 3 then col = c.threatBad
			elseif status == 2 then col = c.threatMid
			elseif status == 1 then col = c.threatYellow end
		end
		if col then return col[1], col[2], col[3] end
	end
	if kind == "class" then
		local col = friendly and db.colors.playerBar or db.colors.enemyPlayer
		return col[1], col[2], col[3]
	elseif kind == "enemyPlayer" then
		return db.colors.enemyPlayer[1], db.colors.enemyPlayer[2], db.colors.enemyPlayer[3]
	elseif kind == "player" then
		local col = friendly and db.colors.playerBar or db.colors.enemyPlayer
		return col[1], col[2], col[3]
	elseif kind == "friendly" then
		return db.colors.friendlyBar[1], db.colors.friendlyBar[2], db.colors.friendlyBar[3]
	end
	local col = db.colors[kind] or db.colors.hostile
	return col[1], col[2], col[3]
end

-- ===================================================================== aura tracking
-- auraDB[guid][key] = { kind = "d"|"b", name, icon, count, duration, expires, dtype, stealable,
--                       spellID, ccType, mine, casterGUID, casterName }
local auraDB, durCache, auraViewCache, unitAuraScanTime = {}, {}, {}, {}
local playerGUID
local guidInfo = {}     -- [guid] = { name, hp, max, raid, t }: lets a plate find its auras again
local nameCount, fullCount, hpCount, claimed = {}, {}, {}, {}
local targetSettleUntil = 0

local CC_ORDER = { "stun", "incap", "fear", "silence", "root", "disarm", "daze", "slow" }
local CC_PRIORITY = { stun = 8, incap = 7, fear = 6, silence = 5, root = 4, disarm = 3, daze = 2, slow = 1 }
local CC_LABEL = { stun = "STUN", incap = "INCAP", fear = "FEAR", silence = "SILENCE", root = "ROOT",
	disarm = "DISARM", daze = "DAZE", slow = "SLOW" }
local CC_SETTING = { stun = "ccStun", incap = "ccIncap", fear = "ccFear", silence = "ccSilence", root = "ccRoot",
	disarm = "ccDisarm", daze = "ccDaze", slow = "ccSlow" }
local CC_IDS = {
	stun = { 408, 853, 1833, 5211, 9005, 20549, 7922, 19577, 22570, 22703, 24394, 30283, 44572, 46968, 50519,
		89766, 90337, 91797, 91800, 102795, 105593, 107570, 108194, 113801, 115001, 117526, 118271, 118345,
		118905, 119072, 119381, 119392, 120086, 122242, 132168, 132169 },
	incap = { 99, 118, 605, 710, 1776, 2637, 3355, 6770, 9484, 19386, 19503, 20066, 28271, 28272, 31661, 33786,
		51514, 61305, 61721, 61780, 76780, 82691, 88625, 107079, 115078 },
	fear = { 1513, 2094, 5246, 5484, 5782, 6358, 6789, 8122, 10326, 20511, 64044, 105421, 115268, 118699, 130616 },
	silence = { 1330, 15487, 18498, 24259, 25046, 28730, 31935, 34490, 47476, 50613, 55021, 69179, 80483,
		81261, 102051, 115782, 116709, 129597 },
	root = { 122, 339, 4167, 19185, 33395, 45334, 50245, 54706, 63685, 64695, 87194, 90327, 96294, 102359,
		105771, 114404, 116706, 128405, 136634 },
	disarm = { 676, 50541, 51722, 64058, 91644, 117368, 126458 },
	daze = { 1604, 5116 },
	slow = { 116, 120, 1715, 2974, 3409, 3600, 8056, 12323, 15407, 31589, 45524, 50435, 58180, 61391, 116095 },
}
local CC_BY_SPELL = {}
for kind, ids in pairs(CC_IDS) do
	for _, id in ipairs(ids) do CC_BY_SPELL[id] = kind end
end
-- NPC versions of player spells have other ids but the same (localised) name.
local ccByName
local function BuildCCNames()
	ccByName = {}
	for _, kind in ipairs(CC_ORDER) do
		for _, id in ipairs(CC_IDS[kind]) do
			local name = GetSpellInfo(id)
			if name and not ccByName[name:lower()] then ccByName[name:lower()] = kind end
		end
	end
end
local CC_WORDS = { { "stun", "stun" }, { "silence", "silence" }, { "daze", "daze" }, { "knockdown", "stun" } }
local function CCFromSpell(spellID, spellName)
	local name = (spellName or ""):lower()
	local custom = db and (db.ccExtra[tostring(spellID)] or db.ccExtra[name])
	if custom then
		local kind = custom:match("^(%a+):")
		if CC_SETTING[kind] then return kind end
	end
	if spellID and CC_BY_SPELL[spellID] then return CC_BY_SPELL[spellID] end
	if name == "" then return nil end
	if not ccByName then BuildCCNames() end
	if ccByName[name] then return ccByName[name] end
	for _, word in ipairs(CC_WORDS) do
		if name:find(word[1], 1, true) then return word[2] end
	end
end
local function CCEnabled(cc) return cc and db[CC_SETTING[cc]] end
function PL.AddCC(text)
	text = (text or ""):match("^%s*(.-)%s*$")
	local spell, kind = text:match("^(.-)%s*:%s*(%a+)$")
	spell, kind = spell or text, (kind or "stun"):lower()
	if spell == "" or not CC_SETTING[kind] then return false end
	db.ccExtra[spell:lower()] = kind .. ":" .. spell
	return true
end

-- Extra entities (totems, pets, guardians, summons) remembered by GUID and by name.
local extraDB, extraDetected = {}, {}
-- Names seen on NPC-controlled units. Many ordinary enemies are Elementals, Demons or
-- guardians, so only player-controlled units may ever be hidden as pets or summons.
local extraNPC = {}
local CONTROL_PLAYER, CONTROL_NPC = 0x100, 0x200
local function MarkNPC(name)
	if not name or name == "" then return end
	local low = name:lower()
	extraNPC[low], extraDetected[low] = true, nil
end
local function Info(guid)
	local info = guidInfo[guid]
	if not info then info = {} guidInfo[guid] = info end
	info.t = GetTime()
	return info
end
local HOSTILE_FLAG = 0x40   -- COMBATLOG_OBJECT_REACTION_HOSTILE
local PET_FLAG = 0x1000     -- COMBATLOG_OBJECT_TYPE_PET (MoP 5.4)
local GUARDIAN_FLAG = 0x2000 -- COMBATLOG_OBJECT_TYPE_GUARDIAN

local EXTRA_RANK = { summon = 1, pet = 2, totem = 3 }
local function MarkExtra(name, category)
	if not name or name == "" or not category then return end
	local low = name:lower()
	local old = extraDetected[low]
	if not old or (EXTRA_RANK[category] or 0) > (EXTRA_RANK[old] or 0) then
		extraDetected[low] = category
	end
end

local function LearnExtraUnit(unit, guid, name)
	if not guid or not unit then return end
	local e = extraDB[guid]
	if not e then e = {} extraDB[guid] = e end
	e.name, e.t = name or e.name, GetTime()
	local ctype = UnitCreatureType and UnitCreatureType(unit)
	local critter = ctype and ctype:lower():find("critter")
	if not critter and not UnitIsPlayer(unit) and not UnitPlayerControlled(unit) then
		extraDB[guid] = nil
		MarkNPC(name)
		return
	end
	if ctype then
		local low = ctype:lower()
		if low:find("totem") then e.totem = true; MarkExtra(name, "totem") end
		if low == "pet" or low:find("non%-combat pet") or low:find("critter") then
			e.pet = true; MarkExtra(name, "pet")
		end
		if low == "demon" or low == "elemental" or low == "guardian" then
			e.guardian = true; MarkExtra(name, "summon")
		end
	end
	if (UnitIsOtherPlayersPet and UnitIsOtherPlayersPet(unit))
		or (UnitIsBattlePetCompanion and UnitIsBattlePetCompanion(unit)) then
		e.pet = true; MarkExtra(name, "pet")
	end
	if name and name:lower():find("totem") then e.totem = true; MarkExtra(name, "totem") end
end

local function ExtraCategory(guid, name)
	local low = (name or ""):lower()
	if extraNPC[low] then return nil end
	if low:find("totem") then return "totem" end
	if extraDetected[low] then return extraDetected[low] end
	local e = guid and extraDB[guid]
	if e then
		if e.totem then return "totem" end
		if e.pet then return "pet" end
		if e.summon or e.guardian then return "summon" end
	end
	return nil
end

local function ExtraHidden(guid, name)
	if not name or name == "" then return false end
	local listed = db.extraNames[name] ~= nil
	if db.extraListMode == "showOnly" then
		return ExtraCategory(guid, name) ~= nil and not listed
	end
	if listed then return true end
	local cat = ExtraCategory(guid, name)
	if cat == "totem" then return not db.showTotems end
	if cat == "pet" then return not db.showPets end
	if cat == "summon" then return not db.showSummons end
	return false
end

-- All wanted crowd control on a unit, most important first.
local function GetCCList(guid, now)
	local list = guid and auraDB[guid]
	if not list then return nil end
	local petGUID = UnitGUID("pet")
	local out
	for _, e in pairs(list) do
		if e.kind == "d" then
			local cc = e.ccType or CCFromSpell(e.spellID, e.name)
			local live = not (e.expires and e.expires > 0 and e.expires < now)
			-- a missed removal must not leave an untimed icon up for ever
			if (e.expires or 0) == 0 and e.applied and now - e.applied > 60 then live = false end
			local mine = e.mine or e.casterGUID == playerGUID or (e.casterGUID and e.casterGUID == petGUID)
			if live and CCEnabled(cc) and (not db.ccOnlyMine or mine) then
				e.ccType = cc
				out = out or {}
				out[#out + 1] = e
			end
		end
	end
	if out then
		table.sort(out, function(a, b)
			local pa, pb = CC_PRIORITY[a.ccType], CC_PRIORITY[b.ccType]
			if pa ~= pb then return pa > pb end
			if (a.expires or 0) ~= (b.expires or 0) then return (a.expires or 0) > (b.expires or 0) end
			return (a.name or "") < (b.name or "")
		end)
	end
	return out
end

local function InvalidateAuraView(guid)
	local cached = auraViewCache[guid]
	if cached then cached.nextUpdate = 0 end
end

local function GetEntry(guid, key, kind)
	local list = auraDB[guid]
	if not list then list = {} auraDB[guid] = list end
	local e = list[key]
	if not e then e = { kind = kind } list[key] = e end
	return e
end

local function BuffWanted(own, stealable)
	if db.buffMode == "all" then return true end
	if db.buffMode == "own" then return own end
	return db.buffMode == "stealable" and stealable
end

local function ScanUnitAuras(guid, unit, now)
	if unitAuraScanTime[guid] and now - unitAuraScanTime[guid] < 0.09 then return end
	unitAuraScanTime[guid] = now
	local list = auraDB[guid]
	if not list then list = {} auraDB[guid] = list end
	for _, e in pairs(list) do e.seen = false end
	LearnExtraUnit(unit, guid, UnitName(unit))
	local petGUID = UnitGUID("pet")

	-- Scan all debuffs: even when only our own are drawn as icons, other players'
	-- crowd control is needed for the CC indicator and its initiator name.
	for i = 1, 40 do
		local name, _, icon, count, dtype, duration, expires, caster, _, _, spellID = UnitDebuff(unit, i)
		if not name then break end
		local e = GetEntry(guid, "d" .. (spellID or name), "d")
		local casterGUID = caster and UnitGUID(caster)
		-- the caster is often unknown for other players, and without a pet petGUID is nil too
		local mine = casterGUID ~= nil and (casterGUID == playerGUID or casterGUID == petGUID)
		-- someone else's copy of the same spell must not replace yours
		if mine or not (e.seen and e.mine) then
			e.name, e.icon, e.count, e.dtype = name, icon, count or 0, dtype
			e.duration, e.expires, e.seen = duration or 0, expires or 0, true
			e.spellID = spellID
			e.casterGUID = casterGUID
			e.casterName = caster and UnitName(caster) or e.casterName
			e.mine = mine
			e.ccType = CCFromSpell(spellID, name)
		end
		if duration and duration > 0 and spellID then durCache[spellID] = duration end
	end

	if db.buffMode ~= "off" and UnitCanAttack("player", unit) then
		for i = 1, 40 do
			local name, _, icon, count, dtype, duration, expires, caster, stealable, _, spellID = UnitBuff(unit, i)
			if not name then break end
			local own = caster and UnitGUID(caster) == guid or false
			if BuffWanted(own, stealable) then
				local e = GetEntry(guid, "b" .. (spellID or name), "b")
				e.name, e.icon, e.count, e.dtype = name, icon, count or 0, dtype
				e.stealable, e.own = stealable and true or false, own
				e.duration, e.expires, e.seen = duration or 0, expires or 0, true
				e.spellID = spellID
				if duration and duration > 0 and spellID then durCache[spellID] = duration end
			end
		end
	end

	for key, e in pairs(list) do
		if not e.seen then list[key] = nil end
	end
	InvalidateAuraView(guid)
end

local function OnCombatLog(_, _, _, sub, _, srcGUID, srcName, _, _, dstGUID, dstName, dstFlags, dstRaidFlags, spellID, spellName, _, auraType, amount)
	if sub == "UNIT_DIED" or sub == "UNIT_DESTROYED" then
		auraDB[dstGUID], guidInfo[dstGUID], extraDB[dstGUID] = nil, nil, nil
		InvalidateAuraView(dstGUID)
		unitAuraScanTime[dstGUID] = nil
		return
	end
	-- Combat log flags tell us a unit is a pet / guardian without needing a target scan.
	if dstName and dstFlags then
		if bit.band(dstFlags, CONTROL_NPC) ~= 0 then MarkNPC(dstName)
		elseif bit.band(dstFlags, CONTROL_PLAYER) ~= 0 then
			if bit.band(dstFlags, PET_FLAG) ~= 0 then MarkExtra(dstName, "pet") end
			if bit.band(dstFlags, GUARDIAN_FLAG) ~= 0 then MarkExtra(dstName, "summon") end
		end
	end
	if sub == "SPELL_INTERRUPT" then
		-- for this event the last two values are the interrupted spell's id and name
		PL.OnInterrupt(dstGUID, dstName, srcName, amount)
		return
	end
	if not dstGUID or not sub:find("^SPELL_AURA_") then return end
	auraViewCache[dstGUID] = nil
	local cc = CCFromSpell(spellID, spellName)
	local mine = srcGUID == playerGUID or (srcGUID and srcGUID == UnitGUID("pet"))
	local kind
	if auraType == "DEBUFF" then
		-- Crowd control is tracked for every initiator, even with "only mine" debuffs.
		if db.debuffMode == "all" or mine or cc then kind = "d" end
	elseif auraType == "BUFF" then
		if db.buffMode ~= "off" and dstFlags and bit.band(dstFlags, HOSTILE_FLAG) ~= 0 then kind = "b" end
	end
	if not kind then return end
	local info = Info(dstGUID)
	if dstName then info.name = dstName end
	info.raid = nil
	local mark = bit.band(dstRaidFlags or 0, 0xFF)
	for i = 1, 8 do
		if mark == 2 ^ (i - 1) then info.raid = i end
	end
	local key = kind .. (spellID or spellName)
	-- another player's copy of your debuff must not take over or remove your icon
	if kind == "d" and not mine and not cc then
		local own = auraDB[dstGUID] and auraDB[dstGUID][key]
		if own and own.mine and not (own.expires and own.expires > 0 and own.expires < GetTime()) then return end
	end
	if sub == "SPELL_AURA_APPLIED" or sub == "SPELL_AURA_REFRESH" then
		local e = GetEntry(dstGUID, key, kind)
		local dur = durCache[spellID]
		e.name, e.icon = spellName, select(3, GetSpellInfo(spellID))
		e.count = e.count or 1
		e.spellID, e.ccType = spellID, cc
		e.applied = GetTime()
		e.casterGUID, e.casterName, e.mine = srcGUID, srcName, mine
		if kind == "b" then e.own = srcGUID == dstGUID end
		e.duration = dur or 0
		e.expires = dur and (GetTime() + dur) or 0
	elseif sub == "SPELL_AURA_APPLIED_DOSE" or sub == "SPELL_AURA_REMOVED_DOSE" then
		local e = auraDB[dstGUID] and auraDB[dstGUID][key]
		if e then e.count = amount or e.count end
	elseif sub == "SPELL_AURA_REMOVED" then
		local list = auraDB[dstGUID]
		if list then list[key] = nil end
	end
end

local function PurgeAuras()
	local now = GetTime()
	for guid, list in pairs(auraDB) do
		local any = false
		for key, e in pairs(list) do
			if e.expires and e.expires > 0 and e.expires < now - 1 then list[key] = nil else any = true end
		end
		if not any then
			auraDB[guid] = nil
			auraViewCache[guid] = nil
			unitAuraScanTime[guid] = nil
		end
	end
	for guid, info in pairs(guidInfo) do
		if not auraDB[guid] and now - info.t > 300 then guidInfo[guid] = nil end
	end
	for guid, e in pairs(extraDB) do
		if now - e.t > 600 then extraDB[guid] = nil end
	end
end

-- ===================================================================== plate parsing
local plates, platesSeen, platesRejected = {}, {}, {}

local function FirstOfType(objType, ...)
	for i = 1, select("#", ...) do
		local o = select(i, ...)
		if o and o.GetObjectType and o:GetObjectType() == objType then return o, i end
	end
end

local function ResolveParts(plate)
	local barFrame, nameFrame = plate:GetChildren()
	if not barFrame then return nil, "plate has no children" end
	if not barFrame.GetChildren then return nil, "first child is not a frame" end
	local healthbar, castbar = barFrame:GetChildren()
	if not (healthbar and castbar and healthbar:GetObjectType() == "StatusBar" and castbar:GetObjectType() == "StatusBar") then
		return nil, "barFrame does not contain two StatusBars (layout differs from 5.x)"
	end
	local threat, border, highlight, _, boss, raid, dragon = barFrame:GetRegions()
	local level = FirstOfType("FontString", barFrame:GetRegions())
	for _, region in ipairs({ barFrame:GetRegions() }) do
		local path = region:GetObjectType() == "Texture" and region:GetTexture()
		if type(path) == "string" and path:lower():find("raidtargetingicons") then raid = region break end
	end
	local nameFS = nameFrame and nameFrame.GetRegions and FirstOfType("FontString", nameFrame:GetRegions())
	if not nameFS then
		nameFS = FirstOfType("FontString", plate:GetRegions())
	end
	if not nameFS then return nil, "could not find the name text" end
	local _, _, cshield, cicon = castbar:GetRegions()
	local cname = FirstOfType("FontString", castbar:GetRegions())
	return {
		barFrame = barFrame, nameFrame = nameFrame, healthbar = healthbar, castbar = castbar,
		threat = threat, border = border, highlight = highlight, level = level,
		boss = boss, raid = raid, dragon = dragon, nameText = nameFS,
		castShield = cshield, castIcon = cicon, castName = cname,
	}
end

local function IsNamePlate(frame)
	local name = frame:GetName()
	if name then return name:match("^NamePlate%d+$") ~= nil end
	local region = frame:GetRegions()
	if region and region.GetObjectType and region:GetObjectType() == "Texture" then
		local tex = region:GetTexture()
		return type(tex) == "string" and tex:lower():find("nameplate%-border") ~= nil
	end
	return false
end

-- ===================================================================== plate widgets
-- StatusBar:SetStatusBarTexture reports nothing on this client, so test the file on a
-- plain texture first (SetTexture returns nil for a missing file).
do
	local probe = CreateFrame("Frame"):CreateTexture()
	function PL.TextureExists(path) return path and probe:SetTexture(path) and true or false end
end
local function SetBarTexture(bar, path)
	bar:SetStatusBarTexture(PL.TextureExists(path) and path or "Interface\\Buttons\\WHITE8X8")
end
local BACKDROP = { edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 }
local ROUND_BAR_TEXTURE = "Interface\\AddOns\\FISHPLATES\\images\\healthbar\\round_base.blp"
local ROUND_BORDER_TEXTURES = {
	[1] = "Interface\\AddOns\\FISHPLATES\\images\\healthbar\\round_border_1px.blp",
	[2] = "Interface\\AddOns\\FISHPLATES\\images\\healthbar\\round_border_2px.blp",
	[3] = "Interface\\AddOns\\FISHPLATES\\images\\healthbar\\round_border_3px.blp",
}

-- A soft glow that wraps the whole bar: four edges plus four rounded corners.
local GLOW_PIECES = {
	-- name, texcoord left, right, top, bottom
	{ "TL", 0, 1, 0, 1 }, { "TR", 1, 0, 0, 1 }, { "BL", 0, 1, 1, 0 }, { "BR", 1, 0, 1, 0 },
	{ "T", 0.97, 0.98, 0, 1 }, { "B", 0.97, 0.98, 1, 0 }, { "L", 0, 1, 0.97, 0.98 }, { "R", 1, 0, 0.97, 0.98 },
}

local function BuildGlow(c)
	local g = CreateFrame("Frame", nil, c)
	g:SetAllPoints(c)
	g.soft, g.line = {}, {}
	g.round = g:CreateTexture(nil, "BACKGROUND")
	g.round:SetTexture(IMG .. "glow_dot")
	g.round:SetBlendMode("ADD")
	g.round:SetPoint("CENTER", c, "CENTER", 0, 0)
	for _, piece in ipairs(GLOW_PIECES) do
		local t = g:CreateTexture(nil, "BACKGROUND")
		t:SetTexture(IMG .. "glow_corner")
		t:SetTexCoord(piece[2], piece[3], piece[4], piece[5])
		t:SetBlendMode("ADD")
		g.soft[piece[1]] = t
	end
	for _, side in ipairs({ "T", "B", "L", "R" }) do
		local t = g:CreateTexture(nil, "BORDER")
		t:SetTexture("Interface\\Buttons\\WHITE8X8")
		g.line[side] = t
	end
	g:Hide()
	return g
end

local function LayoutGlow(g, c)
	local size, line = max(0.01, db.glowSize), db.glowLine
	local o = db.borderSize > 0 and 1 or 0
	local top, bottom = db.glowSides ~= "bottom", db.glowSides ~= "top"
	local s = g.soft
	local function set(t, shown, p1, rp1, x1, y1, p2, rp2, x2, y2)
		t:ClearAllPoints()
		t:SetPoint(p1, c, rp1, x1, y1)
		if p2 then t:SetPoint(p2, c, rp2, x2, y2) end
		if shown then t:Show() else t:Hide() end
	end
	local r = o + line
	for _, key in ipairs({ "TL", "TR", "BL", "BR" }) do s[key]:SetSize(size, size) end
	set(s.TL, top and db.glowSize > 0, "BOTTOMRIGHT", "TOPLEFT", -r, r)
	set(s.TR, top and db.glowSize > 0, "BOTTOMLEFT", "TOPRIGHT", r, r)
	set(s.BL, bottom and db.glowSize > 0, "TOPRIGHT", "BOTTOMLEFT", -r, -r)
	set(s.BR, bottom and db.glowSize > 0, "TOPLEFT", "BOTTOMRIGHT", r, -r)
	s.T:SetHeight(size); s.B:SetHeight(size); s.L:SetWidth(size); s.R:SetWidth(size)
	set(s.T, top and db.glowSize > 0, "BOTTOMLEFT", "TOPLEFT", -r, r, "BOTTOMRIGHT", "TOPRIGHT", r, r)
	set(s.B, bottom and db.glowSize > 0, "TOPLEFT", "BOTTOMLEFT", -r, -r, "TOPRIGHT", "BOTTOMRIGHT", r, -r)
	local both = db.glowSides == "both"
	set(s.L, both and db.glowSize > 0, "TOPRIGHT", "TOPLEFT", -r, r, "BOTTOMRIGHT", "BOTTOMLEFT", -r, -r)
	set(s.R, both and db.glowSize > 0, "TOPLEFT", "TOPRIGHT", r, r, "BOTTOMLEFT", "BOTTOMRIGHT", r, -r)
	local l = g.line
	l.T:SetHeight(max(0.01, line)); l.B:SetHeight(max(0.01, line))
	l.L:SetWidth(max(0.01, line)); l.R:SetWidth(max(0.01, line))
	set(l.T, top and line > 0, "BOTTOMLEFT", "TOPLEFT", -r, o, "BOTTOMRIGHT", "TOPRIGHT", r, o)
	set(l.B, bottom and line > 0, "TOPLEFT", "BOTTOMLEFT", -r, -o, "TOPRIGHT", "BOTTOMRIGHT", r, -o)
	set(l.L, both and line > 0, "TOPRIGHT", "TOPLEFT", -o, o, "BOTTOMRIGHT", "BOTTOMLEFT", -o, -o)
	set(l.R, both and line > 0, "TOPLEFT", "TOPRIGHT", o, o, "BOTTOMLEFT", "BOTTOMRIGHT", o, -o)
end

local function ColorGlow(g, col)
	g.round:SetVertexColor(col[1], col[2], col[3])
	for _, t in pairs(g.soft) do t:SetVertexColor(col[1], col[2], col[3]) end
	for _, t in pairs(g.line) do t:SetVertexColor(col[1], col[2], col[3]) end
end

-- Particles travelling around the outside of the bar.
local function PerimeterPoint(d, w, h)
	if d < w then return d - w / 2, h / 2 end
	d = d - w
	if d < h then return w / 2, h / 2 - d end
	d = d - h
	if d < w then return w / 2 - d, -h / 2 end
	return -w / 2, -h / 2 + (d - w)
end

local function AnimateParticles(fx, elapsed)
	fx.phase = (fx.phase + elapsed * db.particleSpeed) % 1
	local c, style, n = fx.owner, fx.style, db.particleCount
	local w, h = c:GetWidth() + 4, c:GetHeight() + 4
	local around = 2 * (w + h)
	for i = 1, n do
		local t = fx.dots[i]
		local k = (i - 1) / n
		local x, y, a, size = 0, 0, 1, db.particleSize
		if style == "comet" then
			-- two heads, each with a fading tail
			local half = math.ceil(n / 2)
			local head = i <= half and 0 or 0.5
			local tail = ((i - 1) % half) / half
			x, y = PerimeterPoint(((fx.phase + head - tail * 0.16) % 1) * around, w, h)
			a, size = 1 - tail * 0.85, size * (1.2 - tail * 0.7)
		elseif style == "embers" then
			local life = (fx.phase * 3 + k * 7.31) % 1
			x = (((i * 0.618) % 1) - 0.5) * w
			y = h / 2 + life * size * 2
			a = 1 - life
		else
			x, y = PerimeterPoint(((fx.phase + k) % 1) * around, w, h)
			local twinkle = math.sin((fx.phase * 8 + k * 5) * math.pi * 2)
			a = 0.65 + 0.35 * twinkle
			if style == "stars" then size = size * (1.3 + 0.4 * twinkle) end
		end
		t:SetSize(size, size)
		t:ClearAllPoints()
		t:SetPoint("CENTER", c, "CENTER", x, y)
		t:SetAlpha(a)
	end
end

local function SetParticles(c, style, col)
	local level = c.health or c   -- c is the plate body, or the cast bar
	local fx = c.fx
	if not style or style == "off" then
		if fx then fx:Hide() end
		return
	end
	if not fx then
		fx = CreateFrame("Frame", nil, c)
		fx:SetAllPoints(c)
		fx:SetFrameLevel(level:GetFrameLevel() + 2)
		fx.owner, fx.phase, fx.dots = c, 0, {}
		fx:SetScript("OnUpdate", AnimateParticles)
		c.fx = fx
	end
	fx.style = style
	for i = 1, max(db.particleCount, #fx.dots) do
		local t = fx.dots[i]
		if not t then
			t = fx:CreateTexture(nil, "OVERLAY")
			t:SetBlendMode("ADD")
			fx.dots[i] = t
		end
		t:SetTexture(IMG .. (style == "stars" and "glow_star" or "glow_dot"))
		t:SetVertexColor(col[1], col[2], col[3])
		if i <= db.particleCount then t:Show() else t:Hide() end
	end
	fx:Show()
	AnimateParticles(fx, 0)
end

local function ShapeGlow(g, width, height)
	if db.glowShape == "round" then
		for _, t in pairs(g.soft) do t:Hide() end
		g.round:SetSize(width + db.glowSize * 6, height + db.glowSize * 5)
		g.round:Show()
	else
		g.round:Hide()
	end
end

local function LayoutMarker(c, width, height)
	local style, t = db.executeMarker, db.executeMarkerWidth
	local x = width * db.executeAt / 100
	local from, dir = "LEFT", 1
	if db.reverseFill then from, dir = "RIGHT", -1 end
	local col = db.colors.executeLine
	local ticks = style == "ticks"
	local m = c.marker
	m.line:ClearAllPoints()
	m.line:SetPoint("CENTER", c, from, dir * x, 0)
	m.line:SetSize(t, height)
	m.top:ClearAllPoints()
	m.top:SetPoint("BOTTOM", c, "TOP" .. from, dir * x, -2)
	m.top:SetSize(t, 6)
	m.bottom:ClearAllPoints()
	m.bottom:SetPoint("TOP", c, "BOTTOM" .. from, dir * x, 2)
	m.bottom:SetSize(t, 6)
	m.zone:ClearAllPoints()
	m.zone:SetPoint(from, c, from, 0, 0)
	m.zone:SetSize(max(1, x), height)
	for _, tex in ipairs({ m.line, m.top, m.bottom }) do tex:SetTexture(col[1], col[2], col[3], 0.95) end
	local exec = db.colors.execute
	m.zone:SetTexture(exec[1], exec[2], exec[3], 0.3)
	if style == "line" or style == "zoneline" then m.line:Show() else m.line:Hide() end
	if ticks then m.top:Show(); m.bottom:Show() else m.top:Hide(); m.bottom:Hide() end
	if style == "zone" or style == "zoneline" then m.zone:Show() else m.zone:Hide() end
end

local function MakeBar(parent)
	local bar = CreateFrame("StatusBar", nil, parent)
	bar:SetMinMaxValues(0, 1)
	bar:SetValue(1)
	bar.bg = bar:CreateTexture(nil, "BACKGROUND")
	bar.bg:SetAllPoints(bar)
	bar.bg:SetTexture(0, 0, 0, 0.6)
	bar.border = CreateFrame("Frame", nil, bar)
	bar.border:SetPoint("TOPLEFT", -1, 1)
	bar.border:SetPoint("BOTTOMRIGHT", 1, -1)
	bar.border:SetBackdrop(BACKDROP)
	bar.border:SetBackdropBorderColor(0, 0, 0, 1)
	bar.roundBorder = bar:CreateTexture(nil, "OVERLAY")
	bar.roundBorder:SetAllPoints(bar)
	bar.roundBorder:Hide()
	return bar
end

-- Target marks: an indicator at the ends of the bar, and a soft light above and below the bar.
do
local ROWS = { 1, 0.65, 0.35, 0.12 }   -- strength of each 1px row, from the bar outwards
local FADE = 0.22                      -- share of the width that fades out at each end

-- Target indicator art and placement as listed in Plater's TargetIndicators.
-- Two coords = left and right; four = top left, bottom left, bottom right, top right.
local BZ = "Interface\\"
local ARROWS = BZ .. "AddOns\\Plater\\media\\"
local function px(w, h, l, r, t, b) return { l / w, r / w, t / h, b / h } end
local QUAD = { { 0, 0.5, 0, 0.5 }, { 0, 0.5, 0.5, 1 }, { 0.5, 1, 0.5, 1 }, { 0.5, 1, 0, 0.5 } }
local MIRROR = { { 0, 1, 0, 1 }, { 1, 0, 0, 1 } }

PL.indicators = {
	{ key = "Silver", path = BZ .. "PETBATTLES\\PETBATTLEHUD", width = 6, height = 6, x = 1, y = 1, auto = true,
		coords = { px(1024, 512, 848, 868, 454, 474), px(1024, 512, 848, 868, 474, 495),
			px(1024, 512, 868, 889, 474, 495), px(1024, 512, 868, 889, 454, 474) } },
	{ key = "Gray Bold", path = BZ .. "ContainerFrame\\UI-Icon-QuestBorder", width = 10, height = 10, x = 2, y = 2,
		auto = true, gray = true, coords = QUAD },
	{ key = "Pins", path = BZ .. "ITEMSOCKETINGFRAME\\UI-ItemSockets", width = 4, height = 4, x = 2, y = 2, gray = true,
		coords = { px(256, 256, 145, 161, 3, 19), px(256, 256, 145, 161, 19, 3),
			px(256, 256, 161, 145, 19, 3), px(256, 256, 161, 145, 3, 19) } },
	{ key = "Ornament", path = BZ .. "PETBATTLES\\PETJOURNAL", width = 18, height = 12, x = 14, y = 0,
		hscale = 1.2, auto = true,
		coords = { px(512, 1024, 124, 161, 71, 99), px(512, 1024, 119, 156, 29, 57) } },
	{ key = "Epic", path = BZ .. "UNITPOWERBARALT\\WowUI_Horizontal_Frame", width = 6, height = 12, x = 3, y = 0,
		hscale = 1.2, auto = true, blend = "ADD",
		coords = { px(256, 64, 30, 40, 15, 49), px(256, 64, 40, 30, 15, 49) } },
}

function PL.IndicatorChoices()
	local out = {}
	for _, v in ipairs(PL.indicators) do
		if PL.TextureExists(v.path) then out[#out + 1] = { value = v.key, text = v.key } end
	end
	return out
end

-- the chosen art, falling back to Pins; nil only when this client lacks the file
local function Preset()
	local pick, pins
	for _, v in ipairs(PL.indicators) do
		if v.key == db.bracketStyle then pick = v end
		if v.key == "Pins" then pins = v end
	end
	if pick and PL.TextureExists(pick.path) then return pick end
	return PL.TextureExists(pins.path) and pins or nil
end

local function LayoutArt(c, v, barHeight)
	local scale = barHeight / (v.auto and v.height or 10)
	local w, h = v.width * scale * (v.wscale or 1), v.height * scale * (v.hscale or 1)
	local x, y = v.x * scale, v.y * scale
	local spots
	if #v.coords == 4 then
		spots = { { "TOPLEFT", -x, y }, { "BOTTOMLEFT", -x, -y }, { "BOTTOMRIGHT", x, -y }, { "TOPRIGHT", x, y } }
	else
		spots = { { "LEFT", -x, y }, { "RIGHT", x, y } }
	end
	local col = v.color
	for i, t in ipairs(c.brackets.art) do
		local q = spots[i]
		if q then
			t:SetTexture(v.path)
			t:SetTexCoord(unpack(v.coords[i]))
			t:SetSize(w, h)
			t:SetBlendMode(v.blend or "BLEND")
			t:SetDesaturated(v.gray and true or false)
			t:SetVertexColor(col and col[1] or 1, col and col[2] or 1, col and col[3] or 1)
			t:SetAlpha(v.alpha or 1)
			t:ClearAllPoints()
			t:SetPoint(q[1], c, q[1], q[2], q[3])
			t:Show()
		else
			t:Hide()
		end
	end
	PL.artRoom = x
end

function PL.BuildTargetMarks(c)
	c.brackets = CreateFrame("Frame", nil, c.overlay)
	c.brackets:SetAllPoints(c)
	c.brackets:Hide()
	c.brackets.art = {}
	for i = 1, 4 do
		c.brackets.art[i] = c.brackets:CreateTexture(nil, "OVERLAY")
		c.brackets.art[i]:Hide()
	end
	c.light = CreateFrame("Frame", nil, c)
	c.light:SetAllPoints(c)
	c.light:Hide()
	c.light.rows = {}
	for i = 1, #ROWS * 2 do
		c.light.rows[i] = { c.light:CreateTexture(nil, "BACKGROUND"), c.light:CreateTexture(nil, "BACKGROUND"),
			c.light:CreateTexture(nil, "BACKGROUND") }
		for _, t in ipairs(c.light.rows[i]) do t:SetTexture("Interface\\Buttons\\WHITE8X8") end
	end
end

function PL.LayoutTargetMarks(c, width, height)
	local art = Preset()
	if art then
		LayoutArt(c, art, height)
	else
		PL.artRoom = 0
		for _, t in ipairs(c.brackets.art) do t:Hide() end
	end
	local edge = db.showBorder and db.borderSize or 0
	local fade = math.max(1, math.floor(width * FADE + 0.5))
	for n, row in ipairs(c.light.rows) do
		local above = n <= #ROWS
		local step = above and n or n - #ROWS
		local point, rel = above and "BOTTOM" or "TOP", above and "TOP" or "BOTTOM"
		local y = (edge + step - 1) * (above and 1 or -1)
		local left, mid, right = row[1], row[2], row[3]
		for _, t in ipairs(row) do t:ClearAllPoints() t:SetHeight(1) end
		left:SetPoint(point .. "LEFT", c, rel .. "LEFT", 0, y)
		left:SetWidth(fade)
		right:SetPoint(point .. "RIGHT", c, rel .. "RIGHT", 0, y)
		right:SetWidth(fade)
		mid:SetPoint("LEFT", left, "RIGHT", 0, 0)
		mid:SetPoint("RIGHT", right, "LEFT", 0, 0)
	end
end

-- the light takes the bar's current colour, so threat colours carry through
function PL.UpdateTargetMarks(P, targeted)
	local c = P.c
	local brackets = targeted and db.targetBrackets and true or false
	if P.bracketsShown ~= brackets then
		P.bracketsShown = brackets
		if brackets then c.brackets:Show() else c.brackets:Hide() end
	end
	local light = targeted and db.targetEdgeLight and true or false
	local r, g, b = P.healthColorR, P.healthColorG, P.healthColorB
	local key = light and r and format("%.2f:%.2f:%.2f:%.2f", r, g, b, db.edgeLightAlpha) or ""
	if P.lightKey == key then return end
	P.lightKey = key
	if key == "" then c.light:Hide() return end
	for n, row in ipairs(c.light.rows) do
		local a = db.edgeLightAlpha * ROWS[n <= #ROWS and n or n - #ROWS]
		row[1]:SetGradientAlpha("HORIZONTAL", r, g, b, 0, r, g, b, a)
		row[2]:SetGradientAlpha("HORIZONTAL", r, g, b, a, r, g, b, a)
		row[3]:SetGradientAlpha("HORIZONTAL", r, g, b, a, r, g, b, 0)
	end
	c.light:Show()
end

-- room the target marks take beside the bar, so side icons stay clear of them
function PL.TargetRoom()
	local room = db.targetArrows and (db.arrowSize + db.arrowGap) or 0
	if db.targetBrackets then
		room = math.max(room, PL.artRoom or 0)
	end
	return room
end
end

local function BuildPlate(plate, parts)
	local P = parts
	P.plate = plate
	local c = CreateFrame("Frame", nil, plate)
	P.c = c
	c.health = MakeBar(c)
	c.health:SetAllPoints(c)
	c.health.shade = c.health:CreateTexture(nil, "OVERLAY")
	c.health.shade:SetAllPoints(c.health)
	c.health.shade:SetTexture("Interface\\Buttons\\WHITE8X8")
	c.health.shade:SetGradientAlpha("VERTICAL", 0, 0, 0, 0.45, 0, 0, 0, 0)
	c.health.spark = c.health:CreateTexture(nil, "OVERLAY")
	c.health.spark:SetTexture(1, 1, 1, 0.9)
	c.glow = BuildGlow(c)
	c.overlay = CreateFrame("Frame", nil, c)
	c.overlay:SetAllPoints(c)
	c.overlay:SetFrameLevel(c.health:GetFrameLevel() + 4)
	c.marker = CreateFrame("Frame", nil, c.overlay)
	c.marker:SetAllPoints(c)
	c.marker:SetFrameLevel(c.health:GetFrameLevel() + 3)
	c.marker.zone = c.marker:CreateTexture(nil, "BORDER")
	c.marker.line = c.marker:CreateTexture(nil, "ARTWORK")
	c.marker.top = c.marker:CreateTexture(nil, "ARTWORK")
	c.marker.bottom = c.marker:CreateTexture(nil, "ARTWORK")
	c.marker:Hide()
	c.name = c.overlay:CreateFontString(nil, "OVERLAY")
	c.hp = c.overlay:CreateFontString(nil, "OVERLAY")
	c.hp:SetJustifyH("CENTER")
	c.lvl = c.overlay:CreateFontString(nil, "OVERLAY")
	c.lvl:SetJustifyH("LEFT")

	c.cast = MakeBar(c)
	c.cast:Hide()
	c.castText = c.cast:CreateFontString(nil, "OVERLAY")
	c.castText:SetJustifyH("CENTER")
	c.castTime = c.cast:CreateFontString(nil, "OVERLAY")
	c.castSpark = c.cast:CreateTexture(nil, "OVERLAY")
	c.castSpark:SetTexture(IMG .. "glow_star")
	c.castSpark:SetBlendMode("ADD")
	c.castSpark:Hide()
	c.castTime:SetJustifyH("RIGHT")
	-- interrupt effect: a fill that opens from the centre, with a glow running ahead of it
	c.kickFill = c.cast:CreateTexture(nil, "BORDER")
	c.kickFill:SetPoint("CENTER", c.cast, "CENTER", 0, 0)
	c.kickFill:Hide()
	c.kickGlow = c.cast:CreateTexture(nil, "ARTWORK")
	c.kickGlow:SetTexture(IMG .. "glow_dot")
	c.kickGlow:SetBlendMode("ADD")
	c.kickGlow:SetPoint("CENTER", c.cast, "CENTER", 0, 0)
	c.kickGlow:Hide()
	c.castIconTex = c.cast:CreateTexture(nil, "ARTWORK")
	c.castIconTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	c.raidTex = c.overlay:CreateTexture(nil, "OVERLAY")
	c.raidTex:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
	c.raidTex:Hide()
	c.skullTex = c.overlay:CreateTexture(nil, "OVERLAY")
	c.skullTex:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
	c.skullTex:Hide()

	-- Enemy crowd control: a short row of spell icons beside the bar.
	c.ccFrame = CreateFrame("Frame", nil, c.overlay)
	c.ccFrame:SetAllPoints(c)
	c.ccFrame:Hide()
	c.ccIcons = {}
	c.ccText = c.ccFrame:CreateFontString(nil, "OVERLAY")

	-- Target arrows are placed on either side of the bar.
	c.arrowL = c.overlay:CreateTexture(nil, "OVERLAY")
	c.arrowL:SetRotation(-math.pi / 2)
	c.arrowL:Hide()
	c.arrowR = c.overlay:CreateTexture(nil, "OVERLAY")
	c.arrowR:SetRotation(math.pi / 2)
	c.arrowR:Hide()

	PL.BuildTargetMarks(c)

	c.auras = {}
	P.lastName = nil
end

local function GetAuraFrame(c, i)
	local a = c.auras[i]
	if a then return a end
	a = CreateFrame("Frame", nil, c.overlay)
	a.icon = a:CreateTexture(nil, "ARTWORK")
	a.icon:SetAllPoints(a)
	a.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	a.border = CreateFrame("Frame", nil, a)
	a.border:SetPoint("TOPLEFT", -1, 1)
	a.border:SetPoint("BOTTOMRIGHT", 1, -1)
	a.border:SetBackdrop(BACKDROP)
	a.border:SetBackdropBorderColor(0, 0, 0, 1)
	a.textFrame = CreateFrame("Frame", nil, a)
	a.textFrame:SetAllPoints(a)
	a.textFrame:SetFrameLevel(a:GetFrameLevel() + 3)
	a.time = a.textFrame:CreateFontString(nil, "OVERLAY")
	a.time:SetPoint("CENTER", a, "CENTER", 0, 0)
	a.count = a.textFrame:CreateFontString(nil, "OVERLAY")
	a.count:SetPoint("BOTTOMRIGHT", a, "BOTTOMRIGHT", 1, 0)
	a.kindBadge = a.textFrame:CreateFontString(nil, "OVERLAY")
	a.kindBadge:SetPoint("TOPLEFT", a, "TOPLEFT", 1, -1)
	a.kindBadge:SetJustifyH("LEFT")
	c.auras[i] = a
	return a
end

local function StyleAuraFonts(a)
	StyleText(a.time, Sized("auraTextSize"), "aura")
	local stack = db.stackSize > 0 and db.stackSize or max(8, floor(Sized("auraTextSize") * 0.8))
	StyleText(a.count, stack, "stack")
end

local function SizeAura(c, i, size)
	local a = c.auras[i]
	local wide = db.auraShape == "wide"
	local height = wide and floor(size * 0.7 + 0.5) or size
	a:SetSize(size, height)
	if wide then a.icon:SetTexCoord(0.08, 0.92, 0.2, 0.8) else a.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
	if a.glow then a.glow:SetSize(size * 1.85, height * 1.85) end
	a:ClearAllPoints()
	StyleAuraFonts(a)
	if a.kindBadge then SetFont(a.kindBadge, max(7, floor(height * 0.42)), "OUTLINE") end
	return a, height
end

-- Debuffs (1..n) are centred above the bar; separate enemy buffs (n+1..n+nb) go where buffPos says.
local function PlaceAuras(c, n, nb, showHealthText, leftPad, rightPad)
	if c.auraKey and c.akN == n and c.akB == nb and c.akH == showHealthText
		and c.akL == leftPad and c.akR == rightPad then return end
	c.auraKey, c.akN, c.akB, c.akH, c.akL, c.akR = true, n, nb, showHealthText, leftPad, rightPad
	local size, gap = db.auraSize, db.auraGap
	local total = n * size + (n - 1) * gap
	local yoff = 5 + db.auraYOffset
	local N = c.U or db
	if N.showName and N.namePos == "above" then yoff = yoff + (c.nameSizeNow or Sized("nameSize")) + 2 end
	if showHealthText and db.healthTextPosition == "above" then
		yoff = yoff + (c.hpSizeNow or Sized("hpSize")) + 5
	end
	local rowHeight = 0
	for i = 1, n do
		local a, height = SizeAura(c, i, size)
		rowHeight = height
		a:SetPoint("BOTTOMLEFT", c, "TOP", -total / 2 + (i - 1) * (size + gap) + db.auraXOffset, yoff)
	end
	local bsize = db.buffSize > 0 and db.buffSize or size
	local btotal = nb * bsize + (nb - 1) * gap
	local ox, oy = db.buffOffsetX, db.buffOffsetY
	for i = 1, nb do
		local a = SizeAura(c, n + i, bsize)
		local step = (i - 1) * (bsize + gap)
		if db.buffPos == "left" then
			a:SetPoint("RIGHT", c, "LEFT", -leftPad - step + ox, oy)
		elseif db.buffPos == "right" then
			a:SetPoint("LEFT", c, "RIGHT", rightPad + step + ox, oy)
		else
			local above = n > 0 and rowHeight + 4 or 0
			a:SetPoint("BOTTOMLEFT", c, "TOP", -btotal / 2 + step + ox, yoff + above + oy)
		end
	end
end

local function PlaceCastBar(c)
	if db.castAttach == "attached" then
		-- same width as the health bar, so the two stack symmetrically
		c.cast:SetWidth(c:GetWidth())
		c.cast:ClearAllPoints()
		c.cast:SetPoint("TOP", c, "BOTTOM", 0, -db.castGap)
		return
	end
	c.cast:SetWidth(c:GetWidth() + db.castExtraWidth)
	local nameSize = c.nameSizeNow or Sized("nameSize")
	-- cast bar sits under the name when the name is below the bar
	local N = c.U or db
	local castY = (N.namePos == "above" or not N.showName) and -4 or -(nameSize + 8)
	c.cast:ClearAllPoints()
	c.cast:SetPoint("TOP", c, "BOTTOM", db.castOffsetX, castY + db.castOffsetY)
end

-- Name and health text can be sized and outlined per unit type.
local function ApplyUnitFonts(P, U)
	local c = P.c
	c.nameSizeNow = U.nameSize > 0 and U.nameSize or Sized("nameSize")
	c.hpSizeNow = U.hpSize > 0 and U.hpSize or Sized("hpSize")
	StyleText(c.name, c.nameSizeNow, "name", U.nameOutline ~= "global" and U.nameOutline or nil,
		nil, U.nameAlpha > 0 and U.nameAlpha or nil)
	c.U = U
	if U.nameShadow == "on" then
		c.name:SetShadowColor(0, 0, 0, 0.9)
		c.name:SetShadowOffset(1, -1)
	elseif U.nameShadow == "off" then
		c.name:SetShadowOffset(0, 0)
	end
	if db.keepOnScreen ~= "off" then
		local m = db.screenMargin
		local above = db.auraSize + 8 + (U.namePos == "above" and c.nameSizeNow or 0)
		local below = (U.namePos == "below" and c.nameSizeNow + 4 or 0) + db.castHeight + 6
		c:SetClampRectInsets(-m, m, above + m, -(below + m))
	end
	local outline = U.hpOutline ~= "global" and U.hpOutline or db.hpOutline
	StyleText(c.hp, c.hpSizeNow, "hp", outline, db.hpFont, U.hpAlpha > 0 and U.hpAlpha or nil)
	local shadow = db.hpShadow == "on" or (db.hpShadow == "global" and (db.fontShadow or outline == "SHADOW"))
	if shadow then
		c.hp:SetShadowColor(0, 0, 0, 0.9)
		c.hp:SetShadowOffset(db.hpShadowDistance, -db.hpShadowDistance)
	else
		c.hp:SetShadowOffset(0, 0)
	end
	PlaceCastBar(c)
	c.auraKey = nil
end

local function ApplyNameAnchor(P)
	local c = P.c
	local N = c.U or db
	c.name:ClearAllPoints()
	c.name:SetJustifyH("CENTER")
	c.name:SetWidth(N.nameWidth)
	if P.nameOnly then
		c.name:SetPoint("CENTER", c, "CENTER", N.nameOffsetX, N.nameOffsetY)
	elseif N.namePos == "above" then
		local yOffset = 3 + N.nameOffsetY
		if db.healthTextPosition == "above" then yOffset = yOffset + (c.hpSizeNow or Sized("hpSize")) + 6 end
		c.name:SetPoint("BOTTOM", c, "TOP", N.nameOffsetX, yOffset)
	else
		local drop = 0
		if db.castAttach == "attached" and db.showCast and not P.noCast
			and (db.castNameSpace == "reserve" or P.casting) then
			drop = db.castHeight + db.castGap + 1
		end
		c.name:SetPoint("TOP", c, "BOTTOM", N.nameOffsetX, -3 - drop + N.nameOffsetY)
	end
end

-- Everything UpdatePlate remembers to avoid redundant widget calls.
local CACHE_KEYS = {
	"lastNameText", "nameAnchorKey", "nameOnly", "healthVisible", "lastHealthFraction",
	"healthColorR", "healthColorG", "healthColorB", "lastHealthText", "hpColorR", "hpColorG", "hpColorB",
	"lastLevelText", "levelColorR", "levelColorG", "levelColorB", "nameColorR", "nameColorG", "nameColorB",
	"bgR", "bgG", "bgB", "bgA", "bgShape", "borderColorR", "borderColorG", "borderColorB",
	"lastScale", "lastAlpha", "arrowsShown", "bracketsShown", "lightKey", "castProgress", "castColorR", "castColorG", "castColorB",
	"lastCastName", "lastCastTime", "castIconTexture", "raidLeft", "nextAuraUpdate", "aurasHidden", "plateVisible", "glowKey", "clamped", "borderVisible", "sparkPos",
	"unitFontKey", "markerShown", "fxKey", "castFxKey", "ccKey", "lastCCText",
}

-- Friendly plates that should overlap while enemies stack are shrunk to almost nothing. The
-- client picks and stacks by the plate's rectangle, and can only be changed out of combat.
function PL.Shrinks(group)
	if group == "Enemy" or db["stack" .. group] ~= "overlap" then return false end
	local ok, motion = pcall(GetCVar, "nameplateMotion")
	return ok and (motion == "1" or motion == "2")
end

-- The client pins a plate by two opposite corners, which fixes its size and makes SetSize
-- do nothing. Pinning it by the centre to the same anchor lets it follow with our size.
function PL.SetPlateSize(plate, w, h)
	local P = plate.PL
	if plate:GetNumPoints() >= 2 then
		local _, anchor = plate:GetPoint(1)
		if not anchor then return end   -- nothing to follow: leave the plate alone
		P.anchor = anchor
		plate:ClearAllPoints()
		plate:SetPoint("CENTER", anchor, "CENTER", 0, 0)
	end
	plate:SetSize(w, h)
end

-- Our drawing follows the client's anchor, so it does not move when the plate is resized.
function PL.AnchorVisual(plate)
	local P = plate.PL
	local c = P.c
	local target = plate
	if not P.preview then
		local _, anchor = plate:GetPoint(1)
		target = anchor or P.anchor or plate
	end
	local x, y = P.preview and 0 or db.xOffset, P.preview and 0 or db.yOffset
	if P.visualTarget == target and P.visualX == x and P.visualY == y then return end
	P.visualTarget, P.visualX, P.visualY = target, x, y
	c:ClearAllPoints()
	c:SetPoint("CENTER", target, "CENTER", x, y)
end

function PL.ApplyPlateSize(plate)
	local P = plate.PL
	local shrink = PL.Shrinks(P.sizeGroup or "Enemy")
	if shrink then
		P.shrunk, P.wantW, P.wantH = true, 0.5, 0.5
	elseif P.shrunk and PL.baseW then
		P.wantW, P.wantH = PL.baseW, PL.baseH   -- give a shrunken plate its normal size back
	end
	PL.HoldSize(plate)
	PL.AnchorVisual(plate)
end

-- Puts our size back if the client has changed it. Cheap enough to run every frame.
function PL.HoldSize(plate)
	local P = plate.PL
	if P.sizing or not P.wantW or (InCombatLockdown and InCombatLockdown()) then return end
	if math.abs(plate:GetWidth() - P.wantW) > 0.6 or math.abs(plate:GetHeight() - P.wantH) > 0.6 then
		P.sizing = true
		PL.SetPlateSize(plate, P.wantW, P.wantH)
		P.sizing = nil
	end
end

-- Called just before combat locks the plates, and whenever one is hidden out of combat:
-- unused plates go back to the enemy size, because any of them may come back as an enemy.
function PL.PrepareSizes()
	if InCombatLockdown and InCombatLockdown() then return end
	for i = 1, #plates do
		local plate = plates[i]
		if not plate:IsShown() then plate.PL.sizeGroup = nil end
		PL.ApplyPlateSize(plate)
	end
end

local function LayoutPlate(plate, inCombat)
	local P = plate.PL
	if not P then return end
	local c = P.c
	inCombat = inCombat and true or false
	local width = inCombat and db.combatWidth or db.width
	local height = inCombat and db.combatHeight or db.height
	local tex = ResolveMedia("statusbar", db.texture, defaults.texture)
	c:SetSize(width, height)
	c:ClearAllPoints()
	P.visualTarget = nil
	PL.AnchorVisual(plate)

	if db.barShape == "rounded" then
		c.health:SetStatusBarTexture(ROUND_BAR_TEXTURE)
		c.health.border:Hide()
		if db.borderSize > 0 then
			local borderIndex = min(3, max(1, floor(db.borderSize + 0.5)))
			c.health.roundBorder:SetTexture(ROUND_BORDER_TEXTURES[borderIndex])
			c.health.roundBorder:SetVertexColor(0, 0, 0, 1)
			c.health.roundBorder:Show()
		else
			c.health.roundBorder:Hide()
		end
	else
		SetBarTexture(c.health, tex)
		c.health.roundBorder:Hide()
		if db.borderSize > 0 then
			c.health.border:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = db.borderSize })
			c.health.border:Show()
		else
			c.health.border:Hide()
		end
	end
	SetBarTexture(c.cast, tex)
	local cbg = db.colors.castBackground
	c.cast.bg:SetTexture(cbg[1], cbg[2], cbg[3], 0.9)
	c.health.bg:SetVertexColor(1, 1, 1, 1)
	if c.health.SetReverseFill then c.health:SetReverseFill(db.reverseFill) end
	c.health.spark:SetSize(2, height)
	if db.barSpark then c.health.spark:Show() else c.health.spark:Hide() end
	if db.barShade then c.health.shade:Show() else c.health.shade:Hide() end
	if db.showBorder then c.cast.border:Show() else c.cast.border:Hide() end
	c.cast:SetSize(width + db.castExtraWidth, db.castHeight)
	PlaceCastBar(c)
	-- spell icon sits beside the cast bar and matches its height (bar plus border)
	c.castIconTex:SetSize(db.castHeight + 2, db.castHeight + 2)
	c.castIconTex:ClearAllPoints()
	if db.castIconSide == "right" then
		c.castIconTex:SetPoint("LEFT", c.cast, "RIGHT", 2 + db.castIconOffsetX, db.castIconOffsetY)
	else
		c.castIconTex:SetPoint("RIGHT", c.cast, "LEFT", -2 + db.castIconOffsetX, db.castIconOffsetY)
	end
	-- name and health fonts are applied per unit type in UpdatePlate
	c.nameSizeNow, c.hpSizeNow = nil, nil
	StyleText(c.name, Sized("nameSize"), "name")
	StyleText(c.hp, Sized("hpSize"), "hp", nil, db.hpFont)
	StyleText(c.lvl, Sized("levelSize"), "level")
	StyleText(c.castText, Sized("castTextSize"), "cast")
	StyleText(c.castTime, Sized("castTimeSize"), "castTime")

	local arrowTexture = "Interface\\AddOns\\FISHPLATES\\Arrows\\" .. (db.arrow or defaults.arrow) .. ".tga"
	c.arrowL:SetTexture(arrowTexture)
	c.arrowR:SetTexture(arrowTexture)
	c.hp:ClearAllPoints()
	if db.healthTextPosition == "above" then
		c.hp:SetPoint("BOTTOM", c, "TOP", db.healthTextOffsetX, 3 + db.healthTextOffsetY)
	elseif db.healthTextPosition == "below" then
		c.hp:SetPoint("TOP", c, "BOTTOM", db.healthTextOffsetX, -3 + db.healthTextOffsetY)
	elseif db.healthTextPosition == "left" then
		c.hp:SetPoint("LEFT", c, "LEFT", 3 + db.healthTextOffsetX, db.healthTextOffsetY)
	elseif db.healthTextPosition == "right" then
		c.hp:SetPoint("RIGHT", c, "RIGHT", -3 + db.healthTextOffsetX, db.healthTextOffsetY)
	else
		c.hp:SetPoint("CENTER", c, "CENTER", db.healthTextOffsetX, db.healthTextOffsetY)
	end
	c.lvl:ClearAllPoints()
	local lx, ly = db.levelOffsetX, db.levelOffsetY
	if db.levelPos == "inright" then
		c.lvl:SetPoint("RIGHT", c, "RIGHT", -2 + lx, ly)
	elseif db.levelPos == "left" then
		c.lvl:SetPoint("RIGHT", c, "LEFT", -3 + lx, ly)
	elseif db.levelPos == "right" then
		c.lvl:SetPoint("LEFT", c, "RIGHT", 3 + lx, ly)
	else
		c.lvl:SetPoint("LEFT", c, "LEFT", 2 + lx, ly)
	end
	c.castText:ClearAllPoints()
	-- same room on both sides keeps the name centred, clear of the timer on the right
	local side = db.castTimer and 19 or 2
	c.castText:SetPoint("LEFT", c.cast, "LEFT", side + db.castTextOffsetX, db.castTextOffsetY)
	c.castText:SetPoint("RIGHT", c.cast, "RIGHT", -side + db.castTextOffsetX, db.castTextOffsetY)
	c.castTime:ClearAllPoints()
	c.castTime:SetPoint("RIGHT", c.cast, "RIGHT", -2 + db.castTimeOffsetX, db.castTimeOffsetY)

	local ar, gap = db.arrowSize, db.arrowGap
	c.arrowL:SetSize(ar, ar); c.arrowR:SetSize(ar, ar)
	c.arrowL:ClearAllPoints(); c.arrowL:SetPoint("RIGHT", c, "LEFT", -gap, 0)
	c.arrowR:ClearAllPoints(); c.arrowR:SetPoint("LEFT", c, "RIGHT", gap, 0)
	PL.LayoutTargetMarks(c, width, height)
	P.lightKey = nil
	local beside = PL.TargetRoom()   -- room taken by arrows or brackets

	c.raidTex:SetSize(db.raidSize, db.raidSize)
	c.raidTex:ClearAllPoints()
	if db.raidPos == "right" then
		c.raidTex:SetPoint("LEFT", c, "RIGHT", beside + 2 + db.raidOffsetX, db.raidOffsetY)
	elseif db.raidPos == "top" then
		c.raidTex:SetPoint("BOTTOM", c, "TOP", db.raidOffsetX, db.auraSize + db.fontSize + 14 + db.raidOffsetY)
	else
		c.raidTex:SetPoint("RIGHT", c, "LEFT", -beside - 2 + db.raidOffsetX, db.raidOffsetY)
	end
	c.skullTex:SetSize(height + 6, height + 6)
	c.skullTex:ClearAllPoints()
	c.skullTex:SetPoint("LEFT", c, "RIGHT", beside + 2, 0)

	StyleText(c.ccText, db.ccFontSize, "cc")
	for _, f in ipairs(c.ccIcons) do
		f:SetSize(db.ccIconSize, db.ccIconSize)
		StyleText(f.time, db.ccTimeSize, "ccTime")
	end

	if db.keepOnScreen == "off" then
		c:SetClampedToScreen(false)
	else
		-- reserve room for auras above and name / cast bar below
		local m = db.screenMargin
		local above = db.auraSize + 8 + (db.namePos == "above" and Sized("nameSize") or 0)
		local below = (db.namePos == "below" and Sized("nameSize") + 4 or 0) + db.castHeight + 6
		c:SetClampRectInsets(-m, m, above + m, -(below + m))
	end

	LayoutGlow(c.glow, c)
	ShapeGlow(c.glow, width, height)
	LayoutMarker(c, width, height)
	-- BUG FIX: SetBackdrop resets the border to white, so every cache must be dropped.
	for _, key in ipairs(CACHE_KEYS) do P[key] = nil end
	c.auraKey = nil
	P.layoutCombat = inCombat
end

local function HideBlizzard(P)
	local inCombat = InCombatLockdown and InCombatLockdown()
	local function kill(f)
		if not f then return end
		if db.hideMode == "alpha" or inCombat then
			if f:GetAlpha() ~= 0 then f:SetAlpha(0) end
		elseif f:IsShown() then
			f:Hide()
		end
	end
	kill(P.barFrame)
	kill(P.nameFrame)
end

local function SkinPlate(plate)
	if platesSeen[plate] then return end
	local parts, why = ResolveParts(plate)
	if not parts then
		if not platesRejected[plate] then
			platesRejected[plate] = true
			PL.badPlates = (PL.badPlates or 0) + 1
			PL.lastReason = why
		end
		return
	end
	platesSeen[plate] = true
	if not PL.baseW then
		local w, h = plate:GetWidth(), plate:GetHeight()
		if w > 1 and h > 1 then PL.baseW, PL.baseH = w, h end
	end
	-- an older copy of the addon already drew on this plate: hide its frames
	if plate.PL and plate.PL.c then plate.PL.c:Hide() end
	plate.PL = parts
	BuildPlate(plate, parts)
	LayoutPlate(plate, UnitAffectingCombat("player"))
	HideBlizzard(parts)
	local function rehide() HideBlizzard(parts) end
	if parts.barFrame then parts.barFrame:HookScript("OnShow", rehide) end
	if parts.nameFrame then parts.nameFrame:HookScript("OnShow", rehide) end
	-- A reused plate still wears the previous unit's look: keep ours hidden until
	-- it has been updated, which happens on the next frame.
	local function Stale(P)
		P.c:Hide()
		P.plateVisible, P.fresh = nil, true
		P.fadeNext, P.fadeStart = true, nil
	end
	Stale(parts)
	plate:HookScript("OnShow", function(self)
		if self.PL then
			HideBlizzard(self.PL)
			Stale(self.PL)
		end
	end)
	plate:HookScript("OnHide", function(self)
		local P = self.PL
		if P then
			Stale(P)
			PL.Remember(P)
			P.guid, P.lastName, P.unit, P.isTarget, P.nextScan = nil, nil, nil, false, nil
			P.gameAlpha, P.kickStart = nil, nil
			P.castDone, P.doneStart = nil, nil
			if not (InCombatLockdown and InCombatLockdown()) then
				P.sizeGroup = nil
				PL.ApplyPlateSize(self)
			end
		end
	end)
	plate:HookScript("OnSizeChanged", PL.HoldSize)
	plates[#plates + 1] = plate
end

-- ===================================================================== per-plate update
-- A neutral mob you have nothing to do with: not your target, unhurt, not fighting
-- you, not casting, and without your debuff or crowd control on it.
local function IsIdleNeutral(P, now)
	if P.preview then return not (P.fakeTarget or P.plate.state.low) end
	if P.isTarget or ThreatStatus(P.threat) > 0 or P.castbar:IsShown() then return false end
	local _, hpMax = P.healthbar:GetMinMaxValues()
	if P.healthbar:GetValue() < hpMax then return false end
	-- the client turns the name red once the mob is in combat with you
	local r, g, b = P.nameText:GetTextColor()
	if r and r > 0.9 and g < 0.2 and b < 0.2 then return false end
	for _, e in pairs(P.guid and auraDB[P.guid] or {}) do
		if e.kind == "d" and (e.mine or e.ccType)
			and (not e.expires or e.expires == 0 or e.expires > now) then return false end
	end
	return true
end

local sideCache = {}     -- [name] = true if friendly, false if attackable (learned from target/mouseover)
local groupClasses = {}
PL.showFriends = false
local classColorSyncPending = false
local friendlyNameplateSyncPending = false
local function SyncFriendlyNameplates()
	if InCombatLockdown and InCombatLockdown() then
		friendlyNameplateSyncPending = true
		return
	end
	friendlyNameplateSyncPending = false
	local enabled = db.showFriendlyPlates and 1 or 0
	if GetCVar("nameplateShowFriends") ~= nil then
		SetCVar("nameplateShowFriends", enabled)
	end
	PL.showFriends = enabled == 1
end

local function SyncFriendlyClassColor()
	if InCombatLockdown and InCombatLockdown() then
		classColorSyncPending = true
		return
	end
	classColorSyncPending = false
	local enabled = 1
	for _, cvar in ipairs({
		"ShowClassColorInFriendlyNameplate",
		"nameplateShowFriendlyClassColor",
		"ShowClassColorInNameplate",
	}) do
		if GetCVar(cvar) ~= nil then
			SetCVar(cvar, enabled)
		end
	end
end

function PL.OnInterrupt(guid, name, who, spell)
	if not db.interruptFlash or not guid then return end
	local found, candidate, count = nil, nil, 0
	for i = 1, #plates do
		local P = plates[i].PL
		if plates[i]:IsShown() then
			if P.guid == guid then found = P break end
			if not P.guid and P.castVisible and P.lastName == name then candidate, count = P, count + 1 end
		end
	end
	found = found or (count == 1 and candidate)
	if not found then return end
	found.kickStart = GetTime()
	found.castDone, found.doneStart = nil, nil
	found.kickText = who and who:gsub("%-.*$", "") or "Interrupted"
end

-- Player classes are only readable for some units, so remember every one we come across.
local classCache, classCount = {}, 0
local function ShortName(name) return (name:gsub("%s*%(%*%)$", ""):gsub("%-.*$", "")) end

-- NPC names longer than "limit" letters: "initials" K. E. Guard | "last" Guard | "first" Kor'kron
do
	local SMALL = { of = true, the = true, ["and"] = true, de = true, la = true }
	local CHAR = "[%z\1-\127\192-\253][\128-\191]*"
	function PL.AbbrevName(name, style, limit)
		if not style or style == "off" then return name end
		local _, letters = name:gsub(CHAR, "")
		if letters <= (limit or 14) then return name end
		local words = {}
		for word in name:gmatch("%S+") do words[#words + 1] = word end
		local n = #words
		if n < 2 then return name end
		if style == "last" then return words[n] end
		if style == "first" then return words[1] end
		local out = {}
		for i = 1, n - 1 do
			if not SMALL[words[i]:lower()] then out[#out + 1] = words[i]:match(CHAR) .. "." end
		end
		out[#out + 1] = words[n]
		return table.concat(out, " ")
	end
end
local function LearnClass(name, class)
	if not name or not class or not RAID_CLASS_COLORS[class] then return end
	name = ShortName(name)
	if not classCache[name] then
		if classCount >= 3000 then wipe(classCache); classCount = 0 end
		classCount = classCount + 1
	end
	classCache[name] = class
end
local function LearnUnit(unit)
	if UnitExists(unit) and UnitIsPlayer(unit) then
		local _, class = UnitClass(unit)
		LearnClass(UnitName(unit), class)
	end
end
local function LearnGUID(guid, name)
	if not guid or guid == "" or not name or not GetPlayerInfoByGUID then return end
	local _, class = GetPlayerInfoByGUID(guid)
	LearnClass(name, class)
end
local function LearnGuild()
	if not GetNumGuildMembers then return end
	for i = 1, (GetNumGuildMembers() or 0) do
		local name, _, _, _, _, _, _, _, _, _, class = GetGuildRosterInfo(i)
		LearnClass(name, class)
	end
end

-- Lists the client already holds that include a class, so no mouseover is needed.
do
local classByLocal
local function ClassToken(localName)
	if not classByLocal then
		classByLocal = {}
		for _, t in ipairs({ LOCALIZED_CLASS_NAMES_MALE or {}, LOCALIZED_CLASS_NAMES_FEMALE or {} }) do
			for token, name in pairs(t) do classByLocal[name] = token end
		end
	end
	return localName and classByLocal[localName]
end
function PL.LearnFriends()
	if not GetNumFriends then return end
	for i = 1, (GetNumFriends() or 0) do
		local name, _, class = GetFriendInfo(i)
		LearnClass(name, ClassToken(class))
	end
end
function PL.LearnWho()
	if not GetNumWhoResults then return end
	for i = 1, (GetNumWhoResults() or 0) do
		local name, _, _, _, _, _, token = GetWhoInfo(i)
		LearnClass(name, token)
	end
end
function PL.LearnScoreboard()
	if not GetNumBattlefieldScores then return end
	for i = 1, (GetNumBattlefieldScores() or 0) do
		local name, _, _, _, _, _, _, _, token = GetBattlefieldScore(i)
		LearnClass(name, token)
	end
end
end

local function RefreshGroupClasses()
	groupClasses = {}
	local function remember(unit)
		if not UnitExists(unit) or not UnitIsPlayer or not UnitIsPlayer(unit) then return end
		local name = UnitName(unit)
		local _, class = UnitClass(unit)
		if name and class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class] then
			groupClasses[name] = class
			LearnClass(name, class)
			sideCache[name] = true
		end
	end
	remember("player")
	for i = 1, 4 do remember("party" .. i) end
	for i = 1, 40 do remember("raid" .. i) end
end

local function IsFriendly(kind, name)
	if kind == "friendly" or kind == "player" then return true end
	if kind == "class" then
		-- Class-coloured plates are ambiguous. If friendly plates are off, it must be an enemy.
		if not PL.showFriends then return false end
		local known = sideCache[name]
		return known ~= false
	end
	return false
end

local function RaidIndex(P)
	if not (P.raid and P.raid:IsShown()) then return nil end
	local x, y = P.raid:GetTexCoord()
	if not x or not y then return nil end
	return floor(x * 4 + 0.5) + floor(y * 4 + 0.5) * 4 + 1
end

local function HealthKey(name, hp, hpMax) return name .. ":" .. tostring(hp) .. "/" .. tostring(hpMax) end

-- One pass over the visible plates before updating them.
local function CountPlates()
	wipe(nameCount); wipe(fullCount); wipe(hpCount); wipe(claimed)
	for i = 1, #plates do
		local plate = plates[i]
		local P = plate.PL
		if plate:IsShown() then
			local name = P.nameText:GetText() or ""
			nameCount[name] = (nameCount[name] or 0) + 1
			if (P.gameAlpha or plate:GetAlpha()) >= 0.99 then fullCount[name] = (fullCount[name] or 0) + 1 end
			local _, hpMax = P.healthbar:GetMinMaxValues()
			local key = HealthKey(name, P.healthbar:GetValue(), hpMax)
			hpCount[key] = (hpCount[key] or 0) + 1
			if P.guid and P.lastName == name then claimed[P.guid] = true end
		end
	end
end

-- The client can hide a plate and show it again (or another frame) in the same place.
-- Remember what was there, so the link survives without another mouseover.
PL.lost = {}     -- [guid] = { name, x, y, frac, mark, t }
function PL.Remember(P)
	if P.guid and P.x then
		PL.lost[P.guid] = { name = P.lastName, x = P.x, y = P.y, frac = P.frac, mark = P.mark, t = GetTime() }
	end
end
local function Recall(P, name)
	if not P.x then return end
	local now, found, hits = GetTime(), nil, 0
	for guid, was in pairs(PL.lost) do
		if now - was.t > 30 then
			PL.lost[guid] = nil
		elseif now - was.t <= 1.5 and not claimed[guid] and was.name == name and was.mark == P.mark
			and abs(was.x - P.x) <= 20 and abs(was.y - P.y) <= 20 and abs(was.frac - P.frac) <= 0.05 then
			found, hits = guid, hits + 1
		end
	end
	if hits == 1 then
		PL.lost[found] = nil
		return found
	end
end

-- Kept auras: give an unknown plate a remembered same-named unit that no other plate
-- holds, nearest to where it was last seen. Can be wrong; mouseover or target corrects it.
function PL.GuessGUID(P, name, mark, frac)
	local now, best, bestScore = GetTime(), nil, nil
	for guid, info in pairs(guidInfo) do
		local live = false
		for _, e in pairs(auraDB[guid] or {}) do
			if e.kind == "d" and (not e.expires or e.expires == 0 or e.expires > now) then live = true break end
		end
		local healthFits = not (info.hp and info.max and info.max > 0) or abs(info.hp / info.max - frac) <= 0.05
		if live and info.name == name and not claimed[guid] and healthFits
			and (not info.raid or info.raid == mark) then
			local was = PL.lost[guid]
			local score = was and P.x and (abs(was.x - P.x) + abs(was.y - P.y)) or 100000
			if not best or score < bestScore or (score == bestScore and guid < best) then
				best, bestScore = guid, score
			end
		end
	end
	return best
end

-- A plate that left the screen comes back anonymous. Re-link it only when the evidence
-- points at exactly one unit: raid marker, then health, then a unique name.
local function RecoverGUID(P, name)
	local recalled = Recall(P, name)
	if recalled then return recalled end
	local mark = RaidIndex(P)
	-- in combat with you: threat glow, or the client has turned the name red
	local nr, ng, nb = P.nameText:GetTextColor()
	local engaged = ThreatStatus(P.threat) > 0 or (nr and nr > 0.9 and ng < 0.2 and nb < 0.2)
	-- a neutral mob that is not fighting you stays yellow and has nothing to restore
	local r, g, b = P.healthbar:GetStatusBarColor()
	if not (mark or engaged) and Classify(r or 1, g or 0, b or 0) == "neutral" then return end
	local _, hpMax = P.healthbar:GetMinMaxValues()
	local hp = P.healthbar:GetValue()
	local damaged = hp < hpMax and hpCount[HealthKey(name, hp, hpMax)] == 1
	local byHealth, healthHits, byName, nameHits = nil, 0, nil, 0
	for guid, info in pairs(guidInfo) do
		if info.name == name and not claimed[guid] and auraDB[guid] and next(auraDB[guid]) then
			if mark and info.raid == mark then return guid end
			if damaged and info.hp == hp and info.max == hpMax then byHealth, healthHits = guid, healthHits + 1 end
			-- a full-health plate cannot be a unit we last saw hurt
			local possible = (not info.max or info.max == hpMax)
				and not (hp >= hpMax and info.hp and info.hp < info.max)
				and not (info.raid and info.raid ~= mark)
			if possible then byName, nameHits = guid, nameHits + 1 end
		end
	end
	if healthHits == 1 then return byHealth end
	-- name alone is too weak for an untouched mob: at full health it must be fighting you
	if hp >= hpMax and not engaged then return end
	if nameCount[name] == 1 and nameHits == 1 then return byName end
	if db.keepAuras then return PL.GuessGUID(P, name, mark, hpMax > 0 and hp / hpMax or 1) end
end

local function MatchUnit(plate, P, name)
	local unit
	if P.preview then
		P.unit, P.guid, P.isTarget = nil, "preview", P.fakeTarget
		return
	end
	P.isTarget = false
	-- where this plate is and what it shows, in case the client hides it
	P.x, P.y = plate:GetCenter()
	local _, most = P.healthbar:GetMinMaxValues()
	P.frac = most > 0 and P.healthbar:GetValue() / most or 1
	P.mark = RaidIndex(P)
	if UnitExists("target") and (P.gameAlpha or plate:GetAlpha()) >= 0.99 and UnitName("target") == name then
		P.isTarget = true
		-- Right after a target change the old plate can still be at full alpha, so
		-- wait a moment, and never guess between two same-named full-alpha plates.
		if GetTime() >= targetSettleUntil and (fullCount[name] or 1) <= 1 then unit = "target" end
	end
	if not unit and UnitExists("mouseover") and P.highlight and P.highlight:IsShown() and UnitName("mouseover") == name then
		unit = "mouseover"
	end
	P.unit = unit
	if unit then
		local guid = UnitGUID(unit)
		if P.guid ~= guid then
			-- a unit has only one plate: take it away from any other
			for i = 1, #plates do
				local other = plates[i].PL
				if other ~= P and other.guid == guid then other.guid, other.nextAuraUpdate = nil, nil end
			end
		end
		P.guid = guid
		claimed[guid] = true
		sideCache[name] = not UnitCanAttack("player", unit)
		LearnUnit(unit)
		LearnExtraUnit(unit, guid, name)
		local info = Info(guid)
		info.name = name
		info.raid = GetRaidTargetIndex(unit)
		local _, hpMax = P.healthbar:GetMinMaxValues()
		info.hp, info.max = P.healthbar:GetValue(), hpMax
	elseif P.guid then
		local info = guidInfo[P.guid]
		if info then
			local _, hpMax = P.healthbar:GetMinMaxValues()
			info.hp, info.max, info.raid = P.healthbar:GetValue(), hpMax, RaidIndex(P)
		end
	elseif not P.isTarget then
		P.guid = RecoverGUID(P, name)
		if P.guid then claimed[P.guid] = true end
	end
end

local function SortAuras(a, b)
	if a.kind ~= b.kind then return a.kind == "d" end   -- debuffs first
	local ea, eb = a.expires or 0, b.expires or 0
	if ea == 0 and eb == 0 then
		return (a.name or "") < (b.name or "")
	end
	if ea == 0 then return false end
	if eb == 0 then return true end
	return ea < eb
end

local function GetSortedAuras(guid, now)
	local cached = auraViewCache[guid]
	if cached and now < cached.nextUpdate and cached.buffMode == db.buffMode
		and cached.debuffMode == db.debuffMode then
		return cached.list
	end
	local view = cached and cached.list or {}
	wipe(view)
	local list = auraDB[guid]
	if list then
		for _, e in pairs(list) do
			local live = not (e.expires and e.expires > 0 and e.expires < now)
			local wanted = e.kind ~= "b" or BuffWanted(e.own, e.stealable)
			if e.kind == "d" and db.debuffMode == "mine" and not e.mine then wanted = false end
			if e.name and db.auraBlacklist[e.name:lower()] then wanted = false end
			if e.kind == "d" and db.showCC and db.ccHideFromRow and CCEnabled(e.ccType or CCFromSpell(e.spellID, e.name)) then
				wanted = false
			end
			if live and wanted then view[#view + 1] = e end
		end
		table.sort(view, SortAuras)
	end
	if not cached then
		cached = {}
		auraViewCache[guid] = cached
	end
	cached.list = view
	cached.nextUpdate = now + 0.1
	cached.buffMode, cached.debuffMode = db.buffMode, db.debuffMode
	return view
end

local function AuraBorderColor(e)
	if e.kind == "b" then
		if e.stealable then return 1, 0.85, 0.2 end
		local c = db.colors.buffBorder
		return c[1], c[2], c[3]
	end
	local col = DebuffTypeColor and DebuffTypeColor[e.dtype or "none"]
	if col then return col.r, col.g, col.b end
	return 0.8, 0.1, 0.1
end

local function HideAuras(c)
	for _, a in ipairs(c.auras) do
		if a:IsShown() then a:Hide() end
	end
end

local function SetBarBackground(P, r, g, b, a)
	if P.bgR == r and P.bgG == g and P.bgB == b and P.bgA == a and P.bgShape == db.barShape then return end
	P.bgR, P.bgG, P.bgB, P.bgA = r, g, b, a
	P.bgShape = db.barShape
	if db.barShape == "rounded" then
		P.c.health.bg:SetTexture(ROUND_BAR_TEXTURE)
		P.c.health.bg:SetVertexColor(r, g, b)
		P.c.health.bg:SetAlpha(a)
	else
		P.c.health.bg:SetTexture(r, g, b, a)
	end
end

local function SetCachedText(P, key, fontString, text)
	if P[key] == text then return end
	P[key] = text
	fontString:SetText(text)
end

local function SetFrameShown(P, key, frame, shown)
	if P[key] == shown then return end
	P[key] = shown
	if shown then frame:Show() else frame:Hide() end
end

local function DrawAuraTime(a, now)
	local left = max(0, a.expires - now)
	SetCachedText(a, "lastTimeText", a.time, FormatTime(left))
	local urgent = left <= 3
	if a.timeUrgent ~= urgent then
		a.timeUrgent = urgent
		if urgent then TextColor(a.time, 1, 0.25, 0.25) else TextColor(a.time, 1, 1, 1) end
	end
end

-- Countdown text only, cheap enough to run every frame. Which icons exist, and
-- their order, are still decided on the slower refresh tick.
function PL.TickTimers(P, now)
	local c = P.c
	for i = 1, #c.auras do
		local a = c.auras[i]
		if a.expires and a:IsShown() then DrawAuraTime(a, now) end
	end
	for i = 1, #c.ccIcons do
		local f = c.ccIcons[i]
		if f.expires and f:IsShown() then
			SetCachedText(f, "lastTime", f.time, FormatTime(max(0, f.expires - now)))
		end
	end
end

local function UpdateAuras(P, now, showHealthText, ccPad)
	local c = P.c
	if not db.showAuras or P.noAuras or not P.guid then
		if not P.aurasHidden then
			HideAuras(c)
			P.aurasHidden = true
		end
		P.nextAuraUpdate = nil
		return
	end
	P.aurasHidden = false
	if P.auraGuid ~= P.guid then
		P.auraGuid = P.guid
		P.nextAuraUpdate = nil
	end
	if P.nextAuraUpdate and now < P.nextAuraUpdate then return end
	P.nextAuraUpdate = now + 0.09
	if P.unit and (not P.nextScan or now >= P.nextScan) then
		ScanUnitAuras(P.guid, P.unit, now)
		P.nextScan = now + 0.1
	end
	local all = GetSortedAuras(P.guid, now)
	local sortedAuras, debuffs, buffs = P.auraList, 0, 0
	if sortedAuras then wipe(sortedAuras) else sortedAuras = {}; P.auraList = sortedAuras end
	if db.buffPos == "row" then
		for i = 1, min(#all, db.auraMax) do sortedAuras[i] = all[i] end
		debuffs = #sortedAuras
	else
		for _, e in ipairs(all) do   -- debuffs are sorted first
			if e.kind ~= "b" and debuffs < db.auraMax then
				debuffs = debuffs + 1
				sortedAuras[#sortedAuras + 1] = e
			elseif e.kind == "b" and buffs < db.buffMax then
				buffs = buffs + 1
				sortedAuras[#sortedAuras + 1] = e
			end
		end
	end
	local shown = #sortedAuras
	for i = 1, shown do
		local a = GetAuraFrame(c, i)
		a.kind = sortedAuras[i].kind
	end
	-- keep side buffs clear of arrows, the raid marker and the boss skull
	local beside = P.isTarget and PL.TargetRoom() or 0
	local leftPad, rightPad = beside + 4, beside + 4
	if P.raidIconVisible and db.raidPos == "left" then leftPad = leftPad + db.raidSize + 2 end
	if P.raidIconVisible and db.raidPos == "right" then rightPad = rightPad + db.raidSize + 2 end
	if P.skullVisible then rightPad = rightPad + c.skullTex:GetWidth() + 2 end
	if db.ccSide == "left" then leftPad = leftPad + (ccPad or 0)
	elseif db.ccSide == "right" then rightPad = rightPad + (ccPad or 0) end
	PlaceAuras(c, debuffs, buffs, showHealthText, leftPad, rightPad)
	for i = 1, shown do
		local e, a = sortedAuras[i], c.auras[i]
		if a.iconValue ~= e.icon then
			a.iconValue = e.icon
			a.icon:SetTexture(e.icon)
		end
		local br, bg, bb = AuraBorderColor(e)
		if a.borderR ~= br or a.borderG ~= bg or a.borderB ~= bb then
			a.borderR, a.borderG, a.borderB = br, bg, bb
			a.border:SetBackdropBorderColor(br, bg, bb)
		end
		local countText = e.count and e.count > 1 and tostring(e.count) or ""
		SetCachedText(a, "lastCountText", a.count, countText)
		a.expires = db.auraTimers and e.expires and e.expires > 0 and e.expires or nil
		if a.expires then
			DrawAuraTime(a, now)
		else
			SetCachedText(a, "lastTimeText", a.time, "")
		end
		if e.kind == "b" and db.buffBorder ~= "color" then
			if not a.glow then
				a.glow = a.textFrame:CreateTexture(nil, "BACKGROUND")
				a.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
				a.glow:SetBlendMode("ADD")
				a.glow:SetPoint("CENTER", a, "CENTER", 0, 0)
				a.glow:SetSize(a:GetWidth() * 1.85, a:GetHeight() * 1.85)
			end
			a.glow:SetVertexColor(br, bg, bb)
			a.glow:SetAlpha(db.buffBorder == "pulse" and (0.6 + 0.4 * math.sin(now * 7)) or 1)
			a.glow:Show()
		elseif a.glow then
			a.glow:Hide()
		end
		if a.kindBadge then
			if db.auraKindBadge then
				SetCachedText(a, "lastKindBadge", a.kindBadge, e.kind == "b" and "B" or "D")
				if e.kind == "b" then a.kindBadge:SetTextColor(0.35, 0.85, 1)
				else a.kindBadge:SetTextColor(1, 0.35, 0.3) end
				a.kindBadge:Show()
			else
				a.kindBadge:Hide()
			end
		end
		if not a:IsShown() then a:Show() end
	end
	for i = shown + 1, #c.auras do
		if c.auras[i]:IsShown() then c.auras[i]:Hide() end
	end
end

-- The plate's own value can arrive in steps. Fill the gaps by assuming it keeps moving
-- the same way (casts count up, channels down), and resync on every real change.
local function SmoothCast(P, val, lo, hi, now)
	if P.preview or hi - lo >= 100 then return val end
	if val ~= P.rawCast or hi ~= P.rawMax then
		if hi ~= P.rawMax then P.castDir = nil
		elseif P.rawCast then P.castDir = val > P.rawCast and 1 or -1 end
		P.rawCast, P.rawMax, P.rawTime = val, hi, now
		return val
	end
	if not P.castDir then return val end
	return max(lo, min(hi, val + P.castDir * min(now - P.rawTime, 0.15)))
end

local UpdateCast
do
local KICK_OPEN, KICK_GLOW, SUCCESS_TIME = 0.18, 0.45, 0.3

local function HideKick(P)
	if not P.kickShown then return end
	P.kickShown = nil
	P.c.kickFill:Hide()
	P.c.kickGlow:Hide()
end

local function DrawKick(P, age)
	local c, col = P.c, db.colors.castInterrupted
	local width = c.cast:GetWidth()
	c.kickFill:SetTexture(col[1], col[2], col[3], 1)
	c.kickFill:SetSize(max(1, width * min(1, age / KICK_OPEN)), db.castHeight)
	c.kickFill:Show()
	local t = age / KICK_GLOW
	if t < 1 then
		c.kickGlow:SetVertexColor(col[1], col[2], col[3])
		c.kickGlow:SetSize(width * (0.3 + 1.2 * t), db.castHeight * (2.5 + 1.5 * t))
		c.kickGlow:SetAlpha(1 - t)
		c.kickGlow:Show()
	else
		c.kickGlow:Hide()
	end
	P.kickShown = true
end

-- the client counts casts up and channels down
local function IsChannel(P, progress)
	if P.preview then return false end
	if P.unit and UnitChannelInfo and UnitName(P.unit) == P.lastName then
		return UnitChannelInfo(P.unit) and true or false
	end
	if P.castDir then return P.castDir < 0 end
	return progress > 0.9   -- first sight: a channel starts full
end

UpdateCast = function(P, now)
	local c, cb = P.c, P.castbar
	if P.kickStart then
		local age = now - P.kickStart
		-- a new cast replaces the message at once
		if age < 1 and db.showCast and not P.noCast and not (age > 0.2 and cb:IsShown()) then
			c.cast:SetValue(0)
			DrawKick(P, age)
			c.castText:SetText(P.kickText)
			c.castTime:SetText("")
			c.castSpark:Hide()
			SetParticles(c.cast, "off")
			P.castProgress, P.castColorR, P.castFxKey, P.lastCastName, P.lastCastTime = nil, nil, nil, nil, nil
			P.castDone, P.doneStart = nil, nil
			if not P.castVisible then P.castVisible = true; c.cast:Show() end
			return
		end
		P.kickStart = nil
	end
	HideKick(P)
	if not db.showCast or P.noCast or not cb:IsShown() then
		-- a cast that ran to its end stays for a moment in the success colour
		if P.castDone and P.castVisible and db.castSuccessFlash then P.doneStart = now end
		P.castDone = nil
		P.rawCast, P.rawMax, P.castDir = nil, nil, nil
		if P.doneStart and now - P.doneStart < SUCCESS_TIME and db.showCast and not P.noCast then
			local col = db.colors.castSuccess
			c.cast:SetValue(1)
			c.cast:SetStatusBarColor(col[1], col[2], col[3])
			c.castTime:SetText("")
			c.castSpark:Hide()
			SetParticles(c.cast, "off")
			P.castProgress, P.castColorR, P.castFxKey, P.lastCastTime = nil, nil, nil, nil
			return
		end
		P.doneStart = nil
		if P.castVisible then c.cast:Hide(); P.castVisible = false end
		if P.castIconVisible then c.castIconTex:Hide(); P.castIconVisible = false end
		return
	end
	P.doneStart = nil
	local lo, hi = cb:GetMinMaxValues()
	local val = cb:GetValue()
	local span = hi - lo
	if span <= 0 then
		if P.castVisible then c.cast:Hide(); P.castVisible = false end
		if P.castIconVisible then c.castIconTex:Hide(); P.castIconVisible = false end
		return
	end
	val = SmoothCast(P, val, lo, hi, now)
	local progress = (val - lo) / span
	if P.castProgress ~= progress then
		P.castProgress = progress
		c.cast:SetValue(progress)
	end
	local nu = P.castShield and P.castShield:IsShown()
	local channel = IsChannel(P, progress)
	if not P.preview then
		if channel then P.castDone = progress <= 0.1 else P.castDone = progress >= 0.9 end
	end
	local col = nu and db.colors.castNoInterrupt or (channel and db.colors.castChannel) or db.colors.cast
	if P.castColorR ~= col[1] or P.castColorG ~= col[2] or P.castColorB ~= col[3] then
		P.castColorR, P.castColorG, P.castColorB = col[1], col[2], col[3]
		c.cast:SetStatusBarColor(col[1], col[2], col[3])
	end
	local style = (not nu) and db.castSparks or "off"
	local spark = db.colors.castSpark
	local fxKey = style == "off" and "off" or format("%s:%.2f:%.2f:%.2f", style, spark[1], spark[2], spark[3])
	if P.castFxKey ~= fxKey then
		P.castFxKey = fxKey
		SetParticles(c.cast, style, spark)
	end
	if db.castEdgeSpark and not nu then
		local size = db.castHeight * 2.4 * (0.85 + 0.15 * math.sin(now * 30))
		c.castSpark:SetSize(size, size)
		c.castSpark:SetVertexColor(spark[1], spark[2], spark[3])
		c.castSpark:ClearAllPoints()
		c.castSpark:SetPoint("CENTER", c.cast, "LEFT", progress * c.cast:GetWidth(), 0)
		c.castSpark:Show()
	else
		c.castSpark:Hide()
	end
	local spellText = P.castName and P.castName:GetText() or ""
	SetCachedText(P, "lastCastName", c.castText, spellText)
	if P.castIcon and db.castIcon then
		local tex = P.castIcon:GetTexture()
		if tex then
			if P.castIconTexture ~= tex then
				P.castIconTexture = tex
				c.castIconTex:SetTexture(tex)
			end
			if not P.castIconVisible then
				P.castIconVisible = true
				c.castIconTex:Show()
			end
		else
			if P.castIconVisible then c.castIconTex:Hide(); P.castIconVisible = false end
		end
	else
		if P.castIconVisible then c.castIconTex:Hide(); P.castIconVisible = false end
	end
	if db.castTimer then
		local remaining
		if span > 1000 then
			remaining = (hi - val) / 1000
		elseif hi > 100000 then
			remaining = (hi - now) / 1000
		else
			remaining = hi - val
		end
		if remaining < 0 then remaining = 0 end
		SetCachedText(P, "lastCastTime", c.castTime, format("%.1f", remaining))
	else
		SetCachedText(P, "lastCastTime", c.castTime, "")
	end
	if not P.castVisible then
		P.castVisible = true
		c.cast:Show()
	end
end

end

local function UpdateRaidIcons(P)
	local c = P.c
	local U = P.U
	if db.showRaidIcon and U.raidIcon and P.raid and P.raid:IsShown() then
		-- BUG FIX: GetTexCoord returns eight corner values (ULx, ULy, LLx, LLy, URx, URy, LRx, LRy),
		-- not left/right/top/bottom. Pass all of them straight through.
		local ulx, uly, llx, lly, urx, ury, lrx, lry = P.raid:GetTexCoord()
		if P.raidLeft ~= ulx or P.raidTop ~= uly or P.raidRight ~= lrx or P.raidBottom ~= lry then
			P.raidLeft, P.raidTop, P.raidRight, P.raidBottom = ulx, uly, lrx, lry
			c.raidTex:SetTexCoord(ulx, uly, llx, lly, urx, ury, lrx, lry)
		end
		if not P.raidIconVisible then
			P.raidIconVisible = true
			c.raidTex:Show()
		end
	else
		if P.raidIconVisible then
			P.raidIconVisible = false
			c.raidTex:Hide()
		end
	end
	local showSkull = db.showBossIcon and U.bossIcon and not P.iconsHidden and P.boss and P.boss:IsShown() and not P.nameOnly or false
	if P.skullVisible ~= showSkull then
		P.skullVisible = showSkull
		if showSkull then c.skullTex:Show() else c.skullTex:Hide() end
	end
end

local function SetPlateScale(P, scale)
	if P.lastScale == scale then return end
	P.lastScale = scale
	P.c:SetScale(scale)
end

local FADE_TIME = 0.2

local function SetPlateAlpha(P)
	local fade
	if P.preview then fade = P.fakeOther else fade = not P.isTarget and UnitExists("target") end
	local alpha = fade and db.nonTargetAlpha or 1
	if P.fadeStart then
		local done = (GetTime() - P.fadeStart) / FADE_TIME
		-- targeting a plate shows it in full at once
		if done >= 1 or P.isTarget then P.fadeStart = nil else alpha = alpha * done end
	end
	if P.lastAlpha ~= alpha then
		P.lastAlpha = alpha
		P.c:SetAlpha(alpha)
	end
end

local function SetTargetArrows(P, shown)
	if P.arrowsShown == shown then return end
	P.arrowsShown = shown
	if shown then
		P.c.arrowL:Show(); P.c.arrowR:Show()
	else
		P.c.arrowL:Hide(); P.c.arrowR:Hide()
	end
end

local function ShortCCName(name, guid)
	name = (name or ""):gsub("%s*%(%*%)$", "")
	-- only player names carry a "-Realm" suffix; NPC names may contain real hyphens
	local unitType = guid and tonumber(guid:sub(5, 5), 16)
	local npc = unitType and unitType % 8 ~= 0
	if not npc then name = name:gsub("%-.*$", "") end
	local limit = max(3, floor(db.ccNameLength or 9))
	if npc and #name > limit then name = PL.AbbrevName(name, "initials", limit) end
	if #name > limit then
		-- do not cut an accented letter in half
		name = name:sub(1, limit - 1):gsub("[\192-\255][\128-\191]*$", "") .. "."
	end
	return name
end

local function GetCCFrame(c, i)
	local f = c.ccIcons[i]
	if f then return f end
	f = CreateFrame("Frame", nil, c.ccFrame)
	f.icon = f:CreateTexture(nil, "ARTWORK")
	f.icon:SetAllPoints(f)
	f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	f.border = CreateFrame("Frame", nil, f)
	f.border:SetPoint("TOPLEFT", -1, 1)
	f.border:SetPoint("BOTTOMRIGHT", 1, -1)
	f.border:SetBackdrop(BACKDROP)
	f.textFrame = CreateFrame("Frame", nil, f)
	f.textFrame:SetAllPoints(f)
	f.textFrame:SetFrameLevel(f:GetFrameLevel() + 3)
	f.time = f.textFrame:CreateFontString(nil, "OVERLAY")
	f.time:SetPoint("CENTER", f, "CENTER", 0, 0)
	f:SetSize(db.ccIconSize, db.ccIconSize)
	StyleText(f.time, db.ccTimeSize, "ccTime")
	f.who = f.textFrame:CreateFontString(nil, "OVERLAY")
	f.who:SetPoint("TOP", f, "BOTTOM", 0, -2)
	c.ccIcons[i] = f
	return f
end

local function UpdateCC(P, now, friendly)
	local c = P.c
	local list
	if not friendly and db.showCC then
		if P.preview then list = P.previewCC else list = GetCCList(P.guid, now) end
	end
	local n = list and min(#list, db.ccMax) or 0
	if n == 0 then
		if P.ccKey ~= "" then
			P.ccKey = ""
			c.ccFrame:Hide()
		end
		P.ccPad = 0
		return
	end

	local first = list[1]
	local parts = {}
	if db.ccShowType then parts[#parts + 1] = CC_LABEL[first.ccType] end
	local text = table.concat(parts, " ")
	local side, size = db.ccSide, db.ccIconSize
	local beside = P.isTarget and PL.TargetRoom() or 0
	local extra = beside
	if P.raidIconVisible and db.raidPos == side then extra = extra + db.raidSize + 2 end
	if side == "right" and P.skullVisible then extra = extra + c.skullTex:GetWidth() + 2 end
	-- applier names sit under their icon, sized from it; wider spacing keeps them apart
	local nameSize = max(6, floor(size * 0.38 + 0.5))
	local spacing = size + 3
	if db.ccShowName then spacing = max(spacing, floor(nameSize * 0.55 * db.ccNameLength) + 3) end
	local inset = floor((spacing - size - 3) / 2)
	local key = side .. ":" .. extra .. ":" .. text .. ":" .. spacing
	for i = 1, n do
		if db.ccShowName then key = key .. ":" .. tostring(list[i].casterName) end
		local col = db.colors[CC_SETTING[list[i].ccType]]
		key = key .. format(":%s%.2f%.2f%.2f", tostring(list[i].icon), col[1], col[2], col[3])
	end

	if P.ccKey ~= key then
		P.ccKey = key
		for i = 1, n do
			local e, f = list[i], GetCCFrame(c, i)
			local col = db.colors[CC_SETTING[e.ccType]]
			local step = (i - 1) * spacing + inset
			f.icon:SetTexture(e.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
			f.border:SetBackdropBorderColor(col[1], col[2], col[3], 1)
			f:ClearAllPoints()
			if side == "left" then
				f:SetPoint("RIGHT", c, "LEFT", -(extra + 4 + step) + db.ccOffsetX, db.ccOffsetY)
			elseif side == "top" then
				local above = db.auraSize + 12 + (c.U and c.U.showName and c.U.namePos == "above" and (c.nameSizeNow or 10) or 0)
				f:SetPoint("BOTTOM", c, "TOP", (i - 1 - (n - 1) / 2) * spacing + db.ccOffsetX, above + db.ccOffsetY)
			else
				f:SetPoint("LEFT", c, "RIGHT", extra + 4 + step + db.ccOffsetX, db.ccOffsetY)
			end
			if db.ccShowName and e.casterName then
				SetFont(f.who, nameSize, "NONE")
				f.who:SetShadowOffset(0, 0)
				f.who:SetText(ShortCCName(e.casterName, e.casterGUID))
				f.who:SetTextColor(0.85, 0.85, 0.85, db.ccNameAlpha)
				f.who:Show()
			else
				f.who:Hide()
			end
			f:Show()
		end
		for i = n + 1, #c.ccIcons do c.ccIcons[i]:Hide() end
		local col = db.colors[CC_SETTING[first.ccType]]
		c.ccText:ClearAllPoints()
		if side == "left" then c.ccText:SetPoint("RIGHT", c.ccIcons[n], "LEFT", -3, 0)
		elseif side == "top" then c.ccText:SetPoint("BOTTOM", c.ccIcons[1], "TOP", (n - 1) * spacing / 2, 2)
		else c.ccText:SetPoint("LEFT", c.ccIcons[n], "RIGHT", 3, 0) end
		c.ccText:SetText(text)
		TextColor(c.ccText, col[1], col[2], col[3])
		c.ccFrame:Show()
	end
	for i = 1, n do
		local e, f = list[i], c.ccIcons[i]
		f.expires = db.ccTimer and e.expires and e.expires > 0 and e.expires or nil
		SetCachedText(f, "lastTime", f.time, f.expires and FormatTime(max(0, f.expires - now)) or "")
	end
	local textWidth = text ~= "" and (#text * max(4, db.ccFontSize * 0.58) + 6) or 0
	P.ccPad = side ~= "top" and n * spacing + textWidth + 4 or 0
end

local function UpdatePlate(plate, now, inCombat)
	local P = plate.PL
	local c = P.c
	P.fresh = nil
	if P.layoutCombat ~= inCombat then LayoutPlate(plate, inCombat) end
	HideBlizzard(P)
	local name = P.nameText:GetText() or ""
	if name ~= P.lastName then
		P.lastName = name
		P.guid, P.nextScan = nil, nil
	end
	MatchUnit(plate, P, name)
	SetPlateAlpha(P)
	local clamp = not P.preview and (db.keepOnScreen == "all" or (db.keepOnScreen == "target" and P.isTarget)) or false
	if P.clamped ~= clamp then
		P.clamped = clamp
		c:SetClampedToScreen(clamp)
	end

	local br, bg, bb = P.healthbar:GetStatusBarColor()
	local kind, class = Classify(br or 1, bg or 0, bb or 0)
	local nameR, nameG, nameB = P.nameText:GetTextColor()
	local nameClass = ClassFromColor(nameR, nameG, nameB)
	-- BUG FIX: plate name text is white by default, which is also the priest class colour
	if nameClass == "PRIEST" then nameClass = nil end
	local unitPlayer = P.unit and UnitIsPlayer and UnitIsPlayer(P.unit)
	if unitPlayer then
		if UnitClass then
			local _, unitClass = UnitClass(P.unit)
			if RAID_CLASS_COLORS and RAID_CLASS_COLORS[unitClass] then nameClass = unitClass end
		end
		if UnitCanAttack("player", P.unit) then kind = "enemyPlayer" else kind = "class" end
	elseif not nameClass then
		nameClass = not P.preview and groupClasses[name] or nil
		if not nameClass and (kind == "player" or kind == "class") then nameClass = classCache[ShortName(name)] end
	end
	if nameClass then
		class = nameClass
		if kind == "hostile" or kind == "neutral" then
			kind = "enemyPlayer"
		elseif kind == "player" or (kind == "friendly" and groupClasses[name]) then
			kind = "class"
		end
	elseif kind == "player" and Classify(nameR, nameG, nameB) == "player" then
		kind = "player"
	end
	local friendly = IsFriendly(kind, name)
	if P.preview then friendly = P.fakeFriendly end
	local friendlyPlayer = friendly and (kind == "player" or kind == "class"
		or (P.unit and UnitIsPlayer and UnitIsPlayer(P.unit))) or false
	local showTargetDecoration = P.isTarget and not friendlyPlayer
	local unitType
	if friendly then
		unitType = friendlyPlayer and "friendlyPlayer" or "friendlyNPC"
	elseif kind == "enemyPlayer" or kind == "class" or kind == "player" then
		unitType = "enemyPlayer"
	else
		unitType = (kind == "neutral") and "neutralNPC" or "enemyNPC"
	end
	local U = db.units[unitType]
	local group = unitType == "friendlyPlayer" and "FP" or unitType == "friendlyNPC" and "FN" or "Enemy"
	if not P.preview then
		P.sizeGroup = group
		PL.ApplyPlateSize(plate)
	end
	-- a hidden friendly NPC still shows its name while it is your target
	local targetName = not U.enabled and unitType == "friendlyNPC" and P.isTarget
	local visible = (U.enabled or targetName) and not ExtraHidden(P.guid, name)
	SetFrameShown(P, "plateVisible", c, visible)
	if visible and P.fadeNext then
		P.fadeNext = nil
		if db.fadeIn and not P.isTarget and not P.preview then
			P.fadeStart = now
			SetPlateAlpha(P)
		end
	end
	if not visible then
		c.ccFrame:Hide(); P.ccKey, P.ccPad = "", 0
		if P.castVisible then c.cast:Hide() end
		P.castVisible, P.castIconVisible = false, false
		HideAuras(c); P.aurasHidden, P.nextAuraUpdate = true, nil
		SetParticles(c, "off"); P.fxKey = nil
		return
	end
	P.noAuras, P.noCast = not U.auras, not U.cast
	P.U, P.iconsHidden = U, db.hideIcons[name] ~= nil
	local scale = (P.isTarget and db.targetScale or 1) * U.scale
	local idleNeutral = unitType == "neutralNPC" and not db.neutralBars and IsIdleNeutral(P, now)
	local nameOnly = targetName or U.nameOnly or idleNeutral
	local anchorKey = (nameOnly and "o" or "b") .. U.namePos
	-- only the drawn text is shortened: "name" stays whole for matching, lists and colours
	local shownName = name
	if unitType == "enemyNPC" or unitType == "neutralNPC" or unitType == "friendlyNPC" then
		shownName = PL.AbbrevName(name, db.nameAbbrev, db.nameAbbrevLength)
	end
	SetCachedText(P, "lastNameText", c.name, (U.showName or nameOnly) and shownName or "")
	if P.nameAnchorKey ~= anchorKey then
		P.nameAnchorKey, P.nameOnly = anchorKey, nameOnly
		ApplyNameAnchor(P)
	end
	local fontKey = unitType
	if P.unitFontKey ~= fontKey then
		P.unitFontKey = fontKey
		ApplyUnitFonts(P, U)
		ApplyNameAnchor(P)
	end
	-- name colour
	local classR, classG, classB = GetClassColor(class)
	local nameColorR, nameColorG, nameColorB
	local col
	if unitType == "friendlyPlayer" then
		col = db.colors.player
	elseif unitType == "friendlyNPC" then
		col = db.colors.friendly
	elseif unitType == "enemyPlayer" then
		col = db.colors.enemyPlayerName
	elseif unitType == "neutralNPC" then
		-- without a bar the name carries the yellow, like the game's own names
		col = idleNeutral and db.colors.neutral or db.colors.neutralName
	else
		col = db.colors.enemyName
	end
	nameColorR, nameColorG, nameColorB = col[1], col[2], col[3]
	if ((unitType == "friendlyPlayer" and db.classColors) or (unitType == "enemyPlayer" and db.enemyClassColors)) and classR then
		nameColorR, nameColorG, nameColorB = classR, classG, classB
	end
	if P.nameColorR ~= nameColorR or P.nameColorG ~= nameColorG or P.nameColorB ~= nameColorB then
		P.nameColorR, P.nameColorG, P.nameColorB = nameColorR, nameColorG, nameColorB
		TextColor(c.name, nameColorR, nameColorG, nameColorB)
	end
	if nameOnly then
		-- the name and nothing else
		SetFrameShown(P, "healthVisible", c.health, false)
		if P.castVisible then c.cast:Hide() end
		P.castVisible, P.castIconVisible = false, false
		if not P.aurasHidden then HideAuras(c) end
		P.aurasHidden, P.nextAuraUpdate = true, nil
		SetTargetArrows(P, false)
		PL.UpdateTargetMarks(P, false)
		c.glow:Hide(); P.glowKey = nil
		c.marker:Hide(); P.markerShown = nil
		c.ccFrame:Hide(); P.ccKey, P.ccPad = "", 0
		SetParticles(c, "off"); P.fxKey = nil
		local bg = db.colors.barBackground
		SetBarBackground(P, bg[1], bg[2], bg[3], db.backgroundAlpha)
		SetCachedText(P, "lastHealthText", c.hp, "")
		SetCachedText(P, "lastLevelText", c.lvl, "")
		SetPlateScale(P, scale)
		UpdateRaidIcons(P)
		return
	end

	SetFrameShown(P, "healthVisible", c.health, true)
	local lo, hi = P.healthbar:GetMinMaxValues()
	local val = P.healthbar:GetValue()
	local frac = (hi > lo) and ((val - lo) / (hi - lo)) or 1
	if P.lastHealthFraction ~= frac then
		P.lastHealthFraction = frac
		c.health:SetValue(frac)
	end

	local status = db.threat and ThreatStatus(P.threat) or 0
	local r, g, b = ComputeColor(P, kind, name, status, inCombat, friendly)
	local threatShown = db.threat and inCombat and (kind == "hostile" or kind == "neutral")
	if db.barColorMode ~= "normal" and not db.npcColors[name] and not threatShown then
		if db.barColorMode == "single" then
			local col = db.colors.singleBar
			r, g, b = col[1], col[2], col[3]
		else   -- gradient: green at full health, through yellow, to red
			r, g, b = min(1, 2 * (1 - frac)) * 0.9, min(1, 2 * frac) * 0.8, 0.1
		end
	end
	local inExecute = db.execute and not friendly and frac * 100 <= db.executeAt
	if inExecute and db.executeRecolor and not db.npcColors[name] then
		local col = db.colors.execute
		r, g, b = col[1], col[2], col[3]
	end
	if P.healthColorR ~= r or P.healthColorG ~= g or P.healthColorB ~= b then
		P.healthColorR, P.healthColorG, P.healthColorB = r, g, b
		c.health:SetStatusBarColor(r, g, b, db.barAlpha)
	end

	local showHealthText = db.showHealthText and U.healthText
		and ((inCombat and db.healthTextInCombat) or (not inCombat and db.healthTextOutOfCombat))
	if showHealthText then
		local pct = frac * 100
		local mode = db.healthTextMode
		local decimals = min(2, max(0, floor((db.healthTextDecimals or 1) + 0.5)))
		local healthText
		if mode == "remaining" or mode == "value" then
			healthText = Abbrev(val)
		elseif mode == "currentmax" then
			healthText = Abbrev(val) .. " / " .. Abbrev(hi)
		elseif mode == "both" then
			local percent = FormatPercent(pct, decimals)
			if not db.hpPercentSign then percent = percent:gsub("%%", "") end
			if db.hpSeparator == "dash" then
				healthText = Abbrev(val) .. " - " .. percent
			elseif db.hpSeparator == "pipe" then
				healthText = Abbrev(val) .. " || " .. percent
			elseif db.hpSeparator == "space" then
				healthText = Abbrev(val) .. "  " .. percent
			else
				healthText = Abbrev(val) .. " (" .. percent .. ")"
			end
		elseif mode == "precise" then
			healthText = FormatPercent(pct, decimals)
		else
			healthText = FormatPercent(pct, 0)
		end
		if not db.hpPercentSign and mode ~= "both" then healthText = healthText:gsub("%%", "") end
		SetCachedText(P, "lastHealthText", c.hp, healthText)
		local textColor = db.colors.healthText
		if db.hpColorMode == "bar" then
			textColor = { r, g, b }
		elseif db.hpColorMode == "health" then
			textColor = { min(1, 2 * (1 - frac)), min(1, 2 * frac), 0.2 }
		end
		if P.hpColorR ~= textColor[1] or P.hpColorG ~= textColor[2] or P.hpColorB ~= textColor[3] then
			P.hpColorR, P.hpColorG, P.hpColorB = textColor[1], textColor[2], textColor[3]
			TextColor(c.hp, textColor[1], textColor[2], textColor[3])
		end
	else
		SetCachedText(P, "lastHealthText", c.hp, "")
	end

	if db.showLevel and U.level and P.level then
		-- bosses have no level number; the plate may still hold an old one
		local text = (P.boss and P.boss:IsShown()) and "??" or P.level:GetText() or ""
		if db.showEliteTag and U.eliteTag and not P.iconsHidden and P.dragon and P.dragon:IsShown() then text = text .. "+" end
		local lr, lg, lb = P.level:GetTextColor()
		if db.levelColorMode == "custom" then lr, lg, lb = unpack(db.colors.level) end
		SetCachedText(P, "lastLevelText", c.lvl, text)
		lr, lg, lb = lr or 1, lg or 1, lb or 1
		if P.levelColorR ~= lr or P.levelColorG ~= lg or P.levelColorB ~= lb then
			P.levelColorR, P.levelColorG, P.levelColorB = lr, lg, lb
			TextColor(c.lvl, lr, lg, lb)
		end
	else
		SetCachedText(P, "lastLevelText", c.lvl, "")
	end
	UpdateRaidIcons(P)

	local bg = db.colors.barBackground
	if P.isTarget and showTargetDecoration and db.targetBackground then bg = db.colors.targetBackground end
	local bgR, bgG, bgB = bg[1], bg[2], bg[3]
	if db.bgTint and bg == db.colors.barBackground then bgR, bgG, bgB = r * 0.3, g * 0.3, b * 0.3 end
	SetBarBackground(P, bgR, bgG, bgB, db.backgroundAlpha)
	if db.barSpark then
		local pos = floor(frac * c:GetWidth() + 0.5)
		if P.sparkPos ~= pos then
			P.sparkPos = pos
			c.health.spark:ClearAllPoints()
			if db.reverseFill then
				c.health.spark:SetPoint("CENTER", c.health, "RIGHT", -pos, 0)
			else
				c.health.spark:SetPoint("CENTER", c.health, "LEFT", pos, 0)
			end
		end
	end
	local marker = db.execute and db.executeMarker ~= "off" and not friendly
		and (db.executeMarkerAlways or inExecute) or false
	SetFrameShown(P, "markerShown", c.marker, marker)
	local targeted = P.isTarget and not friendly
	local glow
	if inExecute and db.executeGlow then
		glow = db.colors.execute
	elseif targeted and db.targetGlowOn then
		glow = db.colors.targetGlowColor
	elseif db.barGlowOn and not friendly then
		glow = db.colors.targetGlowColor
	end
	local glowKey = glow and format("%.2f:%.2f:%.2f", glow[1], glow[2], glow[3]) or ""
	if P.glowKey ~= glowKey then
		P.glowKey = glowKey
		if glow then
			ColorGlow(c.glow, glow)
			c.glow:Show()
		else
			c.glow:Hide()
		end
	end
	if glow then
		local pulse = (inExecute and db.executeGlow and db.executePulse) and (0.7 + 0.3 * math.sin(now * 6)) or 1
		c.glow:SetAlpha(db.glowAlpha * pulse)
	end
	local style, styleColor = "off", nil
	if inExecute and db.executeParticles ~= "off" then
		style, styleColor = db.executeParticles, db.colors.execute
	elseif targeted and db.targetParticles ~= "off" then
		style, styleColor = db.targetParticles, db.colors.targetGlowColor
	end
	local fxKey = style == "off" and "off" or format("%s:%.2f:%.2f:%.2f", style, styleColor[1], styleColor[2], styleColor[3])
	if P.fxKey ~= fxKey then
		P.fxKey = fxKey
		SetParticles(c, style, styleColor)
	end
	SetPlateScale(P, scale)
	SetTargetArrows(P, P.isTarget and db.targetArrows or false)
	PL.UpdateTargetMarks(P, P.isTarget)

	local border, wantBorder = db.colors.border, db.showBorder
	if P.isTarget and db.targetBorderOn then
		border, wantBorder = db.colors.targetBorder, true
	elseif not P.isTarget and db.hoverBorderOn and P.highlight and P.highlight:IsShown() then
		border, wantBorder = db.colors.hoverBorder, true
	end
	local edge = (db.barShape == "rounded") and c.health.roundBorder or c.health.border
	SetFrameShown(P, "borderVisible", edge, wantBorder and db.borderSize > 0)
	if P.borderColorR ~= border[1] or P.borderColorG ~= border[2] or P.borderColorB ~= border[3] then
		P.borderColorR, P.borderColorG, P.borderColorB = border[1], border[2], border[3]
		c.health.border:SetBackdropBorderColor(border[1], border[2], border[3], 1)
		c.health.roundBorder:SetVertexColor(border[1], border[2], border[3], 1)
	end

	UpdateCast(P, now)
	local casting = P.castVisible and true or false
	if (P.casting or false) ~= casting then
		P.casting = casting
		ApplyNameAnchor(P)
	end
	if db.showCC and P.unit and P.guid and not friendly then ScanUnitAuras(P.guid, P.unit, now) end
	UpdateCC(P, now, friendly)
	UpdateAuras(P, now, showHealthText, P.ccPad)
end

-- ===================================================================== depth
-- Every plate gets its own band of frame levels, so one plate's text can no longer
-- draw through another's bar. Order: target, mouseover, then lowest on screen (nearest).
do
local BAND, BANDS = 8, 15          -- stays under the old client's level limit of 127
local depthList = {}
local function Level(f, n) if f then f:SetFrameLevel(n) end end
local function SetDepth(P, base)
	local c = P.c
	local key = base .. ":" .. #c.auras .. ":" .. #c.ccIcons .. (c.fx and "f" or "") .. (c.cast.fx and "k" or "")
	if P.depthKey == key then return end
	P.depthKey = key
	-- parents first: the client may move children along with them
	Level(c, base)
	Level(c.glow, base)
	for _, barFrame in ipairs({ c.health, c.cast }) do
		Level(barFrame, base + 1)
		Level(barFrame.border, base + 2)
	end
	Level(c.fx, base + 2)
	Level(c.cast.fx, base + 2)
	Level(c.overlay, base + 4)
	Level(c.marker, base + 3)
	Level(c.ccFrame, base + 4)
	for _, list in ipairs({ c.auras, c.ccIcons }) do
		for _, f in ipairs(list) do
			Level(f, base + 5)
			Level(f.border, base + 6)
			Level(f.textFrame, base + 7)
		end
	end
end

local function InFront(a, b)
	if a.depthRank ~= b.depthRank then return a.depthRank > b.depthRank end
	if a.depthY ~= b.depthY then return a.depthY < b.depthY end
	return a.depthIndex < b.depthIndex
end

function PL.OrderPlates()
	wipe(depthList)
	for i = 1, #plates do
		local plate = plates[i]
		if plate:IsShown() then
			local P = plate.PL
			local _, y = plate:GetCenter()
			P.depthRank = P.isTarget and 2 or (P.highlight and P.highlight:IsShown() and 1 or 0)
			P.depthY = floor((y or 0) / 6)   -- coarse, so near-equal plates do not flicker
			P.depthIndex = i
			depthList[#depthList + 1] = P
		end
	end
	table.sort(depthList, InFront)
	for i, P in ipairs(depthList) do
		SetDepth(P, 1 + max(0, BANDS - i) * BAND)
	end
end
end

-- ===================================================================== driver
local driver = CreateFrame("Frame")
local numChildren, acc, purgeAcc, cvarAcc = 0, 0, 0, 0
PL.scoreAcc = 180   -- ticks; first request comes quickly
local reported = {}

local function Scan()
	local n = WorldFrame:GetNumChildren()
	if n == numChildren then return end
	for i = numChildren + 1, n do
		local f = select(i, WorldFrame:GetChildren())
		if f and IsNamePlate(f) then SkinPlate(f) end
	end
	numChildren = n
end

local function SafeUpdate(plate, now, inCombat)
	local ok, err = pcall(UpdatePlate, plate, now, inCombat)
	if not ok and not reported[err] then
		reported[err] = true
		Print("error: " .. tostring(err))
	end
end

-- New or reused plates are styled at once, without waiting for the refresh tick.
local function UpdateFreshPlates()
	local now, inCombat
	for i = 1, #plates do
		local plate = plates[i]
		if plate.PL.fresh and plate:IsShown() then
			if not now then
				now = GetTime()
				inCombat = UnitAffectingCombat("player") and true or false
				CountPlates()
			end
			SafeUpdate(plate, now, inCombat)
		end
	end
	if now then PL.OrderPlates() end
end

-- A plate the game has only just created still wears Blizzard's look. Skin and style
-- it at once. This also runs from WorldFrame's update, a second chance to catch it
-- before it is drawn.
local function CatchNewPlates()
	local known = #plates
	Scan()
	if #plates == known then return end
	for i = known + 1, #plates do
		local plate = plates[i]
		if plate:GetAlpha() < 1 then
			plate.PL.gameAlpha = plate:GetAlpha()
			plate:SetAlpha(1)
		end
	end
	UpdateFreshPlates()
end

local function OnUpdate(_, elapsed)
	-- checked every frame: it only compares a child count unless a plate was added
	CatchNewPlates()
	for i = 1, #plates do
		if plates[i]:IsShown() then PL.HoldSize(plates[i]) end
	end
	acc = acc + elapsed
	purgeAcc = purgeAcc + elapsed
	cvarAcc = cvarAcc + elapsed
	-- timers count down every frame, independent of the refresh interval
	local frameTime = GetTime()
	for i = 1, #plates do
		local plate = plates[i]
		if plate:IsShown() then
			-- The game dims every non-target plate, and our frames inherit that. Remember
			-- its value (it marks the target), then undo it so only our setting applies.
			-- The game writes it again each frame, so this has to run each frame too.
			local P = plate.PL
			P.gameAlpha = plate:GetAlpha()
			if P.gameAlpha < 1 then plate:SetAlpha(1) end
			if P.fadeStart then SetPlateAlpha(P) end
			PL.TickTimers(P, frameTime)
		end
	end
	if acc < (db.updateInterval or 0.05) then
		-- new plates and cast bars are updated every frame; the rest stays on the slower tick
		UpdateFreshPlates()
		local now = GetTime()
		for i = 1, #plates do
			local plate = plates[i]
			local P = plate.PL
			if P.U and P.plateVisible and not P.nameOnly and plate:IsShown()
				and (P.castVisible or P.castbar:IsShown()) then
				local ok, err = pcall(UpdateCast, P, now)
				if not ok and not reported[err] then
					reported[err] = true
					Print("error: " .. tostring(err))
				end
				local casting = P.castVisible and true or false
				if (P.casting or false) ~= casting then
					P.casting = casting
					ApplyNameAnchor(P)
				end
			end
		end
		return
	end
	acc = 0
	if cvarAcc > 1 then cvarAcc = 0 PL.showFriends = (GetCVar("nameplateShowFriends") == "1") end
	if purgeAcc > 20 then purgeAcc = 0 PurgeAuras() end
	-- in battlegrounds and arenas the scoreboard lists every player's class
	PL.scoreAcc = PL.scoreAcc + 1
	if PL.scoreAcc >= 200 then
		PL.scoreAcc = 0
		local _, kind = IsInInstance()
		if (kind == "pvp" or kind == "arena") and RequestBattlefieldScoreData then RequestBattlefieldScoreData() end
	end
	local now = GetTime()
	local inCombat = UnitAffectingCombat("player") and true or false
	CountPlates()
	for i = 1, #plates do
		local plate = plates[i]
		if plate:IsShown() then SafeUpdate(plate, now, inCombat) end
	end
	PL.OrderPlates()
end

function PL.HasMotionSetting()
	local ok, value = pcall(GetCVar, "nameplateMotion")
	return ok and value ~= nil
end

function PL.ApplyMotion()
	if db.plateMotion == "game" or not PL.HasMotionSetting() then return end
	if InCombatLockdown and InCombatLockdown() then return end   -- retried after combat
	pcall(SetCVar, "nameplateMotion", db.plateMotion)
end

function PL.HasDistanceSetting()
	local ok, value = pcall(GetCVar, "nameplateMaxDistance")
	return ok and value ~= nil
end

function PL.ApplyDistance()
	if db.plateDistance <= 0 or not PL.HasDistanceSetting() then return end
	if InCombatLockdown and InCombatLockdown() then return end   -- retried after combat
	pcall(SetCVar, "nameplateMaxDistance", db.plateDistance)
end

function PL.ApplyAll()
	if not db then return end
	PL.ApplyDistance()
	PL.ApplyMotion()
	RefreshRole()
	wipe(auraViewCache)
	local inCombat = InCombatLockdown and InCombatLockdown()
	local combatDimensions = UnitAffectingCombat("player") and true or false
	for i = 1, #plates do
		LayoutPlate(plates[i], combatDimensions)
		PL.ApplyPlateSize(plates[i])
		local P = plates[i].PL
		HideBlizzard(P)
		if not inCombat then
			if db.hideMode == "alpha" then
				P.barFrame:Show(); P.nameFrame:Show()
				P.barFrame:SetAlpha(0); P.nameFrame:SetAlpha(0)
			else
				P.barFrame:SetAlpha(1); P.nameFrame:SetAlpha(1)
				P.barFrame:Hide(); P.nameFrame:Hide()
			end
		end
	end
	if PL.preview then LayoutPlate(PL.preview, PL.preview.state.combat) end
end

-- ===================================================================== text window (dump)
local textWin
function PL.ShowText(title, text)
	if not textWin then
		local w = CreateFrame("Frame", "FISHPLATESTextWin", UIParent)
		w:SetSize(700, 420); w:SetPoint("CENTER"); w:SetFrameStrata("DIALOG")
		w:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
			edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 32,
			insets = { left = 11, right = 12, top = 12, bottom = 11 } })
		w:EnableMouse(true); w:SetMovable(true); w:RegisterForDrag("LeftButton")
		w:SetScript("OnDragStart", w.StartMoving); w:SetScript("OnDragStop", w.StopMovingOrSizing)
		w.title = w:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		w.title:SetPoint("TOP", 0, -16)
		local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", -4, -4)
		local scroll = CreateFrame("ScrollFrame", "FISHPLATESTextScroll", w, "UIPanelScrollFrameTemplate")
		scroll:SetPoint("TOPLEFT", 20, -40); scroll:SetPoint("BOTTOMRIGHT", -40, 20)
		local edit = CreateFrame("EditBox", nil, scroll)
		edit:SetMultiLine(true); edit:SetFontObject(ChatFontNormal); edit:SetWidth(630)
		edit:SetAutoFocus(false)
		edit:SetScript("OnEscapePressed", function() w:Hide() end)
		scroll:SetScrollChild(edit)
		w.edit = edit
		textWin = w
	end
	textWin.title:SetText(title)
	textWin.edit:SetText(text)
	textWin:Show()
	textWin.edit:SetFocus()
	textWin.edit:HighlightText()
end

local function DumpFrame(f, indent, out, depth)
	if depth > 5 then return end
	local nm = f:GetName() or "-"
	out[#out + 1] = format("%s%s name=%s shown=%s alpha=%.2f children=%d regions=%d", indent, f:GetObjectType(), nm,
		tostring(f:IsShown()), f:GetAlpha(), f:GetNumChildren(), f:GetNumRegions())
	if f.GetMinMaxValues then
		local lo, hi = f:GetMinMaxValues()
		out[#out + 1] = format("%s  values: min=%s max=%s value=%s", indent, tostring(lo), tostring(hi), tostring(f:GetValue()))
	end
	for i, r in ipairs({ f:GetRegions() }) do
		local ot = r:GetObjectType()
		local extra = ""
		if ot == "FontString" then extra = " text=" .. tostring(r:GetText())
		elseif ot == "Texture" then extra = " tex=" .. tostring(r:GetTexture()) end
		out[#out + 1] = format("%s  region %d: %s shown=%s%s", indent, i, ot, tostring(r:IsShown()), extra)
	end
	for _, ch in ipairs({ f:GetChildren() }) do DumpFrame(ch, indent .. "    ", out, depth + 1) end
end

function PL.Dump()
	local out = { "FISHPLATES structure dump  (client build " .. tostring((select(2, GetBuildInfo()))) .. ")",
		format("tracked plates=%d  rejected plates=%d  last reason=%s", #plates, PL.badPlates or 0, tostring(PL.lastReason)), "" }
	local target
	for _, p in ipairs(plates) do if p.PL and p:IsShown() then target = p break end end
	if not target then
		for _, f in ipairs({ WorldFrame:GetChildren() }) do
			if IsNamePlate(f) then target = f break end
		end
	end
	if not target then
		out[#out + 1] = "No nameplate frame found. Turn nameplates on (V key / /fp show), stand near enemies, and try again."
	else
		DumpFrame(target, "", out, 0)
	end
	PL.ShowText("FISHPLATES dump - copy and paste this", table.concat(out, "\n"))
end

-- ===================================================================== preview
-- A fake plate driven by the real UpdatePlate, so the preview always matches the game.
local PREVIEW_UNITS = {
	{ key = "hostile",  label = "Enemy NPC",       name = "Nemo", bar = { 1, 0, 0 } },
	{ key = "neutral",  label = "Neutral NPC",     name = "Dory",       bar = { 1, 1, 0 } },
	{ key = "enemy",    label = "Enemy player",    name = "Nemo",       class = "ROGUE" },
	{ key = "friend",   label = "Friendly player", name = "Dory",         class = "PRIEST", friendly = true },
	{ key = "fnpc",     label = "Friendly NPC",    name = "Nemo",        bar = { 0, 1, 0 }, friendly = true },
}
PL.previewUnits = PREVIEW_UNITS

function PL.CreatePreview(parent)
	local plate = CreateFrame("Frame", nil, parent)
	plate:SetSize(1, 1)
	local state = { unit = 1, target = true, combat = false, casting = true, low = false, other = false, cc = false, started = GetTime() }
	plate.state = state
	local function info() return PREVIEW_UNITS[state.unit] end
	local function barColor()
		local u = info()
		if u.bar then return u.bar[1], u.bar[2], u.bar[3] end
		local r, g, b = GetClassColor(u.class)
		return r or 1, g or 0, b or 0
	end
	local P = {
		preview = true,
		healthbar = {
			GetStatusBarColor = barColor,
			GetMinMaxValues = function() return 0, 500000 end,
			GetValue = function() return state.low and 60000 or 365000 end,
		},
		nameText = {
			GetText = function() return info().name end,
			GetTextColor = function()
				if info().class then return barColor() end
				return 1, 1, 1
			end,
		},
		castbar = {
			IsShown = function() return state.casting end,
			GetMinMaxValues = function() return 0, 3 end,
			GetValue = function() return (GetTime() - state.started) % 3 end,
		},
		castName = { GetText = function() return "Tidal Splash" end },
		castIcon = { GetTexture = function() return "Interface\\Icons\\Spell_Frost_FrostBolt02" end },
		boss = { IsShown = function() return state.unit == 1 end },
		level = { GetText = function() return "90" end, GetTextColor = function() return 1, 0.82, 0 end },
		dragon = { IsShown = function() return state.unit == 2 end },
		raid = {
			IsShown = function() return true end,
			GetTexCoord = function() return 0.25, 0.25, 0.25, 0.5, 0.5, 0.25, 0.5, 0.5 end,
		},
	}
	plate.PL = P
	BuildPlate(plate, P)
	LayoutPlate(plate, false)
	PL.preview = plate
	return plate
end

local PREVIEW_AURAS = {
	{ "d", "Corruption", "Interface\\Icons\\Spell_Shadow_AbominationExplosion", 14, 0, "Magic" },
	{ "d", "Rend", "Interface\\Icons\\Ability_Gouge", 9, 0 },
	{ "d", "Deadly Poison", "Interface\\Icons\\Ability_Rogue_DualWeild", 2.5, 5, "Poison" },
	{ "b", "Power Word: Shield", "Interface\\Icons\\Spell_Holy_PowerWordShield", 12, 0, "Magic", true, true },
	{ "b", "Enrage", "Interface\\Icons\\Spell_Shadow_UnholyFrenzy", 8, 0, nil, false, true },
}

function PL.UpdatePreview()
	local plate = PL.preview
	if not plate then return end
	local P, state = plate.PL, plate.state
	local u = PREVIEW_UNITS[state.unit]
	P.fakeTarget, P.fakeFriendly, P.fakeOther = state.target, u.friendly or false, state.other and not state.target
	local t = GetTime()
	P.previewCC = state.cc and not u.friendly and {
		{ ccType = "stun", casterName = "Nemo-Whitemane", icon = "Interface\\Icons\\Spell_Holy_SealOfMight", expires = t + 5 - t % 5 },
		{ ccType = "root", casterName = "Dory", icon = "Interface\\Icons\\Spell_Frost_FrostNova", expires = t + 8 - t % 8 },
	} or nil
	local now = GetTime()
	local list = auraDB.preview or {}
	auraDB.preview = list
	for i, a in ipairs(PREVIEW_AURAS) do
		if not u.friendly and (a[1] == "d" or db.buffMode ~= "off") then
			local e = list[i] or {
				kind = a[1],
				name = a[2],
				icon = a[3],
				duration = a[4],
				count = a[5],
				dtype = a[6],
				stealable = a[7],
				own = a[8],
				mine = (a[1] == "d"),
			}
			if not e.expires or e.expires <= now then e.expires = now + a[4] end
			list[i] = e
		else
			list[i] = nil
		end
	end
	UpdatePlate(plate, now, state.combat)
end

-- ===================================================================== profiles
local root, charKey

local function DeepCopy(t)
	if type(t) ~= "table" then return t end
	local out = {}
	for k, v in pairs(t) do out[k] = DeepCopy(v) end
	return out
end

local function Migrate(p)
	-- 1.17: the Corners indicator and its settings are gone; Pins replaces it
	if p.bracketStyle == "corners" then p.bracketStyle = "Pins" end
	p.bracketLength, p.bracketThickness, p.bracketGap = nil, nil, nil
	if p.colors then p.colors.targetBracket = nil end
	-- start every profile on the flat bar once; a texture picked afterwards is kept
	if not p.flatBarDefault then
		p.flatBarDefault = true
		p.texture = defaults.texture
	end
	-- 1.11: name settings moved from the shared Texts page to each unit type
	p.units = p.units or {}
	local moved
	for unitType in pairs(defaults.units) do
		local u = p.units[unitType] or {}
		p.units[unitType] = u
		if u.namePos == nil then
			moved = true
			for _, key in ipairs({ "showName", "namePos", "nameWidth", "nameOffsetX", "nameOffsetY", "nameShadow" }) do
				if p[key] ~= nil then u[key] = p[key] end
			end
			if (u.nameSize or 0) == 0 then u.nameSize = p.nameSize end
			if (u.nameOutline or "global") == "global" and p.nameOutline ~= "global" then u.nameOutline = p.nameOutline end
			if (u.nameAlpha or 0) == 0 then u.nameAlpha = p.nameAlpha end
		end
	end
	if moved then
		p.showName, p.namePos, p.nameWidth, p.nameOffsetX, p.nameOffsetY = nil, nil, nil, nil, nil
		p.nameShadow, p.nameSize, p.nameOutline, p.nameAlpha = nil, nil, nil, nil
	end
	if p.executeStyle then
		p.executeRecolor = p.executeStyle ~= "glow"
		p.executeGlow = p.executeStyle ~= "colour"
		p.executeStyle = nil
	end
	-- texts that used to share a setting keep their look
	p.castTimeSize = p.castTimeSize or p.castTextSize
	p.castTimeOutline = p.castTimeOutline or p.castOutline
	p.stackOutline = p.stackOutline or p.auraOutline
	p.levelOutline = p.levelOutline or p.hpOutline
end

PL.defaults = defaults

local function PrepareProfile(p)
	Migrate(p)
	if p.healthTextMode == "value" then p.healthTextMode = "remaining" end
	CopyDefaults(defaults, p)
	return p
end

-- 0.8: move existing profiles to the new default layout once, and carry old options over
local function UpdateProfiles()
	if root.lookVersion then return end
	root.lookVersion = 1
	for _, p in pairs(root.profiles) do
		for _, key in ipairs({ "width", "height", "combatWidth", "combatHeight", "castHeight", "namePos",
			"healthTextMode", "healthTextPosition", "healthTextDecimals", "auraSize", "auraGap" }) do
			p[key] = nil
		end
		if p.friendlyNameOnly == false then
			p.units = { friendlyNPC = { nameOnly = false }, friendlyPlayer = { nameOnly = false } }
		end
		p.friendlyNameOnly = nil
	end
end

-- 1.1: undo the NEMO profile and glows that 1.0 switched on by itself
local function RemoveNemo()
	if not root.nemoAdded or root.nemoRemoved then return end
	root.nemoRemoved = true
	if root.profiles.NEMO then
		if not root.profiles.Default then
			-- fresh 1.0 install: keep NPC colours and hidden auras, drop the rest
			local old = root.profiles.NEMO
			root.profiles.Default = { npcColors = old.npcColors, auraBlacklist = old.auraBlacklist }
		end
		root.profiles.NEMO = nil
	end
	for char, name in pairs(root.chars) do
		if name == "NEMO" then root.chars[char] = "Default" end
	end
	for _, p in pairs(root.profiles) do
		p.targetGlowOn, p.executeStyle = nil, nil
	end
end

local function ApplyNemoLook()
	if root.look13 then return end
	root.look13 = true
	local targets = { Default = true }
	for name in pairs(root.profiles) do
		if name:lower() == "nemo" then targets[name] = true end
	end
	for char, name in pairs(root.chars) do
		if char:lower():find("^nemo %-") then targets[name] = true end
	end
	for name in pairs(targets) do
		local p = root.profiles[name]
		if p then
			Migrate(p)   -- first, or an old executeStyle would turn the glow back on
			p.execute, p.executeGlow, p.executeParticles, p.targetGlowOn = false, false, "off", false
			p.auraSize = 18
		end
	end
end

-- 1.4: the Default profile is now called NEMO
local function RenameDefault()
	if root.renamed14 then return end
	root.renamed14 = true
	if root.profiles.Default and not root.profiles.NEMO then
		root.profiles.NEMO, root.profiles.Default = root.profiles.Default, nil
		for char, name in pairs(root.chars) do
			if name == "Default" then root.chars[char] = "NEMO" end
		end
	end
end

-- 1.6: the orange / blue theme was reverted; move its untouched colours back
local function RevertTheme()
	if root.theme16 then return end
	root.theme16 = true
	local themed = { cast = { 1, 0.52, 0.08 }, barBackground = { 0.02, 0.05, 0.12 },
		targetGlowColor = { 1, 0.6, 0.15 }, buffBorder = { 0.15, 0.45, 1 } }
	for _, p in pairs(root.profiles) do
		for key, was in pairs(themed) do
			local c = p.colors and p.colors[key]
			if c and abs(c[1] - was[1]) < 0.01 and abs(c[2] - was[2]) < 0.01 and abs(c[3] - was[3]) < 0.01 then
				p.colors[key] = DeepCopy(defaults.colors[key])
			end
		end
	end
end

-- 1.7: NEMO's look (flat bar, bar/target glow, no cast particles or boss skull)
local function ApplyNemoLook17()
	if root.look17 then return end
	root.look17 = true
	local targets = {}
	for name in pairs(root.profiles) do
		if name:lower() == "nemo" then targets[name] = true end
	end
	for char, name in pairs(root.chars) do
		if char:lower():find("^nemo %-") then targets[name] = true end
	end
	for name in pairs(targets) do
		local p = root.profiles[name]
		if p then
			p.castSparks = "off"
			p.castEdgeSpark = true
			p.showBorder = false
			p.texture = defaults.texture
			p.showBossIcon = false
			p.targetGlowOn = true
			p.glowShape, p.glowSides = "edges", "both"
			p.glowSize, p.glowAlpha, p.glowLine = 10, 0.3, 1
			p.executeGlow = true
			p.executeMarker, p.executeMarkerWidth, p.executeMarkerAlways = "zone", 2, true
		end
	end
end

-- 1.8: bigger CC icons on the right, and thinner enemy names for NEMO
local function ApplyLook18()
	if root.look18 then return end
	root.look18 = true
	for name, p in pairs(root.profiles) do
		if p.ccIconSize == 14 then p.ccIconSize = 20 end
		if name:lower() == "nemo" then
			p.showCC, p.ccSide = true, "right"
			if p.nameOutline == nil or p.nameOutline == "global" then p.nameOutline = "SHADOW" end
		end
	end
end

-- 1.9: applier names are off unless asked for
local function ApplyLook19()
	if root.look19 then return end
	root.look19 = true
	for _, p in pairs(root.profiles) do p.ccShowName = false end
end

-- 1.10: soft round halo and precise percentage are the defaults; move saved profiles over once
local function ApplyLook110()
	if root.look110 then return end
	root.look110 = true
	for _, p in pairs(root.profiles) do
		p.glowShape, p.healthTextMode = "round", "precise"
	end
end

-- 1.11: faster refresh by default; profiles still on the old default move over once
local function ApplyRefresh111()
	if root.refresh111 then return end
	root.refresh111 = true
	for _, p in pairs(root.profiles) do
		if p.updateInterval == 0.2 then p.updateInterval = 0.05 end
	end
end

-- 1.13.9: small, outlined, full-strength cast spell name; custom values are kept, runs once
local function ApplyCastText()
	if root.castText1139 then return end
	root.castText1139 = true
	for _, p in pairs(root.profiles) do
		if p.castTextSize == 0 then p.castTextSize = 9 end
		if p.castOutline == "global" or p.castOutline == "SHADOW" then p.castOutline = "OUTLINE" end
		if p.castAlpha == 0.8 then p.castAlpha = 1 end
	end
end

-- 1.14: no shadow on the cast spell name, and the new cast bar colours.
-- Only values still on the old default are moved, once.
function PL.ApplyCast114()
	if root.cast114 then return end
	root.cast114 = true
	local old = { cast = { 1.00, 0.80, 0.10 }, castNoInterrupt = { 0.60, 0.60, 0.60 } }
	for _, p in pairs(root.profiles) do
		if p.castShadow == "global" then p.castShadow = "off" end
		for key, was in pairs(old) do
			local c = p.colors and p.colors[key]
			if c and abs(c[1] - was[1]) < 0.01 and abs(c[2] - was[2]) < 0.01 and abs(c[3] - was[3]) < 0.01 then
				p.colors[key] = DeepCopy(defaults.colors[key])
			end
		end
	end
end

-- 1.15: brackets and edge light replace the target glow, outline and arrows. Runs once.
function PL.ApplyTarget115()
	if root.target115 then return end
	root.target115 = true
	local old = { hostile = { 0.85, 0.15, 0.15 }, enemyPlayer = { 0.85, 0.15, 0.15 } }
	for _, p in pairs(root.profiles) do
		p.targetGlowOn, p.targetBorderOn, p.targetArrows = false, false, false
		for key, was in pairs(old) do
			local c = p.colors and p.colors[key]
			if c and abs(c[1] - was[1]) < 0.01 and abs(c[2] - was[2]) < 0.01 and abs(c[3] - was[3]) < 0.01 then
				p.colors[key] = DeepCopy(defaults.colors[key])
			end
		end
	end
end

-- 1.15.1: no bar border, no mouseover outline. Runs once.
function PL.ApplyLook1151()
	if root.look1151 then return end
	root.look1151 = true
	for _, p in pairs(root.profiles) do
		p.showBorder, p.hoverBorderOn = false, false
	end
end

-- 1.18: other plates are less faded. Only profiles still on the old default move, once.
function PL.ApplyAlpha118()
	if root.alpha118 then return end
	root.alpha118 = true
	for _, p in pairs(root.profiles) do
		if p.nonTargetAlpha == 0.6 then p.nonTargetAlpha = defaults.nonTargetAlpha end
	end
end

-- 1.18: plates overlap by default. A chosen Stack or Spread is kept. Runs once.
function PL.ApplyMotion118()
	if root.motion118 then return end
	root.motion118 = true
	for _, p in pairs(root.profiles) do
		if p.plateMotion == "game" then p.plateMotion = "0" end
	end
end

-- 1.15.2: softer edge light. Runs once.
function PL.ApplyLight1152()
	if root.light1152 then return end
	root.light1152 = true
	for _, p in pairs(root.profiles) do
		if p.edgeLightAlpha == 0.55 then p.edgeLightAlpha = 0.25 end
	end
end

local function UseProfile(name)
	root.profiles[name] = PrepareProfile(root.profiles[name] or {})
	root.chars[charKey] = name
	db = root.profiles[name]
	PL.db = db
end

function PL.ProfileName() return root.chars[charKey] end

function PL.ProfileList()
	local names = {}
	for name in pairs(root.profiles) do names[#names + 1] = name end
	table.sort(names)
	return names
end

function PL.SetProfile(name)
	if not root.profiles[name] then return end
	UseProfile(name)
	PL.ApplyAll()
end

function PL.NewProfile(name, clean)
	name = (name or ""):match("^%s*(.-)%s*$")
	if name == "" then return false, "type a profile name first" end
	if root.profiles[name] then return false, "a profile with that name already exists" end
	root.profiles[name] = clean and {} or DeepCopy(db)
	UseProfile(name)
	PL.ApplyAll()
	return true
end

function PL.DeleteProfile()
	local name = PL.ProfileName()
	if name == "NEMO" then return false, "the NEMO profile cannot be deleted (you can reset it)" end
	root.profiles[name] = nil
	for char, p in pairs(root.chars) do
		if p == name then root.chars[char] = "NEMO" end
	end
	UseProfile("NEMO")
	PL.ApplyAll()
	return true
end

function PL.ResetProfile()
	local name = PL.ProfileName()
	root.profiles[name] = {}
	UseProfile(name)
	PL.ApplyAll()
end

-- Presets only touch layout; colours, NPC colours, font and blacklist are kept.
local PRESET_KEYS = {
	"width", "height", "combatWidth", "combatHeight", "castHeight", "texture", "barShape", "borderSize",
	"backgroundAlpha", "fontSize", "nameSize", "hpSize", "namePos", "healthTextMode", "healthTextPosition",
	"healthTextDecimals", "auraSize", "auraMax", "auraShape", "auraGap", "targetScale", "nonTargetAlpha",
	"arrowSize", "arrowGap", "targetBrackets", "bracketStyle",
	"targetEdgeLight", "edgeLightAlpha", "targetArrows", "castSparks", "castEdgeSpark", "showBorder", "showBossIcon", "barGlowOn",
	"targetGlowOn", "glowShape", "glowSides", "glowSize", "glowAlpha", "glowLine",
	"executeGlow", "executeMarker", "executeMarkerWidth", "executeMarkerAlways",
	"auraKindBadge", "showCC", "showTotems", "showPets", "showSummons",
}
PL.presets = {
	{ name = "NEMO (default)", values = {} },
	{ name = "Clean (name above)", values = { namePos = "above", healthTextMode = "percent", healthTextDecimals = 0,
		auraSize = 22, castHeight = 10 } },
	{ name = "Compact", values = { width = 100, height = 8, combatWidth = 100, combatHeight = 8, castHeight = 8,
		fontSize = 9, auraSize = 18, auraShape = "wide", healthTextPosition = "right" } },
	{ name = "Large", values = { width = 150, height = 18, combatWidth = 150, combatHeight = 18, castHeight = 14,
		fontSize = 12, auraSize = 28, healthTextMode = "both", nonTargetAlpha = 0.8 } },
}

function PL.ApplyPreset(presetName)
	for _, preset in ipairs(PL.presets) do
		if preset.name == presetName then
			for _, key in ipairs(PRESET_KEYS) do
				local v = preset.values[key]
				if v == nil then v = defaults[key] end
				db[key] = v
			end
			for _, U in pairs(db.units) do
				U.namePos, U.nameSize = preset.values.namePos or "below", 0
			end
			PL.ApplyAll()
			return true
		end
	end
end

-- ===================================================================== import / export
-- A flat "path=type:value" list. Imported text is parsed, never executed.
local function Esc(s) return (s:gsub("[^%w _%.\\'%-]", function(ch) return format("%%%02X", ch:byte()) end):gsub("%.", "%%2E")) end
local function Unesc(s) return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end
local FREE_TABLES = { npcColors = "color", auraBlacklist = "string", hideIcons = "string", extraNames = "string", ccExtra = "string" }

function PL.Export()
	local out = {}
	local function walk(t, prefix)
		for k, v in pairs(t) do
			local path = prefix .. (type(k) == "number" and "#" .. k or Esc(k))
			if type(v) == "table" then
				walk(v, path .. ".")
			else
				out[#out + 1] = path .. "=" .. type(v):sub(1, 1) .. ":" .. (type(v) == "string" and Esc(v) or tostring(v))
			end
		end
	end
	for k, v in pairs(db) do
		if defaults[k] ~= nil then walk({ [k] = v }, "") end
	end
	table.sort(out)
	return "FP1!" .. table.concat(out, ";")
end

local function IsColor(t)
	return type(t) == "table" and type(t[1]) == "number" and type(t[2]) == "number" and type(t[3]) == "number"
end

function PL.Import(text)
	text = (text or ""):gsub("[\r\n]", "")
	local body = text:match("^%s*FP1!(.-)%s*$")
	if not body then return false, "that is not a FISHPLATES profile string" end
	local data = {}
	for item in body:gmatch("[^;]+") do
		local path, kind, raw = item:match("^([^=]+)=([nbs]):(.*)$")
		if not path then return false, "the string is damaged or incomplete" end
		local value
		if kind == "n" then
			value = tonumber(raw)
		elseif kind == "b" then
			value = raw == "true"
		else
			value = Unesc(raw)
		end
		if value == nil then return false, "the string is damaged or incomplete" end
		local keys = {}
		for part in path:gmatch("[^%.]+") do
			keys[#keys + 1] = part:sub(1, 1) == "#" and tonumber(part:sub(2)) or Unesc(part)
		end
		local t = data
		for i = 1, #keys - 1 do
			if type(t[keys[i]]) ~= "table" then t[keys[i]] = {} end
			t = t[keys[i]]
		end
		t[keys[#keys]] = value
	end
	if data.executeStyle then Migrate(data) end
	-- keep only known settings with the expected type
	local profile = {}
	for key, default in pairs(defaults) do
		local v = data[key]
		if FREE_TABLES[key] then
			profile[key] = {}
			for k, item in pairs(type(v) == "table" and v or {}) do
				if FREE_TABLES[key] == "color" and IsColor(item) then profile[key][k] = item
				elseif FREE_TABLES[key] == "string" and type(item) == "string" then profile[key][k] = item end
			end
		elseif key == "colors" then
			profile.colors = {}
			for name in pairs(default) do
				if type(v) == "table" and IsColor(v[name]) then profile.colors[name] = v[name] end
			end
		elseif key == "units" then
			profile.units = {}
			for unitType, fields in pairs(default) do
				local from = type(v) == "table" and v[unitType]
				profile.units[unitType] = {}
				for field, d in pairs(fields) do
					if type(from) == "table" and type(from[field]) == type(d) then profile.units[unitType][field] = from[field] end
				end
			end
		elseif type(v) == type(default) then
			profile[key] = v
		end
	end
	local name = PL.ProfileName()
	root.profiles[name] = profile
	UseProfile(name)
	PL.ApplyAll()
	return true
end

-- ===================================================================== slash commands
PL.Print = Print
PL.SyncFriendlyNameplates = SyncFriendlyNameplates

local function SlashHandler(msg)
	msg = msg or ""
	local cmd, rest = msg:match("^(%S*)%s*(.-)$")
	cmd = cmd:lower()
	if cmd == "" or cmd == "options" or cmd == "config" then
		PL.ToggleOptions()
	elseif cmd == "distance" then
		local n = tonumber(rest)
		if not PL.HasDistanceSetting() then
			Print("this client has no nameplate distance setting, so an addon cannot change the range.")
		elseif n then
			db.plateDistance = max(0, min(100, n))
			PL.ApplyDistance()
			Print("nameplate distance: " .. db.plateDistance)
		else
			Print("usage: /fp distance <yards>   (current: " .. tostring(GetCVar("nameplateMaxDistance")) .. ")")
		end
	elseif cmd == "minimap" then
		PL.SetMinimapShown(not PL.MinimapShown())
	elseif cmd == "dump" then
		PL.Dump()
	elseif cmd == "show" then
		SetCVar("nameplateShowEnemies", 1)
		SyncFriendlyNameplates()
		Print("enemy nameplates on; friendly nameplates " ..
			(db.showFriendlyPlates and "on" or "off") .. " (change this in General).")
	elseif cmd == "hidemode" then
		if rest == "alpha" or rest == "hide" then
			db.hideMode = rest
			PL.ApplyAll()
			Print("hide mode: " .. rest)
		else
			Print("usage: /fp hidemode hide|alpha   (current: " .. db.hideMode .. ")")
		end
	elseif cmd == "texture" or cmd == "font" then
		if rest == "" then
			Print(cmd .. " is: " .. tostring(db[cmd]))
		else
			db[cmd] = rest
			PL.ApplyAll()
		end
	elseif cmd == "npc" then
		local sub, arg = rest:match("^(%S*)%s*(.-)$")
		sub = sub:lower()
		local name = (arg ~= "" and arg) or UnitName("target")
		if sub == "list" then
			PL.ToggleOptions("NPC colors", true)
		elseif sub == "add" or sub == "remove" then
			if not name then Print("target an NPC or pass a name: /fp npc " .. sub .. " <name>") return end
			if sub == "remove" then
				db.npcColors[name] = nil
				Print("removed colour for " .. name)
			else
				db.npcColors[name] = db.npcColors[name] or { 1, 0.4, 0.8 }
				PL.ToggleOptions("NPC colors", true)
			end
		else
			Print("usage: /fp npc add [name] | remove [name] | list   (no name = your target)")
		end
	elseif cmd == "reset" then
		PL.ResetProfile()
		if PL.RefreshOptions then PL.RefreshOptions() end
		Print("profile '" .. PL.ProfileName() .. "' reset to the clean defaults.")
	else
		Print("commands: /fp (options)  distance  minimap  dump  show  reset  hidemode hide|alpha  npc add|remove|list")
	end
end

-- ===================================================================== minimap button
local minimapButton

local function PlaceMinimapButton()
	local rad = math.rad(root.minimap.angle)
	local x, y = math.cos(rad), math.sin(rad)
	local radius = (Minimap:GetWidth() / 2) + 6
	if GetMinimapShape and GetMinimapShape() == "SQUARE" then
		local stretch = 1 / max(abs(x), abs(y))
		x, y = x * stretch, y * stretch
	end
	minimapButton:ClearAllPoints()
	minimapButton:SetPoint("CENTER", Minimap, "CENTER", x * radius, y * radius)
end

local function CreateMinimapButton()
	local b = CreateFrame("Button", "FISHPLATESMinimapButton", Minimap)
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	local halo = b:CreateTexture(nil, "BACKGROUND")
	halo:SetTexture(IMG .. "halo")
	halo:SetBlendMode("ADD")
	halo:SetVertexColor(1, 0.62, 0.15)
	halo:SetSize(54, 54)
	halo:SetPoint("CENTER", b, "CENTER", 0, 0)
	local breathe = CreateFrame("Frame", nil, b)
	local t = 0
	breathe:SetScript("OnUpdate", function(_, elapsed)
		t = t + elapsed
		halo:SetAlpha(0.65 + 0.25 * math.sin(t * 2.2))
	end)
	b.halo = halo
	local back = b:CreateTexture(nil, "BACKGROUND")
	back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	back:SetSize(20, 20)
	back:SetPoint("TOPLEFT", 7, -5)
	local icon = b:CreateTexture(nil, "ARTWORK")
	SetIcon(icon, IMG .. "nemo_round")
	icon:SetSize(19, 19)
	icon:SetPoint("TOPLEFT", 7, -6)
	local ring = b:CreateTexture(nil, "OVERLAY")
	ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	ring:SetSize(53, 53)
	ring:SetPoint("TOPLEFT")
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnClick", function() PL.ToggleOptions() end)
	b:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", function()
			local mx, my = Minimap:GetCenter()
			local cx, cy = GetCursorPosition()
			local scale = Minimap:GetEffectiveScale()
			root.minimap.angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
			PlaceMinimapButton()
		end)
	end)
	b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine("FISHPLATES")
		GameTooltip:AddLine("Click: settings. Drag: move.", 1, 1, 1)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

function PL.MinimapShown() return root.minimap.show end
function PL.MinimapGlow() return root.minimap.glow ~= false end
function PL.SetMinimapGlow(on)
	root.minimap.glow = on and true or false
	PL.SetMinimapShown(root.minimap.show)
end

function PL.SetMinimapShown(show)
	root.minimap.show = show and true or false
	if show and not minimapButton then minimapButton = CreateMinimapButton() end
	if not minimapButton then return end
	if root.minimap.glow == false then minimapButton.halo:Hide() else minimapButton.halo:Show() end
	if show then PlaceMinimapButton(); minimapButton:Show() else minimapButton:Hide() end
end

local function SetupLaunchers()
	root.minimap = root.minimap or { show = true, angle = 215 }
	PL.SetMinimapShown(root.minimap.show)
	local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
	if LDB then
		LDB:NewDataObject("FISHPLATES", { type = "launcher", icon = PL.fishIcon,
			OnClick = function() PL.ToggleOptions() end })
	end
end

-- ===================================================================== events
local function LoadSettings()
	local saved = FISHPLATESDB or {}
	if not saved.profiles then
		-- 0.6 and older stored one flat table: it becomes the Default profile
		local old = saved
		if (old.dbVersion or 0) < DB_VERSION then old = { npcColors = old.npcColors } end
		if old.colors then
			old.colors.targetBackground = old.colors.targetBackground or old.colors.targetGlow
			old.colors.targetGlow = nil
		end
		if old.targetBackground == nil then old.targetBackground = old.targetGlow end
		for _, key in ipairs({ "dbVersion", "targetGlow", "targetGlowStyle", "targetBorder", "targetBorderStyle",
			"classColorOverrides", "healthTextPositionDefaultVersion", "classColorDefaultVersion" }) do
			old[key] = nil
		end
		saved = { profiles = { Default = old }, chars = {} }
	end
	saved.chars = saved.chars or {}
	saved.dbVersion = 3
	FISHPLATESDB = saved
	root = saved
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(self, event, ...)
	if event == "ADDON_LOADED" then
		if (...) ~= ADDON_NAME then return end
		LoadSettings()
		PL.root = root
		self:UnregisterEvent("ADDON_LOADED")
		self:RegisterEvent("PLAYER_LOGIN")
	elseif event == "PLAYER_LOGIN" then
		playerGUID = UnitGUID("player")
		charKey = (UnitName("player") or "?") .. " - " .. (GetRealmName() or "?")
		UpdateProfiles()
		root.classes = root.classes or {}
		classCache, classCount = root.classes, 0
		for _ in pairs(classCache) do classCount = classCount + 1 end
		local name = root.chars[charKey]
		RemoveNemo()
		ApplyNemoLook()
		RenameDefault()
		RevertTheme()
		ApplyNemoLook17()
		ApplyLook18()
		ApplyLook19()
		ApplyLook110()
		ApplyRefresh111()
		ApplyCastText()
		PL.ApplyCast114()
		PL.ApplyTarget115()
		PL.ApplyLook1151()
		PL.ApplyLight1152()
		PL.ApplyAlpha118()
		PL.ApplyMotion118()
		-- 1.6: the settings window now opens at 120%
		if not root.scale16 then
			root.scale16 = true
			if root.window then root.window.scale = 1.2 end
		end
		name = root.chars[charKey]
		UseProfile((name and root.profiles[name]) and name or "NEMO")
		LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
		PL.LSM, PL.bundledFonts = LSM, bundledFonts
		RegisterBundledFonts()
		SyncFriendlyNameplates()
		SyncFriendlyClassColor()
		RefreshGroupClasses()
		RefreshRole()
		SLASH_FISHPLATES1 = "/fp"
		SLASH_FISHPLATES2 = "/fishplates"
		SlashCmdList["FISHPLATES"] = SlashHandler
		if PL.RegisterBlizzardPanel then PL.RegisterBlizzardPanel() end
		SetupLaunchers()
		self:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
		self:RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED")
		self:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
		self:RegisterEvent("PLAYER_ENTERING_WORLD")
		self:RegisterEvent("GROUP_ROSTER_UPDATE")
		self:RegisterEvent("PLAYER_REGEN_ENABLED")
		self:RegisterEvent("PLAYER_REGEN_DISABLED")
		self:RegisterEvent("UNIT_AURA")
		for _, e in ipairs({ "UPDATE_MOUSEOVER_UNIT", "PLAYER_TARGET_CHANGED", "GUILD_ROSTER_UPDATE",
			"UNIT_TARGET", "PLAYER_FOCUS_CHANGED", "ARENA_OPPONENT_UPDATE", "FRIENDLIST_UPDATE",
			"WHO_LIST_UPDATE", "UPDATE_BATTLEFIELD_SCORE",
			"CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE", "CHAT_MSG_TEXT_EMOTE", "CHAT_MSG_CHANNEL",
			"CHAT_MSG_GUILD", "CHAT_MSG_PARTY", "CHAT_MSG_RAID", "CHAT_MSG_WHISPER" }) do
			self:RegisterEvent(e)
		end
		if IsInGuild and IsInGuild() and GuildRoster then GuildRoster() end
		if ShowFriends then ShowFriends() end   -- asks the server for the friend list
		driver:SetScript("OnUpdate", OnUpdate)
		PL.CatchNewPlates = CatchNewPlates
		WorldFrame:HookScript("OnUpdate", CatchNewPlates)
		Print("v" .. PL.version .. " loaded. /fp for options, /fp show to enable enemy nameplates, /fp dump if nothing changes.")
	elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
		OnCombatLog(self, event, ...)
		local _, cle, _, srcGUID, srcName, srcFlags, _, dstGUID, dstName, dstFlags = ...
		if srcName and not classCache[ShortName(srcName)] and bit.band(srcFlags or 0, 0x400) ~= 0 then LearnGUID(srcGUID, srcName) end
		if dstName and not classCache[ShortName(dstName)] and bit.band(dstFlags or 0, 0x400) ~= 0 then LearnGUID(dstGUID, dstName) end
		-- Player/pet-owned summons are extra entities; enemy-summoned adds are not.
		if cle == "SPELL_SUMMON" and dstName
			and (srcGUID == playerGUID or bit.band(srcFlags or 0, CONTROL_PLAYER) ~= 0) then
			MarkExtra(dstName, "summon")
		end
	elseif event == "UNIT_AURA" then
		local unit = ...
		if unit == "target" or unit == "mouseover" then
			local guid = UnitGUID(unit)
			if guid then
				unitAuraScanTime[guid] = nil
				InvalidateAuraView(guid)
				for i = 1, #plates do
					local P = plates[i].PL
					if P.guid == guid then P.nextScan, P.nextAuraUpdate = nil, nil end
				end
			end
		end
	elseif event == "UNIT_TARGET" then
		local unit = ...
		if unit then LearnUnit(unit .. "target") end
	elseif event == "PLAYER_FOCUS_CHANGED" then
		LearnUnit("focus")
	elseif event == "ARENA_OPPONENT_UPDATE" then
		for i = 1, 5 do LearnUnit("arena" .. i) end
	elseif event == "FRIENDLIST_UPDATE" then
		PL.LearnFriends()
	elseif event == "WHO_LIST_UPDATE" then
		PL.LearnWho()
	elseif event == "UPDATE_BATTLEFIELD_SCORE" then
		PL.LearnScoreboard()
	elseif event == "UPDATE_MOUSEOVER_UNIT" then
		LearnUnit("mouseover")
	elseif event == "PLAYER_TARGET_CHANGED" then
		targetSettleUntil = GetTime() + 0.1
		LearnUnit("target")
	elseif event == "GUILD_ROSTER_UPDATE" then
		LearnGuild()
	elseif event:find("^CHAT_MSG_") then
		local _, author = ...
		LearnGUID(select(12, ...), author)
	elseif event == "GROUP_ROSTER_UPDATE" then
		RefreshGroupClasses()
	elseif event == "PLAYER_ENTERING_WORLD" then
		SyncFriendlyNameplates()
		SyncFriendlyClassColor()
		RefreshGroupClasses()
		PL.ApplyAll()
		-- plates already there when the loading screen ends
		if PL.CatchNewPlates then PL.CatchNewPlates() end
	elseif event == "PLAYER_REGEN_DISABLED" then
		PL.PrepareSizes()
	elseif event == "PLAYER_REGEN_ENABLED" then
		if friendlyNameplateSyncPending then SyncFriendlyNameplates() end
		if classColorSyncPending then SyncFriendlyClassColor() end
		PL.ApplyAll()
	else
		RefreshRole()
	end
end)

-- ===================================================================== settings window
;(function(...)
--[[ FISHPLATES settings window: resizable, searchable, reflowing, with a live preview. ]]
local PL = _G.FISHPLATES
local floor, max, min, abs, format = math.floor, math.max, math.min, math.abs, string.format

local WHITE = "Interface\\Buttons\\WHITE8X8"
local ACCENT = { 0.25, 0.75, 1.00 }
local SOFT = { 0.16, 0.34, 0.46 }
local EDGE = { 0.22, 0.22, 0.25 }
local IMG = "Interface\\AddOns\\FISHPLATES\\images\\"
local SIDEBAR, ROW, MINW, MINH = 140, 46, 640, 500

local win, canvas, scroll, bar, preview, searchBox, popup
local pages, order, current, query = {}, {}, nil, ""

local function db() return PL.db end

-- "units.enemyNPC.scale" -> the table holding the value, and its key
local function Ref(path)
	local t = db()
	local head, rest = path:match("^([^%.]+)%.(.+)$")
	while head do
		t, path = t[head], rest
		head, rest = path:match("^([^%.]+)%.(.+)$")
	end
	return t, path
end

-- ------------------------------------------------------------------ primitives
local function Skin(f, shade, edge)
	f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
	f:SetBackdropColor(shade, shade, shade + 0.01, 0.97)
	f:SetBackdropBorderColor(EDGE[1], EDGE[2], EDGE[3], edge == 0 and 0 or 1)
end

local function Text(parent, template, text)
	local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
	fs:SetJustifyH("LEFT")
	if text then fs:SetText(text) end
	return fs
end

local function Button(parent, label, width, onClick)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width or 120, 22)
	Skin(b, 0.14)
	b.text = Text(b)
	b.text:SetPoint("LEFT", 6, 0)
	b.text:SetPoint("RIGHT", -6, 0)
	b.text:SetJustifyH("CENTER")
	b.text:SetHeight(12)
	b.text:SetText(label or "")
	b:SetScript("OnEnter", function(self) self:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1) end)
	b:SetScript("OnLeave", function(self)
		if self.active then self:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
		else self:SetBackdropBorderColor(EDGE[1], EDGE[2], EDGE[3], 1) end
	end)
	b:SetScript("OnClick", onClick)
	function b:SetActive(on)
		self.active = on
		if on then
			self:SetBackdropColor(ACCENT[1] * 0.3, ACCENT[2] * 0.3, ACCENT[3] * 0.3, 1)
			self:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
		else
			self:SetBackdropColor(0.14, 0.14, 0.15, 0.97)
			self:SetBackdropBorderColor(EDGE[1], EDGE[2], EDGE[3], 1)
		end
	end
	return b
end

local function Input(parent, width, onEnter)
	local e = CreateFrame("EditBox", nil, parent)
	e:SetSize(width, 20)
	Skin(e, 0.05)
	e:SetFontObject(GameFontHighlightSmall)
	e:SetTextInsets(6, 6, 0, 0)
	e:SetAutoFocus(false)
	e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	e:SetScript("OnEnterPressed", function(self)
		if onEnter then onEnter(self:GetText()) end
		self:ClearFocus()
	end)
	return e
end

local function Changed(key)
	if key == "showFriendlyPlates" then PL.SyncFriendlyNameplates() end
	PL.ApplyAll()
end

-- ------------------------------------------------------------------ dropdown popup
local POPUP_ROWS = 12
local POPUP_SCROLL_W = 10

local function FillPopup()
	local items = popup.items
	local maxOffset = max(0, #items - POPUP_ROWS)
	popup.offset = max(0, min(popup.offset, maxOffset))
	for i = 1, POPUP_ROWS do
		local row, item = popup.rows[i], items[i + popup.offset]
		if item then
			row.item = item
			if not (item.font and row.text:SetFont(item.font, 12, "")) then row.text:SetFont("Fonts\\FRIZQT__.TTF", 11, "") end
			row.text:SetText(item.text)
			if item.value == popup.selected then row.text:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
			else row.text:SetTextColor(1, 1, 1) end
			row:Show()
		else
			row.item = nil
			row:Hide()
		end
	end
	popup:SetHeight(min(#items, POPUP_ROWS) * 20 + 8)
	popup.filling = true
	popup.scroll:SetMinMaxValues(0, maxOffset)
	popup.scroll:SetValue(popup.offset)
	popup.filling = nil
	if maxOffset > 0 then
		popup.scroll:Show()
		local thumb = popup.scroll:GetThumbTexture()
		if thumb then thumb:SetSize(POPUP_SCROLL_W, max(16, popup:GetHeight() * min(1, POPUP_ROWS / #items))) end
		popup.more:SetText(format("%d-%d of %d", popup.offset + 1, min(popup.offset + POPUP_ROWS, #items), #items))
	else
		popup.scroll:Hide()
		popup.more:SetText("")
	end
end

local function CreatePopup()
	popup = CreateFrame("Frame", nil, UIParent)
	popup:SetFrameStrata("FULLSCREEN_DIALOG")
	popup:SetClampedToScreen(true)
	popup:EnableMouse(true)
	popup:EnableMouseWheel(true)
	Skin(popup, 0.08, 0.4)
	popup.rows = {}
	for i = 1, POPUP_ROWS do
		local row = CreateFrame("Button", nil, popup)
		row:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 20)
		row:SetPoint("RIGHT", -(POPUP_SCROLL_W + 8), 0)
		row:SetHeight(20)
		row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		row.text = row:CreateFontString(nil, "OVERLAY")
		row.text:SetFont("Fonts\\FRIZQT__.TTF", 11, "")
		row.text:SetPoint("LEFT", 4, 0)
		row:SetScript("OnClick", function(self)
			popup:Hide()
			if self.item then popup.pick(self.item.value) end
		end)
		row:EnableMouseWheel(true)
		row:SetScript("OnMouseWheel", function(_, delta) popup:ScrollBy(delta) end)
		popup.rows[i] = row
	end
	popup.track = popup:CreateTexture(nil, "BACKGROUND")
	popup.track:SetTexture(EDGE[1], EDGE[2], EDGE[3], 0.8)
	popup.track:SetPoint("TOPRIGHT", -3, -4)
	popup.track:SetPoint("BOTTOMRIGHT", -3, 4)
	popup.track:SetWidth(POPUP_SCROLL_W)
	popup.scroll = CreateFrame("Slider", nil, popup)
	popup.scroll:SetOrientation("VERTICAL")
	popup.scroll:SetPoint("TOPRIGHT", -3, -4)
	popup.scroll:SetPoint("BOTTOMRIGHT", -3, 4)
	popup.scroll:SetWidth(POPUP_SCROLL_W)
	popup.scroll:EnableMouse(true)
	popup.scroll:EnableMouseWheel(true)
	popup.scroll:SetMinMaxValues(0, 0)
	popup.scroll:SetValueStep(1)
	popup.scroll:SetThumbTexture(WHITE)
	popup.scroll:GetThumbTexture():SetSize(POPUP_SCROLL_W, 28)
	popup.scroll:GetThumbTexture():SetVertexColor(ACCENT[1], ACCENT[2], ACCENT[3])
	popup.scroll:SetScript("OnValueChanged", function(_, v)
		if not popup.filling then
			popup.offset = v
			FillPopup()
		end
	end)
	popup.scroll:SetScript("OnMouseWheel", function(_, delta) popup:ScrollBy(delta) end)
	function popup:ScrollBy(delta)
		self.offset = self.offset - delta * 3
		FillPopup()
	end
	popup:SetScript("OnMouseWheel", function(_, delta) popup:ScrollBy(delta) end)
	popup.more = Text(popup, "GameFontDisableSmall")
	popup.more:SetPoint("TOPRIGHT", popup, "BOTTOMRIGHT", -2, -2)
	popup:Hide()
end

local function OpenPopup(anchor, items, selected, pick)
	if popup:IsShown() and popup.anchor == anchor then popup:Hide() return end
	popup.anchor, popup.items, popup.selected, popup.pick, popup.offset = anchor, items, selected, pick, 0
	popup:SetScale(win:GetScale())
	popup:SetWidth(max(anchor:GetWidth() + POPUP_SCROLL_W + 8, 196))
	popup:ClearAllPoints()
	popup:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
	FillPopup()
	popup:Show()
end

-- ------------------------------------------------------------------ widgets
-- Every widget: .height, .full, :Refresh(), :Resize(width), .search
local function NewWidget(page, label, height, full)
	local w = CreateFrame("Frame", nil, canvas)
	w.height, w.full, w.search = height, full, (label or ""):lower()
	w.Refresh = function() end
	w.Resize = function() end
	w:Hide()
	pages[page].widgets[#pages[page].widgets + 1] = w
	return w
end

local function Page(name)
	pages[name] = { widgets = {} }
	order[#order + 1] = name
	return name
end

local function Header(page, label)
	local w = NewWidget(page, nil, 28, true)
	w.header = true
	local t = Text(w, "GameFontNormal", label)
	t:SetPoint("BOTTOMLEFT", 9, 7)
	t:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
	local chip = w:CreateTexture(nil, "ARTWORK")
	chip:SetTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
	chip:SetSize(3, 13)
	chip:SetPoint("BOTTOMLEFT", 0, 7)
	local line = w:CreateTexture(nil, "ARTWORK")
	line:SetTexture(SOFT[1], SOFT[2], SOFT[3], 0.8)
	line:SetPoint("BOTTOMLEFT", 0, 2)
	line:SetPoint("BOTTOMRIGHT", 0, 2)
	line:SetHeight(1)
end

local function Note(page, label)
	local w = NewWidget(page, nil, 34, true)
	w.header = true
	local t = Text(w, "GameFontDisableSmall", label)
	t:SetPoint("TOPLEFT", 0, -4)
	t:SetHeight(28)
	t:SetJustifyV("TOP")
	w.Resize = function(_, width) t:SetWidth(width) end
end

-- A note about a limitation: dark text on a yellow box.
local function Warning(page, label)
	local w = NewWidget(page, nil, 44, true)
	w.header = true
	local fill = w:CreateTexture(nil, "BACKGROUND")
	fill:SetTexture(1, 0.82, 0.15, 1)
	fill:SetPoint("TOPLEFT", 0, -3)
	fill:SetPoint("BOTTOMRIGHT", 0, 3)
	local t = Text(w, "GameFontNormalSmall", label)
	t:SetTextColor(0.1, 0.07, 0)
	t:SetShadowOffset(0, 0)
	t:SetPoint("LEFT", 8, 0)
	t:SetHeight(30)
	t:SetJustifyV("MIDDLE")
	w.Resize = function(_, width) t:SetWidth(width - 16) end
end

local function Toggle(page, key, label)
	local w = NewWidget(page, label, 26)
	local box = CreateFrame("Button", nil, w)
	box:SetSize(30, 15)
	box:SetPoint("LEFT", 0, 0)
	local pill = box:CreateTexture(nil, "BACKGROUND")
	pill:SetAllPoints(box)
	PL.SetIcon(pill, IMG .. "pill")
	local knob = box:CreateTexture(nil, "OVERLAY")
	knob:SetSize(15, 15)
	PL.SetIcon(knob, IMG .. "knob")
	local t = Text(w, nil, label)
	t:SetPoint("LEFT", box, "RIGHT", 7, 0)
	t:SetHeight(12)
	w.Resize = function(_, width) t:SetWidth(width - 40) end
	local function value()
		if type(key) == "table" then return key.get() end
		local t, k = Ref(key)
		return t[k]
	end
	local function click()
		if type(key) == "table" then
			key.set(not value())
			w:Refresh()
			return
		end
		local t, k = Ref(key)
		t[k] = not t[k]
		w:Refresh()
		Changed(key)
	end
	box:SetScript("OnClick", click)
	w:EnableMouse(true)
	w:SetScript("OnMouseUp", click)
	w.Refresh = function()
		local on = value()
		if on then pill:SetVertexColor(ACCENT[1], ACCENT[2], ACCENT[3])
		else pill:SetVertexColor(EDGE[1], EDGE[2], EDGE[3]) end
		knob:ClearAllPoints()
		knob:SetPoint(on and "RIGHT" or "LEFT", box, on and "RIGHT" or "LEFT", 0, 0)
	end
end

local function SliderControl(w, key, lo, hi, step)
	local s = CreateFrame("Slider", nil, w)
	s:SetOrientation("HORIZONTAL")
	s:SetHeight(14)
	s:SetMinMaxValues(lo, hi)
	s:SetValueStep(step)
	local track = s:CreateTexture(nil, "BACKGROUND")
	track:SetTexture(EDGE[1], EDGE[2], EDGE[3], 1)
	track:SetPoint("LEFT")
	track:SetPoint("RIGHT")
	track:SetHeight(4)
	s:SetThumbTexture(WHITE)
	s:GetThumbTexture():SetSize(8, 14)
	s:GetThumbTexture():SetVertexColor(1, 1, 1)
	local fill = s:CreateTexture(nil, "BORDER")
	fill:SetTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
	fill:SetHeight(4)
	fill:SetPoint("LEFT", s, "LEFT", 0, 0)
	fill:SetPoint("RIGHT", s:GetThumbTexture(), "CENTER", 0, 0)
	local syncing = false
	local function snap(v)
		v = lo + floor((v - lo) / step + 0.5) * step
		return tonumber(format("%.2f", max(lo, min(hi, v))))
	end
	local input
	local function show()
		syncing = true
		local t, k = Ref(key)
		s:SetValue(t[k])
		syncing = false
		input:SetText(tostring(t[k]))
	end
	local function set(v)
		v = snap(v)
		local t, k = Ref(key)
		if v ~= t[k] then
			t[k] = v
			Changed(key)
		end
		show()
	end
	input = Input(w, 40, function(text) if tonumber(text) then set(tonumber(text)) else show() end end)
	input:SetPoint("LEFT", s, "RIGHT", 8, 0)
	-- click for one step, shift-click for five
	local anchor = input
	for _, dir in ipairs({ -1, 1 }) do
		local b = Button(w, dir < 0 and "-" or "+", 16, function()
			local t, k = Ref(key)
			set(t[k] + dir * step * (IsShiftKeyDown() and 5 or 1))
		end)
		b:SetHeight(20)
		b.text:ClearAllPoints()
		b.text:SetPoint("CENTER")
		b.text:SetWidth(14)
		b:SetPoint("LEFT", anchor, "RIGHT", 2, 0)
		anchor = b
	end
	input:SetScript("OnEditFocusLost", show)
	s:SetScript("OnValueChanged", function(_, v) if not syncing then set(v) end end)
	s:EnableMouseWheel(false)
	return s, show
end

local function Slider(page, key, label, lo, hi, step)
	local w = NewWidget(page, label, ROW)
	local t = Text(w, nil, label)
	t:SetPoint("TOPLEFT", 0, -3)
	local s, show = SliderControl(w, key, lo, hi, step)
	s:SetPoint("TOPLEFT", 0, -20)
	w.Resize = function(_, width) s:SetWidth(width - 84) end
	w.Refresh = show
	local function default()
		local v = PL.defaults
		for part in key:gmatch("[^%.]+") do v = v and v[part] end
		return v
	end
	w:EnableMouse(true)
	w:SetScript("OnEnter", function(self)
		if default() == nil then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
		GameTooltip:SetText(label)
		GameTooltip:AddLine("Right-click the name to reset to " .. tostring(default()), 0.8, 0.8, 0.8)
		GameTooltip:Show()
	end)
	w:SetScript("OnLeave", function() GameTooltip:Hide() end)
	w:SetScript("OnMouseUp", function(_, button)
		local v = default()
		if button ~= "RightButton" or v == nil then return end
		local t, k = Ref(key)
		t[k] = v
		show()
		Changed(key)
	end)
end

-- two linked values on one row: X / Y, or width / height
local function Pair(page, label, keyX, keyY, lo, hi, step, nameX, nameY, loY, hiY, stepY)
	nameX, nameY = nameX or "X", nameY or "Y"
	local w = NewWidget(page, label .. " x y horizontal vertical offset position size", ROW, true)
	local t = Text(w, nil, label)
	t:SetPoint("TOPLEFT", 0, -3)
	local lx, ly = Text(w, "GameFontNormalSmall", nameX), Text(w, "GameFontNormalSmall", nameY)
	local sx, showX = SliderControl(w, keyX, lo, hi, step)
	local sy, showY = SliderControl(w, keyY, loY or lo, hiY or hi, stepY or step)
	w.Resize = function(_, width)
		local half = floor(width / 2)
		lx:ClearAllPoints(); lx:SetPoint("TOPLEFT", 0, -21)
		ly:ClearAllPoints(); ly:SetPoint("TOPLEFT", half + 6, -21)
		sx:ClearAllPoints(); sx:SetPoint("TOPLEFT", 16, -20); sx:SetWidth(half - 106)
		sy:ClearAllPoints(); sy:SetPoint("TOPLEFT", half + 22, -20); sy:SetWidth(half - 106)
	end
	w.Refresh = function() showX(); showY() end
end

-- choices: list of { value, text, font } or a function returning one
local function Select(page, label, choices, get, set)
	local w = NewWidget(page, label, ROW)
	local t = Text(w, nil, label)
	t:SetPoint("TOPLEFT", 0, -3)
	local b
	local function list() if type(choices) == "function" then return choices() end return choices end
	b = Button(w, "", 160, function()
		OpenPopup(b, list(), get(), function(value) set(value) w:Refresh() end)
	end)
	b:SetPoint("TOPLEFT", 0, -18)
	w.Resize = function(_, width) b:SetWidth(width) end
	w.Refresh = function()
		local value = get()
		for _, item in ipairs(list()) do
			if item.value == value then b.text:SetText(item.text .. "  |cff888888v|r") return end
		end
		b.text:SetText(tostring(value) .. "  |cff888888v|r")
	end
end

local function Option(page, key, label, choices)
	Select(page, label, choices, function() local t, k = Ref(key) return t[k] end,
		function(v) local t, k = Ref(key) t[k] = v Changed(key) end)
end

local function Outline(page, key, label)
	Option(page, key, label, { { value = "global", text = "Same as global" }, { value = "NONE", text = "None" },
		{ value = "SHADOW", text = "Shadow only" }, { value = "OUTLINE", text = "Outline" },
		{ value = "THICKOUTLINE", text = "Thick outline" } })
end

local OUTLINES = {
	{ value = "global", text = "Same as global" }, { value = "NONE", text = "None" },
	{ value = "SHADOW", text = "Shadow only" }, { value = "OUTLINE", text = "Outline" },
	{ value = "THICKOUTLINE", text = "Thick outline" },
}

-- size slider and outline dropdown for one piece of text, side by side
local function TextStyle(page, label, sizeKey, outlineKey, zero)
	local w = NewWidget(page, label .. " size outline font text", ROW, true)
	local t = Text(w, nil, label .. "  |cff888888size (0 = " .. (zero or "global") .. ")  /  outline|r")
	t:SetPoint("TOPLEFT", 0, -3)
	local s, show = SliderControl(w, sizeKey, 0, 28, 1)
	s:SetPoint("TOPLEFT", 0, -20)
	local function text(v)
		for _, item in ipairs(OUTLINES) do if item.value == v then return item.text end end
		return tostring(v)
	end
	local b
	b = Button(w, "", 160, function()
		local t, k = Ref(outlineKey)
		OpenPopup(b, OUTLINES, t[k], function(v) t[k] = v Changed(outlineKey) w:Refresh() end)
	end)
	w.Resize = function(_, width)
		local half = floor(width / 2)
		s:SetWidth(half - 90)
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", half + 6, -17)
		b:SetWidth(width - half - 6)
	end
	w.Refresh = function()
		show()
		local t, k = Ref(outlineKey)
		b.text:SetText(text(t[k]) .. "  |cff888888v|r")
	end
end

local function PickColor(c, done)
	local old = { c[1], c[2], c[3] }
	ColorPickerFrame.func, ColorPickerFrame.opacityFunc, ColorPickerFrame.cancelFunc = nil, nil, nil
	ColorPickerFrame.hasOpacity = false
	ColorPickerFrame:SetColorRGB(c[1], c[2], c[3])
	ColorPickerFrame.previousValues = old
	ColorPickerFrame.func = function()
		c[1], c[2], c[3] = ColorPickerFrame:GetColorRGB()
		done()
	end
	ColorPickerFrame.cancelFunc = function()
		c[1], c[2], c[3] = old[1], old[2], old[3]
		done()
	end
	ColorPickerFrame:Hide()
	ColorPickerFrame:Show()
end

local function Swatch(parent)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(20, 20)
	Skin(b, 0, 0.5)
	b.tex = b:CreateTexture(nil, "OVERLAY")
	b.tex:SetPoint("TOPLEFT", 2, -2)
	b.tex:SetPoint("BOTTOMRIGHT", -2, 2)
	return b
end

local function Color(page, key, label)
	local w = NewWidget(page, label .. " color colour", 26)
	local b = Swatch(w)
	b:SetPoint("LEFT")
	local t = Text(w, nil, label)
	t:SetPoint("LEFT", b, "RIGHT", 7, 0)
	t:SetHeight(12)
	w.Resize = function(_, width) t:SetWidth(width - 30) end
	w.Refresh = function()
		local c = db().colors[key]
		b.tex:SetTexture(c[1], c[2], c[3], 1)
	end
	b:SetScript("OnClick", function()
		PickColor(db().colors[key], function() w:Refresh() PL.ApplyAll() end)
	end)
end

local function Action(page, label, onClick)
	local w = NewWidget(page, label, 30)
	local b = Button(w, label, 160, onClick)
	b:SetPoint("LEFT")
	w.Resize = function(_, width) b:SetWidth(width) end
end

local function TextEntry(page, label, buttonLabel, onSubmit)
	local w = NewWidget(page, label, ROW, true)
	local t = Text(w, nil, label)
	t:SetPoint("TOPLEFT", 0, -3)
	local e
	local function submit()
		if onSubmit(e:GetText()) then e:SetText("") end
		e:ClearFocus()
	end
	e = Input(w, 240, submit)
	e:SetScript("OnEnterPressed", submit)
	e:SetMaxLetters(0)
	e:SetPoint("TOPLEFT", 0, -20)
	local b = Button(w, buttonLabel, 130, submit)
	b:SetPoint("LEFT", e, "RIGHT", 6, 0)
	w.Resize = function(_, width) e:SetWidth(min(420, width - 136)) end
end

local Layout

-- editable list: entries() -> sorted keys; color(key) optional
local function List(page, emptyText, entries, color, remove)
	local w = NewWidget(page, nil, 30, true)
	w.header = true
	local rows = {}
	local empty = Text(w, "GameFontDisableSmall", emptyText)
	empty:SetPoint("TOPLEFT", 0, -6)
	w.Refresh = function()
		local keys = entries()
		for i, key in ipairs(keys) do
			local row = rows[i]
			if not row then
				row = CreateFrame("Frame", nil, w)
				row:SetHeight(24)
				row:SetPoint("TOPLEFT", 0, -(i - 1) * 26)
				row:SetPoint("RIGHT")
				row.swatch = Swatch(row)
				row.swatch:SetPoint("LEFT")
				row.label = Text(row)
				row.remove = Button(row, "Remove", 70)
				row.remove:SetPoint("LEFT", 270, 0)
				rows[i] = row
			end
			row.label:ClearAllPoints()
			local c = color and color(key)
			if c then
				row.swatch:Show()
				row.swatch.tex:SetTexture(c[1], c[2], c[3], 1)
				row.swatch:SetScript("OnClick", function() PickColor(c, function() w:Refresh() PL.ApplyAll() end) end)
				row.label:SetPoint("LEFT", row.swatch, "RIGHT", 7, 0)
			else
				row.swatch:Hide()
				row.label:SetPoint("LEFT", 0, 0)
			end
			row.label:SetText(key)
			row.remove:SetScript("OnClick", function() remove(key) PL.ApplyAll() Layout() end)
			row:Show()
		end
		for i = #keys + 1, #rows do rows[i]:Hide() end
		if #keys == 0 then empty:Show() else empty:Hide() end
		w.height = max(1, #keys) * 26 + 4
	end
end

local function SortedKeys(t)
	local out = {}
	for k in pairs(t) do out[#out + 1] = k end
	table.sort(out)
	return out
end

local function ArrowGrid(page)
	local w = NewWidget(page, "target arrow style texture", 100, true)
	local names = {}
	for i = 0, 68 do names[#names + 1] = "Arrow" .. i end
	local cells = {}
	for i, name in ipairs(names) do
		local b = CreateFrame("Button", nil, w)
		b:SetSize(28, 28)
		Skin(b, 0.08)
		local icon = b:CreateTexture(nil, "ARTWORK")
		icon:SetPoint("TOPLEFT", 3, -3)
		icon:SetPoint("BOTTOMRIGHT", -3, 3)
		icon:SetTexture("Interface\\AddOns\\FISHPLATES\\Arrows\\" .. name .. ".tga")
		b:SetScript("OnClick", function() db().arrow = name PL.ApplyAll() w:Refresh() end)
		cells[i] = b
	end
	w.Resize = function(_, width)
		local columns = max(1, floor(width / 30))
		for i, b in ipairs(cells) do
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", ((i - 1) % columns) * 30, -floor((i - 1) / columns) * 30)
		end
		w.height = math.ceil(#cells / columns) * 30 + 4
	end
	w.Refresh = function()
		for i, b in ipairs(cells) do
			if names[i] == db().arrow then b:SetBackdropBorderColor(1, 0.82, 0, 1)
			else b:SetBackdropBorderColor(EDGE[1], EDGE[2], EDGE[3], 1) end
		end
	end
end

-- ------------------------------------------------------------------ media lists
local function FontChoices()
	local out, seen = {}, {}
	local function add(value, text, path)
		if path and not seen[path] then
			seen[path] = true
			out[#out + 1] = { value = value, text = (text:gsub("^FISHPLATES%s*%-%s*", "")), font = path }
		end
	end
	local LSM = PL.LSM
	add("Fonts\\FRIZQT__.TTF", "Friz Quadrata (game)", "Fonts\\FRIZQT__.TTF")
	add("Fonts\\ARIALN.TTF", "Arial Narrow (game)", "Fonts\\ARIALN.TTF")
	for _, font in ipairs(PL.bundledFonts) do add(font.path, font.name, font.path) end
	if LSM then
		for _, name in ipairs(LSM:List("font") or {}) do add(name, name, LSM:Fetch("font", name, true)) end
	end
	table.sort(out, function(a, b) return a.text:lower() < b.text:lower() end)
	return out
end

local function TextureChoices()
	local out = {
		{ value = WHITE, text = "Flat" },
		{ value = "Interface\\TargetingFrame\\UI-StatusBar", text = "Blizzard" },
		{ value = "Interface\\RaidFrame\\Raid-Bar-Hp-Fill", text = "Blizzard raid" },
	}
	local seen = {}
	for _, item in ipairs(out) do seen[item.value] = true end
	if PL.LSM then
		for _, name in ipairs(PL.LSM:List("statusbar") or {}) do
			local path = PL.LSM:Fetch("statusbar", name, true)
			if not seen[name] and not seen[path] then
				seen[name], seen[path] = true, true
				out[#out + 1] = { value = name, text = name }
			end
		end
	end
	return out
end

local function C(...)
	local out = {}
	for i = 1, select("#", ...), 2 do
		local value, text = select(i, ...)
		out[#out + 1] = { value = value, text = text }
	end
	return out
end

-- everything about one piece of text, together
local function TextBlock(page, title, sizeKey, kind, offsetX, offsetY)
	Header(page, title)
	Slider(page, sizeKey, title .. ": size (0 = global)", 0, 28, 1)
	Slider(page, kind .. "Alpha", title .. ": opacity", 0.1, 1, 0.05)
	Outline(page, kind .. "Outline", title .. ": outline")
	Option(page, kind .. "Shadow", title .. ": shadow", { { value = "global", text = "Same as global" },
		{ value = "on", text = "On" }, { value = "off", text = "Off" } })
	if offsetX then Pair(page, title .. ": position", offsetX, offsetY, -80, 80, 1) end
end

-- apply one outline / shadow to every text at once
local TEXT_KINDS = { "name", "hp", "level", "cast", "castTime", "aura", "stack", "cc", "ccTime" }
local function AllText(outline, shadow)
	for _, kind in ipairs(TEXT_KINDS) do
		db()[kind .. "Outline"], db()[kind .. "Shadow"] = outline, shadow
	end
	for _, U in pairs(db().units) do U.nameOutline, U.nameShadow, U.hpOutline = outline, shadow, "global" end
	PL.ApplyAll()
	PL.RefreshOptions()
end

-- ------------------------------------------------------------------ pages
local function BuildPages()
	local p = Page("General")
	Header(p, "NPC names")
	Option(p, "nameAbbrev", "Abbreviate long names",
		C("off", "Off", "initials", "K. E. Guard", "last", "Last word", "first", "First word"))
	Slider(p, "nameAbbrevLength", "Abbreviate if longer than (letters)", 6, 30, 1)
	Header(p, "Plates")
	Toggle(p, "showFriendlyPlates", "Show friendly nameplates")
	Toggle(p, "fadeIn", "Fade nameplates in")
	Pair(p, "Plate offset", "xOffset", "yOffset", -100, 100, 1)
	Option(p, "hideMode", "Hide Blizzard plate by", C("hide", "Hiding (recommended)", "alpha", "Transparency"))
	Header(p, "Minimap")
	Toggle(p, { get = PL.MinimapShown, set = PL.SetMinimapShown }, "Show the fish button on the minimap")
	Toggle(p, { get = PL.MinimapGlow, set = PL.SetMinimapGlow }, "Glow around the minimap button")
	Header(p, "Nameplate distance")
	if PL.HasDistanceSetting() then
		Slider(p, "plateDistance", "Distance (0 = game default)", 0, 100, 1)
	else
		Note(p, "Your game client has no nameplate distance setting, so an addon cannot change the range.")
	end
	if PL.HasMotionSetting() then
		Header(p, "Stacking: enemies")
		Option(p, "plateMotion", "Enemy players and NPCs", C("game", "Leave as the game has it", "0", "Overlap", "1", "Stack", "2", "Spread"))
		Header(p, "Stacking: friendly players")
		Option(p, "stackFP", "Friendly players", C("overlap", "Overlap", "same", "Same as enemies"))
		Header(p, "Stacking: friendly NPCs")
		Option(p, "stackFN", "Friendly NPCs", C("overlap", "Overlap", "same", "Same as enemies"))
		Warning(p, "While enemies stack or spread, overlapping friendly plates cannot be clicked by their nameplate. Plates that appear during combat stay full size.")
	end
	Header(p, "NPC nameplates")
	Toggle(p, "units.enemyNPC.enabled", "Show enemy NPC plates")
	Toggle(p, "units.neutralNPC.enabled", "Show neutral NPC plates")
	Toggle(p, "units.friendlyNPC.enabled", "Show friendly NPC plates")
	Note(p, "Totems, pets and summons can be hidden separately on the Extra entities page.")
	Header(p, "Screen")
	Option(p, "keepOnScreen", "Keep plates on screen", C("all", "All plates", "target", "Target only", "off", "Off"))
	Slider(p, "screenMargin", "Distance from screen edge", 0, 80, 2)
	Note(p, "Holds plates at the screen edge. The game still hides plates for units it no longer draws.")
	Slider(p, "updateInterval", "Refresh every (seconds)", 0.02, 0.2, 0.01)
	Header(p, "Font")
	Option(p, "font", "Font", FontChoices)
	Slider(p, "fontSize", "Global font size", 6, 24, 1)
	Option(p, "fontOutline", "Outline", C("NONE", "None", "OUTLINE", "Outline", "THICKOUTLINE", "Thick"))
	Toggle(p, "fontShadow", "Text shadow")

	Header(p, "Quick styles for all text")
	Note(p, "Sets outline and shadow for every text. Fine-tune each one on its own page.")
	Action(p, "Thin (shadow only)", function() AllText("SHADOW", "on") end)
	Action(p, "Outline, no shadow", function() AllText("OUTLINE", "off") end)
	Action(p, "Plain", function() AllText("NONE", "off") end)

	local UNITS = {
		{ "enemyNPC", "Enemy NPC", 1, "hostile", "enemyName" },
		{ "enemyPlayer", "Enemy player", 3, "enemyPlayer", "enemyPlayerName" },
		{ "neutralNPC", "Neutral NPC", 2, "neutral", "neutralName" },
		{ "friendlyNPC", "Friendly NPC", 5, "friendlyBar", "friendly" },
		{ "friendlyPlayer", "Friendly player", 4, "playerBar", "player" },
	}
	for _, unit in ipairs(UNITS) do
		local key = "units." .. unit[1] .. "."
		p = Page(unit[2])
		pages[p].previewUnit = unit[3]
		Header(p, unit[2] .. " plates")
		Toggle(p, key .. "enabled", "Show these plates")
		Toggle(p, key .. "nameOnly", "Name only (no bar)")
		Slider(p, key .. "scale", unit[2] .. " size", 0.5, 1.8, 0.05)
		Header(p, "On the plate")
		Toggle(p, key .. "healthText", "Health text")
		Toggle(p, key .. "auras", "Auras")
		Toggle(p, key .. "cast", "Cast bar")
		Header(p, "Colours")
		Color(p, unit[4], unit[2] .. " bar")
		Color(p, unit[5], unit[2] .. " name")
		Header(p, unit[2] .. " name")
		Toggle(p, key .. "showName", "Show name")
		Option(p, key .. "namePos", "Name position", C("above", "Above bar", "below", "Below bar"))
		Slider(p, key .. "nameWidth", "Maximum name width", 60, 320, 4)
		Slider(p, key .. "nameSize", "Name size (0 = global font size)", 0, 28, 1)
		Slider(p, key .. "nameAlpha", "Name opacity", 0.1, 1, 0.05)
		Outline(p, key .. "nameOutline", "Name outline")
		Option(p, key .. "nameShadow", "Name shadow", C("global", "Same as global", "on", "On", "off", "Off"))
		Pair(p, "Name position offset", key .. "nameOffsetX", key .. "nameOffsetY", -80, 80, 1)
		Header(p, unit[2] .. " health text")
		TextStyle(p, "Health text", key .. "hpSize", key .. "hpOutline", "default")
		Slider(p, key .. "hpAlpha", "Health text opacity (0 = Health bar page)", 0, 1, 0.05)
		Header(p, "Icons on these plates")
		Toggle(p, key .. "bossIcon", "Boss skull")
		Toggle(p, key .. "eliteTag", "Elite '+' next to level")
		Toggle(p, key .. "raidIcon", "Raid marker")
		Toggle(p, key .. "level", "Level (if enabled)")
		if unit[1] == "neutralNPC" then
			Header(p, "Idle neutral mobs")
			Toggle(p, "neutralBars", "Health bar before you engage them")
			Note(p, "Off: only the name, until you target, damage or debuff the mob, or it fights you or casts.")
		end
		if unit[1] == "friendlyPlayer" then
			Toggle(p, "classColors", "Class-coloured names")
			Note(p, "A player's class is known once you see them: target, mouseover, group, guild, chat or combat. Until then the name uses the friendly player colour.")
		elseif unit[1] == "enemyPlayer" then
			Toggle(p, "enemyClassColors", "Class-coloured names")
		end
	end

	p = Page("Health bar")
	Header(p, "Size")
	Pair(p, "Out of combat", "width", "height", 60, 260, 2, "W", "H", 4, 40, 1)
	Pair(p, "In combat", "combatWidth", "combatHeight", 60, 260, 2, "W", "H", 4, 40, 1)
	Header(p, "Fill")
	Option(p, "barColorMode", "Bar colouring", C("normal", "By unit type", "single", "One colour", "gradient", "By health %"))
	Color(p, "singleBar", "Colour for 'One colour'")
	Slider(p, "barAlpha", "Fill opacity", 0.2, 1, 0.05)
	Toggle(p, "reverseFill", "Fill from the right")
	Toggle(p, "barShade", "Shading on the bar")
	Toggle(p, "barSpark", "Line at the health edge")
	Toggle(p, "bgTint", "Background matches bar colour")
	Header(p, "Style")
	Option(p, "texture", "Bar texture (square)", TextureChoices)
	Option(p, "barShape", "Shape", C("square", "Square", "rounded", "Rounded"))
	Slider(p, "borderSize", "Border thickness", 0, 4, 1)
	Slider(p, "backgroundAlpha", "Background opacity", 0, 1, 0.05)
	Color(p, "barBackground", "Background")
	Header(p, "Borders")
	Toggle(p, "showBorder", "Show border")
	Toggle(p, "hoverBorderOn", "Highlight on mouseover")
	Toggle(p, "targetBorderOn", "Outline the target")
	Color(p, "border", "Border")
	Color(p, "hoverBorder", "Mouseover border")
	Color(p, "targetBorder", "Target outline")
	Header(p, "Health text")
	Toggle(p, "showHealthText", "Show health text")
	Toggle(p, "healthTextInCombat", "Show in combat")
	Toggle(p, "healthTextOutOfCombat", "Show out of combat")
	Option(p, "healthTextMode", "Format", C("percent", "Percentage", "precise", "Precise percentage",
		"remaining", "Remaining HP", "currentmax", "Current / max", "both", "HP + percentage"))
	Option(p, "hpSeparator", "HP + percentage style", C("paren", "284 (100%)", "dash", "284 - 100%",
		"pipe", "284 | 100%", "space", "284  100%"))
	Slider(p, "healthTextDecimals", "Percentage decimals", 0, 2, 1)
	Toggle(p, "hpPercentSign", "Show the % sign")
	Option(p, "healthTextPosition", "Health text position", C("center", "On bar, centre", "left", "On bar, left",
		"right", "On bar, right", "above", "Above bar", "below", "Below bar"))
	Option(p, "hpColorMode", "Text colour", C("custom", "Chosen colour", "bar", "Same as bar", "health", "By health %"))
	Color(p, "healthText", "Chosen colour")
	Select(p, "Health text font", function()
		local out = { { value = "global", text = "Same as global" } }
		for _, item in ipairs(FontChoices()) do out[#out + 1] = item end
		return out
	end, function() return db().hpFont end, function(v) db().hpFont = v Changed("hpFont") end)
	Slider(p, "hpSize", "Health text size (0 = global)", 0, 28, 1)
	Slider(p, "hpAlpha", "Health text opacity", 0.1, 1, 0.05)
	Outline(p, "hpOutline", "Health text outline")
	Option(p, "hpShadow", "Health text shadow", C("global", "Same as global", "on", "On", "off", "Off"))
	Pair(p, "Health text offset", "healthTextOffsetX", "healthTextOffsetY", -80, 80, 1)
	Slider(p, "hpShadowDistance", "Shadow distance", 0.5, 4, 0.5)

	p = Page("Glow & execute")
	Header(p, "Execute range")
	Toggle(p, "execute", "Highlight low-health enemies")
	Slider(p, "executeAt", "At or below health %", 5, 50, 1)
	Toggle(p, "executeRecolor", "Recolour the bar")
	Toggle(p, "executeGlow", "Glow around the bar")
	Toggle(p, "executePulse", "Pulse the glow")
	Color(p, "execute", "Execute colour")
	Header(p, "Execute indicator")
	Option(p, "executeMarker", "Indicator", C("off", "None", "line", "Line", "ticks", "Ticks above and below",
		"zone", "Shaded zone", "zoneline", "Zone and line"))
	Slider(p, "executeMarkerWidth", "Line thickness", 1, 5, 1)
	Toggle(p, "executeMarkerAlways", "Show before execute range")
	Color(p, "executeLine", "Line colour")
	Header(p, "Glow shape")
	Note(p, "Used by the execute glow, target glow and bar glow. Tick 'Target' or 'Low HP' in the preview to see it.")
	Option(p, "glowShape", "Glow shape", C("edges", "Around the edges", "round", "Soft round halo"))
	Option(p, "glowSides", "Glow sides (edges shape)", C("both", "All around", "top", "Above only", "bottom", "Below only"))
	Slider(p, "glowSize", "Glow radius", 0, 24, 1)
	Slider(p, "glowLine", "Solid outline thickness", 0, 4, 1)
	Slider(p, "glowAlpha", "Glow strength", 0.1, 1, 0.05)
	Toggle(p, "targetGlowOn", "Glow on the target")
	Toggle(p, "barGlowOn", "Glow on every enemy bar")
	Color(p, "targetGlowColor", "Target glow colour")
	Header(p, "Particles")
	local particles = C("off", "Off", "sparks", "Orbiting sparks", "comet", "Comets", "stars", "Twinkling stars", "embers", "Rising embers")
	Option(p, "executeParticles", "In execute range", particles)
	Option(p, "targetParticles", "On the target", particles)
	Slider(p, "particleCount", "Particle count", 4, 24, 1)
	Slider(p, "particleSize", "Particle size", 4, 20, 1)
	Slider(p, "particleSpeed", "Particle speed", 0.1, 1.5, 0.05)

	p = Page("Icons & level")
	Header(p, "Icons on all plates")
	Note(p, "These switch icons off everywhere. Unit pages can also turn them off for one type only.")
	Toggle(p, "showBossIcon", "Boss skull")
	Toggle(p, "showEliteTag", "Elite '+' next to level")
	Toggle(p, "showRaidIcon", "Raid marker")
	Header(p, "Level")
	Toggle(p, "showLevel", "Show level")
	Option(p, "levelPos", "Position", C("inleft", "On bar, left", "inright", "On bar, right", "left", "Left of bar", "right", "Right of bar"))
	Option(p, "levelColorMode", "Colour", C("difficulty", "By difficulty", "custom", "Chosen colour"))
	Color(p, "level", "Chosen colour")
	TextBlock(p, "Level", "levelSize", "level", "levelOffsetX", "levelOffsetY")

	p = Page("Extra entities")
	Header(p, "Totems, pets and summons")
	Note(p, "Hide extra nameplates in raids without turning off enemy plates. Names are recognised from the combat log and unit scans.")
	Toggle(p, "showTotems", "Show totem nameplates")
	Toggle(p, "showPets", "Show pet / companion nameplates")
	Toggle(p, "showSummons", "Show guardian / summon nameplates")
	Header(p, "Name list")
	Option(p, "extraListMode", "List mode", C("hide", "Hide listed names", "showOnly", "Show only listed extra entities"))
	Note(p, "In 'Show only listed' mode, unlisted totems, pets and summons are hidden; listed names are shown.")
	local function addExtra(name)
		name = (name or ""):match("^%s*(.-)%s*$")
		if name == "" then return false end
		db().extraNames[name] = true
		PL.ApplyAll()
		Layout()
		return true
	end
	TextEntry(p, "Exact unit name", "Add", addExtra)
	Action(p, "Add current target", function()
		if not addExtra(UnitName("target")) then PL.Print("target a unit first.") end
	end)
	List(p, "No names listed yet.", function() return SortedKeys(db().extraNames) end, nil,
		function(key) db().extraNames[key] = nil end)

	p = Page("Auras")
	Header(p, "Debuffs (harmful)")
	Note(p, "Debuffs sit above the bar; enemy buffs are drawn separately to the side. 'D' / 'B' marks which is which.")
	Toggle(p, "showAuras", "Show aura icons")
	Toggle(p, "auraKindBadge", "Mark buffs (B) / debuffs (D) on icons")
	Toggle(p, "auraTimers", "Show timers")
	Toggle(p, "keepAuras", "Keep auras on nameplates")
	Option(p, "debuffMode", "Debuffs", C("mine", "Only mine", "all", "Everyone's"))
	Slider(p, "auraMax", "Maximum debuff icons", 1, 14, 1)
	Header(p, "Buffs (helpful, on the enemy)")
	Option(p, "buffMode", "Show buffs", C("off", "Off", "own", "Cast by the enemy itself", "stealable", "Stealable only", "all", "All"))
	Option(p, "buffPos", "Where", C("right", "Right of bar", "left", "Left of bar", "above", "Own row above", "row", "Mixed with debuffs (both)"))
	Option(p, "buffBorder", "Indicator", C("glow", "Glowing border", "pulse", "Pulsing glow", "color", "Coloured border only"))
	Color(p, "buffBorder", "Buff border colour (stealable is gold)")
	Slider(p, "buffSize", "Buff size (0 = same)", 0, 40, 1)
	Slider(p, "buffMax", "Maximum buff icons", 1, 8, 1)
	Pair(p, "Buff offset", "buffOffsetX", "buffOffsetY", -80, 80, 1)
	Header(p, "Icon layout")
	Option(p, "auraShape", "Icon shape", C("square", "Square", "wide", "Wide"))
	Slider(p, "auraSize", "Debuff icon size", 12, 40, 1)
	Slider(p, "auraGap", "Spacing", 0, 16, 1)
	Pair(p, "Aura row offset", "auraXOffset", "auraYOffset", -80, 80, 1, "X", "Y", -60, 80, 1)
	Header(p, "Hidden auras")
	TextEntry(p, "Hide an aura by its exact spell name", "Hide aura", function(text)
		text = text:match("^%s*(.-)%s*$")
		if text == "" then return false end
		db().auraBlacklist[text:lower()] = text
		PL.ApplyAll()
		Layout()
		return true
	end)
	List(p, "Nothing hidden yet.", function() return SortedKeys(db().auraBlacklist) end, nil,
		function(key) db().auraBlacklist[key] = nil end)
	TextBlock(p, "Aura timer", "auraTextSize", "aura")
	TextBlock(p, "Aura stacks", "stackSize", "stack")

	p = Page("Crowd control")
	pages[p].previewCC = true
	Header(p, "Crowd control icons")
	Note(p, "CC on other plates comes from the combat log. Same-named enemies need one mouseover or target first.")
	Toggle(p, "showCC", "Show crowd control icons")
	Toggle(p, "ccTimer", "Show time left")
	Toggle(p, "ccHideFromRow", "Don't repeat CC in the debuff row")
	Toggle(p, "ccOnlyMine", "Only CC from me or my pet")
	Header(p, "Which types")
	for _, t in ipairs({ { "ccStun", "Stuns" }, { "ccIncap", "Incapacitates (poly, sap, hex)" }, { "ccFear", "Fears and disorients" },
		{ "ccSilence", "Silences" }, { "ccRoot", "Roots" }, { "ccDisarm", "Disarms" }, { "ccDaze", "Dazes" }, { "ccSlow", "Slows" } }) do
		Toggle(p, t[1], t[2])
		Color(p, t[1], t[2] .. " colour")
	end
	Header(p, "Layout")
	Option(p, "ccSide", "Side", C("right", "Right of bar", "left", "Left of bar", "top", "Above"))
	Slider(p, "ccIconSize", "CC icon size", 10, 48, 1)
	Slider(p, "ccMax", "Maximum CC icons", 1, 6, 1)
	Pair(p, "CC offset", "ccOffsetX", "ccOffsetY", -80, 80, 1)
	Header(p, "Label")
	Toggle(p, "ccShowName", "Show who applied it (under icon)")
	Slider(p, "ccNameAlpha", "Applier name opacity", 0.2, 1, 0.05)
	Toggle(p, "ccShowType", "Show CC type")
	Slider(p, "ccNameLength", "Initiator name length", 3, 20, 1)
	Header(p, "Missing a spell?")
	Note(p, "Type a spell name or ID. Add :root, :incap, :fear etc. to set the type (default is stun).")
	TextEntry(p, "Track as crowd control", "Add", function(text)
		if not PL.AddCC(text) then return false end
		PL.ApplyAll()
		Layout()
		return true
	end)
	List(p, "No extra spells.", function() return SortedKeys(db().ccExtra) end, nil,
		function(key) db().ccExtra[key] = nil end)
	TextBlock(p, "CC type label", "ccFontSize", "cc")
	TextBlock(p, "CC timer", "ccTimeSize", "ccTime")

	p = Page("Cast bar")
	Header(p, "Cast bar")
	Toggle(p, "showCast", "Show cast bars")
	Toggle(p, "castTimer", "Show cast time")
	Toggle(p, "interruptFlash", "Show who interrupted a cast")
	Toggle(p, "castSuccessFlash", "Flash when a cast finishes")
	Toggle(p, "castIcon", "Show spell icon")
	Option(p, "castIconSide", "Icon side", C("left", "Left", "right", "Right"))
	Pair(p, "Spell icon offset", "castIconOffsetX", "castIconOffsetY", -80, 80, 1)
	Slider(p, "castHeight", "Height", 4, 30, 1)
	Slider(p, "castExtraWidth", "Width compared to health bar", -60, 80, 2)
	Pair(p, "Cast bar offset", "castOffsetX", "castOffsetY", -80, 80, 1)
	Header(p, "Cast bar colours")
	Color(p, "cast", "Regular")
	Color(p, "castChannel", "Channelled")
	Color(p, "castNoInterrupt", "Uninterruptible")
	Color(p, "castInterrupted", "Interrupted")
	Color(p, "castSuccess", "Success")
	Color(p, "castBackground", "Background")
	Header(p, "Placement")
	Option(p, "castAttach", "Cast bar position", C("attached", "Attached under health bar", "name", "Under the name"))
	Slider(p, "castGap", "Gap between bars (attached)", 0, 10, 1)
	Option(p, "castNameSpace", "Name (when below the bar)", C("slide", "Moves down while casting", "reserve", "Always below cast bar"))
	Note(p, "Attached mode matches the health bar's width and ignores the cast bar offsets and extra width. Icon offsets always apply.")
	Header(p, "Sparks on interruptible casts")
	Option(p, "castSparks", "Particles", C("off", "Off", "sparks", "Orbiting sparks", "comet", "Comets", "stars", "Twinkling stars", "embers", "Rising embers"))
	Toggle(p, "castEdgeSpark", "Spark on the leading edge")
	Color(p, "castSpark", "Spark colour")
	TextBlock(p, "Cast spell name", "castTextSize", "cast", "castTextOffsetX", "castTextOffsetY")
	TextBlock(p, "Cast time", "castTimeSize", "castTime", "castTimeOffsetX", "castTimeOffsetY")

	p = Page("Target")
	Header(p, "Current target")
	Slider(p, "targetScale", "Target scale", 1, 1.6, 0.05)
	Slider(p, "nonTargetAlpha", "Other plates' opacity", 0.2, 1, 0.05)
	Toggle(p, "targetBorderOn", "Outline the target")
	Toggle(p, "targetBackground", "Tint target background")
	Color(p, "targetBackground", "Target background")
	Color(p, "targetBorder", "Target border")
	Header(p, "Target indicator")
	Toggle(p, "targetBrackets", "Show target indicator")
	Select(p, "Style", function() return PL.IndicatorChoices() end,
		function() return db().bracketStyle end, function(v) db().bracketStyle = v Changed("bracketStyle") end)
	Header(p, "Edge light")
	Toggle(p, "targetEdgeLight", "Light above and below the target")
	Slider(p, "edgeLightAlpha", "Strength", 0.1, 1, 0.05)
	Header(p, "Arrows")
	Toggle(p, "targetArrows", "Show target arrows")
	Slider(p, "arrowSize", "Arrow size", 6, 40, 1)
	Slider(p, "arrowGap", "Arrow distance from bar", -8, 24, 1)
	ArrowGrid(p)
	Header(p, "Raid marker")
	Slider(p, "raidSize", "Marker size", 10, 48, 1)
	Option(p, "raidPos", "Marker position", C("left", "Left", "right", "Right", "top", "Top"))
	Pair(p, "Marker offset", "raidOffsetX", "raidOffsetY", -80, 80, 1)

	p = Page("Colors")
	Header(p, "Health bars")
	Color(p, "hostile", "Hostile NPC")
	Color(p, "neutral", "Neutral")
	Color(p, "friendlyBar", "Friendly NPC")
	Color(p, "enemyPlayer", "Enemy player")
	Color(p, "playerBar", "Friendly player")
	Color(p, "tapped", "Tapped by others")
	Header(p, "Names")
	Color(p, "enemyName", "Enemy NPC name")
	Color(p, "enemyPlayerName", "Enemy player name")
	Color(p, "neutralName", "Neutral name")
	Color(p, "friendly", "Friendly NPC name")
	Color(p, "player", "Friendly player (no class colour)")
	Header(p, "Threat")
	Toggle(p, "threat", "Threat colouring")
	Option(p, "threatMode", "Role", C("auto", "Automatic", "tank", "Tank", "dps", "DPS / healer"))
	Color(p, "threatGood", "Tank: you have aggro")
	Color(p, "threatBad", "Lost (tank) / pulled (DPS)")
	Color(p, "threatMid", "Orange warning")
	Color(p, "threatYellow", "Yellow warning")

	p = Page("NPC colors")
	Header(p, "Custom colour per NPC")
	local function addNPC(name)
		name = (name or ""):match("^%s*(.-)%s*$")
		if name == "" then return false end
		db().npcColors[name] = db().npcColors[name] or { 1, 0.4, 0.8 }
		PL.ApplyAll()
		Layout()
		return true
	end
	TextEntry(p, "NPC name (exact)", "Add", addNPC)
	Action(p, "Add current target", function()
		if not addNPC(UnitName("target")) then PL.Print("target an NPC first.") end
	end)
	List(p, "No NPC colours yet. Click a swatch to change a colour once added.",
		function() return SortedKeys(db().npcColors) end,
		function(key) return db().npcColors[key] end,
		function(key) db().npcColors[key] = nil end)
	Header(p, "Hide skull and elite icons for one NPC")
	local function hideFor(name)
		name = (name or ""):match("^%s*(.-)%s*$")
		if name == "" then return false end
		db().hideIcons[name] = name
		PL.ApplyAll()
		Layout()
		return true
	end
	TextEntry(p, "NPC name (exact)", "Hide icons", hideFor)
	Action(p, "Hide for current target", function()
		if not hideFor(UnitName("target")) then PL.Print("target an NPC first.") end
	end)
	List(p, "Icons are shown for every NPC.", function() return SortedKeys(db().hideIcons) end, nil,
		function(key) db().hideIcons[key] = nil end)

	p = Page("Profiles")
	local function report(ok, why)
		if not ok and why then PL.Print(why) end
		PL.RefreshOptions()
		return ok
	end
	Header(p, "Starter layouts")
	Note(p, "Changes size, text and aura layout in this profile. Colours, font and NPC colours are kept.")
	for _, preset in ipairs(PL.presets) do
		Action(p, preset.name, function() PL.ApplyPreset(preset.name) PL.RefreshOptions() end)
	end
	Header(p, "Profile (saved per character)")
	Select(p, "Active profile", function()
		local out = {}
		for _, name in ipairs(PL.ProfileList()) do out[#out + 1] = { value = name, text = name } end
		return out
	end, PL.ProfileName, function(name) PL.SetProfile(name) PL.RefreshOptions() end)
	TextEntry(p, "Copy the current settings into a new profile", "Create", function(name) return report(PL.NewProfile(name)) end)
	Action(p, "Reset this profile", function() StaticPopup_Show("FISHPLATES_RESET") end)
	Action(p, "Delete this profile", function() StaticPopup_Show("FISHPLATES_DELETE") end)
	Header(p, "Share")
	Action(p, "Export this profile", function()
		PL.ShowText("FISHPLATES profile - press Ctrl+C to copy", PL.Export())
	end)
	TextEntry(p, "Paste a profile string (replaces the active profile)", "Import", function(text)
		local ok = report(PL.Import(text))
		if ok then PL.Print("profile imported.") end
		return ok
	end)

	-- most used pages first
	local first = { "General", "Enemy NPC", "Enemy player", "Neutral NPC", "Friendly NPC", "Friendly player", "Crowd control", "Auras", "Cast bar", "Health bar", "Target" }
	local listed, sorted = {}, {}
	for _, name in ipairs(first) do listed[name] = true sorted[#sorted + 1] = name end
	for _, name in ipairs(order) do
		if not listed[name] then sorted[#sorted + 1] = name end
	end
	order = sorted

	StaticPopupDialogs["FISHPLATES_RESET"] = {
		text = "Reset the active FISHPLATES profile to the clean defaults?", button1 = YES, button2 = NO,
		OnAccept = function() PL.ResetProfile() PL.RefreshOptions() end,
		timeout = 0, whileDead = 1, hideOnEscape = 1,
	}
	StaticPopupDialogs["FISHPLATES_DELETE"] = {
		text = "Delete the active FISHPLATES profile?", button1 = YES, button2 = NO,
		OnAccept = function() report(PL.DeleteProfile()) end,
		timeout = 0, whileDead = 1, hideOnEscape = 1,
	}
end

-- ------------------------------------------------------------------ layout (reflow)
Layout = function()
	if not win then return end
	if popup then popup:Hide() end
	local width = win:GetWidth() - SIDEBAR - 48
	local previewHeight = win:GetHeight() < 560 and 120 or 170
	preview:SetHeight(previewHeight)
	canvas:SetWidth(width)
	local columns = max(1, min(3, floor(width / 240)))
	local gap = 18
	local cell = (width - gap * (columns - 1)) / columns
	local x, y, rowHeight = 0, 4, 0
	local function newRow()
		if x > 0 then y, x, rowHeight = y + rowHeight, 0, 0 end
	end
	local function place(w)
		if w.full then newRow() end
		local itemWidth = w.full and width or cell
		w:SetWidth(itemWidth)
		w:Resize(itemWidth)
		w:Refresh()
		w:SetHeight(w.height)
		w:ClearAllPoints()
		w:SetPoint("TOPLEFT", canvas, "TOPLEFT", x * (cell + gap), -y)
		w:Show()
		if w.full then
			y = y + w.height
		else
			rowHeight = max(rowHeight, w.height)
			x = x + 1
			if x >= columns then newRow() end
		end
	end
	for _, name in ipairs(order) do
		for _, w in ipairs(pages[name].widgets) do w:Hide() end
		if pages[name].heading then pages[name].heading:Hide() end
	end
	if query == "" then
		for _, w in ipairs(pages[current].widgets) do place(w) end
	else
		local found = 0
		for _, name in ipairs(order) do
			local titled = false
			for _, w in ipairs(pages[name].widgets) do
				if not w.header and w.search ~= "" and (w.search .. " " .. name:lower()):find(query, 1, true) then
					if not titled then
						-- say which page the matches below come from
						if not pages[name].heading then
							Header(name, name)
							pages[name].heading = table.remove(pages[name].widgets)
						end
						place(pages[name].heading)
						titled = true
					end
					place(w)
					found = found + 1
				end
			end
		end
		newRow()
		win.noResult:SetText(found == 0 and "No setting matches your search." or "")
	end
	if query == "" then win.noResult:SetText("") end
	newRow()
	canvas:SetHeight(y + 8)
	local range = max(0, y + 8 - (win:GetHeight() - previewHeight - 62))
	bar:SetMinMaxValues(0, range)
	if bar:GetValue() > range then bar:SetValue(range) end
	scroll:SetVerticalScroll(bar:GetValue())
	if range > 0 then bar:Show() else bar:Hide() end
	for name, button in pairs(win.tabs) do button:SetActive(query == "" and name == current) end
end

local function ShowPage(name)
	current, query = name, ""
	PL.root.window.page = name
	if pages[name].previewUnit then preview.showUnit(pages[name].previewUnit) end
	if pages[name].previewCC then preview.showCC() end
	searchBox:SetText("")
	searchBox:ClearFocus()
	bar:SetValue(0)
	Layout()
end

-- ------------------------------------------------------------------ preview panel
local function BuildPreview()
	preview = CreateFrame("Frame", nil, win)
	preview:SetPoint("TOPLEFT", SIDEBAR + 16, -40)
	preview:SetPoint("TOPRIGHT", -12, -40)
	preview:SetHeight(170)
	Skin(preview, 0.16)
	local plate = PL.CreatePreview(preview)
	plate:SetPoint("CENTER", preview, "CENTER", 0, -6)
	local state = plate.state
	local x = 6
	local unit
	unit = Button(preview, PL.previewUnits[1].label, 110, function()
		preview.showUnit(state.unit % #PL.previewUnits + 1)
	end)
	unit:SetPoint("BOTTOMLEFT", x, 5)
	preview.showUnit = function(i)
		state.unit = i
		unit.text:SetText(PL.previewUnits[i].label)
	end
	x = x + 114
	local function flag(label, key, width)
		local b
		b = Button(preview, label, width, function()
			state[key] = not state[key]
			b:SetActive(state[key])
		end)
		b:SetPoint("BOTTOMLEFT", x, 5)
		b:SetActive(state[key])
		x = x + width + 4
	end
	flag("Target", "target", 58)
	flag("Other", "other", 54)
	flag("Combat", "combat", 62)
	flag("Cast", "casting", 46)
	flag("Low HP", "low", 62)
	flag("CC", "cc", 40)
	local ccButton
	for _, child in ipairs({ preview:GetChildren() }) do
		if child.text and child.text:GetText() == "CC" then ccButton = child end
	end
	preview.showCC = function()
		state.cc = true
		if ccButton then ccButton:SetActive(true) end
	end
	local title = Text(preview, "GameFontDisableSmall", "Live preview")
	title:SetPoint("TOPLEFT", 8, -6)
	local elapsed = 0
	preview:SetScript("OnUpdate", function(_, e)
		elapsed = elapsed + e
		if PL.preview then PL.TickTimers(PL.preview.PL, GetTime()) end
		if elapsed < 0.05 then return end
		elapsed = 0
		PL.UpdatePreview()
	end)
end

-- ------------------------------------------------------------------ window
local function SavePlacement()
	local w = PL.root.window
	w.width, w.height = win:GetWidth(), win:GetHeight()
	local point, _, relPoint, x, y = win:GetPoint()
	w.point, w.relPoint, w.x, w.y = point, relPoint, x, y
end

local function CreateOptions()
	PL.root.window = PL.root.window or { width = 780, height = 620, scale = 1.2 }
	local saved = PL.root.window
	win = CreateFrame("Frame", "FISHPLATESOptionsFrame", UIParent)
	win:SetSize(saved.width, saved.height)
	win:SetScale(saved.scale or 1.2)
	win:SetPoint(saved.point or "CENTER", UIParent, saved.relPoint or "CENTER", saved.x or 0, saved.y or 0)
	win:SetFrameStrata("HIGH")   -- below the colour picker and popups
	win:SetToplevel(true)
	win:SetClampedToScreen(true)
	win:SetMovable(true)
	win:SetResizable(true)
	win:SetMinResize(MINW, MINH)
	win:SetMaxResize(1200, 900)
	win:EnableMouse(true)
	win:RegisterForDrag("LeftButton")
	win:SetScript("OnDragStart", win.StartMoving)
	win:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() SavePlacement() end)
	Skin(win, 0.07, 0.3)
	win:Hide()
	tinsert(UISpecialFrames, "FISHPLATESOptionsFrame")   -- Escape closes it

	local side = win:CreateTexture(nil, "BORDER")
	side:SetTexture(0.045, 0.045, 0.05, 1)
	side:SetPoint("TOPLEFT", 1, -37)
	side:SetPoint("BOTTOMLEFT", 1, 1)
	side:SetWidth(SIDEBAR + 6)
	local title = Text(win, "GameFontNormalLarge", "|cff40c0ffFISH|rPLATES")
	title:SetPoint("TOPLEFT", 34, -12)
	local fish = win:CreateTexture(nil, "OVERLAY")
	PL.SetIcon(fish, PL.fishIcon)
	fish:SetSize(20, 20)
	fish:SetPoint("TOPLEFT", 10, -9)
	local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -2, -2)

	local scales = { 0.8, 0.9, 1, 1.1, 1.2 }
	local scaleButton
	scaleButton = Button(win, "", 80, function()
		local idx = 3
		for i, v in ipairs(scales) do if abs(v - (saved.scale or 1.2)) < 0.01 then idx = i end end
		saved.scale = scales[idx % #scales + 1]
		win:SetScale(saved.scale)
		scaleButton.text:SetText("UI " .. floor(saved.scale * 100 + 0.5) .. "%")
	end)
	scaleButton.text:SetText("UI " .. floor((saved.scale or 1.2) * 100 + 0.5) .. "%")
	scaleButton:SetPoint("TOPRIGHT", -36, -8)

	searchBox = Input(win, SIDEBAR - 12)
	searchBox:SetPoint("TOPLEFT", 10, -40)
	local hint = Text(searchBox, "GameFontDisableSmall", "Search settings...")
	hint:SetPoint("LEFT", 6, 0)
	searchBox:SetScript("OnTextChanged", function(self)
		local text = self:GetText():lower()
		if text == "" then hint:Show() else hint:Hide() end
		if text ~= query and current then
			query = text
			bar:SetValue(0)
			Layout()
		end
	end)
	searchBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	searchBox:SetScript("OnEscapePressed", function(self) self:SetText("") self:ClearFocus() end)

	BuildPreview()
	scroll = CreateFrame("ScrollFrame", nil, win)
	scroll:SetPoint("TOPLEFT", preview, "BOTTOMLEFT", 2, -8)
	scroll:SetPoint("BOTTOMRIGHT", -30, 14)
	canvas = CreateFrame("Frame", nil, scroll)
	canvas:SetSize(500, 400)
	scroll:SetScrollChild(canvas)
	win.noResult = Text(scroll, "GameFontDisable")
	win.noResult:SetPoint("TOPLEFT", 0, -8)

	bar = CreateFrame("Slider", nil, win)
	bar:SetOrientation("VERTICAL")
	bar:SetPoint("TOPRIGHT", preview, "BOTTOMRIGHT", -2, -8)
	bar:SetPoint("BOTTOMRIGHT", -14, 18)
	bar:SetWidth(8)
	bar:SetThumbTexture(WHITE)
	bar:GetThumbTexture():SetSize(8, 40)
	bar:GetThumbTexture():SetVertexColor(0.4, 0.4, 0.45)
	bar:SetMinMaxValues(0, 0)
	bar:SetValueStep(1)
	bar:SetValue(0)
	bar:SetScript("OnValueChanged", function(_, v)
		if popup then popup:Hide() end
		scroll:SetVerticalScroll(v)
	end)
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(_, delta)
		local lo, hi = bar:GetMinMaxValues()
		bar:SetValue(max(lo, min(hi, bar:GetValue() - delta * 40)))
	end)

	CreatePopup()
	BuildPages()
	win.tabs = {}
	for i, name in ipairs(order) do
		local b = Button(win, name, SIDEBAR - 12, function() ShowPage(name) end)
		b:SetPoint("TOPLEFT", 10, -68 - (i - 1) * 23)
		b:SetHeight(21)
		-- flat sidebar entry with an orange marker on the active page
		b:SetBackdrop(nil)
		b.text:ClearAllPoints()
		b.text:SetPoint("LEFT", 10, 0)
		b.text:SetPoint("RIGHT", -4, 0)
		b.text:SetJustifyH("LEFT")
		local hover = b:CreateTexture(nil, "BACKGROUND")
		hover:SetTexture(SOFT[1], SOFT[2], SOFT[3], 1)
		hover:SetAllPoints(b)
		hover:Hide()
		local marker = b:CreateTexture(nil, "ARTWORK")
		marker:SetTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
		marker:SetPoint("TOPLEFT")
		marker:SetPoint("BOTTOMLEFT")
		marker:SetWidth(3)
		marker:Hide()
		local function paint(over)
			if b.active or over then hover:Show() else hover:Hide() end
			hover:SetAlpha(b.active and 0.75 or 0.35)
			if b.active then marker:Show(); b.text:SetTextColor(1, 1, 1)
			else marker:Hide(); b.text:SetTextColor(0.75, 0.75, 0.78) end
		end
		b.SetActive = function(self, on) self.active = on paint() end
		b:SetScript("OnEnter", function() paint(true) end)
		b:SetScript("OnLeave", function() paint() end)
		paint()
		win.tabs[name] = b
	end

	local grip = CreateFrame("Button", nil, win)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -2, 2)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:SetScript("OnMouseDown", function() win:StartSizing("BOTTOMRIGHT") end)
	grip:SetScript("OnMouseUp", function() win:StopMovingOrSizing() SavePlacement() Layout() end)
	win:SetScript("OnSizeChanged", function() Layout() end)
	win:SetScript("OnShow", function() Layout() end)
	win:SetScript("OnHide", function() popup:Hide() end)
	PL.optionsFrame = win
	current = pages[saved.page] and saved.page or order[1]
end

function PL.RefreshOptions()
	if win and win:IsShown() then Layout() end
end

function PL.ToggleOptions(page, forceShow)
	if not win then CreateOptions() end
	if win:IsShown() and not forceShow then win:Hide() return end
	win:Show()
	ShowPage(page or current)
end

function PL.RegisterBlizzardPanel()
	if not InterfaceOptions_AddCategory then return end
	local panel = CreateFrame("Frame")
	panel.name = "FISHPLATES"
	local b = Button(panel, "Open FISHPLATES settings", 220, function() PL.ToggleOptions(nil, true) end)
	b:SetPoint("TOPLEFT", 16, -16)
	InterfaceOptions_AddCategory(panel)
end
end)(...)
