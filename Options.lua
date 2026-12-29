local _, Me = ...  -- shared addon table

local menuAnchor -- reuse one frame instead of creating a new one every click

local trackedChannels = {
    { key = "SAY",          label = "Say" },
    { key = "EMOTE",        label = "Emote" },
    { key = "YELL",         label = "Yell" },
    { key = "PARTY",        label = "Party" },
    { key = "RAID",         label = "Raid" },
    { key = "RAID_WARNING", label = "Raid Warning" },
}

local typingTrackerRanges = {
    { key = 0, label = "Default (adaptive)" },
    { key = 1, label = "Say Range (25y)" },
    { key = 2, label = "Close Range (10y)" },
    { key = 3, label = "Target Only" },
}

local function GetBottomCenterAnchor(parent)
    if not menuAnchor then
        menuAnchor = CreateFrame("Frame", nil, UIParent)
        menuAnchor:SetSize(1, 1)
    end
    menuAnchor:ClearAllPoints()
    -- Center horizontally under the button, with a slight downward nudge
    menuAnchor:SetPoint("TOP", parent, "BOTTOM", 0, -2)
    return menuAnchor
end

local function AddTrackedChannelButtons(submenu)
    local function IsChannelEnabled(channelKey)
        local db = Me.db
        local channels = db and db.trackedChannels
        if channels and channels[channelKey] ~= nil then
            return channels[channelKey]
        end
        local defaults = Me.dbDefaults and Me.dbDefaults.trackedChannels
        -- It's important to reset this before you set the trackerValue, or names can get stuck
        Me.WhoIsTyping = {}
        return defaults and defaults[channelKey] or false
    end

    local function ToggleChannel(channelKey)
        Me.db = Me.db or {}
        Me.db.trackedChannels = Me.db.trackedChannels or {}
        Me.db.trackedChannels[channelKey] = not IsChannelEnabled(channelKey)
    end

    for _, entry in ipairs(trackedChannels) do
        submenu:CreateCheckbox(entry.label, IsChannelEnabled, ToggleChannel, entry.key)
    end
end


local function AddTrackerRanges(root)
    local function GetTrackerRange(value)
        local db = Me.db
        local trackerValue = db and db.typingTrackerRange
        if trackerValue == nil then
            trackerValue = (Me.dbDefaults and Me.dbDefaults.typingTrackerRange) or 0
        end
        -- It's important to reset this before you set the trackerValue, or names can get stuck
        Me.WhoIsTyping = {}
        return trackerValue == value
    end

    local function SetTrackerRange(value)
        Me.db = Me.db or {}
        Me.db.typingTrackerRange = value
    end

    for _, entry in ipairs(typingTrackerRanges) do
        root:CreateRadio(entry.label, GetTrackerRange, SetTrackerRange, entry.key)
    end
end

local function AddTrackerName(root)
    local function GetTrackerName()
        local db = Me.db
        local current = db and db.showTypingTrackerFullName
        if current == nil then
            current = (Me.dbDefaults and Me.dbDefaults.showTypingTrackerFullName) or false
        end
        -- It's important to reset this before you set the trackerValue, or names can get stuck
        Me.WhoIsTyping = {}
        return current
    end

    local function SetTrackerName()
        Me.db = Me.db or {}
        Me.db.showTypingTrackerFullName = not GetTrackerName()
    end

    root:CreateCheckbox("Show Full Name", GetTrackerName, SetTrackerName)
end

local function AddTrackerColour(root)
    local function GetTrackerColour()
        local db = Me.db
        local current = db and db.showTypingTrackerColours
        if current == nil then
            current = (Me.dbDefaults and Me.dbDefaults.showTypingTrackerColours) or false
        end
        -- It's important to reset this before you set the trackerValue, or names can get stuck
        Me.WhoIsTyping = {}
        return current
    end

    local function SetTrackerColour()
        Me.db = Me.db or {}
        Me.db.showTypingTrackerColours = not GetTrackerColour()
    end

    root:CreateCheckbox("Show Name Colour", GetTrackerColour, SetTrackerColour)
end


function Me.MyAddon_ShowMenu(anchorFrame)
    local proxyAnchor = GetBottomCenterAnchor(anchorFrame)

    MenuUtil.CreateContextMenu(proxyAnchor, function(owner, rootDescription)
        -- Typing Tracker Range
        rootDescription:CreateTitle("Tracker Range")
        AddTrackerRanges(rootDescription)
        rootDescription:CreateDivider()

        -- Typing Tracker Name
        rootDescription:CreateTitle("Tracker Name Appearance")
        AddTrackerName(rootDescription)
        AddTrackerColour(rootDescription)
        rootDescription:CreateDivider()

        -- Tracked Channels
        local submenu = rootDescription:CreateButton("Tracked Channels")
        AddTrackedChannelButtons(submenu)
    end)
end
