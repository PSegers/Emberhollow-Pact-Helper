-- The Options menu (under AddOns) to set toggleable database values.

local _, Me = ...  -- shared addon table

local CHANNEL_OPTIONS = {
	{ key = "SAY",          label = "Say (/s)" },
	{ key = "EMOTE",        label = "Emote (/e)" },
	{ key = "YELL",         label = "Yell (/y)" },
	{ key = "PARTY",        label = "Party (/p)" },
	{ key = "RAID",         label = "Raid (/raid)" },
	{ key = "RAID_WARNING", label = "Raid Warning (/rw)" },
}

local function AddChannels( parentPanel, anchor )
    Me.db.channels = Me.db.channels or {}

    local section = parentPanel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	section:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -16)
	section:SetText("Typing Indicator Channels. If someone talks in these channels, you will see it:")

    local previous = section
	for i, opt in ipairs(CHANNEL_OPTIONS) do
		local cb = CreateFrame("CheckButton", nil, parentPanel, "InterfaceOptionsCheckButtonTemplate")
		if i == 1 then
			cb:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -8)
		else
			cb:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -4)
		end

		cb.Text:SetText(opt.label)

		-- Default to true if nil so false stays false
		local current = Me.db.channels[opt.key]
		if current == nil then
			current = true
			Me.db.channels[opt.key] = true
		end
		cb:SetChecked(current)

		cb:SetScript("OnClick", function(self)
			Me.db.channels[opt.key] = self:GetChecked() and true or false
		end)

		previous = cb
	end
end

function Me.InitOptions()
	local panel = CreateFrame("Frame")

	local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText("Emberhollow")

    -- Init the Channel Options
    AddChannels( panel, title )

	local category = Settings.RegisterCanvasLayoutCategory(panel, "Emberhollow")
	Settings.RegisterAddOnCategory(category)
	Me.settingsCategory = category
end
