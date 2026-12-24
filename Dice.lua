-- Emberhollow -- Dice rolling
--
-- WoW's /roll only emits a plain "Name rolls X (a-b)" system line, with no notion
-- of multiple dice or modifiers. To show a rich roll we (1) broadcast the intended
-- roll to the group, (2) drive RandomRoll() once per die for real server randomness,
-- (3) hide the raw system lines and match them back to the intent, then print one
-- formatted line. Players without the addon still see the raw rolls plus an optional
-- plain-text <Emberhollow> summary.

local _, Me = ...

local ROLL_TIMEOUT = 1.5   -- grace period before we give up matching and print the raw roll
local CLEAN_TIME   = 5     -- how long stale roll data lingers before being discarded

-- Build a locale-independent capture pattern from RANDOM_ROLL_RESULT ("%s rolls
-- %d (%d-%d)"). The last gsub collapses the two "(%d+)" captures from "(%d-%d)"
-- back into the "(min-max)" form.
local SYSTEM_ROLL_PATTERN = RANDOM_ROLL_RESULT
SYSTEM_ROLL_PATTERN = SYSTEM_ROLL_PATTERN:gsub( "%%s", "(%%S+)" )
SYSTEM_ROLL_PATTERN = SYSTEM_ROLL_PATTERN:gsub( "%%d", "(%%d+)" )
SYSTEM_ROLL_PATTERN = SYSTEM_ROLL_PATTERN:gsub( "%(%(%%d%+%)%-%(%%d%+%)%)", "%%((%%d+)%%-(%%d+)%%)" )

local doingRoll = false   -- true while WE are driving RandomRoll()

local playerServerRolls = {}   -- name -> queue of raw server rolls
local playerRollInfo    = {}   -- name -> queue of intended-roll descriptors

-- Format a dice type, e.g. FormatDiceType( 2, 6, 1 ) -> "2D6+1".
local function FormatDiceType( count, sides, mod )
	local dice = "D" .. sides
	if count ~= 1 then
		dice = count .. dice
	end
	if mod > 0 then
		dice = dice .. "+" .. mod
	elseif mod < 0 then
		dice = dice .. mod
	end
	return dice
end

-- Colour a die that hit its min (red) or max (green); d9 and smaller aren't special.
local function ColoredRoll( roll, min, max )
	if max == nil then
		max = min
		min = 1
	end
	if min == 1 and max < 10 then
		return roll
	end
	if roll == min then
		return "|cffff0000" .. roll .. "|r"
	end
	if roll == max then
		return "|cff00ff00" .. roll .. "|r"
	end
	return roll
end

-- Duality dice colours (fixed green / orange / purple). The crit green matches
-- ColoredRoll's max-roll green. This is based on Daggerheart's system, which I'm a big fan of!
local DUALITY_COLOR = {
	dualityCritColor = { r = 0,    g = 1,    b = 0    },  -- matching dice (crit)
	dualityHopeColor = { r = 1,    g = 0.5,  b = 0    },  -- with Hope
	dualityFearColor = { r = 0.64, g = 0.21, b = 0.93 },  -- with Fear
}

-- "rrggbb" hex string for a duality colour (keyed as above).
local function DualityHex( key )
	local c = DUALITY_COLOR[key]
	return string.format( "%02x%02x%02x",
		floor( c.r * 255 + 0.5 ),
		floor( c.g * 255 + 0.5 ),
		floor( c.b * 255 + 0.5 ) )
end

-- Build the human-readable roll line. `you` picks "You roll" vs "<Name> rolls".
local function FormatRoll( name, you, count, sides, mod, rolls )
	local sum = 0
	for _, v in ipairs( rolls ) do
		sum = sum + v
	end

	-- Daggerheart "Duality dice": a single 2d12 is a Hope die + a Fear die. Matching
	-- faces crit (green); otherwise the higher die decides Hope (orange) or Fear
	-- (purple). Flat modifiers don't change the winner. Always on for exactly one 2d12.
	local duality   = count == 2 and sides == 12
	local matchCrit = duality and rolls[1] == rolls[2]

	local rollstring
	if count == 1 then
		rollstring = ColoredRoll( sum + mod, 1 + mod, sides + mod )
		-- A natural min/max on a d10+ gets an exclamation flourish.
		if sides >= 10 and ( sum + mod == sides + mod or sum + mod == 1 + mod ) then
			rollstring = rollstring .. "!"
		end
	else
		-- Under Duality only the total is coloured, so show the two dice plainly.
		local function Die( i )
			if duality then
				return tostring( rolls[i] )
			end
			return tostring( ColoredRoll( rolls[i], sides ) )
		end

		rollstring = Die( 1 )
		for i = 2, count do
			if i == count then
				if count > 2 then
					rollstring = rollstring .. ", and " .. Die( i )
				else
					rollstring = rollstring .. " and " .. Die( i )
				end
			else
				rollstring = rollstring .. ", " .. Die( i )
			end
		end

		local total = sum + mod
		if matchCrit then
			total = "|cff" .. DualityHex( "dualityCritColor" ) .. total .. "|r"   -- crit (matching dice)
		elseif duality then
			if rolls[1] > rolls[2] then
				total = "|cff" .. DualityHex( "dualityHopeColor" ) .. total .. "|r"  -- with Hope
			else
				total = "|cff" .. DualityHex( "dualityFearColor" ) .. total .. "|r"  -- with Fear
			end
		end
		rollstring = rollstring .. " = " .. total
	end

	rollstring = rollstring .. " (" .. FormatDiceType( count, sides, mod ) .. ")"

	if you then
		return "You roll " .. rollstring
	end
	return name .. " rolls " .. rollstring
end

-- Build the line for a compound roll (more than one kind of die, e.g. "2d6+1d6+7d12+25").
-- Same-sided terms are already merged by the parser, so 2d6+1d6 shows as one "3D6".
local function FormatCompoundRoll( name, you, groups, mod, rolls )
	local sum = 0
	for _, v in ipairs( rolls ) do
		sum = sum + v
	end

	-- One "3, 5, 2 (3D6)" segment per die group, in roll order.
	local segments = {}
	local idx = 1
	for _, g in ipairs( groups ) do
		local dice = {}
		for i = 1, g.count do
			dice[i] = tostring( ColoredRoll( rolls[idx], g.sides ) )
			idx = idx + 1
		end
		local label = ( g.count == 1 and "D" or g.count .. "D" ) .. g.sides
		segments[#segments + 1] = table.concat( dice, ", " ) .. " (" .. label .. ")"
	end

	local body = table.concat( segments, " + " )
	if mod > 0 then
		body = body .. " + " .. mod
	elseif mod < 0 then
		body = body .. " - " .. ( -mod )
	end
	body = body .. " = " .. ( sum + mod )

	if you then
		return "You roll " .. body
	end
	return name .. " rolls " .. body
end

-- Strip colour codes for the plain-text group broadcast.
local function StripMessage( msg )
	msg = msg:gsub( "|c%x%x%x%x%x%x%x%x", "" )
	msg = msg:gsub( "|r", "" )
	return msg
end

-- Print a matched roll, and (if it's ours) broadcast a plain-text copy for non-addon members.
local function PrintDiceRoll( name, count, sides, mod, rolls, broadcast )
	local isSelf = ( UnitName( "player" ) == name )

	if IsInGroup() or not isSelf then
		local message = FormatRoll( name, false, count, sides, mod, rolls )

		if broadcast and IsInGroup() and isSelf then
			local channel = IsInRaid() and "RAID" or "PARTY"
			local _, language = GetLanguageByIndex( 1 )
			SendChatMessage( "<Emberhollow> " .. StripMessage( message ), channel, language )
		end

		Me.PrintSystemMessage( message )
	else
		Me.PrintSystemMessage( FormatRoll( name, true, count, sides, mod, rolls ) )
	end
end

-- Same as PrintDiceRoll, for a compound roll.
local function PrintCompoundRoll( name, groups, mod, rolls, broadcast )
	local isSelf = ( UnitName( "player" ) == name )

	if IsInGroup() or not isSelf then
		local message = FormatCompoundRoll( name, false, groups, mod, rolls )

		if broadcast and IsInGroup() and isSelf then
			local channel = IsInRaid() and "RAID" or "PARTY"
			local _, language = GetLanguageByIndex( 1 )
			SendChatMessage( "<Emberhollow> " .. StripMessage( message ), channel, language )
		end

		Me.PrintSystemMessage( message )
	else
		Me.PrintSystemMessage( FormatCompoundRoll( name, true, groups, mod, rolls ) )
	end
end

-- Print a vanilla (single, un-described) server roll.
local function PrintRoll( data )
	if data.handled then return end
	data.handled = true
	Me.PrintSystemMessage( string.format( RANDOM_ROLL_RESULT, data.name, data.roll, data.min, data.max ) )
end

-- Drop queue entries older than CLEAN_TIME.
local function CleanRollTable( t )
	if not t then return end
	local now = GetTime()
	while t[1] and now > t[1].time + CLEAN_TIME do
		table.remove( t, 1 )
	end
end

-- Expand a roll descriptor into the ordered { min, max } dice we expect back.
-- Single and compound rolls flatten to the same shape for CheckRolls.
local function ExpectedDice( r )
	local list = {}
	if r.compound then
		for _, g in ipairs( r.groups ) do
			for _ = 1, g.count do
				list[#list + 1] = { min = 1, max = g.sides }
			end
		end
	else
		for _ = 1, r.count do
			list[#list + 1] = { min = r.min, max = r.max }
		end
	end
	return list
end

-- Pair pending roll descriptors with the raw server rolls we've seen.
local function CheckRolls( name )
	local rollInfo    = playerRollInfo[name]
	local serverRolls = playerServerRolls[name]

	CleanRollTable( rollInfo )
	CleanRollTable( serverRolls )

	if not rollInfo or not rollInfo[1] then return end
	if not serverRolls or not serverRolls[1] then return end

	while rollInfo[1] do
		local r      = rollInfo[1]
		local expect = ExpectedDice( r )
		local n      = #expect

		-- Wait until every die for this descriptor has come back.
		for i = 1, n do
			if not serverRolls[i] then
				return
			end
		end

		-- Verify the ranges match. If a die doesn't line up, flush the mismatched
		-- prefix as raw rolls and bail; a later pass retries with what's left.
		local mismatch = false
		for i = 1, n do
			if serverRolls[i].min ~= expect[i].min or serverRolls[i].max ~= expect[i].max then
				for _ = 1, i do
					PrintRoll( serverRolls[1] )
					table.remove( serverRolls, 1 )
				end
				mismatch = true
				break
			end
		end
		if mismatch then break end

		if r.v then
			-- Vanilla single roll: reprint the raw line.
			PrintRoll( serverRolls[1] )
			table.remove( serverRolls, 1 )
		else
			local rolls = {}
			for i = 1, n do
				rolls[i] = serverRolls[i].roll
				serverRolls[i].handled = true
			end
			for _ = 1, n do
				table.remove( serverRolls, 1 )
			end
			if r.compound then
				PrintCompoundRoll( name, r.groups, r.mod, rolls, true )
			else
				PrintDiceRoll( name, r.count, r.max, r.mod, rolls, true )
			end
		end

		table.remove( rollInfo, 1 )
	end
end

-- Record an intended roll (ours or announced over comms).
local function AddRollInfo( name, count, min, max, mod, vanilla )
	playerRollInfo[name] = playerRollInfo[name] or {}
	table.insert( playerRollInfo[name], {
		count = count or 1,
		min   = min or 1,
		max   = max or 100,
		mod   = mod or 0,
		v     = vanilla,
		time  = GetTime(),
	} )
	CheckRolls( name )
end

-- Record an intended compound roll (ours or announced over comms).
local function AddCompoundRollInfo( name, groups, mod )
	playerRollInfo[name] = playerRollInfo[name] or {}
	table.insert( playerRollInfo[name], {
		compound = true,
		groups   = groups,
		mod      = mod or 0,
		time     = GetTime(),
	} )
	CheckRolls( name )
end

-- Record a raw server roll result.
local function AddServerRoll( name, roll, min, max )
	playerServerRolls[name] = playerServerRolls[name] or {}
	local data = {
		name = name, roll = roll, min = min, max = max,
		time = GetTime(), handled = false,
	}

	-- If nothing claims this roll within the grace period, print it raw.
	C_Timer.After( ROLL_TIMEOUT, function()
		PrintRoll( data )
	end )

	table.insert( playerServerRolls[name], data )
	CheckRolls( name )
end

-- Announce an intended roll to the group and stash it locally.
local function SendRollMessage( count, min, max, mod, vanilla )
	Me.SendComm( "R", count or 1, min or 1, max or 100, mod or 0, vanilla and true or false, "" )
	AddRollInfo( UnitName( "player" ), count, min, max, mod, vanilla )
end

-- Announce a roll, then drive RandomRoll() once per die. doingRoll stops our own
-- RandomRoll hook from re-announcing these.
local function DoRoll( count, sides, mod )
	SendRollMessage( count, 1, sides, mod or 0, nil )

	doingRoll = true
	for _ = 1, count do
		RandomRoll( 1, sides )
	end
	doingRoll = false
end

-- (De)serialise a compound roll's die groups for the wire ("3:6,7:12"). Order is
-- preserved so the receiver expects the server rolls in the same sequence.
local function SerializeGroups( groups )
	local parts = {}
	for i, g in ipairs( groups ) do
		parts[i] = g.count .. ":" .. g.sides
	end
	return table.concat( parts, "," )
end

local function DeserializeGroups( spec )
	local groups = {}
	for c, s in tostring( spec ):gmatch( "(%d+):(%d+)" ) do
		table.insert( groups, { count = tonumber( c ), sides = tonumber( s ) } )
	end
	return groups
end

-- Announce a compound roll, stash it, then drive RandomRoll() per die in group order.
local function DoCompoundRoll( groups, mod )
	Me.SendComm( "C", SerializeGroups( groups ), mod or 0 )
	AddCompoundRollInfo( UnitName( "player" ), groups, mod or 0 )

	doingRoll = true
	for _, g in ipairs( groups ) do
		for _ = 1, g.count do
			RandomRoll( 1, g.sides )
		end
	end
	doingRoll = false
end

-- Parse a dice expression into die groups + a flat modifier. Accepts a chain of
-- XdY terms and bare numbers joined with + / - (e.g. "2d6+1d6+7d12+6"); same-sided
-- dice merge, bare numbers fold into one modifier, dice can't be subtracted.
-- Returns groups, mod, totalDice -- or nil, errorKey.
local function ParseDiceSpec( spec )
	spec = spec:gsub( "%s+", "" )
	if spec == "" then return nil, "empty" end

	local groups       = {}   -- ordered { count, sides }
	local indexBySides = {}   -- sides -> position in groups (for merging)
	local mod          = 0
	local totalDice    = 0

	local pos   = 1
	local first = true
	while pos <= #spec do
		local s, e, sign, count, sides = spec:find( "^([+-]?)(%d*)[dD](%d+)", pos )
		if s then
			-- A dice term.
			if sign == "-"                then return nil, "minusdice" end
			if not first and sign == "" then return nil, "syntax"    end

			count = ( count == "" ) and 1 or tonumber( count )
			sides = tonumber( sides )
			if count < 1     then return nil, "count0"   end
			if sides < 2     then return nil, "sides"    end
			if sides > 13476 then return nil, "sidesmax" end

			totalDice = totalDice + count
			local gi = indexBySides[sides]
			if gi then
				groups[gi].count = groups[gi].count + count
			else
				table.insert( groups, { count = count, sides = sides } )
				indexBySides[sides] = #groups
			end
			pos = e + 1
		else
			-- A bare numeric modifier.
			local s2, e2, sign2, num = spec:find( "^([+-]?)(%d+)", pos )
			if not s2                     then return nil, "syntax" end
			if not first and sign2 == "" then return nil, "syntax" end

			num = tonumber( num )
			if sign2 == "-" then num = -num end
			mod = mod + num
			pos = e2 + 1
		end
		first = false
	end

	if totalDice == 0 then return nil, "nodice" end
	return groups, mod, totalDice
end

-- Public: roll from a format string (e.g. "2d6+1", "d20", "4D4-2").
function Me.Roll( dice )
	local function UIError( msg )
		UIErrorsFrame:AddMessage( msg, 1.0, 0.0, 0.0 )
	end

	if type( dice ) ~= "string" then
		return UIError( "Invalid dice format." )
	end

	local groups, mod, totalDice = ParseDiceSpec( dice )
	if not groups then
		local err = mod   -- on failure the 2nd return value is the error key
		if err == "minusdice" then
			return UIError( "Dice can't be subtracted -- use + to add another XdY." )
		elseif err == "count0" then
			return UIError( "You must have at least one die." )
		elseif err == "sides" then
			return UIError( "Must have at least two sides." )
		elseif err == "sidesmax" then
			return UIError( "Dice cannot have more than 13476 sides." )
		elseif err == "nodice" then
			return UIError( "You need at least one XdY dice term." )
		end
		return UIError( "Invalid dice format." )
	end

	if totalDice > 10 then
		return UIError( "You can only roll 10 dice at a time." )
	end

	if #groups == 1 then
		-- Single die type keeps the original path (matching-dice crits, min/max flourish).
		DoRoll( groups[1].count, groups[1].sides, mod )
	else
		DoCompoundRoll( groups, mod )
	end
end

-- Chat filters: hide the raw system roll lines (we reprint them) and the plain-text
-- <Emberhollow> broadcasts. The <Emberhollow> line exists only for players without the addon;
-- anyone running it gets the rich version, so we always suppress the plain line.
local function RollSystemFilter( self, event, msg, ... )
    if Me.IsSecret ( msg ) then return false end
	if msg:match( SYSTEM_ROLL_PATTERN ) then
		return true
	end
	return false
end

local function RollGroupFilter( self, event, msg, ... )
    if Me.IsSecret ( msg ) then return false end
	if msg:match( "^<Emberhollow> %S+ rolls" ) then
		return true
	end
	return false
end

-- Incoming CHAT_MSG_SYSTEM: pick out roll results.
local function OnSystemMessage( message )
    if Me.IsSecret( message ) then return false end
	local sender, roll, min, max = message:match( SYSTEM_ROLL_PATTERN )
	if sender then
		AddServerRoll( sender, tonumber( roll ), tonumber( min ), tonumber( max ) )
		return true
	end
end

-- Post-hook on RandomRoll: catch native /roll so it gets the rich treatment too
-- (but not the rolls we drive ourselves in Me.Roll).
local function OnRandomRoll( min, max )
	min = tonumber( min )
	max = tonumber( max )
	if not min or not max then return end
	min = floor( min )
	max = floor( max )
	if min < 0 or max < 0 or min > 1000000 or max > 1000000 or max < min then
		return
	end

	if not doingRoll then
		SendRollMessage( 1, min, max, 0, true )
	end
end

-- Addon-comm handler: another player announced a roll. (Called from Core.)
function Me.Dice_OnRollMessage( sender, count, min, max, mod, vanilla, _rollType )
	AddRollInfo( sender, count, min, max, mod, vanilla )
end

-- Addon-comm handler: another player announced a compound roll. (Called from Core.)
function Me.Dice_OnCompoundRollMessage( sender, spec, mod )
	AddCompoundRollInfo( sender, DeserializeGroups( spec ), mod or 0 )
end

function Me.Dice_Init()
	ChatFrame_AddMessageEventFilter( "CHAT_MSG_SYSTEM",       RollSystemFilter )
	ChatFrame_AddMessageEventFilter( "CHAT_MSG_PARTY",        RollGroupFilter )
	ChatFrame_AddMessageEventFilter( "CHAT_MSG_PARTY_LEADER", RollGroupFilter )
	ChatFrame_AddMessageEventFilter( "CHAT_MSG_RAID",         RollGroupFilter )
	ChatFrame_AddMessageEventFilter( "CHAT_MSG_RAID_LEADER",  RollGroupFilter )

	local f = CreateFrame( "Frame" )
	f:RegisterEvent( "CHAT_MSG_SYSTEM" )
	f:SetScript( "OnEvent", function( _, _, msg )
		OnSystemMessage( msg )
	end )

	hooksecurefunc( "RandomRoll", OnRandomRoll )
end
