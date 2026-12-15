local _, ns = ...
local L = ns.L

---------------------------------------------------------------------------
-- List of recent rolls, like a notification area.
--
-- A round button anywhere on screen (shift + left drag moves it). A click opens or closes a list
-- of the last rolls, newest nearest the button: one box per item with its winner and, one line
-- per choice (the game's Need / Greed / Pass icons), who chose it and their roll.
-- The red badge on the button counts the results that came in since the list was last opened.
-- When a roll is still going on and you have already chosen (or its window is gone), a watch
-- shows on the button, and hovering the button shows that roll. Otherwise hovering does nothing.
-- Every box has the same height (Need, Greed and Pass lines always shown), so the list keeps its
-- size while scrolling; a scroll bar on the right goes through the older rolls.
-- The list opens up or down (where there is room) and left or right, depending on where the button
-- is (or as set in the options). By default the button sits right of the loot roll windows.
---------------------------------------------------------------------------

local BTN = 36
local LIST_W = 300
local PAD = 8
local SCROLL_W = 14
local ENTRY_W = LIST_W - 2 * PAD - SCROLL_W - 4
local ENTRY_PAD = 6
local ICON = 28
local GAP = 4
local LINE_H = 14
local LINES = 3 -- Need, Greed, Pass
local ENTRY_H = 2 * ENTRY_PAD + ICON + 4 + LINES * LINE_H
local HEADER_H = 26
local FOOTER_H = 16
local GROUP_W = ENTRY_W - 2 * ENTRY_PAD
local STALE = 300 -- an unfinished roll older than this (s) has lost its result: no longer "in progress"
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

local function ChoseAlready(d)
  local me = UnitName("player")
  for _, r in ipairs(d.rolls) do
    if ns.ShortName(r.name) == me then return (r.state or "pending") ~= "pending" end
  end
  return false
end

-- Rolls still going on where you have chosen already, or whose window is gone: what hovering the
-- button shows.
local function WaitingRolls()
  local t, h = {}, WhoRolledDB.history
  for i = #h, math.max(1, #h - 30), -1 do
    local d = h[i]
    if InProgress(d) and (ChoseAlready(d) or not ns.DropOnScreen(d)) then t[#t + 1] = d end
  end
  return t
end
ns.WaitingRolls = WaitingRolls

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

local function Names(group)
  return group and table.concat(group, ", ") or "|cff666666—|r"
end

-- { result, { Need line, Greed line, Pass line } }: the three lines are always there (a dash when
-- nobody chose it), so every box has the same height. Transmog, rare, joins the Greed line; who is
-- still choosing is counted on the result line.
local function FeedLines(d)
  local groups = {}
  for _, r in ipairs(ns.SortedRolls(d)) do
    local s = r.state or "pending"
    groups[s] = groups[s] or {}
    local g = groups[s]
    g[#g + 1] = ns.Colored(r.name, r.class) .. (r.roll and (" |cffffffff" .. r.roll .. "|r") or "")
  end
  local greed = ns.STATE_ICON.greed .. " " .. Names(groups.greed)
  if groups.transmog then
    greed = greed .. "  " .. ns.STATE_COLOR.transmog .. ns.STATE_LABEL.transmog .. " :|r " .. Names(groups.transmog)
  end
  return ResultText(d), {
    ns.STATE_ICON.need .. " " .. Names(groups.need),
    greed,
    ns.STATE_ICON.pass .. " " .. Names(groups.pass),
  }
end
ns.FeedLines = FeedLines

---------------------------------------------------------------------------
-- Which way the list opens
---------------------------------------------------------------------------
local function ListHeight(n)
  return 2 * PAD + HEADER_H + math.max(n, 0) * (ENTRY_H + GAP) - (n > 0 and GAP or 0) + (n == 0 and FOOTER_H or 0)
end

local function Num(...)
  local ok, v = pcall(...)
  return ok and tonumber(v) or nil
end

-- Which way the list opens, and how many boxes fit that way.
--   up / down: from the half of the screen the button is in (top half: down); when the boxes don't
--   fit that way and there is more room the other way, the other way. Fewer boxes when even that
--   is short, so the list never covers the button.
--   left / right: to the right when the list fits there, else to the left.
local function Layout(want)
  local v, hz = S().feedV, S().feedH
  local sw, sh = Num(UIParent.GetWidth, UIParent), Num(UIParent.GetHeight, UIParent)
  local top, bottom, left
  if button then
    top, bottom = Num(button.GetTop, button), Num(button.GetBottom, button)
    left = Num(button.GetLeft, button)
  end
  local room = {}
  if sh and top and bottom then room.up, room.down = sh - top - 4, bottom - 4 end
  if v == "auto" then
    v = "down"
    if sh and top and bottom and (top + bottom) / 2 < sh / 2 then v = "up" end
    local other = v == "up" and "down" or "up"
    if room[v] and room[v] < ListHeight(want) and room[other] > room[v] then v = other end
  end
  if hz == "auto" then
    hz = "right"
    if sw and left and sw - left < LIST_W then hz = "left" end
  end
  local function fit(way)
    local n = want
    while n > 1 and room[way] and room[way] < ListHeight(n) do n = n - 1 end
    return n
  end
  local n = fit(v)
  if room[v] and room[v] < ListHeight(n) then -- not even one box (forced way): the other way
    local other = v == "up" and "down" or "up"
    if room[other] > room[v] then v, n = other, fit(other) end
  end
  return v, hz, n
end

local function Visible() return S().feedVisible end

local function Directions()
  local v, hz = Layout(Visible())
  return v, hz
end
ns.FeedDirections = Directions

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
  e:SetSize(ENTRY_W, ENTRY_H)
  ns.ApplyBackdrop(e)
  if e.SetBackdropColor then e:SetBackdropColor(0.08, 0.08, 0.08, 0.9) end

  -- the item: its tooltip on hover, shift-click links it in the chat
  local item = CreateFrame("Button", nil, e)
  item:SetSize(GROUP_W, ICON)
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

-- Fills box e with roll d.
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
  for k, text in ipairs(lines) do
    local fs = e.groups[k]
    if not fs then
      -- one line each, cut short when too long (a raid): the box keeps its height
      fs = NewText(e)
      fs:SetSize(GROUP_W, LINE_H)
      if fs.SetWordWrap then fs:SetWordWrap(false) end
      fs:SetPoint("TOPLEFT", e, "TOPLEFT", ENTRY_PAD, -ENTRY_PAD - ICON - 4 - (k - 1) * LINE_H)
      e.groups[k] = fs
    end
    fs:SetText(text)
  end
  e.lineCount = #lines -- for the tests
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

local function MaxOffset(total, n) return math.max(0, total - n) end

-- The scroll bar runs from the oldest roll (top) to the newest when the list opens up, the other
-- way when it opens down: the end next to the button is always the newest.
local function ScrollTo(value)
  local v, _, n = Layout(Visible())
  local max = MaxOffset(#FeedDrops(), n)
  value = math.floor(value + 0.5)
  offset = (v == "up") and (max - value) or value
  Render()
end

local function CreateScrollBar()
  local sb = CreateFrame("Slider", nil, list, ns.BACKDROP_TEMPLATE)
  sb:SetOrientation("VERTICAL")
  sb:SetWidth(SCROLL_W)
  sb:SetPoint("TOPRIGHT", list, "TOPRIGHT", -PAD + 2, -PAD - HEADER_H)
  sb:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -PAD + 2, PAD)
  if sb.SetBackdrop then
    sb:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
    sb:SetBackdropColor(0, 0, 0, 0.5)
  end
  sb:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
  local thumb = sb.GetThumbTexture and sb:GetThumbTexture()
  if thumb and thumb.SetSize then thumb:SetSize(SCROLL_W + 4, 24) end
  sb:SetValueStep(1)
  if sb.SetObeyStepOnDrag then sb:SetObeyStepOnDrag(true) end
  sb:SetScript("OnValueChanged", function(_, value)
    if not sb.updating then ScrollTo(value) end
  end)
  sb:Hide()
  return sb
end

local function CreateList()
  list = CreateFrame("Frame", "WhoRolledFeedList", UIParent, ns.BACKDROP_TEMPLATE)
  list:SetWidth(LIST_W)
  list:SetFrameStrata("MEDIUM")
  list:SetFrameLevel(25)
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
  list.scroll = CreateScrollBar()

  -- the wheel goes through older rolls, away from the button
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(_, delta)
    local v = Layout(Visible())
    offset = offset + ((v == "down") and -delta or delta)
    Render()
  end)
  list:Hide()
end

-- Lays the boxes out from the button's side; the header stays on top. The list's height only
-- depends on how many boxes fit, never on what they say.
Render = function()
  if not (list and list:IsShown()) then return end
  local v, hz, n = Layout(Visible())
  list:ClearAllPoints()
  local side = hz == "right" and "LEFT" or "RIGHT" -- the list's edge lined up with the button's
  if v == "down" then
    list:SetPoint("TOP" .. side, button, "BOTTOM" .. side, 0, -4)
  else
    list:SetPoint("BOTTOM" .. side, button, "TOP" .. side, 0, 4)
  end

  local drops = FeedDrops()
  local max = MaxOffset(#drops, n)
  offset = math.max(0, math.min(offset, max))
  local shown = {}
  for i = offset + 1, math.min(#drops, offset + n) do
    local e = GetEntry(#shown + 1)
    FillEntry(e, drops[i])
    shown[#shown + 1] = e
  end
  for k = #shown + 1, #entries do
    entries[k]:Hide()
    entries[k].drop = nil
  end

  local y = -PAD - HEADER_H
  local first, last, step = 1, #shown, 1
  if v == "up" then first, last, step = #shown, 1, -1 end -- newest at the bottom, next to the button
  for k = first, last, step do
    local e = shown[k]
    e:ClearAllPoints()
    e:SetPoint("TOPLEFT", list, "TOPLEFT", PAD, y)
    e:Show()
    y = y - ENTRY_H - GAP
  end
  if #shown == 0 then
    list.empty:ClearAllPoints()
    list.empty:SetPoint("TOPLEFT", list, "TOPLEFT", PAD + 2, y)
    list.empty:Show()
  else
    list.empty:Hide()
  end
  list:SetHeight(ListHeight(#shown))

  local sb = list.scroll
  if max > 0 then
    sb.updating = true
    sb:SetMinMaxValues(0, max)
    sb:SetValue(v == "up" and (max - offset) or offset)
    sb.updating = false
    sb:Show()
  else
    sb:Hide()
  end

  list.shownDrops = {} -- for the tests, top to bottom
  for k = first, last, step do list.shownDrops[#list.shownDrops + 1] = shown[k].drop end
end

---------------------------------------------------------------------------
-- The button
---------------------------------------------------------------------------
local function ShowProgressTooltip(self)
  local rolls = WaitingRolls()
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

-- Saved place, else right of the loot roll windows (it follows them when they are moved).
local function PlaceButton()
  button:ClearAllPoints()
  local pos = S().feedPos
  if pos then
    button:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
  elseif _G.WhoRolledRollAnchor then
    button:SetPoint("BOTTOMLEFT", _G.WhoRolledRollAnchor, "BOTTOMRIGHT", 12, 0)
  else
    button:SetPoint("BOTTOM", UIParent, "BOTTOM", 175, 300)
  end
end
ns.PlaceFeedButton = function() if button then PlaceButton() end end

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
  if #WaitingRolls() > 0 then button.watch:Show() else button.watch:Hide() end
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

function ns.SetFeedVisible(n)
  S().feedVisible = n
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

  Text(L.FEED_OPT_VISIBLE, 16)
  local vis = CreateFrame("Slider", nil, panel, "OptionsSliderTemplate")
  vis:SetPoint("TOPLEFT", panel, "TOPLEFT", 200, y - 2)
  vis:SetWidth(200)
  vis:SetMinMaxValues(1, 10)
  vis:SetValueStep(1)
  if vis.SetObeyStepOnDrag then vis:SetObeyStepOnDrag(true) end
  for _, part in ipairs({ "Low", "High", "Text" }) do
    if type(vis[part]) == "table" and vis[part].SetText then vis[part]:SetText("") end
  end
  local visValue = Text("", 412)
  vis:SetScript("OnValueChanged", function(_, v)
    v = math.floor(v + 0.5)
    visValue:SetText(v)
    if not refreshing and v ~= S().feedVisible then ns.SetFeedVisible(v) end
  end)
  refreshers[#refreshers + 1] = function()
    refreshing = true
    vis:SetValue(S().feedVisible)
    visValue:SetText(S().feedVisible)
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
