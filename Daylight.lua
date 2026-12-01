-- Kindred: support for the Daylight UI overhaul.
--
-- Daylight UI swaps the game's Social window and mailbox for its own
-- (DaylightUISocial, DaylightUIMail) and parks the game's frames out of
-- sight, so the Kindred tab on SocialUIFrame and the mail name helpers on
-- SendMailNameEditBox can't be seen there. This file adds the same features
-- to Daylight UI's windows:
--
-- * A Kindred tab hung off the right edge of Daylight UI's Social window,
--   opening the Kindred window docked beside it.
-- * Kindred friends among the name chips under the Send page's To box
--   (through Daylight UI's own me.Wrap hook on its Send.Names).
-- * "Send Mail" from a Kindred friend menu fills Daylight UI's To box.
--
-- Everything here is skipped when Daylight UI isn't loaded, and each part
-- only acts while Daylight UI's window is the one in use (players can switch
-- back to the game's windows, where the normal Kindred features apply).
-- Daylight UI's frames are never moved, resized, shown or hidden: the tab is
-- our own child frame, and the Kindred window anchors beside the window.

local _, ns = ...
local Names = ns.Names

local Daylight = {}
ns.Daylight = Daylight

local SOCIAL_NAME = "DaylightUISocial"
local MAIL_NAME = "DaylightUIMail"
local ICON = "Interface\\Icons\\INV_Misc_GroupNeedMore"
local TAB_SIZE = 36
local TAB_GAP = 2
local TAB_TOP = 64 -- below the window's header

local tab, socialFrame
local mailWrapped = false

local function API()
	local dui = _G.DaylightUI
	local api = type(dui) == "table" and dui.API
	if type(api) == "table" and api.major == 1 then return api end
end

Daylight.API = API

function Daylight.Loaded()
	return API() ~= nil
end

local function Frame(name)
	local f = _G[name]
	if type(f) == "table" and f.GetObjectType then return f end
end

-- Daylight UI's windows fade out before hiding; treat a closing one as shut.
local function IsOpen(f)
	if not (f and f:IsShown()) then return false end
	local Win = _G.DaylightUI and _G.DaylightUI.Win
	if Win and type(Win.IsOpen) == "function" then
		local ok, open = pcall(Win.IsOpen, f)
		if ok then return open == true end
	end
	return true
end

local function MailModule()
	local dui = _G.DaylightUI
	if not (dui and type(dui.GetModule) == "function") then return nil end
	local ok, mod = pcall(dui.GetModule, dui, "Mailbox")
	return ok and type(mod) == "table" and type(mod.ns) == "table" and mod.ns or nil
end

-- ---------------------------------------------------------------------
-- Social window tab
-- ---------------------------------------------------------------------

local function ShowTabTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT", -4, -4)
	GameTooltip:AddLine("Kindred", 1, 1, 1)
	GameTooltip:AddLine("Your character friends list. Opens beside this window.", 1, 0.82, 0, true)
	GameTooltip:Show()
end

local function PaintTab()
	if not tab then return end
	local api = API()
	local docked = socialFrame and ns.UI.IsDockedTo(socialFrame)
	local r, g, b = 1, 0.82, 0
	if api and type(api.Accent) == "function" then
		local ok, ar, ag, ab = pcall(api.Accent)
		if ok and ar then r, g, b = ar, ag, ab end
	end
	tab.selected:SetColorTexture(r, g, b, 0.35)
	tab.selected:SetShown(docked)
	tab.icon:SetDesaturated(false)
	tab.icon:SetVertexColor(1, 1, 1, (docked or tab:IsMouseOver()) and 1 or 0.85)
end

local function BuildTab(parent)
	local b = CreateFrame("Button", "KindredForeverDaylightTab", parent)
	b:SetSize(TAB_SIZE, TAB_SIZE)
	b:SetPoint("TOPLEFT", parent, "TOPRIGHT", TAB_GAP, -TAB_TOP)
	b:SetFrameLevel(parent:GetFrameLevel() + 5)

	local api = API()
	if api and type(api.Skin) == "function" then
		pcall(api.Skin, b, { window = true })
	else
		local bg = b:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0, 0, 0, 0.6)
	end

	local selected = b:CreateTexture(nil, "ARTWORK", nil, 1)
	selected:SetPoint("TOPLEFT", 2, -2)
	selected:SetPoint("BOTTOMRIGHT", -2, 2)
	selected:Hide()
	b.selected = selected

	local icon = b:CreateTexture(nil, "ARTWORK", nil, 2)
	icon:SetPoint("TOPLEFT", 5, -5)
	icon:SetPoint("BOTTOMRIGHT", -5, 5)
	icon:SetTexture(ICON)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	b.icon = icon

	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetPoint("TOPLEFT", icon)
	hl:SetPoint("BOTTOMRIGHT", icon)
	hl:SetColorTexture(1, 1, 1, 0.15)

	b:SetScript("OnClick", function()
		-- Open past the tab so it stays clickable. The offset is in the Kindred
		-- window's units, and Daylight UI's window has its own scale.
		local x = (TAB_SIZE + TAB_GAP * 2) * socialFrame:GetEffectiveScale() / UIParent:GetEffectiveScale()
		ns.UI.ToggleDocked(socialFrame, x)
	end)
	b:SetScript("OnEnter", function(self)
		ShowTabTooltip(self)
		PaintTab()
	end)
	b:SetScript("OnLeave", function()
		GameTooltip:Hide()
		PaintTab()
	end)
	b:SetScript("OnShow", PaintTab)
	-- The tab is a child of the window, so this runs when the window closes
	-- (or the player switches back to the game's Social window).
	b:SetScript("OnHide", function()
		if socialFrame then ns.UI.HideIfDocked(socialFrame) end
	end)
	return b
end

-- Daylight UI builds its Social window at login, or later when the player
-- switches to it; called from both, and whenever the game's panel opens.
function Daylight.InstallSocial()
	if tab or not Daylight.Loaded() then return end
	local f = Frame(SOCIAL_NAME)
	if not f then return end
	local ok, result = pcall(BuildTab, f)
	if not ok then
		Daylight.lastError = result
		return
	end
	socialFrame, tab = f, result
	Daylight.Refresh()
end

function Daylight.UpdateChecked()
	PaintTab()
end

function Daylight.Refresh()
	if not tab then return end
	tab:SetShown(ns.db.settings.friendsTab)
	if not ns.db.settings.friendsTab and socialFrame then
		ns.UI.HideIfDocked(socialFrame)
	end
end

-- ---------------------------------------------------------------------
-- Mailbox
-- ---------------------------------------------------------------------

local function Trim(s)
	return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Does any word of the name start with the typed text?
local function WordMatch(lowerName, typed)
	if typed == "" then return true end
	if lowerName:sub(1, #typed) == typed then return true end
	for word in lowerName:gmatch("%s(%S+)") do
		if word:sub(1, #typed) == typed then return true end
	end
	return false
end

-- Daylight UI's chips: its recent names, then Kindred friends (online
-- first), then its own characters and the client's suggestions.
local function WithFriends(original, text, ...)
	local names = original(text, ...)
	if type(names) ~= "table" then return names end
	if not (ns.db and ns.db.settings.mailAutocomplete and ns.Mail and ns.Mail.Candidates) then
		return names
	end
	local typed = Names.Lower(Trim(text))
	local friends = {}
	for _, c in ipairs(ns.Mail.Candidates()) do
		if WordMatch(c.lowerTarget, typed) or WordMatch(c.lowerDisplay, typed) then
			friends[#friends + 1] = c.target
		end
	end
	if #friends == 0 then return names end

	local recent = {}
	local mail = MailModule()
	if mail and mail.Send and type(mail.Send.Recent) == "function" then
		local ok, list = pcall(mail.Send.Recent)
		if ok and type(list) == "table" then
			for _, n in ipairs(list) do recent[n] = true end
		end
	end

	local out, seen = {}, {}
	local function add(n)
		if type(n) == "string" and not seen[n] then
			out[#out + 1], seen[n] = n, true
		end
	end
	for _, n in ipairs(names) do
		if recent[n] then add(n) end
	end
	for _, n in ipairs(friends) do add(n) end
	for _, n in ipairs(names) do add(n) end
	return out
end

function Daylight.InstallMail()
	if mailWrapped then return end
	local api = API()
	local mail = MailModule()
	if not (api and type(api.For) == "function" and mail and type(mail.Send) == "table") then return end
	if type(mail.Send.Names) ~= "function" then return end
	local me = api.For("KindredForever")
	if not (me and type(me.Wrap) == "function") then return end
	local ok, handle = pcall(me.Wrap, mail.Send, "Names", WithFriends)
	mailWrapped = ok and handle ~= nil and handle ~= false
end

function Daylight.MailOpen()
	return Daylight.Loaded() and IsOpen(Frame(MAIL_NAME))
end

-- Fill the To box on Daylight UI's Send page. False if its mailbox isn't the
-- one on screen.
function Daylight.SetRecipient(target)
	if not Daylight.MailOpen() then return false end
	local mail = MailModule()
	local win, send = mail and mail.Window, mail and mail.Send
	if not (win and send and type(win.ShowTab) == "function" and type(send.Pick) == "function") then
		return false
	end
	local ok = pcall(win.ShowTab, "send")
	if not ok then return false end
	ok = pcall(send.Pick, target)
	if not ok then return false end
	local page = send.page
	if page and page.subject and page.subject.SetFocus then page.subject:SetFocus() end
	return true
end

-- ---------------------------------------------------------------------

function Daylight.Init()
	if not Daylight.Loaded() then return end
	Daylight.InstallMail()
	Daylight.InstallSocial()
	-- Daylight UI may build its windows after our login handler.
	C_Timer.After(2, function()
		Daylight.InstallMail()
		Daylight.InstallSocial()
	end)
	ns.On("MAIL_SHOW", Daylight.InstallMail)
	-- Opening the friends list (O, the micro button) still shows the game's
	-- panel, parked, and Daylight UI opens its window then.
	if SocialUIFrame then
		SocialUIFrame:HookScript("OnShow", function() C_Timer.After(0, Daylight.InstallSocial) end)
	else
		ns.On("ADDON_LOADED", function(name)
			if name == "Blizzard_SocialUI" and SocialUIFrame then
				SocialUIFrame:HookScript("OnShow", function() C_Timer.After(0, Daylight.InstallSocial) end)
			end
		end)
	end
end

function Daylight.Dump(p)
	if not Daylight.Loaded() then
		p("  Daylight UI: not loaded")
		return
	end
	local api = API()
	p(string.format("  Daylight UI: API %s.%s, social window %s, Kindred tab %s, mail chips %s",
		tostring(api.major), tostring(api.minor),
		Frame(SOCIAL_NAME) and "yes" or "no",
		tab and "yes" or "no",
		mailWrapped and "yes" or "no"))
	if Daylight.lastError then p("  Daylight error: " .. tostring(Daylight.lastError)) end
end
