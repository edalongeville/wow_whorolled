local _, ns = ...
local RC, L = ns.RC, ns.L

local STATE_LABEL = {
  need = L.NEED, greed = L.GREED, transmog = L.TRANSMOG, pass = L.PASS, pending = L.PENDING,
}
local STATE_COLOR = {
  need = "|cff1eff00", greed = "|cffffd100", transmog = "|cffff80ff", pass = "|cff9d9d9d", pending = "|cff666666",
}
local STATE_SEQ = { "need", "transmog", "greed", "pass", "pending" }
local WIN_ICON = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t"
ns.STATE_LABEL, ns.STATE_COLOR, ns.STATE_SEQ, ns.WIN_ICON = STATE_LABEL, STATE_COLOR, STATE_SEQ, WIN_ICON
-- The game's own roll button icons (no icon for transmog: its colored label is used)
local STATE_ICON = {
  need = "|TInterface\\Buttons\\UI-GroupLoot-Dice-Up:14:14|t",
  greed = "|TInterface\\Buttons\\UI-GroupLoot-Coin-Up:14:14|t",
  pass = "|TInterface\\Buttons\\UI-GroupLoot-Pass-Up:14:14|t",
}
ns.STATE_ICON = STATE_ICON

local function Colored(name, class)
  local colors = CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS
  local c = class and colors and colors[class]
  local short = ns.ShortName(name)
  if c then
    return ("|cff%02x%02x%02x%s|r"):format(math.floor(c.r * 255), math.floor(c.g * 255), math.floor(c.b * 255), short)
  end
  return short
end

local function SortedRolls(d)
  local t = {}
  for i, r in ipairs(d.rolls) do t[i] = r end
  table.sort(t, function(a, b)
    local wa, wb = a.winner and true or false, b.winner and true or false
    if wa ~= wb then return wa end
    local sa = ns.STATE_ORDER[a.state or "pending"] or 9
    local sb = ns.STATE_ORDER[b.state or "pending"] or 9
    if sa ~= sb then return sa < sb end
    local ra, rb = a.roll or -1, b.roll or -1
    if ra ~= rb then return ra > rb end
    return (a.name or "") < (b.name or "")
  end)
  return t
end

local function ApplyBackdrop(f)
  if not f.SetBackdrop then return end
  f:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  f:SetBackdropColor(0, 0, 0, 0.85)
  f:SetBackdropBorderColor(0.5, 0.5, 0.5)
end

local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
-- shared with the list of recent rolls (Feed.lua)
ns.Colored, ns.SortedRolls = Colored, SortedRolls
ns.ApplyBackdrop, ns.BACKDROP_TEMPLATE = ApplyBackdrop, BACKDROP_TEMPLATE

---------------------------------------------------------------------------
-- A bar under each roll frame (the game's frame itself is left as it is):
--  1. the roll appears:      "5 joueurs choisissent"
--  2. players choose:        <need> 2  <greed> 1  <pass> 1
--  3. the roll is decided:   "Garzak gagne 87 <need>" (or "tout le monde a passé")
--  4. it goes away with the roll frame (or RESULT_TIME seconds later if the frame stays up).
-- The bar leaves with the roll frame when the game hides it (you chose, or the roll ended): the
-- roll goes on in the list of recent rolls (Feed.lua).
-- A click on the bar shows, to its right, who chose what.
---------------------------------------------------------------------------
local ROW_H = 14
local PAD = 6
local LIST_W = 176
local MAX_ROWS = 25     -- detail list: past that, the rest is summed up as "+N"
local BAR_H = 20
local RESULT_TIME = 10  -- a decided roll whose frame stays up: the bar goes away after this
local bars = {}         -- [rollFrame] = bar, reused for each roll the frame shows
local hooked = {}       -- [rollFrame] = true

local function NewLine(p)
  local fs = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetJustifyH("LEFT")
  if fs.SetWordWrap then fs:SetWordWrap(false) end
  return fs
end

local function ChoiceIcon(s)
  return STATE_ICON[s] or (STATE_COLOR[s] .. STATE_LABEL[s] .. "|r")
end

local function ChoiceText(r)
  local txt = ChoiceIcon(r.state or "pending")
  if r.roll then txt = txt .. " |cffffffff" .. r.roll .. "|r" end
  return txt
end

local function GroupSize()
  local n = GetNumGroupMembers()
  return (type(n) == "number" and n > 0) and n or 1
end

-- The detail list: everyone, winner first, then by choice and roll.
local function GetRow(p, i)
  local row = p.rows[i]
  if not row then
    row = {}
    row.name = NewLine(p)
    row.name:SetWidth(LIST_W - 2 * PAD - 52)
    row.choice = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.choice:SetJustifyH("RIGHT")
    p.rows[i] = row
  end
  return row
end

local function FillList(p, d)
  local entries = {}
  local pending = 0
  for _, r in ipairs(d and SortedRolls(d) or {}) do
    if (r.state or "pending") == "pending" then
      pending = pending + 1
    else
      entries[#entries + 1] = { (r.winner and (WIN_ICON .. " ") or "") .. Colored(r.name, r.class), ChoiceText(r), 1 }
    end
  end
  if pending > 0 then
    entries[#entries + 1] = { "|cff888888" .. L.PENDING .. " : " .. pending .. "|r", "", pending }
  elseif #entries == 0 then
    entries[1] = { "|cff888888" .. L.WAITING_CHOICES .. "|r", "", 0 }
  end
  if #entries > MAX_ROWS then
    local hidden = 0
    for k = #entries, MAX_ROWS, -1 do
      hidden = hidden + entries[k][3]
      entries[k] = nil
    end
    entries[MAX_ROWS] = { "|cff888888+" .. hidden .. "|r", "", hidden }
  end
  for k, e in ipairs(entries) do
    local row = GetRow(p, k)
    local y = -PAD - 1 - (k - 1) * ROW_H
    row.name:ClearAllPoints()
    row.name:SetPoint("TOPLEFT", p, "TOPLEFT", PAD + 2, y)
    row.choice:ClearAllPoints()
    row.choice:SetPoint("TOPRIGHT", p, "TOPRIGHT", -PAD - 2, y)
    row.name:SetText(e[1])
    row.choice:SetText(e[2])
    row.name:Show()
    row.choice:Show()
  end
  for k = #entries + 1, #p.rows do
    p.rows[k].name:Hide()
    p.rows[k].choice:Hide()
  end
  p:SetHeight(2 * PAD + 2 + #entries * ROW_H)
  p.shownEntries = #entries -- for the tests
end

-- What the bar says, by phase.
local function BarText(d)
  local counts, winner, chosen = {}, nil, false
  for _, r in ipairs(d and d.rolls or {}) do
    local s = r.state or "pending"
    counts[s] = (counts[s] or 0) + 1
    if s ~= "pending" then chosen = true end
    if r.winner then winner = r end
  end
  if d and d.winner then
    local name, class, roll, state = d.winner, nil, nil, nil
    if winner then class, roll, state = winner.class, winner.roll, winner.state end
    local text = roll and L.WINS:format(Colored(name, class), roll) or L.WINS_NO_ROLL:format(Colored(name, class))
    return WIN_ICON .. " " .. text .. (state and STATE_ICON[state] and (" " .. STATE_ICON[state]) or "")
  end
  if d and d.allPassed then
    return "|cff9d9d9d" .. L.ALL_PASSED_BAR .. "|r"
  end
  if chosen then
    local parts = {}
    for _, s in ipairs({ "need", "transmog", "greed", "pass" }) do
      if s ~= "transmog" or counts[s] then
        parts[#parts + 1] = ChoiceIcon(s) .. " " .. (counts[s] or 0)
      end
    end
    return table.concat(parts, "    ")
  end
  local n = counts.pending or GroupSize()
  return n == 1 and L.CHOOSING_ONE or L.CHOOSING:format(n)
end
ns.BarText = BarText -- for the tests

local function CreateBar()
  local b = CreateFrame("Button", nil, UIParent, BACKDROP_TEMPLATE)
  b:SetHeight(BAR_H)
  ApplyBackdrop(b)
  b:RegisterForClicks("LeftButtonUp")
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.text:SetPoint("LEFT", b, "LEFT", PAD, 0)
  b.text:SetPoint("RIGHT", b, "RIGHT", -PAD, 0)
  b.text:SetJustifyH("CENTER")
  if b.text.SetWordWrap then b.text:SetWordWrap(false) end

  -- above the action bars and the like: a roll window at the bottom of the screen sits on them
  b:SetFrameStrata("FULLSCREEN_DIALOG")
  b:SetFrameLevel(50)

  local list = CreateFrame("Frame", nil, b, BACKDROP_TEMPLATE)
  list:SetWidth(LIST_W)
  list:SetPoint("BOTTOMLEFT", b, "BOTTOMRIGHT", 2, 0)
  list:SetFrameStrata("DIALOG")
  ApplyBackdrop(list)
  list.rows = {}
  list:Hide()
  b.list = list

  b:SetScript("OnClick", function(self)
    self.listOpen = not self.listOpen
    ns.ApplyList(self)
  end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(L.BAR_TOOLTIP)
    if self.rollFrame and ns.AddAdviceToTooltip then ns.AddAdviceToTooltip(self.rollFrame) end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:Hide()
  return b
end

-- The detail list beside a bar: open or closed as the bar's listOpen says.
function ns.ApplyList(bar)
  if bar.listOpen and bar:IsShown() then
    FillList(bar.list, bar.drop)
    bar.list:Show()
  else
    bar.list:Hide()
  end
end

local function HideBar(bar)
  bar:Hide()
  bar.list:Hide()
end

-- Hide the bar after delay seconds, unless it has moved on to another roll by then.
local function ScheduleHide(bar, delay)
  bar.hideToken = (bar.hideToken or 0) + 1
  local token, d = bar.hideToken, bar.drop
  C_Timer.After(delay, function()
    if bar.hideToken == token and bar.drop == d then HideBar(bar) end
  end)
end

local function Finished(d)
  return d ~= nil and (d.winner ~= nil or d.allPassed == true)
end
ns.Finished = Finished

local function UpdateBar(bar)
  local d = bar.drop
  bar.text:SetText(BarText(d))
  bar:Show()
  ns.ApplyList(bar)
  if Finished(d) and not bar.finished then
    bar.finished = true
    ScheduleHide(bar, RESULT_TIME)
  end
end

local function Attach(bar, f)
  bar:ClearAllPoints()
  bar:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 0, -2)
  bar:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", 0, -2)
end

-- The bar leaves with the game's roll frame; the roll carries on in the list of recent rolls.
local function OnRollFrameHidden(f)
  local bar = bars[f]
  if bar and bar:IsShown() then HideBar(bar) end
  if ns.FeedRefresh then ns.FeedRefresh() end
end

-- f shows the roll d (nil while no data has arrived for it).
function ns.UpdateRollFrame(f, d)
  if not hooked[f] then
    f:HookScript("OnHide", function() OnRollFrameHidden(f) end)
    hooked[f] = true
  end
  local bar = bars[f]
  if not WhoRolledDB.settings.attach then
    if bar then HideBar(bar) end
    return
  end
  if not bar then
    bar = CreateBar()
    bar.rollFrame = f
    bars[f] = bar
  end
  if bar.drop ~= d or not bar:IsShown() then
    -- a new roll in this frame: start over
    bar.drop, bar.finished = d, nil
    bar.hideToken = (bar.hideToken or 0) + 1
    bar.listOpen = WhoRolledDB.settings.listAlways
    bar.list:Hide()
  end
  if f:IsShown() then Attach(bar, f) end
  UpdateBar(bar)
end
ns.bars = bars -- for the tests

-- The "always show the list" setting changed: open or close every list.
function ns.ApplyListSetting(v)
  for _, bar in pairs(bars) do
    bar.listOpen = v
    ns.ApplyList(bar)
  end
end

function ns.HideAllBars()
  for _, bar in pairs(bars) do HideBar(bar) end
end

-- A roll changed: update the bars showing it, even when their roll frame is gone.
function ns.UpdateBarsFor(d)
  for _, bar in pairs(bars) do
    if bar.drop == d and bar:IsShown() then UpdateBar(bar) end
  end
end

-- The game's open roll windows. Forever keeps them in GroupLootContainer.rollFrames; older
-- clients have GroupLootFrame1..4. Both are checked.
local function RollWindows()
  local list, seen = {}, {}
  local function add(f)
    if type(f) == "table" and f.HookScript and not seen[f] then
      seen[f] = true
      list[#list + 1] = f
    end
  end
  for i = 1, (NUM_GROUP_LOOT_FRAMES or 4) do add(_G["GroupLootFrame" .. i]) end
  local holder = _G.GroupLootContainer
  if holder and type(holder.rollFrames) == "table" then
    for _, f in pairs(holder.rollFrames) do add(f) end
  end
  -- whatever else hangs off the container and carries a roll
  if holder and type(holder.GetChildren) == "function" then
    for _, f in ipairs({ pcall(holder.GetChildren, holder) }) do
      if type(f) == "table" and f.rollID then add(f) end
    end
  end
  return list
end

-- /whorolled windows: what the addon sees of the game's roll windows (for bug reports)
function ns.DescribeWindows(print)
  local holder = _G.GroupLootContainer
  print(("GroupLootContainer: %s, rollFrames: %s, GroupLootContainer_Update: %s"):format(
    holder and "yes" or "NO", holder and type(holder.rollFrames) or "-", type(_G.GroupLootContainer_Update)))
  local list = RollWindows()
  print(("%d roll window(s) found"):format(#list))
  for i, f in ipairs(list) do
    local okID, id = pcall(function() return f.rollID end)
    print(("  #%d %s shown=%s rollID=%s bar=%s advice=%s"):format(i, tostring(f.GetName and f:GetName()),
      tostring(f:IsShown()), tostring(okID and id), ns.bars[f] and "yes" or "no", ns.adviceTags[f] and "yes" or "no"))
  end
  for i, f in ipairs(list) do
    local bar = ns.bars[f]
    if bar then
      print(("  bar #%d: shown=%s strata=%s level=%s alpha=%s left=%s bottom=%s width=%s text=%s"):format(i,
        tostring(bar:IsShown()), tostring(bar:GetFrameStrata()), tostring(bar:GetFrameLevel()),
        tostring(bar:GetAlpha()), tostring(bar:GetLeft()), tostring(bar:GetBottom()), tostring(bar:GetWidth()),
        tostring(bar.text:GetText())))
    end
  end
  local n = 0
  for _ in pairs(RC.active) do n = n + 1 end
  print(("active rolls known: %d, source: %s"):format(n, tostring(WhoRolledDB.settings.source)))
end

local containerHooked = false
local showHooked = {}
function ns.RefreshRollFrames()
  ns.ApplyRollPosition()
  if not containerHooked and type(_G.GroupLootContainer_Update) == "function" then
    hooksecurefunc("GroupLootContainer_Update", ns.RefreshRollFramesSoon)
    containerHooked = true
  end
  for _, f in ipairs(RollWindows()) do
    if not showHooked[f] then
      f:HookScript("OnShow", ns.RefreshRollFramesSoon)
      showHooked[f] = true
    end
    local ok, id = pcall(function() return f.rollID end)
    if ok and id and f:IsShown() then
      local d = RC:DropForRoll(id)
      ns.UpdateRollFrame(f, d)
      local okLink, link = pcall(GetLootRollItemLink, id)
      ns.ShowAdvice(f, (okLink and link) or (d and d.link))
    end
  end
end

function ns.RefreshRollFramesSoon()
  C_Timer.After(0, ns.RefreshRollFrames)
end

---------------------------------------------------------------------------
-- Moving the roll frames: a draggable anchor (/whorolled move). The game's
-- loot roll container (or the first roll frame on clients without one) is
-- pinned to it, and the panels follow because they hang off the roll frames.
---------------------------------------------------------------------------
local anchor
local pinning = false
-- Where the roll windows go until you move them: well above the action bars, with room for
-- the bar under each one. (The game's own spot is low, on top of the bars.)
local DEFAULT_POS = { "BOTTOM", "BOTTOM", 0, 300 }
local function RollPos()
  return WhoRolledDB.settings.rollPos or DEFAULT_POS
end

local function RollRoot()
  return _G.GroupLootContainer or _G.GroupLootFrame1
end

-- A "Center horizontally" button at the bottom of a move box: puts the box in the middle of the
-- screen's width, at the same height, then saves it through the box's OnDragStop.
local function AddCenterButton(box)
  local b = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
  b:SetSize(170, 20)
  b:SetPoint("BOTTOM", box, "BOTTOM", 0, 6)
  b:SetText(L.MOVE_CENTER)
  b:SetScript("OnClick", function()
    local bottom = box:GetBottom()
    if not bottom then
      local _, _, _, _, y = box:GetPoint(1)
      bottom = y or 0
    end
    box:ClearAllPoints()
    box:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, bottom)
    box:GetScript("OnDragStop")(box)
  end)
  box.center = b
  return b
end

local function CreateAnchor()
  anchor = CreateFrame("Frame", "WhoRolledRollAnchor", UIParent, BACKDROP_TEMPLATE)
  anchor:SetSize(280, 66)
  anchor:SetFrameStrata("DIALOG")
  anchor:SetMovable(true)
  anchor:SetClampedToScreen(true)
  anchor:EnableMouse(true)
  anchor:RegisterForDrag("LeftButton")
  ApplyBackdrop(anchor)
  if anchor.SetBackdropColor then anchor:SetBackdropColor(0.1, 0.4, 0.1, 0.8) end
  anchor.text = anchor:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  anchor.text:SetPoint("TOP", anchor, "TOP", 0, -8)
  anchor.text:SetText(L.MOVE_LABEL)
  -- close button = lock, so nothing has to be typed
  local close = CreateFrame("Button", nil, anchor, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", 2, 2)
  close:SetScript("OnClick", function() ns.ToggleMove() end)
  anchor:SetScript("OnDragStart", anchor.StartMoving)
  anchor:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint(1)
    WhoRolledDB.settings.rollPos = { point, relPoint, x, y }
    ns.ApplyRollPosition()
  end)
  AddCenterButton(anchor)
  anchor:Hide()
end

local function PlaceAnchor()
  if not anchor then CreateAnchor() end
  anchor:ClearAllPoints()
  local pos = RollPos()
  anchor:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
end

local function Pin(frame)
  if pinning then return end
  pinning = true
  frame:ClearAllPoints()
  frame:SetPoint("BOTTOM", anchor, "BOTTOM", 0, 0)
  pinning = false
end

local hookedRoot
function ns.ApplyRollPosition()
  PlaceAnchor()
  local root = RollRoot()
  if not root then return end
  if hookedRoot ~= root and hooksecurefunc then
    -- the game re-positions the container; put it back on our anchor each time
    hooksecurefunc(root, "SetPoint", function(frame)
      if not pinning then Pin(frame) end
    end)
    hookedRoot = root
  end
  Pin(root)
end

---------------------------------------------------------------------------
-- Moving the "you won" notification: the game shows it in AlertFrame, the
-- holder of its pop-up notifications (they stack up from it). Once a place is
-- chosen, AlertFrame is pinned to a second (blue) anchor, shown with the green
-- one; until then it is left where the game puts it.
---------------------------------------------------------------------------
local alertAnchor
local alertPinning = false
local alertHooked = false
local alertGamePoints -- where the game had AlertFrame, to give it back on reset
local ALERT_FALLBACK_POS = { "BOTTOM", "BOTTOM", 0, 128 }

local function AlertRoot()
  return _G.AlertFrame
end

-- Where the blue box sits: the saved place, else where the game has its notifications.
local function AlertPos()
  local saved = WhoRolledDB.settings.alertPos
  if saved then return saved end
  local root = AlertRoot()
  if root and root.GetPoint then
    local point, rel, relPoint, x, y = root:GetPoint(1)
    if point and (rel == nil or rel == UIParent) then return { point, relPoint or point, x or 0, y or 0 } end
  end
  return ALERT_FALLBACK_POS
end

local function CreateAlertAnchor()
  alertAnchor = CreateFrame("Frame", "WhoRolledAlertAnchor", UIParent, BACKDROP_TEMPLATE)
  alertAnchor:SetSize(280, 90) -- about the size of the game's "you won" notification
  alertAnchor:SetFrameStrata("DIALOG")
  alertAnchor:SetMovable(true)
  alertAnchor:SetClampedToScreen(true)
  alertAnchor:EnableMouse(true)
  alertAnchor:RegisterForDrag("LeftButton")
  ApplyBackdrop(alertAnchor)
  if alertAnchor.SetBackdropColor then alertAnchor:SetBackdropColor(0.1, 0.25, 0.55, 0.8) end
  alertAnchor.text = alertAnchor:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  alertAnchor.text:SetPoint("TOP", alertAnchor, "TOP", 0, -14)
  alertAnchor.text:SetText(L.MOVE_ALERT_LABEL)
  local close = CreateFrame("Button", nil, alertAnchor, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", alertAnchor, "TOPRIGHT", 2, 2)
  close:SetScript("OnClick", function() ns.ToggleMove() end)
  alertAnchor:SetScript("OnDragStart", alertAnchor.StartMoving)
  alertAnchor:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint(1)
    WhoRolledDB.settings.alertPos = { point, relPoint, x, y }
    ns.ApplyAlertPosition()
  end)
  AddCenterButton(alertAnchor)
  alertAnchor:Hide()
end

local function PlaceAlertAnchor()
  if not alertAnchor then CreateAlertAnchor() end
  local pos = AlertPos()
  alertAnchor:ClearAllPoints()
  alertAnchor:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
end

local function PinAlert(frame)
  if alertPinning or not WhoRolledDB.settings.alertPos then return end
  alertPinning = true
  frame:ClearAllPoints()
  frame:SetPoint("BOTTOM", alertAnchor, "BOTTOM", 0, 0)
  alertPinning = false
end

function ns.ApplyAlertPosition()
  local root = AlertRoot()
  if not root then return end
  if not alertGamePoints and root.GetPoint then
    alertGamePoints = {}
    for i = 1, (root.GetNumPoints and root:GetNumPoints()) or 1 do
      local p = { root:GetPoint(i) }
      if p[1] then alertGamePoints[#alertGamePoints + 1] = p end
    end
  end
  if not WhoRolledDB.settings.alertPos then return end -- the game's own place
  PlaceAlertAnchor()
  if not alertHooked and hooksecurefunc then
    -- the game re-positions it; put it back on our anchor each time (does nothing after a reset)
    hooksecurefunc(root, "SetPoint", function(frame)
      if not alertPinning then PinAlert(frame) end
    end)
    alertHooked = true
  end
  PinAlert(root)
end

function ns.IsMoving()
  return anchor ~= nil and anchor:IsShown()
end

function ns.ToggleMove()
  PlaceAnchor()
  if anchor:IsShown() then
    anchor:Hide()
    if alertAnchor then alertAnchor:Hide() end
    ns.Print(L.MOVE_LOCKED)
  else
    anchor:Show()
    if AlertRoot() then
      PlaceAlertAnchor()
      alertAnchor:Show()
    end
    ns.Print(L.MOVE_UNLOCKED)
  end
end

function ns.ResetRollPosition()
  WhoRolledDB.settings.rollPos = nil
  if anchor then anchor:Hide() end
  local root = AlertRoot()
  if WhoRolledDB.settings.alertPos and root then
    WhoRolledDB.settings.alertPos = nil
    -- the notifications go back to the game's place now (the hook does nothing without a saved place)
    if alertGamePoints and #alertGamePoints > 0 then
      alertPinning = true
      root:ClearAllPoints()
      for _, p in ipairs(alertGamePoints) do root:SetPoint(unpack(p)) end
      alertPinning = false
    end
  end
  WhoRolledDB.settings.alertPos = nil
  if alertAnchor then alertAnchor:Hide() end
  ns.Print(L.MOVE_RESET)
end

---------------------------------------------------------------------------
-- History window
---------------------------------------------------------------------------
local win, smf

local function DropLines(d)
  local head = "|cff888888" .. date("%H:%M", d.time) .. "|r " .. (d.link or "?")
  if d.winner then
    local class
    for _, r in ipairs(d.rolls) do if r.name == d.winner then class = r.class end end
    head = head .. "  " .. WIN_ICON .. " " .. Colored(d.winner, class)
  elseif d.allPassed then
    head = head .. "  |cff9d9d9d" .. L.ALL_PASSED .. "|r"
  end
  if d.encounterName then head = head .. "  |cff888888(" .. d.encounterName .. ")|r" end

  local groups = {}
  for _, r in ipairs(SortedRolls(d)) do
    local s = r.state or "pending"
    groups[s] = groups[s] or {}
    local g = groups[s]
    g[#g + 1] = Colored(r.name, r.class) .. (r.roll and (" " .. r.roll) or "")
  end
  local parts = {}
  for _, s in ipairs(STATE_SEQ) do
    if groups[s] then
      parts[#parts + 1] = STATE_COLOR[s] .. STATE_LABEL[s] .. "|r : " .. table.concat(groups[s], ", ")
    end
  end
  return head, #parts > 0 and ("     " .. table.concat(parts, "    ")) or nil
end

function ns.RenderHistory()
  if not (win and win:IsShown()) then return end
  smf:Clear()
  local h = WhoRolledDB.history
  if #h == 0 then
    smf:AddMessage("|cff888888" .. L.HISTORY_EMPTY .. "|r")
    return
  end
  for i = math.max(1, #h - 150), #h do
    local head, detail = DropLines(h[i])
    smf:AddMessage(head)
    if detail then smf:AddMessage(detail) end
  end
  smf:ScrollToBottom()
end

local function CreateHistory()
  win = CreateFrame("Frame", "WhoRolledHistoryFrame", UIParent, "BasicFrameTemplateWithInset")
  win:SetSize(520, 340)
  win:SetPoint("CENTER")
  win:SetFrameStrata("DIALOG")
  win:SetMovable(true)
  win:SetResizable(true)
  win:EnableMouse(true)
  win:SetClampedToScreen(true)
  win:RegisterForDrag("LeftButton")
  win:SetScript("OnDragStart", win.StartMoving)
  win:SetScript("OnDragStop", win.StopMovingOrSizing)
  win:SetScript("OnShow", ns.RenderHistory)
  tinsert(UISpecialFrames, "WhoRolledHistoryFrame") -- close with Escape

  local title = win.TitleText or win.title
  if not title then
    title = win:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
  end
  title:SetText(L.HISTORY_TITLE)

  smf = CreateFrame("ScrollingMessageFrame", nil, win)
  smf:SetPoint("TOPLEFT", 12, -32)
  smf:SetPoint("BOTTOMRIGHT", -12, 12)
  smf:SetFontObject(GameFontHighlightSmall)
  smf:SetJustifyH("LEFT")
  smf:SetFading(false)
  smf:SetMaxLines(1000)
  smf:SetHyperlinksEnabled(true)
  smf:EnableMouseWheel(true)
  smf:SetScript("OnMouseWheel", function(self, delta)
    if delta > 0 then self:ScrollUp() else self:ScrollDown() end
  end)
  smf:SetScript("OnHyperlinkEnter", function(self, link)
    GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
    GameTooltip:SetHyperlink(link)
    GameTooltip:Show()
  end)
  smf:SetScript("OnHyperlinkLeave", function() GameTooltip:Hide() end)
  smf:SetScript("OnHyperlinkClick", function(self, link, text, button)
    SetItemRef(link, text, button, self) -- shift-click links the item in chat
  end)

  -- Resize grip
  local grip = CreateFrame("Button", nil, win)
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", -4, 4)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetScript("OnMouseDown", function() win:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function() win:StopMovingOrSizing(); ns.RenderHistory() end)

  win:Hide()
end

function ns.ToggleHistory()
  if not win then CreateHistory() end
  win:SetShown(not win:IsShown())
end

---------------------------------------------------------------------------
-- Change notifications from Core
---------------------------------------------------------------------------
local testFrames = {} -- pool of fake roll frames, each with .drop

function ns.OnDropChanged(d)
  ns.RefreshRollFrames()
  ns.UpdateBarsFor(d)
  if d.test then
    for _, f in ipairs(testFrames) do
      if f.drop == d and f:IsShown() then ns.UpdateRollFrame(f, d) end
    end
  end
  ns.RenderHistory()
  if ns.FeedOnDropChanged then ns.FeedOnDropChanged(d) end
end

-- Is the roll d still in one of the roll windows on screen (the game's or a test one)?
function ns.DropOnScreen(d)
  for _, f in ipairs(testFrames) do
    if f.drop == d and f:IsShown() then return true end
  end
  for _, f in ipairs(RollWindows()) do
    if f:IsShown() then
      local ok, id = pcall(function() return f.rollID end)
      if ok and id and RC:DropForRoll(id) == d then return true end
    end
  end
  return false
end

---------------------------------------------------------------------------
-- Test mode: fake roll frames that fill up over a few seconds
---------------------------------------------------------------------------
ns.MAX_TEST_ROLLS = 10
-- { item ID, name used when the client has not cached the item yet, quality colour }
-- Test rolls: gear of each quality and crafting materials, picked at random (PickTestItems).
-- { itemID, name until the game has the item, quality }
local TEST_ITEMS = {
  { 6948, L.ITEM_HEARTHSTONE, 1 },   -- common
  { 1121, L.ITEM_LYNX_FEET, 2 },     -- uncommon
  { 6504, L.ITEM_WINGBLADE, 3 },     -- rare
  { 18832, L.ITEM_BRUTALITY_BLADE, 4 }, -- epic
}
local CRAFT_ITEMS = {
  { 2770, L.ITEM_COPPER_ORE, 1 },
  { 2589, L.ITEM_LINEN, 1 },
  { 4306, L.ITEM_SILK, 1 },
  { 4338, L.ITEM_MAGEWEAVE, 1 },
  { 765, L.ITEM_SILVERLEAF, 1 },
  { 2447, L.ITEM_PEACEBLOOM, 1 },
}
local QUALITY_RGB = { -- used when the client has no ITEM_QUALITY_COLORS
  [0] = { 0.62, 0.62, 0.62 }, [1] = { 1, 1, 1 }, [2] = { 0.12, 1, 0 },
  [3] = { 0, 0.44, 0.87 }, [4] = { 0.64, 0.21, 0.93 }, [5] = { 1, 0.5, 0 },
}
local function QualityColor(q)
  local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
  if c then return c.r, c.g, c.b end
  local t = QUALITY_RGB[q] or QUALITY_RGB[1]
  return t[1], t[2], t[3]
end

-- The items of a test run: picked at random from all of them, none twice until they have all
-- been used (a run of more than the pool starts over with a new shuffle).
local function PickTestItems(count)
  local pool = {}
  for _, item in ipairs(TEST_ITEMS) do pool[#pool + 1] = item end
  for _, item in ipairs(CRAFT_ITEMS) do pool[#pool + 1] = item end
  local picks, bag = {}, {}
  while #picks < count do
    if #bag == 0 then
      for k, item in ipairs(pool) do bag[k] = item end
    end
    picks[#picks + 1] = table.remove(bag, math.random(#bag))
  end
  return picks
end

local TEST_DURATION = 15 -- seconds to choose, like a real roll's timer
local TEST_LINGER = 5    -- seconds a finished test roll stays on screen

-- The game's roll window on the Forever client: its size, how far apart it stacks them
-- (GroupLootContainer.reservedSize), and its art (the loot toast texture, the roll button atlases;
-- older files when an atlas is missing).
local WIN_W, WIN_H = 277, 67
local SLOT_H = 100
local TOAST = "Interface\\LootFrame\\LootToast"
local ROLL_BUTTONS = { -- choice, atlas, fallback file, label, x, y
  { "need", "lootroll-toast-icon-need", "Interface\\Buttons\\UI-GroupLoot-Dice", L.NEED, 202, -7 },
  { "greed", "lootroll-toast-icon-greed", "Interface\\Buttons\\UI-GroupLoot-Coin", L.GREED, 202, -34 },
  { "pass", "lootroll-toast-icon-pass", "Interface\\Buttons\\UI-GroupLoot-Pass", L.PASS, 240, -5 },
}

local function HasAtlas(name)
  if not (C_Texture and C_Texture.GetAtlasInfo) then return false end
  local ok, info = pcall(C_Texture.GetAtlasInfo, name)
  return ok and info ~= nil
end

local function SetArt(tex, atlas, file)
  if atlas and HasAtlas(atlas) then tex:SetAtlas(atlas) else tex:SetTexture(file) end
end

-- Item link for a test roll. The global GetItemInfo errors on the Forever client, so C_Item is
-- tried first and every call is protected; a built link is the fallback.
local function TestItemLink(item)
  local getters = { C_Item and C_Item.GetItemInfo, GetItemInfo }
  for i = 1, 2 do
    local get = getters[i]
    if get then
      local ok, _, link = pcall(get, item[1])
      if ok and link then return link end
    end
  end
  local r, g, b = QualityColor(item[3])
  local hex = ("ff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
  return ("|c%s|Hitem:%d::::::::1:::::::|h[%s]|h|r"):format(hex, item[1], item[2])
end

local function ItemIcon(itemID)
  local getters = { C_Item and C_Item.GetItemIconByID, GetItemIcon }
  for i = 1, 2 do
    local get = getters[i]
    if get then
      local ok, icon = pcall(get, itemID)
      if ok and icon then return icon end
    end
  end
  return "Interface\\Icons\\INV_Misc_QuestionMark"
end
ns.ItemIcon = ItemIcon

local TestChoose -- defined below

local SLIDE_SPEED = 400 -- pixels per second
local restacking = false -- a new test run is hiding the old windows: nothing to slide

local function PlaceAt(f, y)
  f.y = y
  f:ClearAllPoints()
  f:SetPoint("CENTER", f.base, "BOTTOM", 0, y)
end

local function SlotY(f, slot)
  return f.baseY + SLOT_H * (slot - 0.5)
end

-- Moves a window one frame's worth towards its slot.
function ns.SlideStep(f, elapsed)
  local step = SLIDE_SPEED * elapsed
  local gap = f.targetY - f.y
  if math.abs(gap) <= step then PlaceAt(f, f.targetY) else PlaceAt(f, f.y + (gap > 0 and step or -step)) end
end

-- The test windows still up take the lowest slots, in the order they came, and slide there.
function ns.RestackTests()
  local up = {}
  for _, f in ipairs(testFrames) do
    if f:IsShown() and f.slot then up[#up + 1] = f end
  end
  table.sort(up, function(a, b) return a.slot < b.slot end)
  for k, f in ipairs(up) do
    f.slot = k
    f.targetY = SlotY(f, k)
  end
end

-- A test roll window, drawn like the game's own with the game's art (the game's real windows
-- are never touched). Its Need / Greed / Pass buttons play the test.
local function GetTestFrame(i)
  local f = testFrames[i]
  if f then return f end
  f = CreateFrame("Frame", nil, UIParent)
  f:SetSize(WIN_W, WIN_H)
  f:SetFrameStrata("MEDIUM")
  f:SetFrameLevel(20)

  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetTexture(TOAST)
  bg:SetTexCoord(0.28222656, 0.55273438, 0.30859375, 0.57031250)
  bg:SetAllPoints(f)
  f.border = f:CreateTexture(nil, "BORDER")
  f.border:SetTexture(TOAST)
  f.border:SetTexCoord(0.00097656, 0.28027344, 0.43750000, 0.73437500)
  f.border:SetSize(WIN_W + 9, WIN_H + 9)
  f.border:SetPoint("CENTER", f, "CENTER", 0, 0)

  -- the item: tooltip on hover, shift-click links it
  local icon = CreateFrame("Button", nil, f)
  icon:SetSize(34, 34)
  icon:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -11)
  f.iconTex = icon:CreateTexture(nil, "ARTWORK")
  f.iconTex:SetAllPoints(icon)
  f.iconBorder = icon:CreateTexture(nil, "OVERLAY")
  f.iconBorder:SetTexture("Interface\\Common\\WhiteIconFrame")
  f.iconBorder:SetAllPoints(icon)
  icon:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    pcall(GameTooltip.SetHyperlink, GameTooltip, f.link)
    GameTooltip:Show()
  end)
  icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
  icon:SetScript("OnClick", function(self, button)
    if f.link then SetItemRef(f.link, f.link, button, self) end
  end)
  f.icon = icon

  f.name = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  f.name:SetSize(125, 30)
  f.name:SetPoint("TOPLEFT", f, "TOPLEFT", 60, -15)
  f.name:SetJustifyH("LEFT")
  if f.name.SetJustifyV then f.name:SetJustifyV("MIDDLE") end

  f.buttons = {}
  for k, b in ipairs(ROLL_BUTTONS) do
    local btn = CreateFrame("Button", nil, f)
    btn:SetSize(32, 32)
    btn:SetPoint("TOPLEFT", f, "TOPLEFT", b[5], b[6])
    btn:SetFrameLevel(f:GetFrameLevel() + 5)
    btn.art = btn:CreateTexture(nil, "ARTWORK")
    btn.art:SetAllPoints(btn)
    SetArt(btn.art, b[2] .. "-up", b[3] .. "-Up")
    local glow = btn:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints(btn)
    SetArt(glow, b[2] .. "-up", b[3] .. "-Up")
    glow:SetBlendMode("ADD")
    glow:SetAlpha(0.5)
    btn.choice = b[1]
    btn:SetScript("OnClick", function() TestChoose(f, b[1]) end)
    btn:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(b[4])
      GameTooltip:AddLine(L.TEST_TOOLTIP, 0.7, 0.7, 0.7)
      GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.buttons[k] = btn
  end

  -- the timer, tucked under the window's art like the game's
  local bar = CreateFrame("StatusBar", nil, f)
  bar:SetSize(190, 8)
  bar:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 3, 2)
  bar:SetFrameLevel(19)
  bar:SetStatusBarTexture("Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar")
  bar:SetStatusBarColor(1, 1, 0)
  bar:SetMinMaxValues(0, 1)
  local barBg = bar:CreateTexture(nil, "BACKGROUND")
  barBg:SetAllPoints(bar)
  barBg:SetColorTexture(0, 0, 0)
  f.bar = bar

  -- so a test roll is never mistaken for a real one
  local tag = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  tag:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 4)
  tag:SetText(L.TEST_TAG)

  f:SetScript("OnUpdate", function(self, elapsed)
    if self.targetY and self.y ~= self.targetY then ns.SlideStep(self, elapsed or 0) end
    if not self.deadline then return end
    local left = self.deadline - GetTime()
    self.bar:SetValue(math.max(0, left / TEST_DURATION))
    if left <= 0 then ns.TestTimeout(self) end
  end)
  -- a finished roll leaves: the ones above slide down into the free slots
  f:HookScript("OnHide", function()
    if not restacking then ns.RestackTests() end
    if ns.FeedRefresh then ns.FeedRefresh() end
  end)

  testFrames[i] = f
  return f
end

-- Shows the item on a test window: icon, then the name, the icon's edge and the window's border
-- in the colour of its quality, like the game's.
local function ShowTestItem(f, item, link)
  f.link = link
  f.iconTex:SetTexture(ItemIcon(item[1]))
  local r, g, b = QualityColor(item[3])
  f.name:SetText(link:match("|h%[(.-)%]|h") or item[2])
  f.name:SetTextColor(r, g, b)
  f.border:SetVertexColor(r, g, b)
  f.iconBorder:SetVertexColor(r, g, b)
end
ns.testFrames = testFrames -- for the tests

local function SetButtonsEnabled(f, enabled)
  for _, btn in ipairs(f.buttons) do
    if enabled then btn:Enable() else btn:Disable() end
    if btn.art.SetDesaturated then btn.art:SetDesaturated(not enabled) end
    btn.art:SetAlpha(enabled and 1 or 0.5)
  end
end

-- the best need wins, else the best greed, else everyone passed
local function Resolve(f)
  local d = f.drop
  if f.resolved then return end
  f.resolved = true
  f.deadline = nil
  SetButtonsEnabled(f, false)
  local best
  for _, want in ipairs({ "need", "greed" }) do
    for _, r in ipairs(d.rolls) do
      if r.state == want then
        r.roll = math.random(1, 100)
        if not best or r.roll > best.roll then best = r end
      end
    end
    if best then break end
  end
  if best then
    best.winner = true
    d.winner = best.name
  else
    d.allPassed = true
  end
  ns.OnDropChanged(d)
  -- leaves with its bar, so the slot frees up all at once
  C_Timer.After(TEST_LINGER, function()
    if f.drop == d then f:Hide() end
  end)
end

local function ResolveIfDone(f)
  for _, r in ipairs(f.drop.rolls) do
    if (r.state or "pending") == "pending" then return end
  end
  Resolve(f)
end

-- Your choice on a test roll: the buttons work like the real ones.
-- The slow player of a test roll chooses now (see RunTest).
local function LateChoice(f)
  local late = f.late
  if not late or f.resolved then return end
  f.late = nil
  RC:SetRoll(f.drop, late[1], nil, late[2])
  ns.OnDropChanged(f.drop)
end

TestChoose = function(f, choice)
  if f.resolved or f.mine then return end
  f.mine = choice
  SetButtonsEnabled(f, false)
  RC:SetRoll(f.drop, UnitName("player"), nil, choice)
  ns.OnDropChanged(f.drop)
  if f.late then
    local d = f.drop
    C_Timer.After(ns.TEST_LATE, function()
      if f.drop ~= d then return end
      LateChoice(f)
      ResolveIfDone(f)
    end)
  end
  ResolveIfDone(f)
end
ns.TestChoose = TestChoose

-- Time is up: like a real roll, no choice means pass.
function ns.TestTimeout(f)
  if f.resolved then return end
  if not f.mine then
    f.mine = "pass"
    RC:SetRoll(f.drop, UnitName("player"), nil, "pass")
  end
  LateChoice(f)
  Resolve(f)
end

-- What the other players choose on fake roll n: varied from one roll to the next, so a need win,
-- a greed win and everyone passing all show up.
local CAST = { { "Arwyn", "PALADIN" }, { "Brogar", "WARRIOR" }, { "Célia", "PRIEST" }, { "Dorn", "HUNTER" } }
local CHOICES = {
  { "pass", "pass", "need", "greed" },
  { "greed", "pass", "greed", "pass" },
  { "pass", "pass", "pass", "pass" },
  { "greed", "need", "pass", "need" },
}

local testRun = 0
-- The last fake player chooses this long after you, like a slow player in a real group: the roll
-- then goes on after your choice for a while (the watch on the recent rolls button, its tooltip).
ns.TEST_LATE = 4

function ns.RunTest(count)
  count = math.max(1, math.min(ns.MAX_TEST_ROLLS, math.floor(tonumber(count) or 1)))
  testRun = testRun + 1
  local run = testRun

  restacking = true
  for _, f in ipairs(testFrames) do
    f:Hide()
    f.slot = nil
  end
  restacking = false

  local me, myClass = UnitName("player"), select(2, UnitClass("player"))
  local picks = PickTestItems(count)

  -- stack the fake rolls upwards from where real rolls appear
  PlaceAnchor()
  local base, baseY = anchor, 0

  for i = 1, count do
    local f = GetTestFrame(i)
    local item = picks[i]
    local link = TestItemLink(item)
    -- stacked like the game's: one slot of SLOT_H each, room for the bar in between
    f.base, f.baseY, f.slot = base, baseY, i
    PlaceAt(f, SlotY(f, i))
    f.targetY = f.y
    ShowTestItem(f, item, link)
    ns.ShowAdvice(f, link)

    local d = RC:NewDrop("test:" .. run .. ":" .. i .. ":" .. time(), link)
    d.test = true
    d.encounterName = "Test"
    f.drop, f.mine, f.resolved = d, nil, nil
    RC:SetRoll(d, me, myClass, "pending")
    for _, c in ipairs(CAST) do RC:SetRoll(d, c[1], c[2], "pending") end
    SetButtonsEnabled(f, true)
    local delay = 0.3 * (i - 1) -- rolls start one after the other
    f.deadline = GetTime() + delay + TEST_DURATION
    f.bar:SetValue(1)
    f:Show()
    ns.OnDropChanged(d)

    local choices = CHOICES[(i - 1) % #CHOICES + 1]
    f.late = { CAST[#CAST][1], choices[#CAST] }
    for j = 1, #CAST - 1 do
      local c = CAST[j]
      C_Timer.After(delay + 0.6 * j, function()
        if f.drop ~= d or f.resolved then return end -- a newer test took the frame
        RC:SetRoll(d, c[1], nil, choices[j])
        ns.OnDropChanged(d)
        ResolveIfDone(f)
      end)
    end
  end
  return run
end
