-- Emberhollow -- Minimap button / launcher
--
-- A minimap button (+ addon-compartment entry) that opens the marker panel.
-- Provided by LibDataBroker-1.1 + LibDBIcon-1.0; the library owns placement and
-- the hide/show state (Me.db.minimap). Toggle with /ember minimap.

local _, Me = ...

local LDB       = LibStub and LibStub:GetLibrary( "LibDataBroker-1.1", true )
local LibDBIcon = LibStub and LibStub:GetLibrary( "LibDBIcon-1.0", true )

local OBJECT = "EmberhollowPactHelper"
local ICON = "Interface\\AddOns\\EmberhollowPactHelper\\EPHLogo.tga"

-- Hover tooltip, shared by the button and the compartment entry.
local function FillTooltip( tooltip )
	tooltip:AddLine( "Emberhollow" )
	tooltip:AddLine( "|cffffffffClick|r  Marker names", 0.9, 0.8, 0.5 )
end

-- Show/hide the minimap button, remembering the choice (/ember minimap).
function Me.Minimap_SetShown( show )
	Me.db.minimap.hide = not show
	if not LibDBIcon then return end
	if show then
		LibDBIcon:Show( OBJECT )
	else
		LibDBIcon:Hide( OBJECT )
	end
end

-- Build the data object and register the button + compartment entry.
function Me.Minimap_Init()
	Me.db.minimap = Me.db.minimap or {}

	if not LDB or not LibDBIcon then
		Me.Print( "|cffff0000Minimap button unavailable (LibDataBroker / LibDBIcon failed to load).|r" )
		return
	end

	local dataobject = LDB:NewDataObject( OBJECT, {
		type = "launcher",
		icon = ICON,
		OnClick = function( _, mouseButton )
			Me.LauncherClick( mouseButton )
		end,
		OnTooltipShow = FillTooltip,
	} )

	-- LibDBIcon owns Me.db.minimap and honours db.hide on register.
	LibDBIcon:Register( OBJECT, dataobject, Me.db.minimap )

	-- Blizzard's addon compartment (stock since 10.0; guard for older clients).
	if AddonCompartmentFrame and AddonCompartmentFrame.RegisterAddon then
		AddonCompartmentFrame:RegisterAddon( {
			text = "Emberhollow",
			icon = ICON,
			registerForAnyClick = true,
			func = function( ... )
				-- The mouse-button arg's position varies by client; sniff for it.
				local mouseButton = "LeftButton"
				for i = 1, select( "#", ... ) do
					local v = select( i, ... )
					if v == "LeftButton" or v == "RightButton" or v == "MiddleButton" then
						mouseButton = v
						break
					end
				end
				Me.LauncherClick( mouseButton )
			end,
			funcOnEnter = function( self )
				GameTooltip:SetOwner( self, "ANCHOR_LEFT" )
				FillTooltip( GameTooltip )
				GameTooltip:Show()
			end,
			funcOnLeave = function() GameTooltip:Hide() end,
		} )
	end
end
