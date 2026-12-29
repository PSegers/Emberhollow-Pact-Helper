-- Emberhollow -- "Typing..." indicator
--
-- While you compose an IC message (say/emote/party/raid), a small toast tells your
-- group "<Name> is typing...". All UI built in Lua, no XML.

local _, Me = ...   -- shared addon table

-- Registers the toast bar as a native Edit Mode element so it can be repositioned
-- (spot saved per layout in Me.db.typingBarEditMode). Optional: a missing library
-- just disables repositioning.
local EditModeExpanded = LibStub and LibStub:GetLibrary( "EditModeExpanded-1.0", true )

-- Channels we treat as in-character chatter worth announcing.
local TRACKED_CHANNELS = {
	SAY           = true,
	EMOTE         = true,
	YELL          = true,
	PARTY         = true,
	RAID          = true,
	RAID_WARNING  = true,
}
Me.TRACKED_CHANNELS = TRACKED_CHANNELS   -- also used by TypingOthers

Me.WhoIsTyping = {}     -- ordered list of names currently typing

local TEST_SELF_TYPING = false   -- debug string for testing, should be false

local typingFrame       -- the toast that shows "<Name> is typing..."
local selfTyping = false   -- our last-broadcast typing state
local editModePreview = false  -- true while holding a sample bar during Edit Mode
local TYPING_TIMEOUT = 10  -- after 10 seconds of no message, we assume they're not typing anymore
local typingExpires = {}  -- { name: time }
local REPEAT_TIME = 3      -- while typing, re-announce at most this often (keeps us under the timeout)
local lastSent = 0         -- when we last broadcast our typing state

-- Broadcast our typing state to the group.
local function SendTypingUpdate( typing, chatType )
	Me.SendComm( "T", typing, chatType )
end

-- Show/refresh the toast for who's typing, or fade it out when nobody is.
local function RefreshToast()
	-- Don't disturb the sample bar while repositioning in Edit Mode.
	if editModePreview then return end

	if #Me.WhoIsTyping > 0 then
		local text = Me.WhoIsTyping[1]
		local plural = " is"

		if #Me.WhoIsTyping > 3 then
			text = "Several people"
			plural = " are"
		elseif #Me.WhoIsTyping > 1 then
			plural = " are"
			for i = 2, #Me.WhoIsTyping do
				if i == #Me.WhoIsTyping then
					if #Me.WhoIsTyping > 2 then
						text = text .. ", and " .. Me.WhoIsTyping[i]
					else
						text = text .. " and " .. Me.WhoIsTyping[i]
					end
				else
					text = text .. ", " .. Me.WhoIsTyping[i]
				end
			end
		end

		text = "|TInterface/GossipFrame/ChatBubbleGossipIcon:16|t " .. text .. plural .. " typing..."
		typingFrame.Message:SetText( text )

		typingFrame:Show()
		if typingFrame:GetAlpha() < 1 then
			UIFrameFadeIn( typingFrame, 0.3, typingFrame:GetAlpha(), 1 )
		end
	else
		if typingFrame:IsShown() then
			UIFrameFadeOut( typingFrame, 0.6, typingFrame:GetAlpha(), 0 )
			C_Timer.After( 0.6, function()
				if #Me.WhoIsTyping == 0 then
					typingFrame:Hide()
				end
			end )
		end
	end
end

-- Many WoW API functions use a 'unitName' instead of the sender. This is stuff like "party1" for the first
-- person in a party. We can use some magic to figure out who is who though, and thus get the correct unit group name.
local function FindGroupUnitName(sender)
	local shortSender = Ambiguate(sender, "short")
	local prefix = IsInRaid() and "raid" or "party"
	local count = GetNumGroupMembers()

	for i = 1, count do
		local unit = prefix .. i
		if UnitExists(unit) and Ambiguate(GetUnitName(unit, true), "short") == shortSender then
			return unit
		end
	end
	return nil
end

-- We use the Interact range (Inspect) to simulate /say distance. /Say is 25yards, so Inspect's 28 is the closest we have.
local function IsInRange(groupUnitName, distIndex)
	if distIndex == nil then distIndex = 1 end
	if not groupUnitName then return false end
	-- distIndex: 1 = Inspect (~28y), 2 = Trade (~8-11y), 3 = Duel (~10y), 4 = Follow (~28y)
	return CheckInteractDistance(groupUnitName, distIndex) and true or false
end

-- Checks the id of the zone the target is in, compared to the player's.
local function IsInSameZone(groupUnitName)
	if not groupUnitName then return false end

	local myMap = C_Map.GetBestMapForUnit("player")
	local theirMap = C_Map.GetBestMapForUnit(groupUnitName)
	if myMap and theirMap then
		return myMap == theirMap
	end
	return false
end

-- Checks the user's "typingTrackerRange" and trackedChannels settings,
-- and checks whether an incoming chat should be visible to them
local function IsChatVisible(groupUnitName, sender, channel)
	local db = Me.db

	local trackedChannels = db and db.trackedChannels
	local trackedChannel = trackedChannels[channel] or true
	if not trackedChannel then return false end

	local range = db and db.typingTrackerRange
	if range == nil then
		range = (Me.dbDefaults and Me.dbDefaults.typingTrackerRange) or 0
	end

	if TEST_SELF_TYPING then return true end

	-- Default
	if range == 0 then
	    -- RAID and PARTY are anywhere, so we don't range-check those
		-- YELL is zone wide
		if channel == "YELL" and not IsInSameZone(groupUnitName) then return false end

		-- SAY and EMOTE are range-checked
		if (channel == "SAY" or channel == "EMOTE") and not IsInRange(groupUnitName, 1) then return false end
		return true
	elseif range == 1 then
		-- 28 yards
		return IsInRange(groupUnitName, 1)
	elseif range == 2 then
		-- 10 yards
		return IsInRange(groupUnitName, 3)
	else
		return UnitName("target") == Ambiguate(sender, "short")
	end
end

-- Add/remove a name from the typing list. Each call while typing restarts the timeout.
function Me.SetTyping( sender, typing, channel )
	local db = Me.db

	local showFullName = db and db.showTypingTrackerFullName
	if showFullName == nil then
		showFullName = (Me.dbDefaults and Me.dbDefaults.showTypingTrackerFullName) or false
	end

	local showColour = db and db.showTypingTrackerColours
	if showColour == nil then
		showColour = (Me.dbDefaults and Me.dbDefaults.showTypingTrackerColours) or false
	end

	local displayName = Me.TRPName( sender, showFullName, showColour )
	local groupUnitName = FindGroupUnitName( sender )

	if not IsChatVisible(groupUnitName, sender, channel) then return end

    -- Keep the table keyed by the unique OOC Name-Realm, otherwise you might start corrupting the data
    typingExpires[sender] = typing and (GetTime() + TYPING_TIMEOUT) or nil

	-- Already listed: leave the order alone, or repeats would reshuffle the names.
	if typing and tContains( Me.WhoIsTyping, displayName ) then return end

	for i = #Me.WhoIsTyping, 1, -1 do
		if Me.WhoIsTyping[i] == displayName then
			table.remove( Me.WhoIsTyping, i )
		end
	end
	if typing then
		table.insert( Me.WhoIsTyping, displayName )
	end
	RefreshToast()
end

-- Periodically checks whether someone's still typing, and removes those that aren't
local function ExpireTyping()
	local now = GetTime()
	for name, expires in pairs( typingExpires ) do
		if expires <= now then
			Me.SetTyping( name, false )
		end
	end
end

-- A chat edit box changed: decide whether we're "typing" and broadcast changes, plus
-- a repeat every few seconds for as long as the keystrokes keep coming.
local function OnEditUpdate( editBox )
	if not TEST_SELF_TYPING and not Me.GroupChannel() then  -- not in a (home) group; nothing to tell
		selfTyping = false
		return
	end

	local chatType = editBox:GetAttribute( "chatType" )
	local msg = editBox:GetText() or ""
	local hasText = ( #msg > 0 ) and not msg:match( "^/" )  -- ignore slash commands

	local typing = hasText and TRACKED_CHANNELS[chatType] and editBox:HasFocus() and true or false

	if TEST_SELF_TYPING then
		local me = Me.ResolveFullName and Me.ResolveFullName( UnitName( "player" ) ) or UnitName( "player" )
		Me.SetTyping( me, typing, "YELL" )   -- "YELL" avoids SAY/EMOTE range checks
	end

	local now = GetTime()
	if typing ~= selfTyping or ( typing and now - lastSent >= REPEAT_TIME ) then
		selfTyping = typing
		lastSent = now
		SendTypingUpdate( typing, chatType )
	end
end

-- Build the toast frame.
local function CreateToastFrame()
	local f = CreateFrame( "Frame", "EmberhollowTypingFrame", UIParent )
	f:SetSize( 301, 32 )
	f:SetFrameStrata( "LOW" )
	f:SetPoint( "BOTTOMLEFT", ChatFrame1Tab, "TOPLEFT", 0, -2 )
	f:SetAlpha( 0 )
	f:Hide()

	local bg = f:CreateTexture( nil, "BACKGROUND" )
	bg:SetAtlas( "quickjoin-toast-background" )
	bg:SetAllPoints( f )
	f.Background = bg

	local msg = f:CreateFontString( nil, "ARTWORK", "GameFontNormalSmall2" )
	msg:SetJustifyH( "LEFT" )
	msg:SetSize( 272, 11 )
	msg:SetPoint( "LEFT", f, "LEFT", 10, 2 )
	msg:SetTextColor( 0.8, 0.8, 0.8 )
	f.Message = msg

	-- Grow to fit longer "Several people are typing..." text.
	f:SetScript( "OnUpdate", function( self )
		local width = self.Message:GetStringWidth() + 25
		if width < 200 then width = 200 end
		self:SetWidth( width )
	end )

	typingFrame = f
end

-- Register the toast bar with Edit Mode so it can be repositioned natively
-- (spot saved per layout). No-op if EditModeExpanded is missing.
local function RegisterFrameWithEditMode()
	if not EditModeExpanded or not Me.db then return end

	EditModeExpanded:RegisterFrame(
		typingFrame,
		"Emberhollow: \"is typing...\" bar",
		Me.db.typingBarEditMode,
		UIParent, "BOTTOMLEFT", true
	)

	-- The bar is invisible when nobody's typing, so while Edit Mode is open we force
	-- a sample onto it (guarded by editModePreview) so there's something to grab.
	if EditModeManagerFrame then
		hooksecurefunc( EditModeManagerFrame, "EnterEditMode", function()
			editModePreview = true
			typingFrame.Message:SetText( "|TInterface/GossipFrame/ChatBubbleGossipIcon:16|t Someone is typing..." )
			typingFrame:SetAlpha( 1 )
		end )
		hooksecurefunc( EditModeManagerFrame, "ExitEditMode", function()
			editModePreview = false
			if #Me.WhoIsTyping == 0 then
				typingFrame:SetAlpha( 0 )
			end
			RefreshToast()
		end )
	end
end

function Me.Typing_Init()
	CreateToastFrame()
	RegisterFrameWithEditMode()

	-- Hook every chat edit box. pcall-wrapped so a bug here can never block chatting.
	local function SafeEditUpdate( editBox )
		pcall( OnEditUpdate, editBox )
	end
	for i = 1, NUM_CHAT_WINDOWS do
		local editBox = _G["ChatFrame" .. i .. "EditBox"]
		if editBox then
			editBox:HookScript( "OnTextChanged", SafeEditUpdate )
			editBox:HookScript( "OnEditFocusLost", SafeEditUpdate )
		end
	end

	-- Prune people who leave the group while flagged as typing.
	local f = CreateFrame( "Frame" )
	f:RegisterEvent( "GROUP_ROSTER_UPDATE" )
	f:SetScript( "OnEvent", function()
		for i = #Me.WhoIsTyping, 1, -1 do
			local name = Me.WhoIsTyping[i]
			if not UnitInParty( name ) and not UnitInRaid( name ) then
				typingExpires[name] = nil
				table.remove( Me.WhoIsTyping, i )
			end
		end
		RefreshToast()
	end )

	C_Timer.NewTicker( 1, ExpireTyping )  -- Run the expire every second
end
