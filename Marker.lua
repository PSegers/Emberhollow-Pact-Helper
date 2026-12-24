-- Emberhollow -- Marker naming
--
-- Give the 8 raid target icons custom RP names (e.g. Skull = "The Cursed Altar"),
-- shared with the group over the "M" message and stored in saved vars. The panel
-- is the one place to view/edit them; anyone in the group may edit. Open with
-- /ember marker.

local _, Me = ...

-- Prefer WoW's localized marker names, falling back to English.
local FALLBACK_NAME = { "Star", "Circle", "Diamond", "Triangle", "Moon", "Square", "Cross", "Skull" }
local MARKER_NAME   = {}
for i = 1, 8 do
	MARKER_NAME[i] = _G["RAID_TARGET_" .. i] or FALLBACK_NAME[i]
end

local frame        -- the panel (EmberhollowMarkerFrame)
local rows         -- per-marker { icon, label, edit } widgets, [1..8]
local clearButton  -- the "Clear All" button

-- Geometry. Resizable window; the 8-row list needs the full default height.
local ROW_H          = 28
local TOP            = 38   -- y-offset of the first row from the top
local DEFAULT_WIDTH  = 300
local DEFAULT_HEIGHT = TOP + ROW_H * 8 + 44   -- rows + room for the Clear button
local MIN_WIDTH      = 260
local MIN_HEIGHT     = DEFAULT_HEIGHT

-- Save/restore the panel's size and position (Me.db.markerPanel).
local function SavePlacement()
	if not frame then return end
	local cfg = Me.db.markerPanel
	local point, _, relPoint, x, y = frame:GetPoint( 1 )
	cfg.point    = point
	cfg.relPoint = relPoint
	cfg.x        = x
	cfg.y        = y
	cfg.width    = frame:GetWidth()
	cfg.height   = frame:GetHeight()
end

local function RestorePlacement()
	if not frame then return end
	local cfg = Me.db.markerPanel

	frame:SetSize( cfg.width or DEFAULT_WIDTH, cfg.height or DEFAULT_HEIGHT )

	frame:ClearAllPoints()
	if cfg.point then
		frame:SetPoint( cfg.point, UIParent, cfg.relPoint or cfg.point, cfg.x or 0, cfg.y or 0 )
	else
		frame:SetPoint( "CENTER" )
	end
end

-- Store a row's trimmed name and broadcast it; no-op if unchanged.
local function CommitRow( i, edit )
	edit:ClearFocus()

	local text = ( edit:GetText() or "" ):gsub( "^%s+", "" ):gsub( "%s+$", "" )

	if ( Me.db.markerNames[i] or "" ) == text then return end

	Me.db.markerNames[i] = text
	Me.SendComm( "M", i, text )
end

-- Clear every name, broadcasting each clear. Runs after the popup is accepted.
local function ClearAllNames()
	for i = 1, 8 do
		Me.db.markerNames[i] = ""
		Me.SendComm( "M", i, "" )
	end
	if Me.Marker_Refresh then Me.Marker_Refresh() end
	Me.Print( "Cleared all marker names." )
end

-- Confirmation dialog for the Clear All button.
StaticPopupDialogs["EPH_MARKER_CLEAR"] = {
	text         = "Clear all marker names for you and your group?",
	button1      = YES,
	button2      = NO,
	OnAccept     = ClearAllNames,
	timeout      = 0,
	whileDead    = true,
	hideOnEscape = true,
	preferredIndex = 3,   -- avoids tainting Blizzard's UIParent popups
}

-- Sync edit boxes from saved vars, skipping any box the player is typing in.
function Me.Marker_Refresh()
	if not frame or not rows then return end

	for i = 1, 8 do
		local edit = rows[i].edit
		if not edit:HasFocus() then
			edit:SetText( Me.db.markerNames[i] or "" )
			edit:SetCursorPosition( 0 )
		end
	end
end

-- Show / hide the panel (/ember marker).
function Me.Marker_Toggle()
	if not frame then return end   -- init failed

	if frame:IsShown() then
		frame:Hide()
	else
		Me.Marker_Refresh()
		frame:Show()
	end
end

-- Incoming "M" message from a groupmate: store, and refresh if visible.
function Me.Marker_OnMessage( sender, index, name )
	if not Me.db then return end
	if not index or index < 1 or index > 8 then return end

	Me.db.markerNames[index] = name or ""
	if frame and frame:IsShown() then
		Me.Marker_Refresh()
	end
end

-- Build the panel and wire it up. Registered with Core's SafeInit.
function Me.Marker_Init()
	-- Core seeds these, but never assume.
	Me.db.markerNames = Me.db.markerNames or {}
	Me.db.markerPanel = Me.db.markerPanel or {}

	local f = CreateFrame( "Frame", "EmberhollowMarkerFrame", UIParent, "BackdropTemplate" )
	f:SetSize( DEFAULT_WIDTH, DEFAULT_HEIGHT )
	f:SetPoint( "CENTER" )
	f:SetFrameStrata( "HIGH" )
	f:SetToplevel( true )
	f:EnableMouse( true )
	f:SetMovable( true )
	f:SetResizable( true )
	f:SetClampedToScreen( true )
	if f.SetResizeBounds then
		f:SetResizeBounds( MIN_WIDTH, MIN_HEIGHT )
	elseif f.SetMinResize then
		f:SetMinResize( MIN_WIDTH, MIN_HEIGHT )
	end
	f:Hide()

	-- Shared parchment look + gold border.
	Me.StyleParchmentFrame( f )
	local tc = Me.TEXT_COLOR

	local title = f:CreateFontString( nil, "OVERLAY", "GameFontNormal" )
	title:SetPoint( "TOP", 0, -14 )
	title:SetText( "Marker Names" )
	title:SetTextColor( tc.r, tc.g, tc.b )

	local close = CreateFrame( "Button", nil, f, "UIPanelCloseButton" )
	close:SetPoint( "TOPRIGHT", -3, -3 )

	-- "Clear All" button (asks for confirmation first).
	clearButton = CreateFrame( "Button", nil, f, "UIPanelButtonTemplate" )
	clearButton:SetSize( 96, 22 )
	clearButton:SetPoint( "BOTTOM", 0, 12 )
	clearButton:SetText( "Clear All" )
	clearButton:SetScript( "OnClick", function() StaticPopup_Show( "EPH_MARKER_CLEAR" ) end )

	-- The eight rows: icon + localized name + an edit box for the RP name.
	rows = {}
	for i = 1, 8 do
		local row = CreateFrame( "Frame", nil, f )
		row:SetHeight( ROW_H )
		row:SetPoint( "TOPLEFT",  f, "TOPLEFT",  18, -TOP - ( i - 1 ) * ROW_H )
		row:SetPoint( "TOPRIGHT", f, "TOPRIGHT", -18, -TOP - ( i - 1 ) * ROW_H )

		local icon = row:CreateTexture( nil, "ARTWORK" )
		icon:SetSize( 20, 20 )
		icon:SetPoint( "LEFT", 0, 0 )
		icon:SetTexture( "Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. i )

		local label = row:CreateFontString( nil, "ARTWORK", "GameFontHighlightSmall" )
		label:SetPoint( "LEFT", icon, "RIGHT", 6, 0 )
		label:SetWidth( 54 )
		label:SetJustifyH( "LEFT" )
		label:SetText( MARKER_NAME[i] )
		label:SetTextColor( tc.r, tc.g, tc.b )

		local edit = CreateFrame( "EditBox", nil, row, "InputBoxTemplate" )
		edit:SetHeight( 20 )
		edit:SetPoint( "LEFT", label, "RIGHT", 8, 0 )
		edit:SetPoint( "RIGHT", row, "RIGHT", -6, 0 )   -- stretch with the window
		edit:SetAutoFocus( false )
		edit:SetMaxLetters( 50 )
		edit:SetScript( "OnEnterPressed",   function( self ) CommitRow( i, self ) end )
		edit:SetScript( "OnEditFocusLost",  function( self ) CommitRow( i, self ) end )
		edit:SetScript( "OnEscapePressed",  function( self ) self:ClearFocus() end )

		rows[i] = { icon = icon, label = label, edit = edit }
	end

	-- Drag anywhere to move; remember where it lands.
	f:RegisterForDrag( "LeftButton" )
	f:SetScript( "OnDragStart", f.StartMoving )
	f:SetScript( "OnDragStop", function( self )
		self:StopMovingOrSizing()
		SavePlacement()
	end )

	-- Resize grip in the bottom-right corner.
	local resize = CreateFrame( "Button", nil, f )
	resize:SetSize( 16, 16 )
	resize:SetPoint( "BOTTOMRIGHT", -5, 5 )
	resize:SetNormalTexture( "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up" )
	resize:SetPushedTexture( "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down" )
	resize:SetHighlightTexture( "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight" )
	resize:SetScript( "OnMouseDown", function() f:StartSizing( "BOTTOMRIGHT" ) end )
	resize:SetScript( "OnMouseUp", function()
		f:StopMovingOrSizing()
		SavePlacement()
	end )

	-- Sync boxes on show; save placement on hide.
	f:SetScript( "OnShow", Me.Marker_Refresh )
	f:HookScript( "OnHide", SavePlacement )

	frame = f
	RestorePlacement()
end
