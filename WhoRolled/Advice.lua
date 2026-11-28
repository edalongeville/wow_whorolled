local _, ns = ...
local L = ns.L

---------------------------------------------------------------------------
-- Recommendation: Need or Greed for your own character, shown next to each
-- roll window. Built from what the game tells addons about you (class, level,
-- professions, the gear you wear) and the spec you pick in the options, since
-- Forever may not give addons your talents.
--
--   * Can't use it (armour or weapon your class can't use, a lighter armour
--     type than yours): Greed. Gear above your level is judged like the rest
--     (keeping gear for later is common) and says from which level.
--   * Gear: a score for the item (each stat times what your spec values it)
--     against the score of what you wear in that slot. Better: Need.
--   * A recipe for one of your professions: Need.
--   * Anything else (materials included, with a note when one of your
--     professions uses them): Greed.
--
-- The stat values are rough levelling values written for this addon, not a
-- simulation. /whorolled advice [item] prints the working in the chat.
---------------------------------------------------------------------------

local UPGRADE_MIN = 2 -- % better than what you wear to call it an upgrade

-- Stat names the game uses in GetItemStats, grouped under short keys.
local STAT_KEYS = {
  STR = { "ITEM_MOD_STRENGTH_SHORT" },
  AGI = { "ITEM_MOD_AGILITY_SHORT" },
  STA = { "ITEM_MOD_STAMINA_SHORT" },
  INT = { "ITEM_MOD_INTELLECT_SHORT" },
  SPI = { "ITEM_MOD_SPIRIT_SHORT" },
  AP = { "ITEM_MOD_ATTACK_POWER_SHORT", "ITEM_MOD_MELEE_ATTACK_POWER_SHORT" },
  RAP = { "ITEM_MOD_RANGED_ATTACK_POWER_SHORT" },
  SP = { "ITEM_MOD_SPELL_POWER_SHORT", "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT" },
  HEAL = { "ITEM_MOD_SPELL_HEALING_DONE_SHORT" },
  CRIT = { "ITEM_MOD_CRIT_RATING_SHORT", "ITEM_MOD_CRIT_MELEE_RATING_SHORT", "ITEM_MOD_CRIT_RANGED_RATING_SHORT" },
  HIT = { "ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_HIT_MELEE_RATING_SHORT", "ITEM_MOD_HIT_RANGED_RATING_SHORT" },
  SPCRIT = { "ITEM_MOD_CRIT_SPELL_RATING_SHORT" },
  SPHIT = { "ITEM_MOD_HIT_SPELL_RATING_SHORT" },
  MP5 = { "ITEM_MOD_MANA_REGENERATION_SHORT", "ITEM_MOD_POWER_REGEN0_SHORT" },
  DEF = { "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT" },
  ARMOR = { "RESISTANCE0_NAME" },
  DPS = { "ITEM_MOD_DAMAGE_PER_SECOND_SHORT" },
}

-- What each spec values, per point. DPS is a melee weapon's damage per second, RDPS a ranged
-- one's (or a wand's).
local MELEE = { STR = 1, AGI = 0.7, STA = 0.5, AP = 0.5, CRIT = 12, HIT = 10, ARMOR = 0.02, DPS = 5 }
local TANK = { STA = 1, STR = 0.6, AGI = 0.6, DEF = 1.2, ARMOR = 0.1, HIT = 4, DPS = 2 }
local HEALER = { INT = 1, SPI = 0.6, STA = 0.3, HEAL = 0.9, SP = 0.4, MP5 = 2, SPCRIT = 8, ARMOR = 0.01, RDPS = 1 }
local CASTER = { INT = 0.9, SPI = 0.5, STA = 0.5, SP = 1, SPCRIT = 10, SPHIT = 10, MP5 = 1, ARMOR = 0.01, RDPS = 3 }

local SPECS = {
  WARRIOR = {
    { "ARMS", MELEE },
    { "FURY", MELEE },
    { "PROTECTION", TANK },
  },
  PALADIN = {
    { "HOLY", { INT = 1, SPI = 0.4, STA = 0.3, HEAL = 0.9, SP = 0.6, MP5 = 2, SPCRIT = 10, ARMOR = 0.01 } },
    { "PROTECTION", { STA = 1, STR = 0.6, AGI = 0.5, INT = 0.4, SP = 0.5, DEF = 1.2, ARMOR = 0.1, DPS = 2 } },
    { "RETRIBUTION", { STR = 1, AGI = 0.6, STA = 0.5, INT = 0.3, AP = 0.5, CRIT = 12, HIT = 10, ARMOR = 0.02, DPS = 6 } },
  },
  HUNTER = {
    { "BEAST_MASTERY", { AGI = 1, STA = 0.4, INT = 0.3, RAP = 0.5, AP = 0.1, CRIT = 12, HIT = 12, ARMOR = 0.01, RDPS = 4, DPS = 0.5 } },
    { "MARKSMANSHIP", { AGI = 1, STA = 0.3, INT = 0.3, RAP = 0.5, AP = 0.1, CRIT = 12, HIT = 12, ARMOR = 0.01, RDPS = 5, DPS = 0.5 } },
    { "SURVIVAL", { AGI = 1, STA = 0.5, INT = 0.3, RAP = 0.5, AP = 0.2, CRIT = 12, HIT = 12, ARMOR = 0.01, RDPS = 4, DPS = 1 } },
  },
  ROGUE = {
    { "ASSASSINATION", { AGI = 1, STR = 0.5, STA = 0.4, AP = 0.5, CRIT = 12, HIT = 12, ARMOR = 0.01, DPS = 6 } },
    { "COMBAT", { AGI = 1, STR = 0.5, STA = 0.4, AP = 0.5, CRIT = 12, HIT = 12, ARMOR = 0.01, DPS = 6 } },
    { "SUBTLETY", { AGI = 1, STR = 0.5, STA = 0.4, AP = 0.5, CRIT = 12, HIT = 12, ARMOR = 0.01, DPS = 6 } },
  },
  PRIEST = {
    { "DISCIPLINE", HEALER },
    { "HOLY", HEALER },
    { "SHADOW", { INT = 0.8, SPI = 0.6, STA = 0.5, SP = 1, SPCRIT = 8, SPHIT = 10, MP5 = 1.5, ARMOR = 0.01, RDPS = 3 } },
  },
  SHAMAN = {
    { "ELEMENTAL", { INT = 1, SPI = 0.3, STA = 0.4, SP = 1, SPCRIT = 10, SPHIT = 10, MP5 = 2, ARMOR = 0.01 } },
    { "ENHANCEMENT", { STR = 1, AGI = 0.8, STA = 0.5, INT = 0.3, AP = 0.5, CRIT = 12, HIT = 10, ARMOR = 0.02, DPS = 6 } },
    { "RESTORATION", { INT = 1, SPI = 0.4, STA = 0.3, HEAL = 0.9, SP = 0.3, MP5 = 2.5, SPCRIT = 6, ARMOR = 0.01 } },
  },
  MAGE = {
    { "ARCANE", CASTER },
    { "FIRE", CASTER },
    { "FROST", CASTER },
  },
  WARLOCK = {
    { "AFFLICTION", { STA = 0.7, INT = 0.7, SPI = 0.5, SP = 1, SPCRIT = 6, SPHIT = 10, ARMOR = 0.01, RDPS = 3 } },
    { "DEMONOLOGY", { STA = 0.8, INT = 0.7, SPI = 0.5, SP = 1, SPCRIT = 6, SPHIT = 10, ARMOR = 0.01, RDPS = 3 } },
    { "DESTRUCTION", { STA = 0.6, INT = 0.7, SPI = 0.4, SP = 1, SPCRIT = 10, SPHIT = 10, ARMOR = 0.01, RDPS = 3 } },
  },
  DRUID = {
    { "BALANCE", { INT = 1, SPI = 0.5, STA = 0.4, SP = 1, SPCRIT = 10, SPHIT = 10, MP5 = 1.5, ARMOR = 0.01 } },
    { "FERAL", { AGI = 1, STR = 0.9, STA = 0.6, AP = 0.5, CRIT = 12, HIT = 10, ARMOR = 0.05, DPS = 0.2 } },
    { "RESTORATION", { INT = 1, SPI = 0.8, STA = 0.3, HEAL = 0.9, SP = 0.3, MP5 = 2, SPCRIT = 6, ARMOR = 0.01 } },
  },
}
ns.SPECS = SPECS

-- Armour (item class 4) subclasses: 0 misc, 1 cloth, 2 leather, 3 mail, 4 plate, 6 shield,
-- 7 libram, 8 idol, 9 totem. A class's best armour, as { below level 40, from level 40 }.
local ARMOR_BEST = {
  WARRIOR = { 3, 4 }, PALADIN = { 3, 4 }, HUNTER = { 2, 3 }, SHAMAN = { 2, 3 },
  ROGUE = { 2, 2 }, DRUID = { 2, 2 }, PRIEST = { 1, 1 }, MAGE = { 1, 1 }, WARLOCK = { 1, 1 },
}
local ARMOR_EXTRA = { -- shields and relics
  WARRIOR = { [6] = true }, PALADIN = { [6] = true, [7] = true }, SHAMAN = { [6] = true, [9] = true },
  DRUID = { [8] = true },
}

-- Weapon (item class 2) subclasses a class can learn: 0 1H axe, 1 2H axe, 2 bow, 3 gun,
-- 4 1H mace, 5 2H mace, 6 polearm, 7 1H sword, 8 2H sword, 10 staff, 13 fist, 15 dagger,
-- 16 thrown, 18 crossbow, 19 wand.
local function Set(...)
  local t = {}
  for _, v in ipairs({ ... }) do t[v] = true end
  return t
end
local WEAPONS = {
  WARRIOR = Set(0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18),
  PALADIN = Set(0, 1, 4, 5, 6, 7, 8),
  HUNTER = Set(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18),
  ROGUE = Set(2, 3, 4, 7, 13, 15, 16, 18),
  PRIEST = Set(4, 10, 15, 19),
  SHAMAN = Set(0, 1, 4, 5, 10, 13, 15),
  MAGE = Set(7, 10, 15, 19),
  WARLOCK = Set(7, 10, 15, 19),
  DRUID = Set(4, 5, 10, 13, 15),
}
local DUAL_WIELD = { WARRIOR = true, ROGUE = true, HUNTER = true }

-- Where an item goes: the slots it would replace.
local SLOTS = {
  INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 },
  INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 },
  INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 },
  INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 },
  INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 },
  INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 },
  INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}
local RANGED_SLOT = 18

-- Professions by skill line, with their names (for clients without GetProfessions).
local PROFESSIONS = {
  [171] = { "Alchemy", "Alchimie" }, [164] = { "Blacksmithing", "Forge" },
  [333] = { "Enchanting", "Enchantement" }, [202] = { "Engineering", "Ingénierie" },
  [182] = { "Herbalism", "Herboristerie" }, [165] = { "Leatherworking", "Travail du cuir" },
  [186] = { "Mining", "Minage" }, [393] = { "Skinning", "Dépeçage" },
  [197] = { "Tailoring", "Couture" }, [185] = { "Cooking", "Cuisine" },
  [129] = { "First Aid", "Secourisme" }, [356] = { "Fishing", "Pêche" },
  [755] = { "Jewelcrafting", "Joaillerie" },
}
-- Trade goods (item class 7) subclasses and the professions that use them.
local MATERIALS = {
  [1] = { 202 }, [2] = { 202 }, [3] = { 202 }, [5] = { 197, 129 }, [6] = { 165 },
  [7] = { 164, 202, 755 }, [8] = { 185 }, [9] = { 171 }, [10] = { 171, 164, 165, 197, 333, 202 },
  [12] = { 333 }, [4] = { 755 },
}
-- Recipes (item class 9) subclasses and their profession.
local RECIPES = {
  [1] = 165, [2] = 197, [3] = 202, [4] = 164, [5] = 185, [6] = 171, [7] = 129, [8] = 333,
  [9] = 356, [10] = 755,
}
local CLASS_WEAPON, CLASS_ARMOR, CLASS_TRADEGOODS, CLASS_RECIPE = 2, 4, 7, 9

---------------------------------------------------------------------------
-- Game data, protected: on Forever some functions are missing or error.
---------------------------------------------------------------------------
local function Try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g, h, i, j, k, l, m = pcall(fn, ...)
  if not ok then return nil end
  return a, b, c, d, e, f, g, h, i, j, k, l, m
end

-- name, quality, minLevel, equipLoc, classID, subclassID (nil until the game has the item)
local function ItemFacts(link)
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local name, _, quality, _, minLevel, _, _, _, equipLoc, _, _, classID, subclassID = Try(get, link)
  if not name then return nil end
  return { name = name, quality = quality or 1, minLevel = minLevel or 0, equipLoc = equipLoc or "",
    classID = classID, subclassID = subclassID }
end

local function ItemStats(link)
  local get = (C_Item and C_Item.GetItemStats) or GetItemStats
  return Try(get, link) or {}
end

local function Stat(stats, key)
  local total = 0
  for _, name in ipairs(STAT_KEYS[key]) do total = total + (tonumber(stats[name]) or 0) end
  return total
end

-- Your professions, as a set of skill lines.
local function MyProfessions()
  local mine = {}
  if type(GetProfessions) == "function" then
    for _, index in pairs({ Try(GetProfessions) }) do
      if index then
        local skillLine = select(7, Try(GetProfessionInfo, index))
        if skillLine then mine[skillLine] = true end
      end
    end
    if next(mine) then return mine end
  end
  -- older API: the skill list, matched by name
  local count = Try(GetNumSkillLines) or 0
  for i = 1, count do
    local name = Try(GetSkillLineInfo, i)
    for id, names in pairs(PROFESSIONS) do
      if name == names[1] or name == names[2] then mine[id] = true end
    end
  end
  return mine
end

local function ProfessionName(id)
  local names = PROFESSIONS[id]
  if not names then return "?" end
  return (GetLocale and GetLocale() == "frFR") and names[2] or names[1]
end

---------------------------------------------------------------------------
-- Spec, saved per character
---------------------------------------------------------------------------
local function CharKey()
  local name, realm = UnitName("player"), (GetRealmName and GetRealmName()) or ""
  return (name or "?") .. "-" .. realm
end

function ns.MyClass()
  return select(2, UnitClass("player"))
end

-- index of your spec in SPECS[class], and whether you picked it
function ns.GetSpec()
  local specs = SPECS[ns.MyClass() or ""]
  local saved = WhoRolledDB.specs and WhoRolledDB.specs[CharKey()]
  if specs and saved and specs[saved] then return saved, true end
  return 1, false
end

function ns.SetSpec(index)
  WhoRolledDB.specs = WhoRolledDB.specs or {}
  WhoRolledDB.specs[CharKey()] = index
  if ns.RefreshAdvice then ns.RefreshAdvice() end
end

function ns.SpecName(class, index)
  local spec = SPECS[class] and SPECS[class][index]
  return spec and (L["SPEC_" .. spec[1]] or spec[1]) or "?"
end

---------------------------------------------------------------------------
-- The verdict
---------------------------------------------------------------------------
local function Score(stats, weights, ranged)
  local total = 0
  for key, w in pairs(weights) do
    if key ~= "DPS" and key ~= "RDPS" then total = total + w * Stat(stats, key) end
  end
  local dps = Stat(stats, "DPS")
  total = total + dps * ((ranged and weights.RDPS or weights.DPS) or 0)
  return total
end

local function EquippedScore(slot, weights)
  local link = Try(GetInventoryItemLink, "player", slot)
  if not link then return 0, nil end
  return Score(ItemStats(link), weights, slot == RANGED_SLOT), link
end

local function CanUse(facts, class, level)
  if facts.classID == CLASS_ARMOR then
    local sub = facts.subclassID
    if sub == 0 or facts.equipLoc == "INVTYPE_CLOAK" then return true end
    if ARMOR_EXTRA[class] and ARMOR_EXTRA[class][sub] then return true end
    local best = ARMOR_BEST[class] and ARMOR_BEST[class][level >= 40 and 2 or 1]
    if not best or sub > 4 or sub > best then return false, L.ADV_CANT_WEAR end
    if sub < best then return false, L.ADV_LIGHTER end
    return true
  elseif facts.classID == CLASS_WEAPON then
    if not (WEAPONS[class] and WEAPONS[class][facts.subclassID]) then return false, L.ADV_CANT_WEAR end
    return true
  end
  return true
end

-- What to pick on this item: { choice = "need" | "greed", reason = text, lines = { working } },
-- or nil while the game hasn't loaded the item yet.
function ns.Advise(link)
  if not link then return nil end
  local facts = ItemFacts(link)
  if not facts then return nil end
  local class, level = ns.MyClass(), Try(UnitLevel, "player") or 1
  local greed = function(reason, lines) return { choice = "greed", reason = reason, lines = lines or {} } end

  if facts.classID == CLASS_RECIPE then
    local prof = RECIPES[facts.subclassID]
    if prof and MyProfessions()[prof] then
      return { choice = "need", reason = L.ADV_RECIPE:format(ProfessionName(prof)), lines = {} }
    end
    return greed(L.ADV_NOT_FOR_YOU)
  end

  local slots = SLOTS[facts.equipLoc]
  if not slots then
    if facts.classID == CLASS_TRADEGOODS then
      for _, prof in ipairs(MATERIALS[facts.subclassID] or {}) do
        if MyProfessions()[prof] then return greed(L.ADV_MATERIAL:format(ProfessionName(prof))) end
      end
    end
    return greed(L.ADV_NOT_GEAR)
  end
  if facts.quality == 0 then return greed(L.ADV_POOR) end

  -- gear for later counts: it's judged as you'll be when you can wear it (mail at 40, say)
  local later = facts.minLevel > level
  local ok, why = CanUse(facts, class, math.max(level, facts.minLevel))
  if not ok then return greed(why) end

  local specIndex = ns.GetSpec()
  local weights = SPECS[class] and SPECS[class][specIndex] and SPECS[class][specIndex][2]
  if not weights then return greed(L.ADV_NOT_FOR_YOU) end

  -- the slot it would replace: the weaker of two (rings, trinkets, one-hand weapons when
  -- you can wield two), and both hands for a two-hand weapon
  local candidates = slots
  if facts.equipLoc == "INVTYPE_WEAPON" and not DUAL_WIELD[class] then candidates = { 16 } end
  local ranged = slots[1] == RANGED_SLOT
  local new = Score(ItemStats(link), weights, ranged)
  local old, oldLink
  for _, slot in ipairs(candidates) do
    local s, l = EquippedScore(slot, weights)
    if old == nil or s < old then old, oldLink = s, l end
  end
  if facts.equipLoc == "INVTYPE_2HWEAPON" then
    old = old + (EquippedScore(17, weights))
  end

  local lines = {
    L.ADV_SPEC:format(ns.SpecName(class, specIndex)),
    L.ADV_SCORE_NEW:format(new),
    L.ADV_SCORE_OLD:format(old, oldLink or L.ADV_EMPTY),
  }
  if later then table.insert(lines, 1, L.ADV_LATER:format(facts.minLevel)) end
  local function need(reason, gain)
    if later then reason = reason .. " – " .. L.ADV_LEVEL:format(facts.minLevel) end
    return { choice = "need", reason = reason, lines = lines, gain = gain, later = later }
  end
  if not oldLink and old == 0 then
    if new > 0 then return need(L.ADV_EMPTY_SLOT) end
    return greed(L.ADV_NO_USEFUL_STATS, lines)
  end
  local gain = old > 0 and (new - old) / old * 100 or (new > 0 and 100 or 0)
  if gain >= UPGRADE_MIN then return need(L.ADV_UPGRADE:format(gain), gain) end
  return greed(L.ADV_NO_UPGRADE:format(gain), lines)
end

---------------------------------------------------------------------------
-- Display: a small label to the left of each roll window
---------------------------------------------------------------------------
local ICON = {
  need = "Interface\\Buttons\\UI-GroupLoot-Dice-Up",
  greed = "Interface\\Buttons\\UI-GroupLoot-Coin-Up",
}
local tags = {}  -- [roll window] = label
ns.adviceTags = tags -- for the tests
local RETRIES = 10

local function CreateTag(f)
  local t = CreateFrame("Button", nil, UIParent)
  t:SetSize(96, 28)
  t:SetFrameStrata("DIALOG")
  t.icon = t:CreateTexture(nil, "ARTWORK")
  t.icon:SetSize(22, 22)
  t.icon:SetPoint("RIGHT", t, "RIGHT", 0, 0)
  t.text = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  t.text:SetPoint("RIGHT", t.icon, "LEFT", -4, 0)
  t.text:SetJustifyH("RIGHT")
  t:SetScript("OnEnter", function(self)
    local a = self.advice
    if not a then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(L.ADV_TITLE)
    GameTooltip:AddLine(a.reason, 1, 1, 1, true)
    for _, line in ipairs(a.lines) do GameTooltip:AddLine(line, 0.7, 0.7, 0.7, true) end
    local _, picked = ns.GetSpec()
    if not picked then GameTooltip:AddLine(L.ADV_PICK_SPEC, 1, 0.5, 0.25, true) end
    GameTooltip:Show()
  end)
  t:SetScript("OnLeave", function() GameTooltip:Hide() end)
  f:HookScript("OnHide", function() t:Hide() end)
  tags[f] = t
  return t
end

-- Shows the recommendation for link next to roll window f.
function ns.ShowAdvice(f, link, tries)
  local t = tags[f]
  if not WhoRolledDB.settings.advice or not link then
    if t then t:Hide() end
    return
  end
  t = t or CreateTag(f)
  t.link = link
  local a = ns.Advise(link)
  if not a then
    -- the game hasn't loaded the item yet: ask again shortly
    t:Hide()
    tries = (tries or 0) + 1
    if tries <= RETRIES then
      C_Timer.After(0.3, function()
        if t.link == link and f:IsShown() then ns.ShowAdvice(f, link, tries) end
      end)
    end
    return
  end
  t.advice = a
  t.icon:SetTexture(ICON[a.choice])
  t.text:SetText(a.choice == "need" and L.NEED or L.GREED)
  if a.choice == "need" then t.text:SetTextColor(0.2, 1, 0.2) else t.text:SetTextColor(1, 0.82, 0) end
  t:ClearAllPoints()
  t:SetPoint("RIGHT", f, "LEFT", -6, 0)
  t:Show()
end

function ns.RefreshAdvice()
  for f, t in pairs(tags) do
    if f:IsShown() and t.link then ns.ShowAdvice(f, t.link) end
  end
end

-- /whorolled advice [item]: the working in the chat
function ns.PrintAdvice(link)
  if not link or link == "" then
    ns.Print(L.ADV_USAGE)
    return
  end
  local a = ns.Advise(link)
  if not a then
    ns.Print(L.ADV_LOADING)
    return
  end
  ns.Print(("%s: %s – %s"):format(link, a.choice == "need" and L.NEED or L.GREED, a.reason))
  for _, line in ipairs(a.lines) do ns.Print("  " .. line) end
end

---------------------------------------------------------------------------
-- Options: a "Recommandation" page under WhoRolled in the game's settings
---------------------------------------------------------------------------
function ns.BuildAdviceOptions(parentCategory)
  if not (Settings and Settings.RegisterCanvasLayoutSubcategory and parentCategory) then return end
  local panel = CreateFrame("Frame")
  panel.name = L.ADV_TITLE
  local y = -16
  local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, y)
  title:SetText(L.ADV_TITLE)
  y = y - 28
  local intro = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  intro:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, y)
  intro:SetWidth(580)
  intro:SetJustifyH("LEFT")
  intro:SetText(L.ADV_INTRO)
  y = y - 52

  local checks = {}
  local refresh
  local function Check(text, onClick)
    local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, y)
    local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    fs:SetPoint("TOPLEFT", panel, "TOPLEFT", 48, y - 6)
    fs:SetText(text)
    cb:SetScript("OnClick", function() onClick(); refresh() end)
    y = y - 28
    return cb
  end

  local enable = Check(L.OPT_ADVICE, function()
    WhoRolledDB.settings.advice = not WhoRolledDB.settings.advice
    ns.RefreshAdvice()
  end)
  y = y - 10
  local header = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  header:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, y)
  header:SetText(L.OPT_SPEC)
  y = y - 24
  local class = ns.MyClass()
  for i = 1, #(SPECS[class or ""] or {}) do
    checks[i] = Check(ns.SpecName(class, i), function() ns.SetSpec(i) end)
  end

  refresh = function()
    enable:SetChecked(WhoRolledDB.settings.advice)
    local spec, picked = ns.GetSpec()
    for i, cb in ipairs(checks) do cb:SetChecked(picked and i == spec) end
  end
  panel:SetScript("OnShow", refresh)
  Settings.RegisterCanvasLayoutSubcategory(parentCategory, panel, L.ADV_TITLE)
  ns.adviceOptions = panel
end
