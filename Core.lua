-- Emberhollow (folder/internal name: EmberhollowPactHelper)
-- Core: shared namespace, saved variables, addon-comm plumbing, small helpers.
-- Stock WoW API throughout.

local ADDON_NAME, Me = ...

-- Exposed globally for debugging.
_G.EmberhollowPactHelper = Me

Me.version = C_AddOns.GetAddOnMetadata( ADDON_NAME, "Version" ) or "?"

-- Addon-message prefix. Kept as "EPH1" (the old name) so existing users stay compatible.
Me.PREFIX = "EPH1"

-- Wire-format field separator (never appears in names/numbers).
local SEP = "\t"

-- Default saved variables.
local DB_DEFAULTS = {
	-- Edit Mode position store for the typing bar (owned by EditModeExpanded).
	typingBarEditMode = {},

	-- RP names for the 8 raid target icons, shared over "M"; plus panel placement.
	markerNames = { "", "", "", "", "", "", "", "" },
	markerPanel = {},

	-- Minimap button state (owned by LibDBIcon).
	minimap = { hide = false },

	-- Which channels are shown for the typing tracker
	-- This is for other players, not yourself
	trackedChannels = {
		SAY           = true,
		EMOTE         = true,
		YELL          = true,
		PARTY         = true,
		RAID          = true,
		RAID_WARNING  = true,
	},

	-- Typing tracker range. 0 = Default / 1 = Say-Range / 2 = Close-Range / 3 = Target
	typingTrackerRange = 0,

	-- Typing tracker colours
	showTypingTrackerColours = true,

	-- Typing tracker names
	showTypingTrackerFullName = false,

}

Me.dbDefaults = DB_DEFAULTS

-- This is new since Midnight. "IsSecret" checks whether the message is allowed to be sent
-- such as during combat and such. We add this so the addon doesn't cuase lua errors
function Me.IsSecret( value )
    return issecretvalue and issecretvalue( value ) or false
end

-- Turns a regular name "Tyrantula" into "Tyrantula-ArgentDawn" which is needed for stuff like TRP
function Me.ResolveFullName( name )
	if not name or name == "" then return name end
	if name:find( "-" ) then return name end

	-- 1. Check party/raid first (handles cross-realm players)
	if IsInGroup() then
		local prefix = IsInRaid() and "raid" or "party"
		for i = 1, GetNumGroupMembers() do
			local unit = prefix .. i
			if UnitExists( unit ) and UnitName( unit ) == name then
				local fullName = GetUnitName( unit, true )
				if fullName and not fullName:find( "-" ) then
					return fullName .. "-" .. GetNormalizedRealmName()
				end
				return fullName
			end
		end
	end

	-- 2. Fallback: assume same realm
	return name .. "-" .. GetNormalizedRealmName()
end

function Me.ToWoWColour( text, hexColor )
	if hexColor and hexColor ~= "" then
		-- Strip a leading '#' just in case
		hexColor = hexColor:gsub("^#", "")
		return "|cff" .. hexColor .. text .. "|r"
	end
	return text
end

-- Turns a name (Name-Realm) into either the First Name of their TRP profile or their OOC Name without realm.
function Me.TRPName( sender, showFullName, showColour )
    local firstName -- added local so it doesn't leak globally or keep stale values
	local lastName
	local nameColour

    -- Fetch the name from TRP3 if at all possible
    if TRP3_API and TRP3_API.register then
		local characteristics = nil
		local profile = nil
		if Me.IsSelf(sender) then
			-- The player itself is handled a bit different, for some reason
			profile = TRP3_API.profile.getPlayerCurrentProfile()
			if profile ~= nil then
				characteristics = profile.player.characteristics
			end
		else
			profile = TRP3_API.register.getUnitIDProfile(sender)
			if profile ~= nil then
				characteristics = profile.characteristics
			end
		end

        if characteristics then
			firstName = characteristics.FN or ""
			lastName = characteristics.LN or ""
			nameColour = characteristics.CH or ""
		end
    end

    -- Ambiguate (remove the realm name) if we didn't get a TRP3 name
	if not firstName or firstName == "" then
		return Ambiguate(sender, "short")
	end

	local name = firstName
	if showFullName and lastName and lastName ~= "" then
		name = firstName .. " " .. lastName
	end

	return showColour and Me.ToWoWColour(name, nameColour) or name
end

function Me.IsSelf( sender )
	return UnitName( "player" ) == Ambiguate(sender, "short")
end

-- Print a system message to every chat frame showing the given channel (default
-- SYSTEM), mirroring how Blizzard prints /roll results.
function Me.PrintSystemMessage( msg, channel )
	channel = channel or "SYSTEM"
	local info = ChatTypeInfo["SYSTEM"]

	for i = 1, NUM_CHAT_WINDOWS do
		local frame = _G["ChatFrame" .. i]
		if frame then
			for _, v in ipairs( { GetChatWindowMessages( i ) } ) do
				if v == channel then
					frame:AddMessage( msg, info.r, info.g, info.b )
					break
				end
			end
		end
	end
end

-- Prefixed help/status line in the default chat frame.
function Me.Print( msg )
	DEFAULT_CHAT_FRAME:AddMessage( "|cffffd100Emberhollow:|r " .. tostring( msg ) )
end

-- Shared window look (TRP-style): dark parchment interior inside the gold dialog
-- border, white text on top. All stock WoW textures. The frame must inherit
-- BackdropTemplate; we paint the interior ourselves for full control of brightness.
local FRAME_BORDER = {
	edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
	edgeSize = 32,
}

-- Warm near-white for text drawn on the shadowed parchment.
Me.TEXT_COLOR = { r = 0.98, g = 0.95, b = 0.88 }

local function StyleInterior( frame )
	if frame.ephStyled then return end   -- build the textures once
	frame.ephStyled = true

	-- Parchment grain, inset to sit inside the gold border.
	local bg = frame:CreateTexture( nil, "BACKGROUND" )
	bg:SetPoint( "TOPLEFT", 11, -12 )
	bg:SetPoint( "BOTTOMRIGHT", -12, 11 )
	bg:SetTexture( "Interface\\AchievementFrame\\UI-Achievement-Parchment-Horizontal" )

	-- Dark warm overlay so white text lifts off the paper.
	local shade = frame:CreateTexture( nil, "BORDER" )
	shade:SetAllPoints( bg )
	shade:SetColorTexture( 0.06, 0.03, 0.01, 0.72 )
end

function Me.StyleParchmentFrame( frame )
	if not frame or not frame.SetBackdrop then return end
	frame:SetBackdrop( FRAME_BORDER )
	frame:SetBackdropBorderColor( 1, 1, 1 )  -- natural gold border
	StyleInterior( frame )
end

-- Group channel for addon messages: "RAID", "PARTY", or nil. Ignores instance/LFG groups.
function Me.GroupChannel()
	if IsInGroup( LE_PARTY_CATEGORY_INSTANCE ) and not IsInGroup( LE_PARTY_CATEGORY_HOME ) then
		return nil
	end
	if IsInRaid( LE_PARTY_CATEGORY_HOME ) then
		return "RAID"
	elseif IsInGroup( LE_PARTY_CATEGORY_HOME ) then
		return "PARTY"
	end
	return nil
end

-- Send an addon message to our group. Args are stringified and tab-joined.
function Me.SendComm( ... )
	local channel = Me.GroupChannel()
	if not channel then return end

	local n = select( "#", ... )
	local parts = {}
	for i = 1, n do
		local v = select( i, ... )
		if type( v ) == "boolean" then
			v = v and "1" or "0"
		elseif v == nil then
			v = ""
		end
		parts[i] = tostring( v )
	end

	C_ChatInfo.SendAddonMessage( Me.PREFIX, table.concat( parts, SEP ), channel )
end

-- Call this inside ADDON_LOADED or PLAYER_LOGIN after SavedVariables are loaded
function MyAddon_InitMinimap()
    MyAddonDB = MyAddonDB or { minimap = {} }
    icon:Register("MyAddon", LDB, MyAddonDB.minimap)
end

-- Route an incoming addon message to the right handler.
local function OnAddonMessage( prefix, text, channel, sender )
	if Me.IsSecret( prefix ) or Me.IsSecret( text ) or Me.IsSecret( sender ) then return end
	if prefix ~= Me.PREFIX then return end

	-- Never react to our own broadcasts.
	if Me.IsSelf(sender) then return end

	local fields = { strsplit( SEP, text ) }
	local msgtype = table.remove( fields, 1 )

	if msgtype == "R" then
		-- count, min, max, mod, vanilla, rollType
		Me.Dice_OnRollMessage(
			sender,
			tonumber( fields[1] ),
			tonumber( fields[2] ),
			tonumber( fields[3] ),
			tonumber( fields[4] ),
			fields[5] == "1",
			fields[6] ~= "" and fields[6] or nil
		)
	elseif msgtype == "C" then
		-- compound roll: spec ("count:sides,..."), mod
		Me.Dice_OnCompoundRollMessage( sender, fields[1], tonumber( fields[2] ) )
	elseif msgtype == "T" then
		Me.SetTyping( sender, fields[1] == "1", fields[2] )
	elseif msgtype == "M" then
		-- marker name: index (1-8), name (empty to clear)
		if Me.Marker_OnMessage then
			Me.Marker_OnMessage( sender, tonumber( fields[1] ), fields[2] or "" )
		end
	end
end

-- Bootstrap.
local bootstrap = CreateFrame( "Frame" )
bootstrap:RegisterEvent( "ADDON_LOADED" )
bootstrap:RegisterEvent( "PLAYER_LOGIN" )
bootstrap:SetScript( "OnEvent", function( self, event, arg1 )
	if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
		EmberhollowPactHelperDB = EmberhollowPactHelperDB or {}

		for k, v in pairs( Me.dbDefaults ) do
			if EmberhollowPactHelperDB[k] == nil then
				if type( v ) == "table" then
					-- Copy table defaults so edits don't mutate DB_DEFAULTS.
					local copy = {}
					for kk, vv in pairs( v ) do copy[kk] = vv end
					EmberhollowPactHelperDB[k] = copy
				else
					EmberhollowPactHelperDB[k] = v
				end
			end
		end
		Me.db = EmberhollowPactHelperDB

	elseif event == "PLAYER_LOGIN" then
		C_ChatInfo.RegisterAddonMessagePrefix( Me.PREFIX )

		local comm = CreateFrame( "Frame" )
		comm:RegisterEvent( "CHAT_MSG_ADDON" )
		comm:SetScript( "OnEvent", function( _, _, ... )
			OnAddonMessage( ... )
		end )

		-- Init each module in its own pcall so one failure can't block the others.
		local function SafeInit( name, fn )
			if type( fn ) ~= "function" then
				Me.Print( "|cffff0000" .. name .. " module failed to load (its file errored).|r" )
				return
			end
			local ok, err = pcall( fn )
			if not ok then
				Me.Print( "|cffff0000error initialising " .. name .. ":|r " .. tostring( err ) )
			end
		end

		SafeInit( "Dice", Me.Dice_Init )
		SafeInit( "Typing", Me.Typing_Init )
		SafeInit( "TypingOthers", Me.TypingOthers_Init)
		SafeInit( "Marker", Me.Marker_Init )
		SafeInit( "Minimap", Me.Minimap_Init )
		SafeInit( "Console", Me.Console_Init )

		Me.Print( "v" .. Me.version .. " loaded. Type |cffffd100/ember|r for help, |cffffd100/dice|r to roll." )

		-- Which EditModeExpanded-1.0 won the LibStub version race (highest MINOR loaded
		-- across all addons) -- first thing to check if Edit Mode misbehaves for some users.
		Me.emeVersion = LibStub and LibStub.minors and LibStub.minors["EditModeExpanded-1.0"]
		if Me.emeVersion then
			Me.Print( "EditModeExpanded-1.0 r" .. Me.emeVersion .. " in use." )
		end
	end
end )

