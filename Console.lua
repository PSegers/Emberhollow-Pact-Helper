-- Emberhollow -- Chat commands
--
--   /dice [XdY+/-Z]  roll dice (also: /ember roll ...)
--   /ember           config & help

local _, Me = ...

-- /dice -- roll dice
local function RollCommand( msg )
	msg = msg:gsub( "^%s+", "" ):gsub( "%s+$", "" )

	if msg == "" then
		Me.Print( "/dice (XdY[+/-]Z)" )
		Me.PrintSystemMessage( "- X is how many dice to roll." )
		Me.PrintSystemMessage( "- Y is how many sides those dice have." )
		Me.PrintSystemMessage( "- Z is added to / subtracted from the total." )
		Me.PrintSystemMessage( "- Chain terms with +, e.g. /dice 2d6+1d6+7d12+6 (max 10 dice)." )
		return
	end

	Me.Roll( msg:lower() )
end

-- /ember -- everything else
local function MainCommand( msg )
	local command, rest = msg:match( "^(%S*)%s*(.-)$" )
	command = command:lower()
	rest = rest:lower()

	if command == "roll" or command == "dice" then
		RollCommand( rest )

	elseif command == "marker" or command == "mark" then
		if Me.Marker_Toggle then Me.Marker_Toggle() end

	elseif command == "minimap" then
		local show
		if rest == "on" then
			show = true
		elseif rest == "off" then
			show = false
		else
			show = Me.db.minimap and Me.db.minimap.hide   -- flip: hidden -> show
		end
		if Me.Minimap_SetShown then Me.Minimap_SetShown( show ) end
		Me.Print( "Minimap button " .. ( show and "|cff00ff00shown|r" or "|cffff0000hidden|r" ) .. "." )

	elseif command == "typing" then
		if rest == "on" then
			Me.db.typingEnabled = true
		elseif rest == "off" then
			Me.db.typingEnabled = false
		else
			Me.db.typingEnabled = not Me.db.typingEnabled
		end
		Me.Typing_RefreshButton()
		Me.Print( "Typing indicator " .. ( Me.db.typingEnabled and "|cff00ff00enabled|r" or "|cffff0000disabled|r" ) .. "." )

	else
		Me.Print( "Emberhollow v" .. Me.version )
		Me.PrintSystemMessage( "- /dice (XdY[+/-]Z) to roll dice, chainable (e.g. 2d6, d20+5, etc." )
		Me.PrintSystemMessage( "- Move the \"is typing...\" bar and button in WoW's Edit Mode." )
		Me.PrintSystemMessage( "- /ember marker, name the raid target icons (panel, syncs to your group)" )
		Me.PrintSystemMessage( "- /ember minimap (on || off), show/hide the minimap button" )
	end
end

-- Registered at file-load time (not inside an init fn) so the commands always
-- exist even if another module errors. /emberdice is the collision-proof alias for
-- /dice, which another addon (e.g. DiceMaster) may also claim.
SLASH_EMBERDICE1 = "/dice"
SLASH_EMBERDICE2 = "/emberdice"
SlashCmdList["EMBERDICE"] = RollCommand

SLASH_EMBER1 = "/ember"
SlashCmdList["EMBER"] = MainCommand

-- Kept for the bootstrap's call site; registration already happened above.
function Me.Console_Init()
end
