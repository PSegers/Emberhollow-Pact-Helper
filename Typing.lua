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

local typingFrame       -- the toast that shows "<Name> is typing..."
local selfTyping = false   -- our last-broadcast typing state
local editModePreview = false  -- true while holding a sample bar during Edit Mode
local TYPING_TIMEOUT = 10  -- after 10 seconds of no message, we assume they're not typing anymore
local typingExpires = {}  -- { name: time }
local REPEAT_TIME = 3      -- while typing, re-announce at most this often (keeps us under the timeout)
local lastSent = 0         -- when we last broadcast our typing state

-- Broadcast our typing state to the group.
local function SendTypingUpdate( typing )
	Me.SendComm( "T", typing )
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

-- Add/remove a name from the typing list. Each call while typing restarts the timeout.
function Me.SetTyping( name, typing )
	typingExpires[name] = typing and ( GetTime() + TYPING_TIMEOUT ) or nil

	-- Already listed: leave the order alone, or repeats would reshuffle the names.
	if typing and tContains( Me.WhoIsTyping, name ) then return end

	for i = #Me.WhoIsTyping, 1, -1 do
		if Me.WhoIsTyping[i] == name then
			table.remove( Me.WhoIsTyping, i )
		end
	end
	if typing then
		table.insert( Me.WhoIsTyping, name )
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
	if not Me.db or not Me.db.typingEnabled then return end
	if not Me.GroupChannel() then  -- not in a (home) group; nothing to tell
		selfTyping = false
		return
	end

	local chatType = editBox:GetAttribute( "chatType" )
	local msg = editBox:GetText() or ""
	local hasText = ( #msg > 0 ) and not msg:match( "^/" )  -- ignore slash commands

	local typing = hasText and TRACKED_CHANNELS[chatType] and editBox:HasFocus() and true or false

	local now = GetTime()
	if typing ~= selfTyping or ( typing and now - lastSent >= REPEAT_TIME ) then
		selfTyping = typing
		lastSent = now
		SendTypingUpdate( typing )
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

-- Addon-comm handler: someone else's typing state changed. (Called from Core.)
function Me.Typing_OnTyping( sender, typing )
	if not Me.db.typingEnabled then return end
	Me.SetTyping( sender, typing )
end

-- The setting changed (/ember typing). When turned off, don't leave the group
-- thinking we're still typing.
function Me.Typing_OnSettingChanged()
	if not Me.db.typingEnabled and selfTyping then
		selfTyping = false
		SendTypingUpdate( false )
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
