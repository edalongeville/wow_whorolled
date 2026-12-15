local _, ns = ...
local L = ns.L

---------------------------------------------------------------------------
-- List of recent rolls, like a notification area.
--
-- A round button anywhere on screen (shift + left drag moves it). A click opens or closes a list
-- of the last rolls, newest nearest the button: one box per item with its winner and, one line
-- per choice (the game's Need / Greed / Pass icons), who chose it and their roll.
-- The red badge on the button counts the results that came in since the list was last opened.
-- When a roll is still going on but its window is gone (you chose, the game closed it), a watch
-- shows on the button, and hovering the button shows that roll. Otherwise hovering does nothing.
-- The list opens up or down, left or right, depending on where the button is (or as set in the
-- options).
---------------------------------------------------------------------------

local BTN = 36
local LIST_W = 300
local PAD = 8
local ENTRY_PAD = 6
local ICON = 28
local GAP = 4
local HEADER_H = 26
local FOOTER_H = 16
local GROUP_W = LIST_W - 2 * PAD - 2 * ENTRY_PAD
local STALE = 300 -- an unfinished roll older than this (s) has lost its result: no longer "in progress"
local DEFAULT_POS = { "RIGHT", "RIGHT", -80, 150 }
local WATCH = "Interface\\Icons\\INV_Misc_PocketWatch_01"

local button, list
local entries = {} -- pool of item boxes
local offset = 0   -- how many of the newest rolls are scrolled past

local function S() return WhoRolledDB.settings end

function ns.FeedEnabled()
  return WhoRolledDB ~= nil and S().feed and true or false
end

local function InProgress(d)
  return not ns.Finished(d) and not d.dismissed and (time() - (d.time or 0)) < STALE
end

-- The rolls in the list, newest first.
local function FeedDrops()
  local t, h = {}, WhoRolledDB.history
  for i = #h, 1, -1 do
    if #t >= S().feedSize then break end
    if not h[i].dismissed then t[#t + 1] = h[i] end
  end
  return t
end
ns.FeedDrops = FeedDrops

-- Rolls still going on whose window is no longer on screen: what hovering the button shows.
local function OffscreenRolls()
  local t, h = {}, WhoRolledDB.history
  for i = #h, math.max(1, #h - 30), -1 do
    local d = h[i]
    if InProgress(d) and not ns.DropOnScreen(d) then t[#t + 1] = d end
  end
  return t
end
ns.OffscreenRolls = OffscreenRolls

local function UnreadCount()
  local n = 0
  for _, d in ipairs(WhoRolledDB.history) do
    if d.unread and not d.dismissed then n = n + 1 end
  end
  return n
end
ns.UnreadCount = UnreadCount

---------------------------------------------------------------------------
-- What a box says: the result line, then one line per choice.
---------------------------------------------------------------------------
local function ResultText(d)
  if ns.Finished(d) then return ns.BarText(d) end
  if InProgress(d) then
    local pending = 0
    for _, r in ipairs(d.rolls) do
      if (r.state or "pending") == "pending" then pending = pending + 1 end
    end
    local txt = "|cffffd100" .. L.FEED_IN_PROGRESS .. "|r"
    if pending > 0 then txt = txt .. " |cff888888– " .. L.FEED_PENDING:format(pending) .. "|r" end
    return txt
  end
  return "|cff888888" .. L.FEED_NO_RESULT .. "|r"
end

local function ChoiceHead(s)
  if ns.STATE_ICON[s] then return ns.STATE_ICON[s] end
  return ns.STATE_COLOR[s] .. ns.STATE_LABEL[s] .. " :|r"
end

-- { result, { line per choice, in the order Need, Transmog, Greed, Pass, still choosing } }
local function FeedLines(d)
  local groups = {}
  for _, r in ipairs(ns.SortedRolls(d)) do
    local s = r.state or "pending"
    groups[s] = groups[s] or {}
    local g = groups[s]
    g[#g + 1] = ns.Colored(r.name, r.class) .. (r.roll and (" |cffffffff" .. r.roll .. "|r") or "")
  end
  local lines = {}
  for _, s in ipairs(ns.STATE_SEQ) do
    if groups[s] then lines[#lines + 1] = ChoiceHead(s) .. " " .. table.concat(groups[s], ", ") end
  end
  return ResultText(d), lines
end
ns.FeedLines = FeedLines

---------------------------------------------------------------------------
-- Which way the list opens
---------------------------------------------------------------------------
local function Directions()
  local v, hz = S().feedV, S().feedH
  if v == "auto" or hz == "auto" then
    local cx, cy
    if button and button.GetCenter then cx, cy = button:GetCenter() end
    local w = UIParent.GetWidth and UIParent:GetWidth()
    local h = UIParent.GetHeight and UIParent:GetHeight()
    w, h = tonumber(w) or 0, tonumber(h) or 0
    if v == "auto" then v = (tonumber(cy) and h > 0 and cy < h / 2) and "up" or "down" end
    if hz == "auto" then hz = (tonumber(cx) and w > 0 and cx < w / 2) and "right" or "left" end
  end
  return v, hz
end
ns.FeedDirections = Directions

local function MaxListHeight()
  local h = tonumber(UIParent.GetHeight and UIParent:GetHeight()) or 0
  return h > 0 and math.floor(h * 0.6) or 450
end

---------------------------------------------------------------------------
-- An item box
---------------------------------------------------------------------------
local function QualityRGB(link)
  local hex = link and link:match("|c%x%x(%x%x%x%x%x%x)")
  if not hex then return 0.5, 0.5, 0.5 end
  return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
end

local function NewText(parent, template)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  fs:SetJustifyH("LEFT")
  return fs
end

local function GetEntry(i)
  local e = entries[i]
  if e then return e end
  e = CreateFrame("Frame", nil, list, ns.BACKDROP_TEMPLATE)
  e:SetWidth(LIST_W - 2 * PAD)
  ns.ApplyBackdrop(e)
  if e.SetBackdropColor then e:SetBackdropColor(0.08, 0.08, 0.08, 0.9) end

  -- the item: its tooltip on hover, shift-click links it in the chat
  local item = CreateFrame("Button", nil, e)
  item:SetSize(LIST_W - 2 * PAD - 2 * ENTRY_PAD, ICON)
  item:SetPoint("TOPLEFT", e, "TOPLEFT", ENTRY_PAD, -ENTRY_PAD)
  item:SetScript("OnEnter", function(self)
    if not e.drop or not e.drop.link then return end
    GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
    pcall(GameTooltip.SetHyperlink, GameTooltip, e.drop.link)
    GameTooltip:Show()
  end)
  item:SetScript("OnLeave", function() GameTooltip:Hide() end)
  item:SetScript("OnClick", function(self, mouse)
    local link = e.drop and e.drop.link
    if link then SetItemRef(link, link, mouse, self) end
  end)
  e.item = item

  e.icon = item:CreateTexture(nil, "ARTWORK")
  e.icon:SetSize(ICON, ICON)
  e.icon:SetPoint("TOPLEFT", item, "TOPLEFT", 0, 0)
  e.name = NewText(item, "GameFontNormalSmall")
  e.name:SetPoint("TOPLEFT", item, "TOPLEFT", ICON + 6, -1)
  e.name:SetWidth(GROUP_W - ICON - 6 - 44)
  if e.name.SetWordWrap then e.name:SetWordWrap(false) end
  e.when = NewText(item, "GameFontDisableSmall")
  e.when:SetPoint("TOPRIGHT", item, "TOPRIGHT", 0, -1)
  e.when:SetJustifyH("RIGHT")
  e.result = NewText(item)
  e.result:SetPoint("TOPLEFT", item, "TOPLEFT", ICON + 6, -15)
  e.result:SetWidth(GROUP_W - ICON - 6)
  if e.result.SetWordWrap then e.result:SetWordWrap(false) end

  e.groups = {}
  entries[i] = e
  return e
end

-- Fills box e with roll d; returns its height.
local function FillEntry(e, d)
  e.drop = d
  e.icon:SetTexture(d.itemID and ns.ItemIcon(d.itemID) or "Interface\\Icons\\INV_Misc_QuestionMark")
  e.name:SetText(d.link or "?")
  local when = d.time and date("%H:%M", d.time) or ""
  if d.test then when = L.TEST_TAG .. " " .. when end
  e.when:SetText(when)
  if e.SetBackdropBorderColor then e:SetBackdropBorderColor(QualityRGB(d.link)) end

  local result, lines = FeedLines(d)
  e.result:SetText(result)
  local y = -ENTRY_PAD - ICON - 4
  for k, text in ipairs(lines) do
    local fs = e.groups[k]
    if not fs then
      fs = NewText(e)
      fs:SetWidth(GROUP_W)
      if fs.SetWordWrap then fs:SetWordWrap(true) end
      e.groups[k] = fs
    end
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", e, "TOPLEFT", ENTRY_PAD, y)
    fs:SetText(text)
    fs:Show()
    y = y - (tonumber(fs.GetStringHeight and fs:GetStringHeight()) or 12) - 2
  end
  for k = #lines + 1, #e.groups do e.groups[k]:Hide() end
  e.lineCount = #lines -- for the tests
  local height = -y + ENTRY_PAD - 2
  e:SetHeight(height)
  return height
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------
local Render -- defined below

local function SmallButton(parent, text, width, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 18)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

local function CreateList()
  list = CreateFrame("Frame", "WhoRolledFeedList", UIParent, ns.BACKDROP_TEMPLATE)
  list:SetWidth(LIST_W)
  list:SetFrameStrata("MEDIUM")
  list:SetFrameLevel(25)
  list:SetClampedToScreen(true)
  list:EnableMouse(true)
  ns.ApplyBackdrop(list)

  list.title = list:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  list.title:SetPoint("TOPLEFT", list, "TOPLEFT", PAD + 2, -PAD - 1)
  list.title:SetText(L.FEED_TITLE)
  list.clear = SmallButton(list, L.FEED_CLEAR, 56, function() ns.ClearFeed() end)
  list.clear:SetPoint("TOPRIGHT", list, "TOPRIGHT", -PAD, -PAD + 2)
  list.history = SmallButton(list, L.FEED_HISTORY, 82, function() ns.ToggleHistory() end)
  list.history:SetPoint("TOPRIGHT", list.clear, "TOPLEFT", -4, 0)

  list.empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  list.empty:SetText(L.FEED_EMPTY)
  list.more = list:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")

  -- the wheel goes through older rolls, away from the button
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(_, delta)
    local v = Directions()
    offset = offset + ((v == "down") and -delta or delta)
    Render()
  end)
  list:Hide()
end

-- Lays the boxes out from the button's side; the header stays on top.
Render = function()
  if not (list and list:IsShown()) then return end
  local v, hz = Directions()
  list:ClearAllPoints()
  local side = hz == "right" and "LEFT" or "RIGHT" -- the list's edge lined up with the button's
  if v == "down" then
    list:SetPoint("TOP" .. side, button, "BOTTOM" .. side, 0, -4)
  else
    list:SetPoint("BOTTOM" .. side, button, "TOP" .. side, 0, 4)
  end

  local drops = FeedDrops()
  offset = math.max(0, math.min(offset, #drops - 1))
  local room = MaxListHeight() - HEADER_H - FOOTER_H - 2 * PAD
  local shown, used = {}, 0
  for i = offset + 1, #drops do
    local e = GetEntry(#shown + 1)
    local h = FillEntry(e, drops[i])
    if #shown > 0 and used + h + GAP > room then break end
    shown[#shown + 1] = e
    used = used + h + GAP
  end
  for k = #shown + 1, #entries do
    entries[k]:Hide()
    entries[k].drop = nil
  end

  local older = #drops - offset - #shown
  local moreText
  if offset > 0 or older > 0 then
    local parts = {}
    if offset > 0 then parts[#parts + 1] = L.FEED_NEWER:format(offset) end
    if older > 0 then parts[#parts + 1] = L.FEED_OLDER:format(older) end
    moreText = table.concat(parts, " · ")
  end

  -- top to bottom: header, [more, when it opens up], boxes, [more, when it opens down]
  local y = -PAD - HEADER_H
  local function placeMore()
    list.more:ClearAllPoints()
    list.more:SetPoint("TOPLEFT", list, "TOPLEFT", PAD + 2, y)
    list.more:SetText(moreText)
    list.more:Show()
    y = y - FOOTER_H
  end
  list.more:Hide()
  if moreText and v == "up" then placeMore() end
  local first, last, step = 1, #shown, 1
  if v == "up" then first, last, step = #shown, 1, -1 end -- newest at the bottom, next to the button
  for k = first, last, step do
    local e = shown[k]
    e:ClearAllPoints()
    e:SetPoint("TOPLEFT", list, "TOPLEFT", PAD, y)
    e:Show()
    y = y - e:GetHeight() - GAP
  end
  if #shown == 0 then
    list.empty:ClearAllPoints()
    list.empty:SetPoint("TOPLEFT", list, "TOPLEFT", PAD + 2, y)
    list.empty:Show()
    y = y - FOOTER_H
  else
    list.empty:Hide()
  end
  if moreText and v == "down" then placeMore() end
  list:SetHeight(-y + PAD - GAP)
  list.shownDrops = {} -- for the tests, top to bottom
  for k = first, last, step do list.shownDrops[#list.shownDrops + 1] = shown[k].drop end
end

---------------------------------------------------------------------------
-- The button
---------------------------------------------------------------------------
local function ShowProgressTooltip(self)
  local rolls = OffscreenRolls()
  if #rolls == 0 then return end
  local _, hz = Directions()
  GameTooltip:SetOwner(self, hz == "right" and "ANCHOR_RIGHT" or "ANCHOR_LEFT")
  GameTooltip:SetText(L.FEED_TT_TITLE)
  for _, d in ipairs(rolls) do
    local result, lines = FeedLines(d)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(d.link or "?")
    GameTooltip:AddLine(result)
    for _, line in ipairs(lines) do GameTooltip:AddLine(line, 1, 1, 1, true) end
  end
  GameTooltip:Show()
  self.tooltipShown = true -- for the tests
end

local function PlaceButton()
  local pos = S().feedPos or DEFAULT_POS
  button:ClearAllPoints()
  button:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
end

local function CreateButton()
  button = CreateFrame("Button", "WhoRolledFeedButton", UIParent, ns.BACKDROP_TEMPLATE)
  button:SetSize(BTN, BTN)
  button:SetFrameStrata("MEDIUM")
  button:SetFrameLevel(30)
  button:SetMovable(true)
  button:SetClampedToScreen(true)
  button:EnableMouse(true)
  button:RegisterForClicks("LeftButtonUp")
  button:RegisterForDrag("LeftButton")
  ns.ApplyBackdrop(button)

  local icon = button:CreateTexture(nil, "ARTWORK")
  icon:SetTexture("Interface\\Buttons\\UI-GroupLoot-Dice-Up")
  icon:SetPoint("TOPLEFT", button, "TOPLEFT", 5, -5)
  icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -5, 5)
  local glow = button:CreateTexture(nil, "HIGHLIGHT")
  glow:SetTexture("Interface\\Buttons\\UI-GroupLoot-Dice-Highlight")
  glow:SetAllPoints(icon)
  glow:SetBlendMode("ADD")

  -- the red badge, top right: results not seen yet
  local badge = CreateFrame("Frame", nil, button)
  badge:SetSize(18, 18)
  badge:SetPoint("CENTER", button, "TOPRIGHT", -3, -3)
  badge:SetFrameLevel(button:GetFrameLevel() + 5)
  badge.bg = badge:CreateTexture(nil, "BACKGROUND")
  badge.bg:SetAllPoints(badge)
  badge.bg:SetColorTexture(0.85, 0.1, 0.1, 1)
  pcall(function() -- round, where the client can mask textures
    local mask = badge:CreateMaskTexture()
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(badge.bg)
    badge.bg:AddMaskTexture(mask)
  end)
  badge.text = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  badge.text:SetPoint("CENTER", badge, "CENTER", 0, 0)
  badge:Hide()
  button.badge = badge

  -- the watch, bottom left: a roll goes on without its window (hover to see it)
  local watch = button:CreateTexture(nil, "OVERLAY")
  watch:SetSize(14, 14)
  watch:SetTexture(WATCH)
  watch:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", -3, -3)
  watch:Hide()
  button.watch = watch

  button:SetScript("OnMouseDown", function(self) self.dragged = false end)
  button:SetScript("OnDragStart", function(self)
    if IsShiftKeyDown and IsShiftKeyDown() then
      self.dragged = true
      GameTooltip:Hide()
      self:StartMoving()
    end
  end)
  button:SetScript("OnDragStop", function(self)
    if not self.dragged then return end
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint(1)
    S().feedPos = { point, relPoint, x, y }
    Render()
  end)
  button:SetScript("OnClick", function(self)
    if self.dragged then
      self.dragged = false -- the end of a move, not a click
      return
    end
    ns.ToggleFeed()
  end)
  button:SetScript("OnEnter", ShowProgressTooltip)
  button:SetScript("OnLeave", function(self)
    if self.tooltipShown then
      self.tooltipShown = false
      GameTooltip:Hide()
    end
  end)
  PlaceButton()
end

local function UpdateButton()
  local n = UnreadCount()
  local badge = button.badge
  if n > 0 then
    local txt = n > 99 and "99+" or tostring(n)
    badge.text:SetText(txt)
    badge:SetWidth(#txt <= 1 and 18 or (#txt == 2 and 24 or 30))
    badge:Show()
  else
    badge:Hide()
  end
  if #OffscreenRolls() > 0 then button.watch:Show() else button.watch:Hide() end
end

---------------------------------------------------------------------------
-- Entry points
---------------------------------------------------------------------------
function ns.FeedRefresh()
  if not button then return end
  UpdateButton()
  Render()
end

function ns.InitFeed()
  if not button then CreateButton() end
  if S().feed then button:Show() else button:Hide() end
  if S().feed and S().feedOpen then
    if not list then CreateList() end
    list:Show()
  end
  ns.FeedRefresh()
end

-- A roll changed (Core -> UI.OnDropChanged). A result that comes in while the list is closed is
-- unread until the list is opened.
function ns.FeedOnDropChanged(d)
  if ns.Finished(d) and not d.done then
    d.done = true
    if not (list and list:IsShown()) then d.unread = true end
  end
  ns.FeedRefresh()
end

local function MarkRead()
  for _, d in ipairs(WhoRolledDB.history) do d.unread = nil end
end

function ns.SetFeedOpen(open)
  if not button then return end
  S().feedOpen = open and true or false
  if open then
    if not list then CreateList() end
    offset = 0
    MarkRead()
    list:Show()
  elseif list then
    list:Hide()
  end
  ns.FeedRefresh()
end

function ns.ToggleFeed()
  ns.SetFeedOpen(not (list and list:IsShown()))
end

-- "Clear": empties the list; the history window keeps the rolls.
function ns.ClearFeed()
  for _, d in ipairs(WhoRolledDB.history) do
    d.dismissed = true
    d.unread = nil
  end
  offset = 0
  ns.FeedRefresh()
end

function ns.SetFeed(v)
  S().feed = v and true or false
  if not button then return end
  if v then
    button:Show()
    if S().feedOpen then ns.SetFeedOpen(true) end
  else
    button:Hide()
    if list then list:Hide() end
  end
  ns.FeedRefresh()
end

function ns.SetFeedSize(n)
  S().feedSize = n
  ns.FeedRefresh()
end

-- "auto" -> one way -> the other -> "auto"
local CYCLE = {
  feedV = { auto = "up", up = "down", down = "auto" },
  feedH = { auto = "left", left = "right", right = "auto" },
}
function ns.CycleFeedDirection(key)
  S()[key] = CYCLE[key][S()[key]] or "auto"
  ns.FeedRefresh()
  return S()[key]
end

function ns.ResetFeedPosition()
  S().feedPos = nil
  if button then PlaceButton() end
  ns.FeedRefresh()
end

ns.feedButton = function() return button end -- for the tests
ns.feedList = function() return list end
ns.feedEntries = entries

---------------------------------------------------------------------------
-- Options sub-page: WhoRolled > Recent rolls
---------------------------------------------------------------------------
local DIR_LABEL = {
  auto = L.FEED_DIR_AUTO, up = L.FEED_DIR_UP, down = L.FEED_DIR_DOWN, left = L.FEED_DIR_LEFT, right = L.FEED_DIR_RIGHT,
}

function ns.BuildFeedOptions(parentCategory)
  if not (Settings and Settings.RegisterCanvasLayoutSubcategory and parentCategory) then return end
  local panel = CreateFrame("Frame")
  panel.name = L.FEED_OPT_TITLE
  local refreshers = {}
  local y = -16
  local function Text(text, x, template)
    local fs = panel:CreateFontString(nil, "ARTWORK", template or "GameFontHighlight")
    fs:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    return fs
  end
  local function PanelButton(text, x, width, onClick)
    local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    b:SetSize(width, 24)
    b:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
  end

  Text(L.FEED_OPT_TITLE, 16, "GameFontNormalLarge")
  y = y - 28
  Text(L.FEED_OPT_INTRO, 16):SetWidth(580)
  y = y - 52

  local enable = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  enable:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, y)
  local label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  label:SetPoint("TOPLEFT", panel, "TOPLEFT", 48, y - 6)
  label:SetText(L.FEED_OPT_ENABLE)
  enable:SetScript("OnClick", function(self) ns.SetFeed(self:GetChecked() and true or false) end)
  refreshers[#refreshers + 1] = function() enable:SetChecked(S().feed) end
  y = y - 36

  Text(L.FEED_OPT_SIZE, 16)
  local slider = CreateFrame("Slider", nil, panel, "OptionsSliderTemplate")
  slider:SetPoint("TOPLEFT", panel, "TOPLEFT", 200, y - 2)
  slider:SetWidth(200)
  slider:SetMinMaxValues(5, 50)
  slider:SetValueStep(5)
  if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
  for _, part in ipairs({ "Low", "High", "Text" }) do
    if type(slider[part]) == "table" and slider[part].SetText then slider[part]:SetText("") end
  end
  local value = Text("", 412)
  local refreshing = false
  slider:SetScript("OnValueChanged", function(_, v)
    v = math.floor(v / 5 + 0.5) * 5
    value:SetText(v)
    if not refreshing and v ~= S().feedSize then ns.SetFeedSize(v) end
  end)
  refreshers[#refreshers + 1] = function()
    refreshing = true
    slider:SetValue(S().feedSize)
    value:SetText(S().feedSize)
    refreshing = false
  end
  y = y - 40

  local vButton, hButton
  vButton = PanelButton("", 16, 260, function()
    ns.CycleFeedDirection("feedV")
    vButton:SetText(L.FEED_OPT_V:format(DIR_LABEL[S().feedV]))
  end)
  hButton = PanelButton("", 284, 260, function()
    ns.CycleFeedDirection("feedH")
    hButton:SetText(L.FEED_OPT_H:format(DIR_LABEL[S().feedH]))
  end)
  refreshers[#refreshers + 1] = function()
    vButton:SetText(L.FEED_OPT_V:format(DIR_LABEL[S().feedV]))
    hButton:SetText(L.FEED_OPT_H:format(DIR_LABEL[S().feedH]))
  end
  y = y - 34
  PanelButton(L.FEED_OPT_RESET, 16, 260, function() ns.ResetFeedPosition() end)

  panel:SetScript("OnShow", function() for _, r in ipairs(refreshers) do r() end end)
  Settings.RegisterCanvasLayoutSubcategory(parentCategory, panel, L.FEED_OPT_TITLE)
  ns.feedOptions = panel
end
