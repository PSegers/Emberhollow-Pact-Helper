-- Emberhollow -- typing status from other AddOns
--
-- Receive-only: shows RPDice and Simply RP users in our "is typing..." bar.
-- Neither AddOn needs to be installed.

local _, Me = ...  -- shared addon table

local function OnRPDice( name, text )
	local kind = text:match( "^(TYPING_%u+)|" )
	if kind == "TYPING_START" then
		Me.SetTyping( name, true )
	elseif kind == "TYPING_STOP" then
		Me.SetTyping( name, false )
	end
end

local function OnSimplyRP( name, text )
	-- Match the "typing,CHATTYPE,zone" run: RP names may contain commas.
	local state, chatType = text:match( ",([01]),([%u_]+),%d+," )
	if not state then return end

	-- Guild/officer typing is sent to the group too; only show tracked channels.
	Me.SetTyping( name, state == "1" and Me.TRACKED_CHANNELS[chatType] )
end

-- These translate the messages from other AddOns into ours
local TRANSLATORS = {
	RPDICE           = OnRPDice,
	SRPTypingTracker = OnSimplyRP,
}

local CHAT_EVENTS = {
	"CHAT_MSG_SAY", "CHAT_MSG_EMOTE", "CHAT_MSG_YELL",
	"CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
	"CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING",
}

local function OnEvent( _, event, ... )
	if not Me.db.typingEnabled then return end

	if event == "CHAT_MSG_ADDON" then
		local prefix, text, channel, sender = ...
		if Me.IsSecret( prefix ) or Me.IsSecret( text ) or Me.IsSecret( sender ) then return end

		local translator = TRANSLATORS[prefix]
		if not translator then return end
		if channel ~= "PARTY" and channel ~= "RAID" then return end

		local name = Ambiguate( sender, "short" )
		if name ~= UnitName( "player" ) then
			translator( name, text )
		end
	else
		-- Their post arrived, so don't wait for the timeout.
		local _, sender = ...
		if Me.IsSecret( sender ) then return end
		Me.SetTyping( Ambiguate( sender, "short" ), false )
	end
end

function Me.TypingOthers_Init()
	-- Register other AddOns so we can listen to them
	for prefix in pairs( TRANSLATORS ) do
		C_ChatInfo.RegisterAddonMessagePrefix( prefix )
	end

	local f = CreateFrame( "Frame" )
	f:RegisterEvent( "CHAT_MSG_ADDON" )
	for _, event in ipairs( CHAT_EVENTS ) do
		f:RegisterEvent( event )
	end
	f:SetScript( "OnEvent", OnEvent )
end
