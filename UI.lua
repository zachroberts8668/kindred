-- Kindred: the main window, styled after the classic dialog frames.

local _, ns = ...
local Names = ns.Names

local UI = {}
ns.UI = UI

-- Three looks. "modern" matches Forever's own Friends panel (SocialUIFrame;
-- templates and atlases from Gethe/wow-ui-source, branch "forever").
-- "classic" is the original dialog-box look. "daylight" is built from the
-- Daylight UI addon's own pieces (DaylightUI.API: window shell, fonts,
-- buttons, search box, colors) and is only offered while it's loaded.
local ICON = "Interface\\Icons\\INV_Misc_GroupNeedMore"
local METRICS = {
	classic = { w = 350, h = 500, friendH = 34, headerH = 20 },
	modern = { w = 360, h = 580, friendH = 60, headerH = 28 },
	daylight = { w = 360, h = 580, friendH = 58, headerH = 26 },
}
local STYLE = "classic"
local FRAME_W, FRAME_H = 350, 500
local FRIEND_H, HEADER_H = 34, 20
local dockX

local frame, list, scrollBar, summaryText, searchBox, sortButton
local buttons = {}
local friendRows, headerRows = {}, {}
local items = {}
local offset = 0
local selectedKey
local searchText = ""
local dockedTo -- Blizzard frame the window is docked beside, if any

local STATUS_ICONS = {
	online = "Interface\\FriendsFrame\\StatusIcon-Online",
	away = "Interface\\FriendsFrame\\StatusIcon-Away",
	busy = "Interface\\FriendsFrame\\StatusIcon-DnD",
	offline = "Interface\\FriendsFrame\\StatusIcon-Offline",
}

local MODERN_STATUS = {
	online = "friends-status-online",
	away = "friends-status-away",
	busy = "friends-status-busy",
	offline = "friends-status-offline",
	unknown = "friends-status-offline",
}

local function HasAtlas(name)
	return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end

-- The modern look needs Forever's social UI art and Blizzard's newer
-- templates; anything else falls back to classic.
function UI.ModernAvailable()
	return HasAtlas("friends-card-default") and HasAtlas("common-button-list-minus")
		and PortraitFrameMixin ~= nil
end

-- Daylight UI's public API, or nil when it isn't loaded.
local function DUI()
	return ns.Daylight and ns.Daylight.API and ns.Daylight.API() or nil
end

function UI.DaylightAvailable()
	local api = DUI()
	return api ~= nil and type(api.Skin) == "function" and type(api.Text) == "function"
		and type(api.Button) == "function" and type(api.Input) == "function" and type(api.Colors) == "function"
end

-- While Daylight UI is loaded the look comes from its own setting.
local function StyleSetting()
	if UI.DaylightAvailable() then return "daylightStyle" end
	return "style"
end

local function ResolveStyle()
	local want = ns.db.settings[StyleSetting()]
	if want == "daylight" and not UI.DaylightAvailable() then want = "modern" end
	if want == "modern" and not UI.ModernAvailable() then want = "classic" end
	if want ~= "modern" and want ~= "daylight" then want = "classic" end
	return want
end

-- Looks that can be picked right now, for /ff style.
function UI.Styles()
	local out = {}
	if UI.DaylightAvailable() then out[#out + 1] = "daylight" end
	if UI.ModernAvailable() then out[#out + 1] = "modern" end
	out[#out + 1] = "classic"
	return out
end

-- Daylight UI's text colors ({ r, g, b } by role), with fallbacks.
local INK_FALLBACK = {
	TITLE = { 1, 0.82, 0 }, VALUE = { 1, 1, 1 }, TEXT = { 0.9, 0.9, 0.9 }, LABEL = { 0.8, 0.7, 0.55 },
	OFF = { 0.5, 0.5, 0.5 }, GOOD = { 0.3, 0.85, 0.4 }, WARN = { 1, 0.7, 0.2 }, BAD = { 0.95, 0.3, 0.3 },
}
local function Ink(role)
	local api = DUI()
	if api then
		local ok, colors = pcall(api.Colors)
		local c = ok and type(colors) == "table" and colors[role]
		if c then return c[1], c[2], c[3] end
	end
	local c = INK_FALLBACK[role] or INK_FALLBACK.TEXT
	return c[1], c[2], c[3]
end

local function Accent()
	local api = DUI()
	if api and type(api.Accent) == "function" then
		local ok, r, g, b = pcall(api.Accent)
		if ok and r then return r, g, b end
	end
	return 1, 0.82, 0
end

local function Hex(r, g, b)
	return string.format("|cff%02x%02x%02x", r * 255, g * 255, b * 255)
end

-- A font string in the player's Daylight UI font and size.
local function DText(parent, size, justify)
	local fs = DUI().Text(parent, size, justify or "LEFT")
	fs:SetWordWrap(false)
	return fs
end

local function Font(name, fallback)
	return _G[name] and name or fallback
end

local SORTS = { "status", "name", "level", "zone" }
local SORT_LABELS = { status = "Status", name = "Name", level = "Level", zone = "Zone" }

---------------------------------------------------------------------------
-- Formatting helpers
---------------------------------------------------------------------------

local function ClassColor(classFile)
	if not classFile then return nil end
	-- Daylight UI softens class colors; match it in its look.
	local api = STYLE == "daylight" and DUI()
	if api and type(api.ClassColor) == "function" then
		local ok, r, g, b = pcall(api.ClassColor, classFile)
		if ok and r then return r, g, b end
	end
	if C_ClassColor and C_ClassColor.GetClassColor then
		local c = C_ClassColor.GetClassColor(classFile)
		if c then return c.r, c.g, c.b end
	end
	local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
	if c then return c.r, c.g, c.b end
end

local function ClassName(classFile)
	if not classFile then return nil end
	return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[classFile]) or classFile
end

local function Ago(t)
	if not t then return nil end
	local d = time() - t
	if d < 120 then return "just now" end
	if d < 3600 then return math.floor(d / 60) .. " min ago" end
	if d < 86400 then
		local h = math.floor(d / 3600)
		return h .. (h == 1 and " hour ago" or " hours ago")
	end
	local days = math.floor(d / 86400)
	return days .. (days == 1 and " day ago" or " days ago")
end

-- Returns status ("online"/"away"/"busy"/"offline"/"unknown"), info line.
local function Describe(key, f)
	local s = ns.Presence.Get(key)
	local seen = f.lastSeen

	if s and s.online then
		local status = s.dnd and "busy" or (s.afk and "away" or "online")
		local parts = {}
		local level = s.level or (seen and seen.level)
		local class = s.class or (seen and seen.class)
		if level then table.insert(parts, "Level " .. level) end
		if class then table.insert(parts, ClassName(class)) end
		local who = table.concat(parts, " ")
		local zone = type(s.zone) == "string" and s.zone or nil
		local where
		if s.mutual == false and not s.bnet then
			where = "hasn't added you"
		elseif s.unreachable then
			where = "in an instance?" .. (zone and (" (last: " .. zone .. ")") or "")
		elseif zone then
			where = zone
		elseif s.addon == false and not s.bnet then
			where = "no addon"
		end
		local line
		if who ~= "" and where then
			line = who .. " - " .. where
		else
			line = (who ~= "" and who) or ("Online" .. (where and (" - " .. where) or ""))
		end
		return status, line
	end

	if s and s.online == false then
		local line = "Offline"
		if seen and seen.time then
			line = line .. " - seen " .. Ago(seen.time)
			if seen.zone then line = line .. " in " .. seen.zone end
		end
		return "offline", line
	end

	local line = "Checking..."
	if seen and seen.time then
		line = "Last seen " .. Ago(seen.time) .. (seen.zone and (" in " .. seen.zone) or "")
	end
	return "unknown", line
end

---------------------------------------------------------------------------
-- Dialogs
---------------------------------------------------------------------------

local function EditBoxOf(dialog)
	if dialog.GetEditBox then return dialog:GetEditBox() end
	return dialog.editBox or dialog.EditBox
end

-- Blizzard passes (editBox, data) to EditBoxOnEnterPressed.
local function EnterAccepts(editBox, data)
	local dialog = editBox:GetParent()
	local info = StaticPopupDialogs[dialog.which]
	if info and info.OnAccept then info.OnAccept(dialog, data ~= nil and data or dialog.data) end
	dialog:Hide()
end

local EscapeHides = StaticPopup_StandardEditBoxOnEscapePressed or function(editBox)
	editBox:GetParent():Hide()
end

local function EditPopup(t)
	t.button1 = t.button1 or ACCEPT or "Accept"
	t.button2 = t.button2 or CANCEL or "Cancel"
	t.hasEditBox = true
	t.EditBoxOnEnterPressed = EnterAccepts
	t.EditBoxOnEscapePressed = EscapeHides
	t.timeout, t.whileDead, t.hideOnEscape, t.preferredIndex = 0, true, true, 3
	return t
end

StaticPopupDialogs.KINDREDFOREVER_ADD = EditPopup({
	text = "Enter your friend's first and last name:",
	maxLetters = 32,
	OnShow = function(self)
		local eb = EditBoxOf(self)
		eb:SetText("")
		eb:SetFocus()
	end,
	OnAccept = function(self, group)
		ns.AddFriend(EditBoxOf(self):GetText(), group)
	end,
})

StaticPopupDialogs.KINDREDFOREVER_NOTE = EditPopup({
	text = "Set a note for %s:",
	maxLetters = 120,
	OnShow = function(self, key)
		local f = ns.GetFriend(key)
		local eb = EditBoxOf(self)
		eb:SetText(f and f.note or "")
		eb:SetFocus()
		eb:HighlightText()
	end,
	OnAccept = function(self, key)
		ns.SetNote(key, EditBoxOf(self):GetText())
	end,
})

-- data = friend key to move into the new group (optional)
StaticPopupDialogs.KINDREDFOREVER_NEW_GROUP = EditPopup({
	text = "Name of the new group:",
	maxLetters = 24,
	OnShow = function(self)
		local eb = EditBoxOf(self)
		eb:SetText("")
		eb:SetFocus()
	end,
	OnAccept = function(self, key)
		local name = ns.CreateGroup(EditBoxOf(self):GetText())
		if name and key then ns.MoveFriend(key, name) end
	end,
})

StaticPopupDialogs.KINDREDFOREVER_RENAME_GROUP = EditPopup({
	text = "Rename group %s:",
	maxLetters = 24,
	OnShow = function(self, group)
		local eb = EditBoxOf(self)
		eb:SetText(group or "")
		eb:SetFocus()
		eb:HighlightText()
	end,
	OnAccept = function(self, group)
		ns.RenameGroup(group, EditBoxOf(self):GetText())
	end,
})

StaticPopupDialogs.KINDREDFOREVER_REMOVE = {
	text = "Remove %s from your Kindred list?",
	button1 = YES or "Yes",
	button2 = NO or "No",
	OnAccept = function(_, key)
		if key == selectedKey then selectedKey = nil end
		ns.RemoveFriend(key)
	end,
	timeout = 0, whileDead = true, hideOnEscape = true, showAlert = true, preferredIndex = 3,
}

StaticPopupDialogs.KINDREDFOREVER_DELETE_GROUP = {
	text = "Delete the group %s? Its friends move to the first group.",
	button1 = YES or "Yes",
	button2 = NO or "No",
	OnAccept = function(_, group) ns.DeleteGroup(group) end,
	timeout = 0, whileDead = true, hideOnEscape = true, showAlert = true, preferredIndex = 3,
}

local function DisplayOf(key)
	local f = ns.GetFriend(key)
	return f and Names.Display(f.first, f.last) or "?"
end

function UI.PromptAdd(group)
	StaticPopup_Show("KINDREDFOREVER_ADD", nil, nil, group)
end

function UI.PromptNote(key)
	StaticPopup_Show("KINDREDFOREVER_NOTE", DisplayOf(key), nil, key)
end

function UI.PromptRemove(key)
	StaticPopup_Show("KINDREDFOREVER_REMOVE", DisplayOf(key), nil, key)
end

function UI.PromptNewGroup(moveKey)
	StaticPopup_Show("KINDREDFOREVER_NEW_GROUP", nil, nil, moveKey)
end

---------------------------------------------------------------------------
-- Context menus
---------------------------------------------------------------------------

local function FriendMenu(owner, key)
	if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
	local f = ns.GetFriend(key)
	if not f then return end
	MenuUtil.CreateContextMenu(owner, function(_, root)
		root:CreateTitle(Names.Display(f.first, f.last))
		root:CreateButton(WHISPER or "Whisper", function() ns.Whisper(key) end)
		root:CreateButton(INVITE or "Invite", function() ns.Invite(key) end)
		if ns.Social.CanWho() then
			root:CreateButton("Who (look up zone)", function() ns.Social.Who(key) end)
		end
		if ns.Mail and ns.Mail.IsOpen() then
			root:CreateButton("Send Mail", function() ns.Mail.SendTo(key) end)
		end
		if ns.Social.TitleFriendsEnabled() then
			root:CreateButton("Send Title Friend Request", function() ns.Social.SendTitleFriendRequest(key) end)
		end
		root:CreateDivider()
		root:CreateButton("Set Note", function() UI.PromptNote(key) end)
		local move = root:CreateButton("Move to Group")
		for _, g in ipairs(ns.db.groups) do
			move:CreateRadio(g,
				function() return f.group == g end,
				function() ns.MoveFriend(key, g) end)
		end
		move:CreateDivider()
		move:CreateButton("New Group...", function() UI.PromptNewGroup(key) end)
		root:CreateCheckbox("Online Alerts",
			function() return not f.muted end,
			function() ns.ToggleFriendAlerts(key) end)
		root:CreateDivider()
		root:CreateButton("|cffff3030Remove Friend|r", function() UI.PromptRemove(key) end)
	end)
end

local function GroupMenu(owner, group)
	if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
	MenuUtil.CreateContextMenu(owner, function(_, root)
		root:CreateTitle(group)
		root:CreateButton("Add Friend to Group", function() UI.PromptAdd(group) end)
		root:CreateButton("New Group...", function() UI.PromptNewGroup() end)
		root:CreateButton("Rename Group", function()
			StaticPopup_Show("KINDREDFOREVER_RENAME_GROUP", group, nil, group)
		end)
		root:CreateButton("Move Up", function() ns.MoveGroup(group, -1) end)
		root:CreateButton("Move Down", function() ns.MoveGroup(group, 1) end)
		if #ns.db.groups > 1 then
			root:CreateDivider()
			root:CreateButton("|cffff3030Delete Group|r", function()
				StaticPopup_Show("KINDREDFOREVER_DELETE_GROUP", group, nil, group)
			end)
		end
	end)
end

local function Setting(root, label, field, onChange)
	root:CreateCheckbox(label,
		function() return ns.db.settings[field] end,
		function()
			ns.db.settings[field] = not ns.db.settings[field]
			if onChange then onChange() end
			ns.RequestRefresh()
		end)
end

local function OptionsMenu(owner)
	if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
	MenuUtil.CreateContextMenu(owner, function(_, root)
		root:CreateTitle("Kindred")
		Setting(root, "Hide offline friends", "hideOffline")
		root:CreateDivider()
		root:CreateTitle("Alerts")
		Setting(root, "Online / offline alerts", "alerts")
		Setting(root, "Play a sound", "alertSound")
		Setting(root, "Level-up alerts", "levelAlerts")
		Setting(root, "Ask to add back people who add me", "addBackPrompt")
		root:CreateDivider()
		root:CreateTitle("Map")
		Setting(root, "Share my map position with my list", "shareMapPosition")
		Setting(root, "Show friends on the world map", "showMapPins")
		root:CreateDivider()
		root:CreateTitle("Blizzard UI")
		Setting(root, "Kindred tab on the Friends panel", "friendsTab", function()
			if ns.FriendsPanel then ns.FriendsPanel.Refresh() end
		end)
		Setting(root, "Complete friend names in mail", "mailAutocomplete", function()
			if ns.Mail then ns.Mail.Refresh() end
		end)
		root:CreateDivider()
		root:CreateTitle("Window style")
		if UI.DaylightAvailable() then
			root:CreateRadio("Daylight UI",
				function() return STYLE == "daylight" end,
				function() UI.SetStyle("daylight") end)
		end
		local modernOk = UI.ModernAvailable()
		local modern = root:CreateRadio("Modern" .. (modernOk and "" or " (not available)"),
			function() return STYLE == "modern" end,
			function() UI.SetStyle("modern") end)
		if not modernOk and modern.SetEnabled then modern:SetEnabled(false) end
		root:CreateRadio("Classic",
			function() return STYLE == "classic" end,
			function() UI.SetStyle("classic") end)
		root:CreateDivider()
		root:CreateCheckbox("Minimap button",
			function() return not ns.db.settings.minimap.hide end,
			function()
				ns.db.settings.minimap.hide = not ns.db.settings.minimap.hide
				ns.Minimap.Refresh()
			end)
	end)
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

local function ShowFriendTooltip(row)
	local key = row.key
	local f = ns.GetFriend(key)
	if not f then return end
	local s = ns.Presence.Get(key)
	local seen = f.lastSeen
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	local r, g, b = ClassColor((s and s.class) or (seen and seen.class))
	GameTooltip:AddLine(Names.Display(f.first, f.last), r or 1, g or 0.82, b or 0)
	local _, line = Describe(key, f)
	GameTooltip:AddLine(line, 1, 1, 1, true)
	if s and s.bnet then
		GameTooltip:AddLine("Title Friend - status from Battle.net.", 0.6, 0.6, 0.6, true)
	elseif s and s.online and s.addon == false then
		GameTooltip:AddLine("They don't run Kindred, so their zone is unknown. Right-click > Who to look it up.", 0.6, 0.6, 0.6, true)
	elseif s and s.mutual == false then
		GameTooltip:AddLine("Online, but they haven't added you, so their zone stays private.", 0.6, 0.6, 0.6, true)
	elseif s and s.unreachable then
		GameTooltip:AddLine("They run the addon but aren't answering - usually a dungeon or raid.", 0.6, 0.6, 0.6, true)
	end
	if f.note ~= "" then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Note: |cffffffff" .. f.note .. "|r", 1, 0.82, 0, true)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Group: " .. f.group .. (f.muted and " (alerts off)" or ""), 0.6, 0.6, 0.6)
	GameTooltip:AddLine("Double-click to whisper, right-click for options", 0.5, 0.5, 0.5)
	GameTooltip:Show()
end

local function FriendRowScripts(row)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:SetScript("OnClick", function(self, button)
		if button == "RightButton" then
			selectedKey = self.key
			UI.Refresh()
			FriendMenu(self, self.key)
		else
			selectedKey = (selectedKey == self.key) and nil or self.key
			UI.Refresh()
		end
	end)
	row:SetScript("OnDoubleClick", function(self) ns.Whisper(self.key) end)
	row:SetScript("OnEnter", ShowFriendTooltip)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function HeaderRowScripts(row)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:SetScript("OnClick", function(self, button)
		if button == "RightButton" then
			GroupMenu(self, self.group)
		else
			ns.db.collapsed[self.group] = not ns.db.collapsed[self.group] or nil
			UI.Refresh()
		end
	end)
end

local function Text(parent, font, justify)
	local fs = parent:CreateFontString(nil, "ARTWORK", font)
	fs:SetJustifyH(justify or "LEFT")
	fs:SetWordWrap(false)
	return fs
end

local function CreateClassicFriendRow()
	local row = CreateFrame("Button", nil, list)
	row:SetHeight(FRIEND_H)

	row.selected = row:CreateTexture(nil, "BACKGROUND")
	row.selected:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
	row.selected:SetBlendMode("ADD")
	row.selected:SetAllPoints()
	row.selected:SetVertexColor(1, 0.82, 0, 0.6)
	row.selected:Hide()

	row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(16, 16)
	row.icon:SetPoint("TOPLEFT", 8, -4)

	row.name = Text(row, "GameFontNormal")
	row.name:SetPoint("TOPLEFT", 28, -4)
	row.name:SetPoint("RIGHT", -24, 0)

	row.info = Text(row, "GameFontHighlightSmall")
	row.info:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
	row.info:SetPoint("RIGHT", -8, 0)

	row.note = row:CreateTexture(nil, "ARTWORK")
	row.note:SetSize(14, 14)
	row.note:SetPoint("TOPRIGHT", -6, -4)
	row.note:SetTexture("Interface\\Buttons\\UI-GuildButton-PublicNote-Up")

	FriendRowScripts(row)
	return row
end

-- A card like FriendsListSocialCardTemplate: name, then level/class,
-- then location, with the presence dot in the top-left corner.
local function CreateModernFriendRow()
	local row = CreateFrame("Button", nil, list)
	row:SetHeight(FRIEND_H - 4)

	local bg = row:CreateTexture(nil, "BACKGROUND")
	bg:SetAtlas("friends-card-default")
	bg:SetAllPoints()

	row.selected = row:CreateTexture(nil, "BORDER")
	row.selected:SetAtlas("friends-card-selected")
	row.selected:SetBlendMode("ADD")
	row.selected:SetAllPoints()
	row.selected:Hide()

	local hl = row:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAtlas("friends-card-selected")
	hl:SetBlendMode("ADD")
	hl:SetAlpha(0.5)
	hl:SetAllPoints()

	row.icon = row:CreateTexture(nil, "OVERLAY")
	row.icon:SetSize(12, 12)
	row.icon:SetPoint("TOPLEFT", 3, -4)

	row.name = Text(row, Font("UserScaledFontHeader", "GameFontNormalLarge"))
	row.name:SetPoint("TOPLEFT", 14, -6)
	row.name:SetPoint("RIGHT", -28, 0)

	row.info = Text(row, Font("UserScaledFontBody", "GameFontHighlight"))
	row.info:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 1, -3)
	row.info:SetPoint("RIGHT", -10, 0)

	row.where = Text(row, Font("UserScaledFontBody", "GameFontHighlight"))
	row.where:SetPoint("TOPLEFT", row.info, "BOTTOMLEFT", 0, -3)
	row.where:SetPoint("RIGHT", -10, 0)
	row.where:SetTextColor(0.6, 0.6, 0.6)

	row.note = row:CreateTexture(nil, "ARTWORK")
	row.note:SetSize(16, 16)
	row.note:SetPoint("TOPRIGHT", -8, -6)
	row.note:SetTexture("Interface\\Buttons\\UI-GuildButton-PublicNote-Up")

	FriendRowScripts(row)
	return row
end

-- Daylight UI card: a faint panel, accent wash and edge when selected, a
-- round presence dot, and text in the player's Daylight font.
local function CreateDaylightFriendRow()
	local row = CreateFrame("Button", nil, list)
	row:SetHeight(FRIEND_H - 4)

	local bg = row:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(1, 1, 1, 0.035)

	local ar, ag, ab = Accent()
	row.selected = row:CreateTexture(nil, "BORDER")
	row.selected:SetAllPoints()
	row.selected:SetColorTexture(ar, ag, ab, 0.14)
	row.selected:Hide()
	row.edge = row:CreateTexture(nil, "ARTWORK")
	row.edge:SetPoint("TOPLEFT")
	row.edge:SetPoint("BOTTOMLEFT")
	row.edge:SetWidth(2)
	row.edge:SetColorTexture(ar, ag, ab, 1)
	row.edge:Hide()

	local hl = row:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.05)

	row.icon = row:CreateTexture(nil, "OVERLAY")
	row.icon:SetSize(8, 8)
	row.icon:SetPoint("TOPLEFT", 10, -12)
	row.icon:SetTexture("Interface\\Buttons\\WHITE8X8")
	local mask = row:CreateMaskTexture()
	mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetAllPoints(row.icon)
	row.icon:AddMaskTexture(mask)
	row.daylightDot = true

	row.name = DText(row, "body")
	row.name:SetPoint("TOPLEFT", 26, -8)
	row.name:SetPoint("RIGHT", -28, 0)

	row.info = DText(row, "small")
	row.info:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -4)
	row.info:SetPoint("RIGHT", -10, 0)

	row.where = DText(row, "small")
	row.where:SetPoint("TOPLEFT", row.info, "BOTTOMLEFT", 0, -3)
	row.where:SetPoint("RIGHT", -10, 0)

	row.note = row:CreateTexture(nil, "ARTWORK")
	row.note:SetSize(14, 14)
	row.note:SetPoint("TOPRIGHT", -8, -8)
	row.note:SetTexture("Interface\\Buttons\\UI-GuildButton-PublicNote-Up")
	row.note:SetDesaturated(true)
	row.note:SetVertexColor(Ink("LABEL"))

	FriendRowScripts(row)
	return row
end

local function CreateFriendRow()
	if STYLE == "daylight" then return CreateDaylightFriendRow() end
	if STYLE == "modern" then return CreateModernFriendRow() end
	return CreateClassicFriendRow()
end

-- Daylight UI group header: label and count, a +/- on the right, a hairline.
local function CreateDaylightHeaderRow()
	local row = CreateFrame("Button", nil, list)
	row:SetHeight(HEADER_H - 2)
	local hl = row:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.04)

	row.toggleText = DText(row, "body", "RIGHT")
	row.toggleText:SetPoint("RIGHT", -8, 0)
	row.toggleText:SetTextColor(Ink("LABEL"))

	row.text = DText(row, "small")
	row.text:SetPoint("LEFT", 6, 0)
	row.text:SetPoint("RIGHT", row.toggleText, "LEFT", -4, 0)

	row.line = row:CreateTexture(nil, "BACKGROUND")
	local lr, lg, lb = Ink("LABEL")
	row.line:SetColorTexture(lr, lg, lb, 0.2)
	row.line:SetPoint("BOTTOMLEFT", 4, 0)
	row.line:SetPoint("BOTTOMRIGHT", -4, 0)
	row.line:SetHeight(1)

	HeaderRowScripts(row)
	return row
end

local function CreateClassicHeaderRow()
	local row = CreateFrame("Button", nil, list)
	row:SetHeight(HEADER_H)
	row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

	row.toggle = row:CreateTexture(nil, "ARTWORK")
	row.toggle:SetSize(14, 14)
	row.toggle:SetPoint("LEFT", 6, 0)

	row.text = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	row.text:SetPoint("LEFT", row.toggle, "RIGHT", 6, 0)
	row.text:SetPoint("RIGHT", -8, 0)
	row.text:SetJustifyH("LEFT")

	row.line = row:CreateTexture(nil, "BACKGROUND")
	row.line:SetColorTexture(1, 0.82, 0, 0.15)
	row.line:SetPoint("BOTTOMLEFT", 4, 0)
	row.line:SetPoint("BOTTOMRIGHT", -4, 0)
	row.line:SetHeight(1)

	HeaderRowScripts(row)
	return row
end

-- Like ListHeaderVisualTemplate: a bar with the +/- button on the right.
local function CreateModernHeaderRow()
	local row = CreateFrame("Button", nil, list)
	row:SetHeight(HEADER_H - 4)

	local bg = row:CreateTexture(nil, "BACKGROUND")
	bg:SetAtlas("common-button-list-collapseExpand")
	bg:SetAllPoints()
	local hl = row:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAtlas("common-button-list-collapseExpand")
	hl:SetBlendMode("ADD")
	hl:SetAlpha(0.4)
	hl:SetAllPoints()

	row.toggle = row:CreateTexture(nil, "ARTWORK")
	row.toggle:SetPoint("RIGHT", -8, 0)

	row.text = row:CreateFontString(nil, "ARTWORK", Font("Game15Font_Shadow", "GameFontNormal"))
	row.text:SetPoint("LEFT", 8, 0)
	row.text:SetPoint("RIGHT", row.toggle, "LEFT", -4, 0)
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)
	row.text:SetTextColor(1, 0.82, 0)

	HeaderRowScripts(row)
	return row
end

local function CreateHeaderRow()
	if STYLE == "daylight" then return CreateDaylightHeaderRow() end
	if STYLE == "modern" then return CreateModernHeaderRow() end
	return CreateClassicHeaderRow()
end

-- Card text: (level/class line, location line) for the modern look.
local function CardLines(key, f, status)
	local s = ns.Presence.Get(key)
	local seen = f.lastSeen
	local _, line = Describe(key, f)
	if status == "offline" then
		local where = ""
		if seen and seen.time then
			where = "Seen " .. Ago(seen.time) .. (seen.zone and (" in " .. seen.zone) or "")
		end
		return "Offline", where
	elseif status == "unknown" then
		return "Checking...", (line ~= "Checking..." and line or "")
	end
	local level = (s and s.level) or (seen and seen.level)
	local class = (s and s.class) or (seen and seen.class)
	local parts = {}
	if level then table.insert(parts, "|cffffffffLvl " .. level .. "|r") end
	if class then
		local r, g, b = ClassColor(class)
		local hex = r and string.format("|cff%02x%02x%02x", r * 255, g * 255, b * 255) or "|cffffffff"
		table.insert(parts, hex .. ClassName(class) .. "|r")
	end
	local top = #parts > 0 and table.concat(parts, "  ") or "Online"
	-- Describe's line is "who - where"; keep just the where part.
	local where = line:match(" %- (.+)$") or (#parts == 0 and line:gsub("^Online ?%-? ?", "") or "")
	return top, where
end

---------------------------------------------------------------------------
-- List building
---------------------------------------------------------------------------

local STATUS_ORDER = { online = 1, away = 1, busy = 1, unknown = 2, offline = 3 }

local function Matches(e)
	if searchText == "" then return true end
	local f = e.f
	local hay = Names.Lower(Names.Display(f.first, f.last) .. " " .. f.note .. " " .. e.line)
	return hay:find(searchText, 1, true) ~= nil
end

local COMPARE = {
	status = function(a, b)
		local oa, ob = STATUS_ORDER[a.status], STATUS_ORDER[b.status]
		if oa ~= ob then return oa < ob end
		return a.sortName < b.sortName
	end,
	name = function(a, b) return a.sortName < b.sortName end,
	level = function(a, b)
		if a.level ~= b.level then return a.level > b.level end
		return a.sortName < b.sortName
	end,
	zone = function(a, b)
		if a.zone ~= b.zone then
			if a.zone == "" then return false end
			if b.zone == "" then return true end
			return a.zone < b.zone
		end
		return a.sortName < b.sortName
	end,
}

local function BuildItems()
	wipe(items)
	local byGroup = {}
	for _, g in ipairs(ns.db.groups) do byGroup[g] = {} end
	for key, f in pairs(ns.db.friends) do
		if not ns.IsMyKey(key) then
			local status, line = Describe(key, f)
			local s = ns.Presence.Get(key)
			local online = STATUS_ORDER[status] == 1
			local zone = online and s and type(s.zone) == "string" and Names.Lower(s.zone) or ""
			local level = (s and s.level) or (f.lastSeen and f.lastSeen.level) or 0
			local bucket = byGroup[f.group] or byGroup[ns.db.groups[1]]
			table.insert(bucket, { key = key, f = f, status = status, line = line,
				sortName = Names.Lower(Names.Display(f.first, f.last)), zone = zone, level = level })
		end
	end
	local hideOffline = ns.db.settings.hideOffline
	local compare = COMPARE[ns.db.settings.sortBy] or COMPARE.status
	local searching = searchText ~= ""
	for _, g in ipairs(ns.db.groups) do
		local entries = byGroup[g]
		table.sort(entries, compare)
		local online, shown = 0, {}
		for _, e in ipairs(entries) do
			if STATUS_ORDER[e.status] == 1 then online = online + 1 end
			if Matches(e) and not (hideOffline and e.status == "offline") then
				table.insert(shown, e)
			end
		end
		if not searching or #shown > 0 then
			table.insert(items, { header = true, group = g, online = online, total = #entries })
			if searching or not ns.db.collapsed[g] then
				for _, e in ipairs(shown) do table.insert(items, e) end
			end
		end
	end
end

local function ListHeight()
	return list:GetHeight() - 8
end

-- Largest offset that still fills the list from the bottom.
local function MaxOffset()
	local h, avail = 0, ListHeight()
	for i = #items, 1, -1 do
		h = h + (items[i].header and HEADER_H or FRIEND_H)
		if h > avail then return i end
	end
	return 0
end

local function Layout()
	for _, r in ipairs(friendRows) do r:Hide() end
	for _, r in ipairs(headerRows) do r:Hide() end

	local maxOffset = MaxOffset()
	if offset > maxOffset then offset = maxOffset end
	if offset < 0 then offset = 0 end

	local y, avail = -4, ListHeight()
	local nf, nh = 0, 0
	-- Classic keeps its scroll bar inside the list box; the others hang it outside.
	local width = list:GetWidth() - (STYLE == "classic" and 26 or 4)
	for i = offset + 1, #items do
		local item = items[i]
		local h = item.header and HEADER_H or FRIEND_H
		if -y + h > avail + 4 then break end
		local row
		if item.header then
			nh = nh + 1
			row = headerRows[nh] or CreateHeaderRow()
			headerRows[nh] = row
			row.group = item.group
			local collapsed = ns.db.collapsed[item.group] and searchText == ""
			if STYLE == "daylight" then
				row.toggleText:SetText(collapsed and "+" or "-")
				local lr, lg, lb = Ink("LABEL")
				local vr, vg, vb = Ink("VALUE")
				local or_, og, ob = Ink("OFF")
				row.text:SetText(string.format("%s%s|r  %s%d|r%s/%d|r", Hex(lr, lg, lb), item.group,
					Hex(vr, vg, vb), item.online, Hex(or_, og, ob), item.total))
			elseif STYLE == "modern" then
				row.toggle:SetAtlas(collapsed and "common-button-list-plus" or "common-button-list-minus", true)
				row.text:SetText(string.format("%s %d/%d", item.group, item.online, item.total))
			else
				row.toggle:SetTexture(collapsed and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
				row.text:SetText(string.format("%s |cffaaaaaa(%d/%d)|r", item.group, item.online, item.total))
			end
		else
			nf = nf + 1
			row = friendRows[nf] or CreateFriendRow()
			friendRows[nf] = row
			local f, status = item.f, item.status
			row.key = item.key
			if STYLE == "daylight" then
				local role = status == "online" and "GOOD" or status == "away" and "WARN"
					or status == "busy" and "BAD" or "OFF"
				row.icon:SetVertexColor(Ink(role))
			elseif STYLE == "modern" then
				row.icon:SetAtlas(MODERN_STATUS[status] or MODERN_STATUS.offline)
			else
				row.icon:SetTexture(STATUS_ICONS[status] or STATUS_ICONS.offline)
			end
			row.icon:SetAlpha(status == "unknown" and 0.4 or 1)
			row.name:SetText(Names.Display(f.first, f.last))
			local s = ns.Presence.Get(item.key)
			if STYLE == "daylight" then
				local online = STATUS_ORDER[status] == 1
				if online then
					local r, g, b = ClassColor((s and s.class) or (f.lastSeen and f.lastSeen.class))
					if r then row.name:SetTextColor(r, g, b) else row.name:SetTextColor(Ink("VALUE")) end
				else
					row.name:SetTextColor(Ink("OFF"))
				end
				local top, where = CardLines(item.key, f, status)
				row.info:SetText(top)
				row.where:SetText(where)
				row.info:SetTextColor(Ink(online and "TEXT" or "OFF"))
				row.where:SetTextColor(Ink(online and "LABEL" or "OFF"))
			elseif STATUS_ORDER[status] == 1 then
				local r, g, b = ClassColor((s and s.class) or (f.lastSeen and f.lastSeen.class))
				row.name:SetTextColor(r or 1, g or 0.82, b or 0)
				row.info:SetTextColor(0.9, 0.9, 0.9)
			else
				row.name:SetTextColor(0.55, 0.55, 0.55)
				row.info:SetTextColor(0.45, 0.45, 0.45)
			end
			if STYLE == "daylight" then
				-- Colored and filled in above.
			elseif STYLE == "modern" then
				local top, where = CardLines(item.key, f, status)
				row.info:SetText(top)
				row.where:SetText(where)
				if STATUS_ORDER[status] == 1 then
					row.info:SetTextColor(1, 1, 1)
					row.where:SetTextColor(0.6, 0.6, 0.6)
				end
			else
				row.info:SetText(item.line)
			end
			row.note:SetShown(f.note ~= "")
			row.selected:SetShown(item.key == selectedKey)
			if row.edge then row.edge:SetShown(item.key == selectedKey) end
		end
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", list, "TOPLEFT", STYLE == "classic" and 4 or 2, y)
		row:SetWidth(width)
		row:Show()
		y = y - h
	end

	scrollBar:SetMinMaxValues(0, maxOffset)
	scrollBar.updating = true
	scrollBar:SetValue(offset)
	scrollBar.updating = false
	local scrollable = maxOffset > 0
	scrollBar:SetShown(scrollable)
	scrollBar.up:SetShown(scrollable and not scrollBar.noArrows)
	scrollBar.down:SetShown(scrollable and not scrollBar.noArrows)
	scrollBar.up:SetEnabled(offset > 0)
	scrollBar.down:SetEnabled(offset < maxOffset)

	-- Rows may now show a different friend: refresh an open row tooltip.
	local owner = GameTooltip:IsShown() and GameTooltip:GetOwner()
	for _, row in ipairs(friendRows) do
		if row == owner then
			if row:IsShown() and row:IsMouseOver() then ShowFriendTooltip(row) else GameTooltip:Hide() end
		end
	end
end

-- Daylight UI's buttons dim through their own SetOff.
local function SetButtonEnabled(b, on)
	on = on and true or false
	if b.SetOff then b.SetOff(not on) else b:SetEnabled(on) end
end

local function SetButtonText(b, text)
	if b.SetOff and b.text then b.text:SetText(text) else b:SetText(text) end
end

local function UpdateButtons()
	if not frame or not frame:IsShown() then return end
	local has = selectedKey ~= nil and ns.GetFriend(selectedKey) ~= nil
	if not has then selectedKey = nil end
	SetButtonEnabled(buttons.whisper, has)
	SetButtonEnabled(buttons.invite, has)
	SetButtonEnabled(buttons.remove, has)
	local okP, isPlayer = pcall(UnitIsPlayer, "target")
	SetButtonEnabled(buttons.target, okP and Names.IsSafeValue(isPlayer) and isPlayer or false)
end

function UI.Refresh()
	if not frame or not frame:IsShown() then return end
	BuildItems()
	Layout()
	UpdateButtons()
	local online, total = ns.CountFriends()
	if STYLE == "daylight" then
		summaryText:SetText(string.format("%s%d|r online of %d", Hex(Accent()), online, total))
	else
		summaryText:SetText(string.format("Online: |cffffffff%d|r / %d", online, total))
	end
	SetButtonText(sortButton, "Sort: " .. (SORT_LABELS[ns.db.settings.sortBy] or "Status"))
	if total == 0 then
		frame.empty:SetText("No friends yet.\nClick Add Friend, or target a player and click Add Target.")
		frame.empty:Show()
	elseif #items == 0 or (searchText ~= "" and #items == 0) then
		frame.empty:SetText("No friends match your search.")
		frame.empty:Show()
	else
		frame.empty:Hide()
	end
end

---------------------------------------------------------------------------
-- Frame construction
---------------------------------------------------------------------------

local function MakeButton(parent, text, width, onClick)
	if STYLE == "daylight" then
		local b = DUI().Button(parent, text, 24)
		b:SetWidth(width)
		b:SetScript("OnClick", onClick)
		return b
	end
	local modern = STYLE == "modern"
	local b = CreateFrame("Button", nil, parent, modern and "SharedButtonTemplate" or "UIPanelButtonTemplate")
	b:SetSize(width, modern and 24 or 22)
	b:SetText(text)
	b:SetScript("OnClick", onClick)
	return b
end

local function ArrowButton(parent, dir)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(18, 18)
	local base = "Interface\\Buttons\\UI-ScrollBar-Scroll" .. dir .. "Button-"
	b:SetNormalTexture(base .. "Up")
	b:SetPushedTexture(base .. "Down")
	b:SetDisabledTexture(base .. "Disabled")
	b:SetHighlightTexture(base .. "Highlight", "ADD")
	return b
end

local function SavePosition()
	local point, _, relPoint, x, y = frame:GetPoint()
	ns.db.settings.window = { point = point, relPoint = relPoint, x = x, y = y }
end

local function RestorePosition()
	frame:ClearAllPoints()
	local pos = ns.db.settings.window
	if pos and pos.point then
		frame:SetPoint(pos.point, UIParent, pos.relPoint, pos.x, pos.y)
	else
		frame:SetPoint("LEFT", UIParent, "LEFT", 60, 40)
	end
end

-- Close on Escape without joining UISpecialFrames: on Forever an addon frame
-- in that list taints the Group Finder bootstrap (see BetterFriendlist).
-- Keyboard propagation can't change in combat; there we just hide.
local function InstallEscape(f)
	f:EnableKeyboard(true)
	if not InCombatLockdown() then f:SetPropagateKeyboardInput(true) end
	f:SetScript("OnKeyDown", function(self, key)
		if key ~= "ESCAPE" then return end
		if InCombatLockdown() then
			self:Hide()
			return
		end
		self:SetPropagateKeyboardInput(false)
		self:Hide()
		C_Timer.After(0, function()
			if not InCombatLockdown() then self:SetPropagateKeyboardInput(true) end
		end)
	end)
	f:HookScript("OnShow", function(self)
		if not InCombatLockdown() then self:SetPropagateKeyboardInput(true) end
	end)
end

-- Copy box: addons can't write to the clipboard, so show the text in a
-- read-only edit box with everything selected; the player presses Ctrl+C.
local copyFrame, copyEdit, copyTitle

local function SelectAllCopy()
	copyEdit:SetFocus()
	copyEdit:HighlightText()
end

local function BuildCopyBox()
	copyFrame = CreateFrame("Frame", "KindredForeverCopyFrame", UIParent, "BackdropTemplate")
	copyFrame:SetSize(520, 340)
	copyFrame:SetPoint("CENTER")
	copyFrame:SetFrameStrata("DIALOG")
	copyFrame:SetToplevel(true)
	copyFrame:SetClampedToScreen(true)
	copyFrame:SetMovable(true)
	copyFrame:EnableMouse(true)
	copyFrame:RegisterForDrag("LeftButton")
	copyFrame:SetScript("OnDragStart", copyFrame.StartMoving)
	copyFrame:SetScript("OnDragStop", copyFrame.StopMovingOrSizing)
	copyFrame:SetBackdrop({
		bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
		edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true, tileSize = 32, edgeSize = 32,
		insets = { left = 11, right = 12, top = 12, bottom = 11 },
	})
	copyFrame:Hide()

	local header = copyFrame:CreateTexture(nil, "ARTWORK")
	header:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
	header:SetSize(300, 64)
	header:SetPoint("TOP", 0, 12)
	copyTitle = copyFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	copyTitle:SetPoint("TOP", header, "TOP", 0, -14)

	local close = CreateFrame("Button", nil, copyFrame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -6, -6)

	local hint = copyFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	hint:SetPoint("TOPLEFT", 22, -34)
	hint:SetText("Press |cffffd100Ctrl+C|r to copy, then paste it anywhere with Ctrl+V.")

	local inset = CreateFrame("Frame", nil, copyFrame, "BackdropTemplate")
	inset:SetPoint("TOPLEFT", 18, -52)
	inset:SetPoint("BOTTOMRIGHT", -18, 46)
	inset:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 16,
		insets = { left = 4, right = 4, top = 4, bottom = 4 },
	})
	inset:SetBackdropColor(0, 0, 0, 0.8)

	local scroll = CreateFrame("ScrollFrame", nil, inset, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 8, -8)
	scroll:SetPoint("BOTTOMRIGHT", -28, 8)

	copyEdit = CreateFrame("EditBox", nil, scroll)
	copyEdit:SetMultiLine(true)
	copyEdit:SetAutoFocus(false)
	copyEdit:SetFontObject(ChatFontNormal)
	copyEdit:SetWidth(440)
	copyEdit:SetScript("OnEscapePressed", function() copyFrame:Hide() end)
	-- Read-only: any edit puts the original text back.
	copyEdit:SetScript("OnTextChanged", function(self, userInput)
		if userInput and self.original and self:GetText() ~= self.original then
			self:SetText(self.original)
			self:HighlightText()
		end
	end)
	scroll:SetScrollChild(copyEdit)
	scroll:EnableMouse(true)
	scroll:SetScript("OnMouseDown", SelectAllCopy)

	local selectAll = MakeButton(copyFrame, "Select All", 100, SelectAllCopy)
	selectAll:SetPoint("BOTTOMLEFT", 20, 16)
	local done = MakeButton(copyFrame, "Close", 100, function() copyFrame:Hide() end)
	done:SetPoint("BOTTOMRIGHT", -20, 16)
end

function UI.ShowCopyBox(titleText, text)
	if not copyFrame then BuildCopyBox() end
	copyTitle:SetText(titleText or "Kindred")
	copyEdit.original = text or ""
	copyEdit:SetText(copyEdit.original)
	copyFrame:Show()
	copyFrame:Raise()
	C_Timer.After(0, SelectAllCopy)
end

-- Window shell: frame art, title and close button.
local function BuildClassicShell()
	frame = CreateFrame("Frame", "KindredForeverFrame", UIParent, "BackdropTemplate")
	frame:SetBackdrop({
		bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
		edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true, tileSize = 32, edgeSize = 32,
		insets = { left = 11, right = 12, top = 12, bottom = 11 },
	})

	-- Classic gold header plate.
	local header = frame:CreateTexture(nil, "ARTWORK")
	header:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
	header:SetSize(300, 64)
	header:SetPoint("TOP", 0, 12)
	local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOP", header, "TOP", 0, -14)
	title:SetText("Kindred")

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -6, -6)
end

-- Same frame template and fades as SocialUIFrame.
local function BuildModernShell()
	frame = CreateFrame("Frame", "KindredForeverFrame", UIParent, "PortraitFrameTemplate")
	if frame.SetTitle then frame:SetTitle("Kindred") end
	if frame.SetPortraitToAsset then
		frame:SetPortraitToAsset(ICON)
	elseif frame.PortraitContainer and frame.PortraitContainer.portrait then
		frame.PortraitContainer.portrait:SetTexture(ICON)
	end
	-- The template's close button calls HideUIPanel; we aren't a managed
	-- panel, and calling into the panel manager from addon code taints it.
	if frame.CloseButton then
		frame.CloseButton:SetScript("OnClick", function() frame:Hide() end)
	end

	local top = frame:CreateTexture(nil, "ARTWORK")
	top:SetAtlas("friends-frame-toptexbg", true)
	top:SetPoint("TOP", 0, -21)
	local bottom = frame:CreateTexture(nil, "ARTWORK")
	bottom:SetAtlas("friends-frame-bottomtexbg", true)
	bottom:SetPoint("BOTTOM", 0, 2)
end

-- Daylight UI's window shell: icon, title and its close X.
local function BuildDaylightShell()
	local api = DUI()
	frame = CreateFrame("Frame", "KindredForeverFrame", UIParent)
	frame:SetSize(FRAME_W, FRAME_H)
	api.Skin(frame, { window = true })
	-- The shell is laid out for the size it's given; redo it when docking
	-- changes the height.
	frame:HookScript("OnSizeChanged", function(self) pcall(api.Skin, self, { window = true }) end)

	local icon = frame:CreateTexture(nil, "ARTWORK")
	icon:SetSize(28, 28)
	icon:SetPoint("TOPLEFT", 14, -12)
	icon:SetTexture(ICON)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	local title = DText(frame, "title")
	title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, 1)
	title:SetText("Kindred")
	title:SetTextColor(Ink("TITLE"))
	frame.daylightTitle = title

	if type(api.Close) == "function" then
		local close = api.Close(frame, function() frame:Hide() end)
		close:SetPoint("TOPRIGHT", -10, -10)
	end
end

local function Divider(y, fromBottom)
	local d = frame:CreateTexture(nil, "BORDER")
	d:SetAtlas("perks-divider-short")
	d:SetHeight(3)
	if fromBottom then
		d:SetPoint("BOTTOMLEFT", 10, y)
		d:SetPoint("BOTTOMRIGHT", -10, y)
	else
		d:SetPoint("TOPLEFT", 10, y)
		d:SetPoint("TOPRIGHT", -10, y)
	end
end

-- The Friends panel's square menu button (SocialUIBattleNetMenuButtonTemplate).
local function MenuIconButton(onClick)
	local b = CreateFrame("Button", nil, frame)
	b:SetSize(30, 30)
	b:SetNormalAtlas("common-button-tertiary-square-normal")
	b:SetPushedAtlas("common-button-tertiary-square-pressed")
	b:SetHighlightAtlas("common-button-tertiary-square-normal", "ADD")
	local icon = b:CreateTexture(nil, "OVERLAY")
	icon:SetAtlas("friends-icon-menu", true)
	icon:SetPoint("CENTER")
	b:SetScript("OnClick", onClick)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Options")
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

local function OnSearchChanged(self)
	local text = self:GetText() or ""
	searchText = Names.Lower(text:gsub("^%s+", ""):gsub("%s+$", ""))
	offset = 0
	UI.Refresh()
end

local function BuildClassicSearch()
	searchBox = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
	searchBox:SetSize(190, 20)
	searchBox:SetPoint("TOPLEFT", 26, -56)
	searchBox:SetAutoFocus(false)
	searchBox:SetMaxLetters(40)
	local hint = searchBox:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	hint:SetPoint("LEFT", 2, 0)
	hint:SetText("Search names, notes, zones")
	searchBox:SetScript("OnTextChanged", function(self)
		hint:SetShown((self:GetText() or "") == "" and not self:HasFocus())
		OnSearchChanged(self)
	end)
	searchBox:SetScript("OnEditFocusGained", function() hint:Hide() end)
	searchBox:SetScript("OnEditFocusLost", function(self) hint:SetShown((self:GetText() or "") == "") end)
end

local function BuildModernSearch()
	searchBox = CreateFrame("EditBox", nil, frame, "SearchBoxTemplate")
	searchBox:SetSize(200, 20)
	searchBox:SetPoint("TOPLEFT", 22, -66)
	searchBox:SetAutoFocus(false)
	searchBox:SetMaxLetters(40)
	if searchBox.Instructions then searchBox.Instructions:SetText("Search names, notes, zones") end
	-- Hook, not replace: the template's own handler drives its hint and
	-- clear button.
	searchBox:HookScript("OnTextChanged", OnSearchChanged)
end

local function BuildDaylightSearch()
	searchBox = DUI().Input(frame, { search = true, hint = "Search names, notes, zones", maxLetters = 40,
		onChange = function() OnSearchChanged(searchBox) end })
	searchBox:SetPoint("TOPLEFT", 14, -60)
	searchBox:SetWidth(210)
end

local function BuildScrollBar(modern)
	scrollBar = CreateFrame("Slider", nil, list)
	scrollBar:SetOrientation("VERTICAL")
	scrollBar:SetValueStep(1)
	scrollBar:SetObeyStepOnDrag(true)
	scrollBar:SetScript("OnValueChanged", function(self, value)
		if self.updating then return end
		offset = math.floor(value + 0.5)
		Layout()
	end)
	scrollBar.up = ArrowButton(list, "Up")
	scrollBar.up:SetScript("OnClick", function() offset = offset - 1; Layout() end)
	scrollBar.down = ArrowButton(list, "Down")
	scrollBar.down:SetScript("OnClick", function() offset = offset + 1; Layout() end)

	if STYLE == "daylight" then
		-- A thin track with an accent thumb, no arrows.
		scrollBar.noArrows = true
		scrollBar:SetWidth(4)
		scrollBar:SetPoint("TOPRIGHT", list, "TOPRIGHT", 12, -4)
		scrollBar:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", 12, 4)
		local track = scrollBar:CreateTexture(nil, "BACKGROUND")
		track:SetAllPoints()
		track:SetColorTexture(1, 1, 1, 0.06)
		local thumb = scrollBar:CreateTexture(nil, "ARTWORK")
		local ar, ag, ab = Accent()
		thumb:SetColorTexture(ar, ag, ab, 0.8)
		thumb:SetSize(4, 40)
		scrollBar:SetThumbTexture(thumb)
	elseif modern then
		-- MinimalScrollBar look: thin track and thumb, no arrows.
		scrollBar.noArrows = true
		scrollBar:SetWidth(8)
		scrollBar:SetPoint("TOPRIGHT", list, "TOPRIGHT", 14, -4)
		scrollBar:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", 14, 4)
		local track = scrollBar:CreateTexture(nil, "BACKGROUND")
		track:SetAtlas("!minimal-scrollbar-track-middle", true)
		track:SetPoint("TOP")
		track:SetPoint("BOTTOM")
		local thumb = scrollBar:CreateTexture(nil, "ARTWORK")
		thumb:SetAtlas("minimal-scrollbar-small-thumb-middle")
		thumb:SetSize(8, 40)
		scrollBar:SetThumbTexture(thumb)
	else
		scrollBar:SetWidth(16)
		scrollBar:SetPoint("TOPRIGHT", -4, -22)
		scrollBar:SetPoint("BOTTOMRIGHT", -4, 22)
		scrollBar:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
		scrollBar:GetThumbTexture():SetSize(18, 24)
		scrollBar.up:SetPoint("BOTTOM", scrollBar, "TOP", 0, 2)
		scrollBar.down:SetPoint("TOP", scrollBar, "BOTTOM", 0, -2)
	end
end

local function Build()
	STYLE = ResolveStyle()
	local m = METRICS[STYLE]
	FRAME_W, FRAME_H, FRIEND_H, HEADER_H = m.w, m.h, m.friendH, m.headerH
	local modern = STYLE == "modern"
	local daylight = STYLE == "daylight"

	if daylight then
		BuildDaylightShell()
	elseif modern then
		BuildModernShell()
	else
		BuildClassicShell()
	end
	frame:SetSize(FRAME_W, FRAME_H)
	frame:SetFrameStrata("MEDIUM")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		-- Dragging a docked window undocks it where it was dropped.
		dockedTo = nil
		SavePosition()
		if ns.FriendsPanel then ns.FriendsPanel.UpdateChecked() end
	end)
	frame:Hide()
	RestorePosition()

	-- Row 1: online count + options.
	local options
	if daylight then
		summaryText = DText(frame, "small")
		summaryText:SetPoint("TOPLEFT", frame.daylightTitle, "BOTTOMLEFT", 0, -2)
		summaryText:SetTextColor(Ink("LABEL"))
		options = MakeButton(frame, "Options", 80, function(self) OptionsMenu(self) end)
		options:SetPoint("TOPRIGHT", -40, -12)
	else
		summaryText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	end
	if daylight then
		-- Placed above.
	elseif modern then
		summaryText:SetPoint("TOPLEFT", 64, -36)
		options = MenuIconButton(function(self) OptionsMenu(self) end)
		options:SetPoint("TOPRIGHT", -10, -28)
	else
		summaryText:SetPoint("TOPLEFT", 22, -36)
		options = MakeButton(frame, "Options", 80, function(self) OptionsMenu(self) end)
		options:SetPoint("TOPRIGHT", -18, -30)
	end

	-- Row 2: search + sort.
	if daylight then
		-- Daylight UI's box handles Escape (clear, then let go) and Enter itself.
		BuildDaylightSearch()
	else
		if modern then BuildModernSearch() else BuildClassicSearch() end
		searchBox:SetScript("OnEscapePressed", function(self)
			self:SetText("")
			self:ClearFocus()
		end)
		searchBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	end

	sortButton = MakeButton(frame, "Sort: Status", (modern or daylight) and 110 or 100, function()
		local current = ns.db.settings.sortBy
		local nextSort = SORTS[1]
		for i, s in ipairs(SORTS) do
			if s == current then nextSort = SORTS[i % #SORTS + 1] end
		end
		ns.db.settings.sortBy = nextSort
		UI.Refresh()
	end)
	if daylight then
		sortButton:SetPoint("TOPRIGHT", -14, -60)
	else
		sortButton:SetPoint("TOPRIGHT", modern and -12 or -18, modern and -63 or -55)
	end

	-- List area: an inset box (classic) or open cards between dividers.
	if daylight then
		list = CreateFrame("Frame", nil, frame)
		list:SetPoint("TOPLEFT", 12, -96)
		list:SetPoint("BOTTOMRIGHT", -24, 84)
		local lr, lg, lb = Ink("LABEL")
		for _, edge in ipairs({ "TOP", "BOTTOM" }) do
			local line = frame:CreateTexture(nil, "BORDER")
			line:SetColorTexture(lr, lg, lb, 0.18)
			line:SetHeight(1)
			line:SetPoint(edge .. "LEFT", list, edge .. "LEFT", 0, edge == "TOP" and 3 or -3)
			line:SetPoint(edge .. "RIGHT", list, edge .. "RIGHT", 12, edge == "TOP" and 3 or -3)
		end
	elseif modern then
		Divider(-94)
		Divider(80, true)
		list = CreateFrame("Frame", nil, frame)
		list:SetPoint("TOPLEFT", 10, -100)
		list:SetPoint("BOTTOMRIGHT", -26, 86)
	else
		list = CreateFrame("Frame", nil, frame, "BackdropTemplate")
		list:SetPoint("TOPLEFT", 16, -84)
		list:SetPoint("BOTTOMRIGHT", -16, 76)
		list:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 16,
			insets = { left = 4, right = 4, top = 4, bottom = 4 },
		})
		list:SetBackdropColor(0, 0, 0, 0.6)
		list:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
	end
	list:EnableMouseWheel(true)
	list:SetScript("OnMouseWheel", function(_, delta)
		offset = offset - delta
		Layout()
	end)

	if daylight then
		frame.empty = DText(list, "body", "CENTER")
		frame.empty:SetWordWrap(true)
		frame.empty:SetTextColor(Ink("OFF"))
	else
		frame.empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	end
	frame.empty:SetPoint("CENTER")
	frame.empty:SetWidth(240)

	BuildScrollBar(modern)

	-- Bottom buttons, two rows of three.
	local bw = (modern or daylight) and 108 or 102
	local x0, gap = (modern or daylight) and 14 or 18, 4
	local y1, y2 = (modern or daylight) and 46 or 44, (modern or daylight) and 16 or 18
	if daylight then bw = math.floor((FRAME_W - 2 * x0 - 2 * gap) / 3) end
	buttons.add = MakeButton(frame, "Add Friend", bw, function() UI.PromptAdd() end)
	buttons.add:SetPoint("BOTTOMLEFT", x0, y1)
	buttons.target = MakeButton(frame, "Add Target", bw, function() ns.AddFromUnit("target") end)
	buttons.target:SetPoint("LEFT", buttons.add, "RIGHT", gap, 0)
	buttons.group = MakeButton(frame, "New Group", bw, function() UI.PromptNewGroup() end)
	buttons.group:SetPoint("LEFT", buttons.target, "RIGHT", gap, 0)

	buttons.whisper = MakeButton(frame, WHISPER or "Whisper", bw, function()
		if selectedKey then ns.Whisper(selectedKey) end
	end)
	buttons.whisper:SetPoint("BOTTOMLEFT", x0, y2)
	buttons.invite = MakeButton(frame, INVITE or "Invite", bw, function()
		if selectedKey then ns.Invite(selectedKey) end
	end)
	buttons.invite:SetPoint("LEFT", buttons.whisper, "RIGHT", gap, 0)
	buttons.remove = MakeButton(frame, REMOVE or "Remove", bw, function()
		if selectedKey then UI.PromptRemove(selectedKey) end
	end)
	buttons.remove:SetPoint("LEFT", buttons.invite, "RIGHT", gap, 0)

	frame:SetScript("OnShow", function()
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
		ns.Presence.PingAll()
		UI.Refresh()
		if ns.FriendsPanel then ns.FriendsPanel.UpdateChecked() end
	end)
	frame:SetScript("OnHide", function(self)
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE)
		if searchBox:HasFocus() then searchBox:ClearFocus() end
		-- Next normal open goes back to the saved spot and size.
		if dockedTo then
			dockedTo = nil
			self:SetHeight(FRAME_H)
			RestorePosition()
		end
		if ns.FriendsPanel then ns.FriendsPanel.UpdateChecked() end
	end)
	InstallEscape(frame)
end

local eventsHooked = false

function UI.Init()
	if not frame then Build() end
	if eventsHooked then return end
	eventsHooked = true
	ns.On("PLAYER_TARGET_CHANGED", UpdateButtons)
	-- Daylight UI's font, accent or sizes changed: the Daylight look reads
	-- them as it's built, so build it again (once a burst of changes settles).
	local api = DUI()
	if api and type(api.On) == "function" then
		local pending = false
		pcall(api.On, "StyleChanged", function()
			if ns.Daylight then ns.Daylight.UpdateChecked() end
			if STYLE ~= "daylight" or pending then return end
			pending = true
			C_Timer.After(0.3, function()
				pending = false
				if STYLE == "daylight" then UI.Rebuild(true) end
			end)
		end, "KindredForever")
	end
	-- Refresh "x min ago" text while open.
	C_Timer.NewTicker(30, function() if frame and frame:IsShown() then ns.RequestRefresh() end end)
end

function UI.Toggle()
	if not frame then UI.Init() end
	frame:SetShown(not frame:IsShown())
end

-- Open beside another panel (e.g. the Friends frame), or close if already
-- docked there. An undocked open window moves over to dock.
function UI.ToggleDocked(anchor, xOffset)
	if not frame then UI.Init() end
	if frame:IsShown() and dockedTo == anchor then
		frame:Hide()
		return
	end
	dockedTo, dockX = anchor, xOffset
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", anchor, "TOPRIGHT", xOffset or 0, 0)
	-- Modern: same height as the panel so the two read as one window.
	-- Converted through effective scale: the panel may be scaled differently
	-- (Daylight UI's windows have their own scale).
	if STYLE ~= "classic" and anchor:GetHeight() then
		local h = anchor:GetHeight() * anchor:GetEffectiveScale() / frame:GetEffectiveScale()
		frame:SetHeight(h)
	end
	if frame:IsShown() then
		UI.Refresh()
	else
		frame:Show()
	end
	-- Already-open windows don't fire OnShow again.
	if ns.FriendsPanel then ns.FriendsPanel.UpdateChecked() end
end

function UI.IsDockedTo(anchor)
	return frame ~= nil and frame:IsShown() and dockedTo == anchor
end

function UI.HideIfDocked(anchor)
	if frame and frame:IsShown() and dockedTo == anchor then frame:Hide() end
end

function UI.GetStyle()
	return STYLE
end

-- Rebuild the window in the other look, keeping it open (and docked) if it was.
function UI.SetStyle(style)
	ns.db.settings[StyleSetting()] = style
	UI.Rebuild()
end

-- Build the window again (keeping it open and docked if it was). force:
-- even when the look is unchanged, e.g. Daylight UI's font or accent changed.
function UI.Rebuild(force)
	if not frame then return end
	if not force and ResolveStyle() == STYLE then return end
	local wasShown, dock, x = frame:IsShown(), dockedTo, dockX
	frame:Hide()
	frame:SetScript("OnHide", nil)
	frame:SetScript("OnShow", nil)
	frame:SetScript("OnKeyDown", nil)
	frame:EnableKeyboard(false)
	frame = nil
	wipe(friendRows)
	wipe(headerRows)
	wipe(buttons)
	offset = 0
	searchText = ""
	Build()
	if wasShown then
		if dock and dock:IsShown() then
			UI.ToggleDocked(dock, x)
		else
			frame:Show()
		end
	end
end
