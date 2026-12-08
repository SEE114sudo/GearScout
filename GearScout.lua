-- GearScout: finds gear upgrades on the Auction House, for you or your alts.
--
-- Targets the 1.12 client (OctoWoW / Turtle-style). Written so it runs on the
-- stock Lua 5.0 *and* on clients patched to Lua 5.1 (ClassicAPI):
--   * no '#', no '%' operator, no string.match; helpers below pick whichever
--     of the 5.0 / 5.1 function names exists
--   * script handlers take (self, ...) and fall back to the 5.0 globals
--     'this', 'event', 'arg1'
-- Works with replacement AH addons (Aegis, aux): the AH is tracked through
-- events instead of the Blizzard AuctionFrame.

local ADDON = "GearScout"
local ROWS = 14
local ROW_HEIGHT = 20

---------------------------------------------------------------------------
-- Lua 5.0 / 5.1 compatibility
---------------------------------------------------------------------------
local G = getfenv(0)
local mod = math.mod or math.fmod
local gfind = string.gfind or string.gmatch
local getn = table.getn or function(t)
  local n = 0
  while t[n + 1] ~= nil do n = n + 1 end
  return n
end

---------------------------------------------------------------------------
-- Default stat weights per class (leveling-oriented starting points).
-- Change with  /gsc weight STAT VALUE  while logged in on that character.
---------------------------------------------------------------------------
local DEFAULT_WEIGHTS = {
  WARRIOR = { STR=2.0, AGI=1.0, STA=0.8, AP=1.0, CRIT=20, HIT=18, ARMOR=0.02,
              DEF=0.5, DODGE=8, PARRY=8, BLOCK=4, DPS=12, RDPS=1 },
  ROGUE   = { STR=1.0, AGI=2.0, STA=0.6, AP=1.0, CRIT=20, HIT=22, ARMOR=0.01,
              DODGE=4, DPS=12, RDPS=1 },
  HUNTER  = { STR=0.2, AGI=2.0, STA=0.6, INT=0.4, AP=1.0, RAP=0.9, CRIT=20, HIT=20,
              ARMOR=0.01, MP5=0.5, DPS=2, RDPS=14 },
  PALADIN = { STR=1.5, AGI=0.8, STA=0.8, INT=0.8, SPI=0.2, AP=0.8, CRIT=16, HIT=14,
              SPELLDMG=0.6, HEAL=0.4, SPELLCRIT=8, MP5=1.5, ARMOR=0.02, DEF=0.3, DPS=10 },
  SHAMAN  = { STR=1.0, AGI=0.8, STA=0.7, INT=1.0, SPI=0.2, AP=0.8, CRIT=14, HIT=12,
              SPELLDMG=0.8, HEAL=0.5, SPELLCRIT=10, SPELLHIT=8, MP5=1.5, ARMOR=0.01, DPS=10 },
  DRUID   = { STR=1.0, AGI=1.2, STA=0.8, INT=0.9, SPI=0.4, AP=0.8, FERALAP=0.8, CRIT=14,
              HIT=12, SPELLDMG=0.8, HEAL=0.5, SPELLCRIT=10, MP5=1.5, ARMOR=0.02, DODGE=6 },
  PRIEST  = { STA=0.6, INT=1.0, SPI=0.9, SPELLDMG=1.0, HEAL=0.7, SPELLCRIT=12,
              SPELLHIT=10, MP5=2.0, RDPS=2 },
  MAGE    = { STA=0.6, INT=1.0, SPI=0.5, SPELLDMG=1.2, SCHOOLDMG=0.6, SPELLCRIT=14,
              SPELLHIT=14, MP5=1.0, RDPS=2 },
  WARLOCK = { STA=0.9, INT=0.8, SPI=0.4, SPELLDMG=1.2, SCHOOLDMG=0.6, SPELLCRIT=12,
              SPELLHIT=14, MP5=0.8, RDPS=2 },
}

local STAT_HELP = {
  STR="Strength", AGI="Agility", STA="Stamina", INT="Intellect", SPI="Spirit",
  ARMOR="Armor", AP="Attack Power", RAP="Ranged AP", FERALAP="Feral AP (druid forms)",
  CRIT="Crit %", HIT="Hit %", SPELLCRIT="Spell crit %", SPELLHIT="Spell hit %",
  SPELLDMG="Spell damage+healing", SCHOOLDMG="Single-school spell damage",
  HEAL="Healing", MP5="Mana per 5", DEF="Defense", DODGE="Dodge %", PARRY="Parry %",
  BLOCK="Block %", DPS="Melee weapon DPS", RDPS="Ranged/wand DPS",
}

---------------------------------------------------------------------------
-- What each class can equip (vanilla rules). Used for alts, since the
-- game's own "can you use this" only applies to the character logged in.
-- If OctoWoW changed a class's proficiencies, edit these lists.
---------------------------------------------------------------------------
local function Set(list)
  local s = {}
  for item in gfind(list, "[^,]+") do s[item] = true end
  return s
end

-- armor type -> class -> minimum level
local ARMOR_PROF = {
  Cloth   = { WARRIOR=1, PALADIN=1, HUNTER=1, ROGUE=1, PRIEST=1, SHAMAN=1, MAGE=1, WARLOCK=1, DRUID=1 },
  Leather = { WARRIOR=1, PALADIN=1, HUNTER=1, ROGUE=1, SHAMAN=1, DRUID=1 },
  Mail    = { WARRIOR=1, PALADIN=1, HUNTER=40, SHAMAN=40 },
  Plate   = { WARRIOR=40, PALADIN=40 },
  Shield  = { WARRIOR=1, PALADIN=1, SHAMAN=1 },
}

local RELIC_PROF = { Libram="PALADIN", Idol="DRUID", Totem="SHAMAN" }

-- kinds that exist as both one- and two-handed
local TWO_HAND_VARIANT = { Axe=true, Mace=true, Sword=true }

local WEAPON_KINDS = Set("Axe,Mace,Sword,Dagger,Fist Weapon,Polearm,Staff,Bow,Crossbow,Gun,Wand,Thrown,Fishing Pole")

local WEAPON_PROF = {
  WARRIOR = Set("1H Axe,2H Axe,1H Mace,2H Mace,1H Sword,2H Sword,Dagger,Fist Weapon,Polearm,Staff,Bow,Crossbow,Gun,Thrown"),
  PALADIN = Set("1H Axe,2H Axe,1H Mace,2H Mace,1H Sword,2H Sword,Polearm"),
  HUNTER  = Set("1H Axe,2H Axe,1H Sword,2H Sword,Dagger,Fist Weapon,Polearm,Staff,Bow,Crossbow,Gun,Thrown"),
  ROGUE   = Set("1H Mace,1H Sword,Dagger,Fist Weapon,Bow,Crossbow,Gun,Thrown"),
  PRIEST  = Set("1H Mace,Dagger,Staff,Wand"),
  SHAMAN  = Set("1H Axe,2H Axe,1H Mace,2H Mace,Dagger,Fist Weapon,Staff"),
  MAGE    = Set("1H Sword,Dagger,Staff,Wand"),
  WARLOCK = Set("1H Sword,Dagger,Staff,Wand"),
  DRUID   = Set("1H Mace,2H Mace,Dagger,Fist Weapon,Staff"),
}

local function CanDualWield(class)
  return class == "WARRIOR" or class == "ROGUE" or class == "HUNTER"
end

---------------------------------------------------------------------------
-- Tooltip parsing (English client text)
---------------------------------------------------------------------------
local SLOTS = {
  ["Head"]=1, ["Neck"]=2, ["Shoulder"]=3, ["Chest"]=5, ["Waist"]=6, ["Legs"]=7,
  ["Feet"]=8, ["Wrist"]=9, ["Hands"]=10, ["Back"]=15, ["Main Hand"]=16,
  ["Ranged"]=18, ["Thrown"]=18, ["Relic"]=18,
  ["Finger"]="RING", ["Trinket"]="TRINKET",
  ["One-Hand"]="1H", ["Two-Hand"]="2H",
  ["Off Hand"]="OH", ["Held In Off-hand"]="OH",
}

-- On 1.12 clients a ranged weapon or relic shows its type on the LEFT of
-- the slot line ("Wand", "Bow", "Libram") instead of "Ranged" / "Relic".
local LEFT_TYPES = {
  Wand = "Ranged", Bow = "Ranged", Gun = "Ranged", Crossbow = "Ranged", Thrown = "Thrown",
  Libram = "Relic", Idol = "Relic", Totem = "Relic",
}

local BASE_STATS = { Strength="STR", Agility="AGI", Stamina="STA", Intellect="INT", Spirit="SPI" }

-- First match wins, so more specific lines come first.
local EQUIP_PATTERNS = {
  { "^Equip: Improves your chance to get a critical strike with spells by (%d+)%%", "SPELLCRIT" },
  { "^Equip: Improves your chance to hit with spells by (%d+)%%", "SPELLHIT" },
  { "^Equip: Improves your chance to get a critical strike by (%d+)%%", "CRIT" },
  { "^Equip: Improves your chance to hit by (%d+)%%", "HIT" },
  { "^Equip: %+(%d+) ranged Attack Power", "RAP" },
  { "^Equip: %+(%d+) Attack Power in Cat", "FERALAP" },
  { "^Equip: %+(%d+) Attack Power", "AP" },
  { "^Equip: Increases damage and healing done by magical spells and effects by up to (%d+)", "SPELLDMG" },
  { "^Equip: Increases healing done by spells and effects by up to (%d+)", "HEAL" },
  { "^Equip: Increases damage done by %a+ spells and effects by up to (%d+)", "SCHOOLDMG" },
  { "^Equip: Restores (%d+) mana per 5 sec", "MP5" },
  { "^Equip: Increased Defense %+(%d+)", "DEF" },
  { "^Equip: Increases your chance to dodge an attack by (%d+)%%", "DODGE" },
  { "^Equip: Increases your chance to parry an attack by (%d+)%%", "PARRY" },
  { "^Equip: Increases your chance to block attacks with a shield by (%d+)%%", "BLOCK" },
}

local tip = CreateFrame("GameTooltip", "GearScoutTip", nil, "GameTooltipTemplate")

local function AddStat(stats, key, v)
  stats[key] = (stats[key] or 0) + v
end

local function ParseLine(text, stats)
  local _, _, sign, num, name = string.find(text, "^([%+%-])(%d+) (%a+)$")
  if sign and BASE_STATS[name] then
    local v = tonumber(num)
    if sign == "-" then v = -v end
    AddStat(stats, BASE_STATS[name], v)
    return
  end

  local _, _, armor = string.find(text, "^(%d+) Armor$")
  if armor then AddStat(stats, "ARMOR", tonumber(armor)); return end

  local _, _, dps = string.find(text, "%(([%d%.]+) damage per second%)")
  if dps then AddStat(stats, "DPS", tonumber(dps)); return end

  if string.sub(text, 1, 6) == "Equip:" then
    for i = 1, getn(EQUIP_PATTERNS) do
      local p = EQUIP_PATTERNS[i]
      local _, _, v = string.find(text, p[1])
      if v then AddStat(stats, p[2], tonumber(v)); return end
    end
  end
end

local function IsRed(fontString)
  local r, g, b = fontString:GetTextColor()
  return r and r > 0.9 and g < 0.2 and b < 0.2
end

-- Reads whatever is loaded in the hidden tooltip. Returns a table:
--   stats, slotName ("Head", "Two-Hand"...), kind (right text on the slot
--   line: "Plate", "Sword"...), unusable (game shows it red for you),
--   reqLevel, classes ("Priest, Mage" if class-restricted), lines (raw text)
local function ReadTip()
  local info = { stats = {}, unusable = false, lines = {} }
  for i = 1, tip:NumLines() do
    local left = G["GearScoutTipTextLeft" .. i]
    local right = G["GearScoutTipTextRight" .. i]
    local text = left and left:GetText()
    local rtext = right and right:IsShown() and right:GetText()
    if text then
      table.insert(info.lines, rtext and (text .. "  ||  " .. rtext) or text)
      if not info.slotName and LEFT_TYPES[text] then
        info.slotName = LEFT_TYPES[text]
        info.kind = text
        if IsRed(left) then info.unusable = true end
      elseif not info.slotName and SLOTS[text] then
        info.slotName = text
        if IsRed(left) then info.unusable = true end
        if rtext then
          info.kind = rtext
          if IsRed(right) then info.unusable = true end
        end
      end
      local _, _, lvl = string.find(text, "^Requires Level (%d+)")
      if lvl then info.reqLevel = tonumber(lvl) end
      local _, _, classes = string.find(text, "^Classes: (.+)")
      if classes then info.classes = classes end
      ParseLine(text, info.stats)
    end
  end
  return info
end

local function PrepTip()
  tip:SetOwner(WorldFrame, "ANCHOR_NONE")
  tip:ClearLines()
end

-- Fallback when the tooltip's slot line isn't recognised (seen with wands
-- on OctoWoW): ask the client for the item's slot code, which doesn't
-- depend on tooltip wording or language.
local EQUIPLOC = {
  INVTYPE_HEAD="Head", INVTYPE_NECK="Neck", INVTYPE_SHOULDER="Shoulder",
  INVTYPE_CHEST="Chest", INVTYPE_ROBE="Chest", INVTYPE_WAIST="Waist",
  INVTYPE_LEGS="Legs", INVTYPE_FEET="Feet", INVTYPE_WRIST="Wrist",
  INVTYPE_HAND="Hands", INVTYPE_FINGER="Finger", INVTYPE_TRINKET="Trinket",
  INVTYPE_CLOAK="Back", INVTYPE_WEAPON="One-Hand", INVTYPE_2HWEAPON="Two-Hand",
  INVTYPE_WEAPONMAINHAND="Main Hand", INVTYPE_WEAPONOFFHAND="Off Hand",
  INVTYPE_SHIELD="Off Hand", INVTYPE_HOLDABLE="Held In Off-hand",
  INVTYPE_RANGED="Ranged", INVTYPE_RANGEDRIGHT="Ranged", INVTYPE_THROWN="Thrown",
  INVTYPE_RELIC="Relic",
}
local SUBTYPE_KIND = {
  ["Wands"]="Wand", ["Bows"]="Bow", ["Guns"]="Gun", ["Crossbows"]="Crossbow",
  ["Thrown"]="Thrown", ["Shields"]="Shield", ["Daggers"]="Dagger", ["Staves"]="Staff",
  ["Polearms"]="Polearm", ["Fist Weapons"]="Fist Weapon",
  ["One-Handed Axes"]="Axe", ["Two-Handed Axes"]="Axe",
  ["One-Handed Maces"]="Mace", ["Two-Handed Maces"]="Mace",
  ["One-Handed Swords"]="Sword", ["Two-Handed Swords"]="Sword",
  ["Cloth"]="Cloth", ["Leather"]="Leather", ["Mail"]="Mail", ["Plate"]="Plate",
  ["Librams"]="Libram", ["Idols"]="Idol", ["Totems"]="Totem",
}

local function FillFromItemInfo(info, link)
  if info.slotName or not link or not GetItemInfo then return end
  local _, _, id = string.find(link, "item:(%d+)")
  if not id then return end
  -- 1.12 and ClassicAPI return the slot code at different positions, so
  -- look for the INVTYPE_ value; the sub-type is always two before it.
  local r = { GetItemInfo(tonumber(id)) }
  for i = 1, 12 do
    local v = r[i]
    if type(v) == "string" and string.find(v, "^INVTYPE_") then
      info.slotName = EQUIPLOC[v]
      if not info.kind and i > 2 and type(r[i - 2]) == "string" then
        info.kind = SUBTYPE_KIND[r[i - 2]]
      end
      if v == "INVTYPE_SHIELD" then info.kind = "Shield" end
      return
    end
  end
end

-- Slot names for the character sheet, used when an equipped item's
-- tooltip doesn't say.
local SLOT_FALLBACK = { [1]="Head", [2]="Neck", [3]="Shoulder", [5]="Chest", [6]="Waist",
  [7]="Legs", [8]="Feet", [9]="Wrist", [10]="Hands", [11]="Finger", [12]="Finger",
  [13]="Trinket", [14]="Trinket", [15]="Back", [16]="Main Hand", [17]="Off Hand", [18]="Ranged" }

-- Item quality, as the AH search takes it: this quality or better.
local QUALITY = { [0] = "grey", [1] = "white", [2] = "green", [3] = "blue", [4] = "epic" }
local QUALITY_BY_NAME = { poor = 0, grey = 0, gray = 0, common = 1, white = 1,
  uncommon = 2, green = 2, rare = 3, blue = 3, epic = 4, purple = 4 }

-- Below this level greens are scarce, so "auto" quality includes whites.
local AUTO_WHITE_UNTIL = 12
local MAX_LEVEL = 60

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
local db    -- GearScoutDB: this character's settings
local acct  -- GearScoutAccount: shared by all characters (alts, debug log)
local equipped = {}
local equippedDirty = true
local ahOpen = false
local lastHover -- last tooltip read, for /gsc dump

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99GearScout|r: " .. msg)
end

local function Latency()
  if not GetNetStats then return nil end
  local _, _, lat = GetNetStats()
  return lat
end

local function AddLog(msg)
  if not acct then return end
  acct.log = acct.log or {}
  table.insert(acct.log, date("%H:%M:%S") .. " [" .. (Latency() or "?") .. "ms] " .. msg)
  while getn(acct.log) > 400 do table.remove(acct.log, 1) end
end

-- Logged only while /gsc debug is on.
local function Log(msg)
  if db and db.debug then AddLog(msg) end
end

local function Money(c)
  c = math.floor(c or 0)
  local g = math.floor(c / 10000)
  local s = math.floor(mod(c, 10000) / 100)
  local cc = mod(c, 100)
  local out = ""
  if g > 0 then out = out .. "|cffffd700" .. g .. "g|r " end
  if s > 0 or g > 0 then out = out .. "|cffc7c7cf" .. s .. "s|r " end
  return out .. "|cffeda55f" .. cc .. "c|r"
end

local function CopyTable(t)
  local n = {}
  for k, v in pairs(t) do n[k] = v end
  return n
end

local function MyClass()
  local _, class = UnitClass("player")
  return class
end

local function ClassDefaults()
  return CopyTable(DEFAULT_WEIGHTS[MyClass()] or DEFAULT_WEIGHTS.WARRIOR)
end

local function MyKey()
  return UnitName("player") .. "-" .. GetRealmName()
end

---------------------------------------------------------------------------
-- Scoring
---------------------------------------------------------------------------
local function IsRangedSlot(slotName)
  return slotName == "Ranged" or slotName == "Thrown"
end

local function Score(stats, ranged, w)
  local s = 0
  for stat, v in pairs(stats) do
    local key = stat
    if stat == "DPS" and ranged then key = "RDPS" end
    s = s + v * (w[key] or 0)
  end
  return s
end

-- gear[slot] = { stats, slotName, kind, link }  ->  eq[slot] = { score, ... }
local function BuildEquipped(gear, w)
  local eq = {}
  for slot = 1, 18 do
    local g = gear[slot]
    if g then
      eq[slot] = { score = Score(g.stats, slot == 18, w), slotName = g.slotName,
                   kind = g.kind, link = g.link }
    else
      eq[slot] = { score = 0 }
    end
  end
  return eq
end

-- Returns gain over what the item would replace, and a slot label.
local function Evaluate(slotName, score, eq, class)
  local m = SLOTS[slotName]
  local mhIs2H = eq[16].slotName == "Two-Hand"

  if type(m) == "number" then
    return score - eq[m].score, slotName
  elseif m == "RING" then
    return score - math.min(eq[11].score, eq[12].score), "Finger"
  elseif m == "TRINKET" then
    return score - math.min(eq[13].score, eq[14].score), "Trinket"
  elseif m == "2H" then
    return score - (eq[16].score + eq[17].score), "Two-Hand"
  elseif m == "1H" then
    local base = eq[16].score
    local ohIsWeapon = eq[17].link and eq[17].kind ~= "Shield"
      and eq[17].slotName ~= "Held In Off-hand"
    if CanDualWield(class) and not mhIs2H and ohIsWeapon then
      base = math.min(eq[16].score, eq[17].score)
    end
    return score - base, "One-Hand"
  elseif m == "OH" then
    if mhIs2H then return nil end -- can't use an off-hand with a 2H equipped
    return score - eq[17].score, "Off Hand"
  end
  return nil
end

-- Lowest level at which this class can wear the item's armor type (mail
-- for hunters and shamans and plate for warriors and paladins start at 40).
local function ProfLevel(class, info)
  local armor = info.kind and ARMOR_PROF[info.kind]
  return (armor and armor[class]) or 1
end

-- Can this character (profile) wear the item? For the logged-in character
-- the game's red text decides; for alts, and for gear above your level,
-- the class tables above, at the profile's level.
local function CanEquip(p, info)
  if p.isMe then return not info.unusable end
  if info.reqLevel and info.reqLevel > p.level then return false end
  if info.classes and p.classLocal
     and not string.find(info.classes, p.classLocal, 1, true) then
    return false
  end
  local kind, slot = info.kind, info.slotName
  if slot == "Thrown" then kind = "Thrown" end
  if not kind then return true end -- rings, necks, trinkets, held-in-off-hand

  local armor = ARMOR_PROF[kind]
  if armor then
    local lvl = armor[p.class]
    return lvl ~= nil and p.level >= lvl
  end
  if RELIC_PROF[kind] then return RELIC_PROF[kind] == p.class end
  if WEAPON_KINDS[kind] then
    local key = kind
    if TWO_HAND_VARIANT[kind] then
      if slot == "Two-Hand" then key = "2H " .. kind else key = "1H " .. kind end
    end
    if slot == "Off Hand" and not CanDualWield(p.class) then return false end
    local prof = WEAPON_PROF[p.class]
    return (prof and prof[key]) and true or false
  end
  return true -- unknown kind (custom item type): don't hide it
end

---------------------------------------------------------------------------
-- Equip Compare Adv (optional, by stealthzi, MIT licence)
-- github.com/notforever-ship-it/EquipCompareAdv
--
-- When it is installed, GearScout scores items for the character that is
-- logged in with its engine instead of its own flat weights. Equip Compare
-- Adv knows your spec, stat caps (hit), enchants, dual wield and off-hand
-- weapon damage, and gives a verdict (UPGRADE, SIDEGRADE...). Alts are
-- still scored by GearScout: Equip Compare Adv only knows the character
-- that is logged in.
--
-- These functions are not a published API, so every call is checked and
-- wrapped in pcall; on any problem GearScout uses its own scoring.
---------------------------------------------------------------------------
local ecaFailed = false

local function ECAReady()
  if ecaFailed or (db and db.engine == "own") then return false end
  local E = EquipCompareAdv
  return type(E) == "table" and type(E.ParseTooltip) == "function"
    and type(E.Compare) == "function" and E.char ~= nil and E.db ~= nil
end

-- Scores whatever is loaded in GearScoutTip. Returns gain, slot label,
-- verdict text, verdict colour { r, g, b }, or nil if it can't.
local function ECAScore()
  if not ECAReady() then return nil end
  local ok, gain, label, verdict, colour = pcall(function()
    local item = EquipCompareAdv.ParseTooltip("GearScoutTip", tip:NumLines(), false)
    if not item then return nil end
    local comps = EquipCompareAdv.Compare(item)
    local best = comps and (comps.best or comps[1])
    if not best or type(best.diff) ~= "number" then return nil end
    local v = best.verdict
    return best.diff, best.label, v and v.text, v and { v.r, v.g, v.b }
  end)
  if not ok then
    ecaFailed = true
    AddLog("ERROR Equip Compare Adv scoring failed, using GearScout's own: " .. tostring(gain))
    Print("Equip Compare Adv scoring failed; using GearScout's own scoring this session.")
    return nil
  end
  return gain, label, verdict, colour
end

---------------------------------------------------------------------------
-- Character snapshots (so alts can be scored from any character)
---------------------------------------------------------------------------
local function SaveSnapshot(gear)
  if not acct then return end
  local classLocal, class = UnitClass("player")
  acct.chars[MyKey()] = {
    name = UnitName("player"), realm = GetRealmName(),
    faction = UnitFactionGroup("player"),
    class = class, classLocal = classLocal, level = UnitLevel("player"),
    weights = CopyTable(db.weights), gear = gear, updated = time(),
  }
end

local function ScoreEquipped()
  local gear = {}
  for slot = 1, 18 do
    local link = GetInventoryItemLink("player", slot)
    if slot ~= 4 and link then
      PrepTip()
      tip:SetInventoryItem("player", slot)
      local info = ReadTip()
      FillFromItemInfo(info, link)
      gear[slot] = { stats = info.stats, slotName = info.slotName or SLOT_FALLBACK[slot],
                     kind = info.kind, link = link }
    end
  end
  equipped = BuildEquipped(gear, db.weights)
  equippedDirty = false
  SaveSnapshot(gear)
end

local function EnsureEquipped()
  if equippedDirty then ScoreEquipped() end
end

-- Alts you can trade with: same realm and faction, not this character.
local function AltKeys()
  local keys = {}
  if not acct then return keys end
  local me, realm, faction = MyKey(), GetRealmName(), UnitFactionGroup("player")
  for key, c in pairs(acct.chars) do
    if key ~= me and c.realm == realm and c.faction == faction then
      table.insert(keys, key)
    end
  end
  table.sort(keys)
  return keys
end

local altCache = {}
local function AltProfile(key)
  local c = acct and acct.chars[key]
  if not c then return nil end
  if not altCache[key] then
    altCache[key] = { key = key, name = c.name, class = c.class, classLocal = c.classLocal,
                      level = c.level, weights = c.weights,
                      eq = BuildEquipped(c.gear or {}, c.weights), isMe = false }
  end
  return altCache[key]
end

local function MyProfile()
  EnsureEquipped()
  local classLocal = UnitClass("player")
  return { key = MyKey(), name = UnitName("player"), class = MyClass(), classLocal = classLocal,
           level = UnitLevel("player"), weights = db.weights, eq = equipped, isMe = true }
end

local function TargetProfile()
  if db.target and db.target ~= MyKey() then
    local p = AltProfile(db.target)
    if p then return p end
    db.target = nil
  end
  return MyProfile()
end

---------------------------------------------------------------------------
-- Auction House scanning
--
-- Network safety:
--  * one search at a time: the next page is only requested after the
--    previous one has answered
--  * at least db.queryDelay seconds (default 5) since the last AH search
--    by ANY addon, not just GearScout. Don't rely on CanSendAuctionQuery():
--    AuctionQueryThrottle.dll may make it always say yes.
--  * yields to other addons: while another addon (Aegis, aux...) is
--    searching, GearScout sends nothing until the AH has been quiet for
--    db.yieldTime seconds (default 10)
--  * adapts to the server: a page that takes over 3s to answer doubles the
--    extra wait (up to +30s); no answer within 5s means at least +20s.
--    In the logged disconnect the server went silent for 11s, then two more
--    searches arrived and the client was dropped.
--  * pauses while reported latency is above db.maxLatency (default 600ms).
--    The client's latency number updates slowly, so response time above
--    is the more reliable signal.
---------------------------------------------------------------------------
local scan = { active = false }
local seen = {}     -- itemString -> entry
local display = {}  -- filtered + sorted entries
local offset = 0
local UpdateList, SetStatus -- forward declarations

local SCAN_CLASSES = { 1, 2 } -- auction categories: 1 = Weapon, 2 = Armor

-- Quality floor for a character of this level: the user's setting, or
-- "auto": whites while greens are scarce, greens after.
local function QualityFloor(level)
  if db.minQuality then return db.minQuality end
  if level <= AUTO_WHITE_UNTIL then return 1 end
  return 2
end

-- The searches a scan runs. Required level is limited to a window around
-- the character (db.levelsBelow / db.levelsAhead) and quality to the
-- floor above, so the server only sends pages that can hold upgrades.
-- For yourself each category is searched twice:
--   * up to your level with the game's "usable" filter (it only returns
--     gear you can equip right now, so the server drops other classes' gear)
--   * the levels ahead without it, checked against your class here
-- For an alt there is one search per category without the usable filter
-- (the server only knows the character that is logged in).
local function BuildSteps(p)
  local steps = {}
  local L = p.level
  local lo = math.max(1, L - db.levelsBelow)
  local hi = math.min(MAX_LEVEL, L + db.levelsAhead)
  local q = QualityFloor(L)
  for _, class in ipairs(SCAN_CLASSES) do
    if p.isMe then
      table.insert(steps, { class = class, min = lo, max = L, usable = 1, quality = q })
      if hi > L then
        table.insert(steps, { class = class, min = L + 1, max = hi, quality = q, future = true })
      end
    else
      table.insert(steps, { class = class, min = lo, max = hi, quality = q })
    end
  end
  return steps, lo, hi, q
end

local ourQuery = false   -- true while GearScout itself is calling QueryAuctionItems
local lastQueryOurs = false
local lastAnyQueryAt = -1000     -- last search by anyone
local lastForeignQueryAt = -1000 -- last search by another addon
local foreignCount = 0

-- Watch every AH search, ours or another addon's.
local origQuery = QueryAuctionItems
if origQuery then QueryAuctionItems = function(a1, a2, a3, a4, a5, a6, a7, a8, a9)
  local now = GetTime()
  lastAnyQueryAt = now
  lastQueryOurs = ourQuery
  if not ourQuery then
    lastForeignQueryAt = now
    if scan.active then
      foreignCount = foreignCount + 1
      if scan.waiting then
        -- the answer that comes back will be theirs, not our page
        scan.waiting = false
        scan.processAt = nil
        scan.queryPending = true
      end
      Log("Another addon searched the AH (#" .. foreignCount .. "); GearScout waits for it to go quiet")
    end
  end
  return origQuery(a1, a2, a3, a4, a5, a6, a7, a8, a9)
end end

local function StartScan()
  if not ahOpen then
    Print("Open the Auction House first.")
    return
  end
  if scan.active then Print("Already scanning."); return end
  scan.target = TargetProfile()
  local lo, hi, q
  scan.steps, lo, hi, q = BuildSteps(scan.target)
  scan.range = "levels " .. lo .. "-" .. hi .. ", " .. QUALITY[q] .. "+"
  seen = {}
  offset = 0
  scan.active = true
  scan.stepPos = 1
  scan.page = 0
  scan.waiting = false
  scan.queryPending = true
  scan.processAt = nil
  scan.nextAt = GetTime()
  scan.queries = 0
  scan.backoff = 0
  foreignCount = 0
  Log("Scan start for " .. scan.target.name .. " (level " .. scan.target.level ..
      ", " .. scan.range .. ", delay " .. db.queryDelay .. "s, yield " .. db.yieldTime .. "s)")
  SetStatus("Starting scan for " .. scan.target.name .. " (" .. scan.range .. ")...")
  UpdateList()
end

local function StopScan(msg)
  if scan.active then Log(msg or "Scan stopped: done") end
  scan.active = false
  scan.waiting = false
  scan.queryPending = false
  scan.processAt = nil
  if msg then SetStatus(msg) end
  UpdateList()
end

local function SendQuery()
  local st = scan.steps[scan.stepPos]
  ourQuery = true
  -- name, minLevel, maxLevel, invType, class, subclass, page, usableOnly, minQuality
  QueryAuctionItems("", st.min, st.max, nil, st.class, nil, scan.page, st.usable, st.quality)
  ourQuery = false
  scan.queryPending = false
  scan.waiting = true
  scan.sentAt = GetTime()
  scan.stallNoted = false
  scan.queries = scan.queries + 1
  Log("Query class " .. st.class .. " levels " .. st.min .. "-" .. st.max .. " page " .. scan.page ..
      (scan.backoff > 0 and (" (slowed +" .. scan.backoff .. "s)") or ""))
end

local function ProcessItem(i, p, st)
  local name, texture, count, quality, canUse, level, minBid, minInc, buyout =
    GetAuctionItemInfo("list", i)
  if not name then return end
  -- gear above your level is never "usable" yet; it is checked below instead
  if p.isMe and not st.future and not canUse then return end
  if not buyout or buyout <= 0 then return end -- bid-only auctions are skipped
  if (quality or 0) < st.quality then return end

  local link = GetAuctionItemLink("list", i)
  if not link then return end
  local _, _, itemString = string.find(link, "(item:%d+:%d+:%d+:%d+)")
  if not itemString then return end

  local entry = seen[itemString]
  if entry then
    if buyout < entry.price then entry.price = buyout end
    entry.listings = entry.listings + 1
    return
  end

  PrepTip()
  tip:SetAuctionItem("list", i)
  local info = ReadTip()
  FillFromItemInfo(info, link)
  entry = { name = name, link = link, itemString = itemString, texture = texture,
            price = buyout, listings = 1 }
  -- Gear above the character's level: check the class rules at the top of
  -- the window, and remember the level it becomes wearable at.
  local check = p
  if st.future or not p.isMe then
    check = { class = p.class, classLocal = p.classLocal, level = st.max, isMe = false }
  end
  entry.useLevel = math.max(info.reqLevel or 0, ProfLevel(p.class, info))
  entry.future = entry.useLevel > p.level
  if info.slotName and CanEquip(check, info) then
    local gain, label, verdict
    if p.isMe then gain, label, verdict = ECAScore() end
    if gain then
      entry.engine = "eca"
      entry.verdict = verdict
    else
      local s = Score(info.stats, IsRangedSlot(info.slotName), p.weights)
      gain, label = Evaluate(info.slotName, s, p.eq, p.class)
      entry.score = s
    end
    entry.gain = gain
    entry.slot = label
  end
  seen[itemString] = entry
end

local function ProcessPage()
  scan.waiting = false
  if not lastQueryOurs then
    -- the list on screen came from another addon's search; ask again
    scan.queryPending = true
    scan.nextAt = GetTime() + db.queryDelay
    return
  end
  -- Adapt to the server: slow answers -> wait longer between searches,
  -- quick answers -> gradually return to the normal delay.
  local took = GetTime() - 0.3 - scan.sentAt
  if took > 3 then
    scan.backoff = math.min(math.max(scan.backoff * 2, db.queryDelay), 30)
    Log(string.format("Slow answer (%.1fs); adding %ds between searches", took, scan.backoff))
  else
    scan.backoff = math.floor(scan.backoff / 2)
  end

  local st = scan.steps[scan.stepPos]
  local batch, total = GetNumAuctionItems("list")
  for i = 1, batch do ProcessItem(i, scan.target, st) end

  local classes = { GetAuctionItemClasses() }
  local cname = (classes[st.class] or "?") .. " " .. st.min .. "-" .. st.max
  local pages = math.max(1, math.ceil(total / 50))
  Log("Got " .. batch .. " of " .. total .. " (" .. cname .. " page " .. (scan.page + 1) .. "/" .. pages .. ")")
  SetStatus(scan.target.name .. ": " .. cname .. ", page " .. (scan.page + 1) .. " / " .. pages ..
            "  (search " .. scan.stepPos .. " of " .. getn(scan.steps) .. ")")

  if (scan.page + 1) * 50 < total then
    scan.page = scan.page + 1
  else
    scan.stepPos = scan.stepPos + 1
    scan.page = 0
  end

  if scan.stepPos > getn(scan.steps) then
    StopScan()
    SetStatus("Done: " .. getn(display) .. " upgrade(s) for " .. scan.target.name .. ".")
    Print("Scan complete: " .. getn(display) .. " upgrade(s) for " .. scan.target.name .. ".")
  else
    scan.queryPending = true
    scan.nextAt = GetTime() + db.queryDelay
    UpdateList()
  end
end

---------------------------------------------------------------------------
-- Result list
---------------------------------------------------------------------------
local function BuildDisplay()
  display = {}
  local maxCopper = (db.maxPrice or 0) * 10000
  for _, e in pairs(seen) do
    if e.gain and e.gain >= db.minGain and (maxCopper == 0 or e.price <= maxCopper) then
      table.insert(display, e)
    end
  end
  if db.sortMode == "value" then
    table.sort(display, function(a, b)
      return (a.gain / math.max(a.price, 1)) > (b.gain / math.max(b.price, 1))
    end)
  else
    table.sort(display, function(a, b) return a.gain > b.gain end)
  end
end

-- Read-only access for the offline tests.
GearScout = {
  GetResults = function() return display end,
  CanEquip = CanEquip,
}

---------------------------------------------------------------------------
-- UI
---------------------------------------------------------------------------
local frame = CreateFrame("Frame", "GearScoutFrame", UIParent)
frame:SetWidth(470)
frame:SetHeight(120 + ROWS * ROW_HEIGHT)
frame:SetPoint("RIGHT", UIParent, "RIGHT", -40, 40)
frame:SetBackdrop({
  bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
  edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
  tile = true, tileSize = 32, edgeSize = 32,
  insets = { left = 11, right = 12, top = 12, bottom = 11 },
})
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", function(self) (self or this):StartMoving() end)
frame:SetScript("OnDragStop", function(self) (self or this):StopMovingOrSizing() end)
frame:SetFrameStrata("DIALOG")
frame:Hide()
tinsert(UISpecialFrames, "GearScoutFrame") -- close with Escape

local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
title:SetPoint("TOP", frame, "TOP", 0, -18)
title:SetText("GearScout")

local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -6)

local status = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
status:SetPoint("TOPLEFT", frame, "TOPLEFT", 22, -44)
status:SetWidth(420)
status:SetJustifyH("LEFT")
SetStatus = function(msg) status:SetText(msg) end

local function MakeButton(text, w, onClick)
  local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  b:SetWidth(w); b:SetHeight(22)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

local scanBtn = MakeButton("Scan AH", 80, function() StartScan() end)
scanBtn:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 18, 16)

local sortBtn = MakeButton("Sort: Gain", 90, function()
  if db.sortMode == "value" then db.sortMode = "gain" else db.sortMode = "value" end
  offset = 0
  UpdateList()
end)
sortBtn:SetPoint("LEFT", scanBtn, "RIGHT", 4, 0)

-- Cycles through: you, then each alt on this realm and faction.
local forBtn = MakeButton("For: you", 120, function()
  if scan.active then return end
  local keys = AltKeys()
  local current = db.target
  local nextKey = nil
  if not current then
    nextKey = keys[1]
  else
    for i = 1, getn(keys) do
      if keys[i] == current then nextKey = keys[i + 1] end
    end
  end
  db.target = nextKey
  seen = {}
  offset = 0
  if getn(keys) == 0 then
    Print("No alts known yet. Log in on each alt once with GearScout enabled.")
  end
  UpdateList()
  SetStatus("Press Scan AH to look for upgrades for " .. TargetProfile().name .. ".")
end)
forBtn:SetPoint("LEFT", sortBtn, "RIGHT", 4, 0)

local nextBtn = MakeButton(">", 30, function()
  if offset + ROWS < getn(display) then offset = offset + ROWS; UpdateList() end
end)
nextBtn:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -18, 16)

local prevBtn = MakeButton("<", 30, function()
  if offset > 0 then offset = math.max(0, offset - ROWS); UpdateList() end
end)
prevBtn:SetPoint("RIGHT", nextBtn, "LEFT", -4, 0)

local pageText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
pageText:SetPoint("RIGHT", prevBtn, "LEFT", -6, 0)

local function Header(text, x)
  local h = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  h:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -62)
  h:SetText(text)
end
Header("Item", 44); Header("Slot", 240); Header("Gain", 320); Header("Buyout", 370)

local rows = {}
for i = 1, ROWS do
  local r = CreateFrame("Button", nil, frame)
  r:SetWidth(430); r:SetHeight(ROW_HEIGHT)
  r:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, -76 - (i - 1) * ROW_HEIGHT)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
  r:RegisterForClicks("LeftButtonUp")

  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetWidth(18); r.icon:SetHeight(18)
  r.icon:SetPoint("LEFT", r, "LEFT", 2, 0)

  local function FS(x, w, justify)
    local f = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f:SetPoint("LEFT", r, "LEFT", x, 0)
    f:SetWidth(w); f:SetHeight(ROW_HEIGHT)
    f:SetJustifyH(justify or "LEFT")
    return f
  end
  r.name  = FS(24, 194)
  r.slot  = FS(220, 76)
  r.gain  = FS(300, 44)
  r.price = FS(346, 84, "RIGHT")

  r:SetScript("OnEnter", function(self)
    self = self or this
    local e = self.entry
    if not e then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(e.itemString)
    GameTooltip:AddLine(" ")
    if e.engine == "eca" then
      GameTooltip:AddLine(string.format("%s  (+%.1f points, Equip Compare Adv)", e.verdict or "Upgrade", e.gain), 0.2, 1, 0.6)
    else
      GameTooltip:AddLine(string.format("Score %.1f  (+%.1f over equipped)", e.score or 0, e.gain), 0.2, 1, 0.6)
    end
    if e.future then
      GameTooltip:AddLine("Wearable at level " .. e.useLevel .. " - you can buy it now and equip it then.", 1, 0.65, 0)
    end
    GameTooltip:AddLine(e.listings .. " listing(s), cheapest " .. Money(e.price), 1, 1, 1)
    GameTooltip:AddLine("Click: search it in the AH.  Shift-click: link in chat.", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  r:SetScript("OnClick", function(self)
    self = self or this
    local e = self.entry
    if not e then return end
    if IsShiftKeyDown() and ChatFrameEditBox and ChatFrameEditBox:IsVisible() then
      ChatFrameEditBox:Insert(e.link)
      return
    end
    if scan.active then Print("Wait for the scan to finish."); return end
    if BrowseName and AuctionFrameBrowse and AuctionFrameBrowse:IsVisible() then
      BrowseName:SetText(e.name)
      AuctionFrameBrowse.page = 0
      AuctionFrameBrowse_Search()
    else
      -- Replacement AH addons (Aegis, aux) have their own search box.
      Print("Search for this in your AH window: " .. e.link)
    end
  end)
  rows[i] = r
end

UpdateList = function()
  BuildDisplay()
  local n = getn(display)
  if offset >= n then offset = 0 end
  for i = 1, ROWS do
    local r = rows[i]
    local e = display[offset + i]
    r.entry = e
    if e then
      r.icon:SetTexture(e.texture)
      r.name:SetText(e.link)
      if e.future then
        r.slot:SetText("|cffffa500Lvl " .. e.useLevel .. "|r")
      else
        r.slot:SetText(e.slot or "")
      end
      r.gain:SetText(string.format("|cff33ff33+%.1f|r", e.gain))
      r.price:SetText(Money(e.price))
      r:Show()
    else
      r:Hide()
    end
  end
  if db.sortMode == "value" then sortBtn:SetText("Sort: Value") else sortBtn:SetText("Sort: Gain") end
  local who = "you"
  if db.target and acct.chars[db.target] then who = acct.chars[db.target].name end
  forBtn:SetText("For: " .. who)
  pageText:SetText((math.floor(offset / ROWS) + 1) .. " / " .. math.max(1, math.ceil(n / ROWS)))
  if scan.active then scanBtn:Disable(); forBtn:Disable() else scanBtn:Enable(); forBtn:Enable() end
end

---------------------------------------------------------------------------
-- Tooltip comparison: bags, vendors, loot, AH, quest rewards.
-- Adds a line for you and, if any, for alts it would be an upgrade for.
---------------------------------------------------------------------------
local function AppendComparison(tooltip, loadIntoTip, link)
  if not db or not db.tooltip then return end
  local me = MyProfile()
  PrepTip()
  loadIntoTip()
  local info = ReadTip()
  FillFromItemInfo(info, link)
  lastHover = info
  if not info.slotName then return end -- not equippable gear

  local added = false
  if ECAReady() then
    -- Equip Compare Adv already shows its panel for you; add only the alts.
  elseif info.unusable then
    tooltip:AddLine("GearScout: you can't use this", 0.6, 0.6, 0.6)
    added = true
  else
    local s = Score(info.stats, IsRangedSlot(info.slotName), me.weights)
    local gain, label = Evaluate(info.slotName, s, me.eq, me.class)
    if gain and info.reqLevel and info.reqLevel > me.level then
      label = label .. ", Lvl " .. info.reqLevel
    end
    if gain then
      if gain > 0.05 then
        tooltip:AddLine(string.format("GearScout: +%.1f upgrade (%s)", gain, label), 0.2, 1, 0.2)
      elseif gain < -0.05 then
        tooltip:AddLine(string.format("GearScout: %.1f vs equipped (%s)", gain, label), 1, 0.3, 0.3)
      else
        tooltip:AddLine("GearScout: same as equipped (" .. label .. ")", 0.8, 0.8, 0.8)
      end
      added = true
    end
  end

  if db.tooltipAlts then
    local keys = AltKeys()
    for i = 1, getn(keys) do
      local p = AltProfile(keys[i])
      -- include gear the alt can wear within the "levels ahead" window
      local check = p and { class = p.class, classLocal = p.classLocal,
                            level = p.level + db.levelsAhead, isMe = false }
      if p and CanEquip(check, info) then
        local s = Score(info.stats, IsRangedSlot(info.slotName), p.weights)
        local gain, label = Evaluate(info.slotName, s, p.eq, p.class)
        local need = math.max(info.reqLevel or 0, ProfLevel(p.class, info))
        if label and need > p.level then label = label .. ", Lvl " .. need end
        if gain and gain > 0.05 then
          tooltip:AddLine(string.format("  %s: +%.1f (%s)", p.name, gain, label), 0.4, 0.8, 1)
          added = true
        end
      end
    end
  end
  if added then tooltip:Show() end -- resize to fit the new lines
end

-- getLink(a1, a2) returns the item's link, for the slot fallback above.
local function HookSetter(name, getLink)
  local orig = GameTooltip[name]
  if not orig then return end
  GameTooltip[name] = function(self, a1, a2, a3)
    local r1, r2, r3 = orig(self, a1, a2, a3)
    local link = nil
    if getLink then link = getLink(a1, a2) end
    AppendComparison(self, function() tip[name](tip, a1, a2, a3) end, link)
    return r1, r2, r3
  end
end

local function LinkVia(fname)
  return function(a1, a2)
    local f = G[fname]
    if f then return f(a1, a2) end
  end
end

HookSetter("SetBagItem", LinkVia("GetContainerItemLink"))   -- bags and bank bags
HookSetter("SetMerchantItem", LinkVia("GetMerchantItemLink"))
HookSetter("SetLootItem", LinkVia("GetLootSlotLink"))
HookSetter("SetAuctionItem", LinkVia("GetAuctionItemLink"))
HookSetter("SetQuestItem", LinkVia("GetQuestItemLink"))     -- quest reward choices
HookSetter("SetQuestLogItem", LinkVia("GetQuestLogItemLink"))

---------------------------------------------------------------------------
-- Events & scan driver
---------------------------------------------------------------------------
local driver = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT",
                     "PLAYER_LEVEL_UP", "UNIT_INVENTORY_CHANGED", "AUCTION_HOUSE_SHOW",
                     "AUCTION_HOUSE_CLOSED", "AUCTION_ITEM_LIST_UPDATE" }) do
  driver:RegisterEvent(e)
end

local snapshotAt -- refresh this character's snapshot shortly after login

local function OnLoad()
  GearScoutDB = GearScoutDB or {}
  db = GearScoutDB
  db.weights = db.weights or ClassDefaults()
  db.minGain = db.minGain or 1
  db.maxPrice = db.maxPrice or 0
  -- db.minQuality: nil = auto (white+ to level 12, green+ after), or 0-4
  db.sortMode = db.sortMode or "gain"
  db.queryDelay = db.queryDelay or 5
  db.yieldTime = db.yieldTime or 10
  db.maxLatency = db.maxLatency or 600
  db.levelsBelow = db.levelsBelow or 5
  db.levelsAhead = db.levelsAhead or 5
  if (db.schema or 1) < 2 then
    -- 1.2 defaulted to 3s between searches; raise saved settings to 5s
    db.queryDelay = math.max(db.queryDelay, 5)
    db.schema = 2
  end
  if db.schema < 3 then
    -- before 1.5 every character saved minQuality = 1 (white) by default;
    -- switch those to "auto" so greens are the floor after level 12
    if db.minQuality == 1 then db.minQuality = nil end
    db.schema = 3
  end
  if db.autoShow == nil then db.autoShow = true end
  if db.tooltip == nil then db.tooltip = true end
  if db.tooltipAlts == nil then db.tooltipAlts = true end

  GearScoutAccount = GearScoutAccount or {}
  acct = GearScoutAccount
  acct.chars = acct.chars or {}
  acct.log = acct.log or {}
  acct.dumps = acct.dumps or {}

  -- Record Lua errors that mention GearScout in the saved log.
  if geterrorhandler and seterrorhandler then
    local old = geterrorhandler()
    seterrorhandler(function(msg)
      if msg and string.find(tostring(msg), "GearScout") then AddLog("ERROR " .. tostring(msg)) end
      if old then return old(msg) end
    end)
  end

  UpdateList()
  SetStatus("Open the Auction House and press Scan AH.")
end

driver:SetScript("OnEvent", function(self, ev, a1)
  ev = ev or event
  a1 = a1 or arg1
  if ev == "ADDON_LOADED" then
    if a1 == ADDON then OnLoad() end
    return
  end
  if not db then return end

  if ev == "PLAYER_ENTERING_WORLD" or ev == "PLAYER_LEVEL_UP" then
    equippedDirty = true
    snapshotAt = GetTime() + 2
  elseif ev == "PLAYER_LOGOUT" then
    if equippedDirty then ScoreEquipped() end
  elseif ev == "UNIT_INVENTORY_CHANGED" then
    if a1 == "player" then equippedDirty = true; snapshotAt = GetTime() + 1 end
  elseif ev == "AUCTION_HOUSE_SHOW" then
    ahOpen = true
    Log("AH opened")
    if db.autoShow then frame:Show() end
  elseif ev == "AUCTION_HOUSE_CLOSED" then
    -- fires more than once per close (and on disconnect); log it once
    if ahOpen then Log("AH closed") end
    ahOpen = false
    if scan.active then StopScan("Scan stopped: Auction House closed.") end
  elseif ev == "AUCTION_ITEM_LIST_UPDATE" then
    -- fires several times per search; wait for it to settle
    if scan.active and scan.waiting then scan.processAt = GetTime() + 0.3 end
  end
end)

driver:SetScript("OnUpdate", function()
  local now = GetTime()
  if snapshotAt and now >= snapshotAt and db then
    snapshotAt = nil
    if equippedDirty then ScoreEquipped() end
  end
  if not scan.active then return end

  if scan.processAt and now >= scan.processAt then
    scan.processAt = nil
    ProcessPage()
    return
  end
  if scan.queryPending and now >= scan.nextAt then
    local quietFor = now - lastForeignQueryAt
    if quietFor < db.yieldTime then
      SetStatus(string.format("Waiting: another addon is using the AH (%ds)...",
        math.ceil(db.yieldTime - quietFor)))
      return
    end
    local wait = db.queryDelay + scan.backoff
    if now - lastAnyQueryAt < wait then
      if scan.backoff > 0 then
        SetStatus(string.format("Server is slow; waiting %ds before the next page...",
          math.ceil(wait - (now - lastAnyQueryAt))))
      end
      return
    end
    if not CanSendAuctionQuery() then return end
    local lat = Latency()
    if lat and lat > db.maxLatency then
      scan.nextAt = now + 2
      SetStatus("Paused: latency " .. lat .. "ms (limit " .. db.maxLatency .. "ms)...")
      Log("Paused for latency")
      return
    end
    SendQuery()
  elseif scan.waiting and not scan.processAt and now - scan.sentAt > 5 and not scan.stallNoted then
    -- In the logged disconnect the server went silent for 11s first.
    -- Whatever happens next, wait at least 20s before searching again.
    scan.stallNoted = true
    scan.backoff = math.max(scan.backoff, 20)
    Log("No answer after 5s; server may be struggling, backing off")
    SetStatus("Server is slow to answer; waiting...")
  elseif scan.waiting and not scan.processAt and now - scan.sentAt > 30 then
    -- long wait before retrying, so a slow answer is never overlapped
    Log("No answer in 30s, retrying page " .. scan.page)
    scan.waiting = false
    scan.queryPending = true
    scan.nextAt = now + db.queryDelay
  end
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local function ShowHelp()
  Print("/gsc  - toggle window")
  Print("/gsc scan  - scan the AH (must be open)")
  Print("/gsc for NAME  - scan for an alt (or /gsc for me)")
  Print("/gsc chars  - list characters GearScout knows")
  Print("/gsc forget NAME  - remove a character")
  Print("/gsc weights | weight STAT VALUE | reset  - stat weights")
  Print("/gsc levels BELOW AHEAD  - level window to search (now -" .. db.levelsBelow .. " / +" .. db.levelsAhead .. ")")
  Print("/gsc quality auto|white|green|blue|epic  - lowest quality to search (now " ..
        (db.minQuality and QUALITY[db.minQuality] or "auto") .. ")")
  Print("/gsc maxprice GOLD | mingain N  - result filters")
  Print("/gsc delay SECONDS  - wait between AH searches (now " .. db.queryDelay .. ")")
  Print("/gsc yield SECONDS  - quiet time needed after another addon searches (now " .. db.yieldTime .. ")")
  Print("/gsc maxping MS  - pause scanning above this latency (now " .. db.maxLatency .. ")")
  Print("/gsc tooltip | alttips | autoshow  - toggles")
  Print("/gsc engine [eca|own]  - who scores items for you (Equip Compare Adv if installed)")
  Print("/gsc debug  - toggle debug log;  /gsc log  - show it;  /gsc clearlog")
  Print("/gsc dump  - save the last hovered item's tooltip text for bug reports")
end

local function FindChar(name)
  name = string.lower(name or "")
  for key, c in pairs(acct.chars) do
    if string.lower(c.name) == name and c.realm == GetRealmName()
       and c.faction == UnitFactionGroup("player") then
      return key
    end
  end
end

SLASH_GEARSCOUT1 = "/gearscout"
SLASH_GEARSCOUT2 = "/gsc"
SlashCmdList["GEARSCOUT"] = function(msg)
  local _, _, cmd, rest = string.find(msg or "", "^(%S*)%s*(.-)$")
  cmd = string.lower(cmd or "")

  if cmd == "" then
    if frame:IsVisible() then frame:Hide() else frame:Show() end
  elseif cmd == "scan" then
    frame:Show(); StartScan()
  elseif cmd == "for" then
    if scan.active then Print("Wait for the scan to finish."); return end
    if rest == "" or string.lower(rest) == "me" or string.lower(rest) == string.lower(UnitName("player")) then
      db.target = nil
    else
      local key = FindChar(rest)
      if not key then Print("Unknown character '" .. rest .. "'. Log in on it once first. See /gsc chars."); return end
      db.target = key
    end
    seen = {}; UpdateList()
    Print("Scanning for: " .. TargetProfile().name)
  elseif cmd == "chars" then
    for key, c in pairs(acct.chars) do
      Print(c.name .. " - " .. c.realm .. ", level " .. c.level .. " " .. (c.classLocal or c.class) ..
            " (" .. (c.faction or "?") .. ")")
    end
  elseif cmd == "forget" then
    local key = FindChar(rest)
    if key and key ~= MyKey() then
      acct.chars[key] = nil; altCache[key] = nil
      if db.target == key then db.target = nil end
      Print("Forgot " .. rest .. "."); UpdateList()
    else
      Print("Can't forget '" .. rest .. "'.")
    end
  elseif cmd == "weights" then
    local keys = {}
    for k in pairs(db.weights) do table.insert(keys, k) end
    table.sort(keys)
    for _, k in ipairs(keys) do
      Print(k .. " = " .. db.weights[k] .. "  (" .. (STAT_HELP[k] or "?") .. ")")
    end
  elseif cmd == "weight" then
    local _, _, stat, val = string.find(rest, "^(%S+)%s+(%S+)$")
    stat = stat and string.upper(stat)
    val = tonumber(val)
    if not stat or not val or not STAT_HELP[stat] then
      local keys = {}
      for k in pairs(STAT_HELP) do table.insert(keys, k) end
      table.sort(keys)
      Print("Usage: /gsc weight STAT VALUE. Stats: " .. table.concat(keys, ", "))
      return
    end
    if val == 0 then db.weights[stat] = nil else db.weights[stat] = val end
    equippedDirty = true
    Print(stat .. " weight set to " .. val .. ". Rescan to apply.")
  elseif cmd == "reset" then
    db.weights = ClassDefaults()
    equippedDirty = true
    Print("Weights reset to class defaults. Rescan to apply.")
  elseif cmd == "maxprice" then
    db.maxPrice = tonumber(rest) or 0
    Print("Max price: " .. (db.maxPrice == 0 and "no limit" or db.maxPrice .. "g"))
    UpdateList()
  elseif cmd == "mingain" then
    db.minGain = tonumber(rest) or 1
    Print("Minimum gain: " .. db.minGain); UpdateList()
  elseif cmd == "quality" then
    local v = string.lower(rest or "")
    if v == "auto" then
      db.minQuality = nil
    elseif QUALITY_BY_NAME[v] then
      db.minQuality = QUALITY_BY_NAME[v]
    elseif tonumber(v) and QUALITY[tonumber(v)] then
      db.minQuality = tonumber(v)
    elseif v ~= "" then
      Print("Usage: /gsc quality auto|grey|white|green|blue|epic")
      return
    end
    if db.minQuality then
      Print("Searching " .. QUALITY[db.minQuality] .. " items and better. Rescan to apply.")
    else
      Print("Quality: auto (white+ up to level " .. AUTO_WHITE_UNTIL .. ", green+ after). Rescan to apply.")
    end
  elseif cmd == "levels" then
    local _, _, below, ahead = string.find(rest or "", "^(%d+)%s*(%d*)$")
    below, ahead = tonumber(below), tonumber(ahead)
    if below then db.levelsBelow = math.min(below, 60) end
    if ahead then db.levelsAhead = math.min(ahead, 20) end
    local L = UnitLevel("player")
    Print("Searching required levels " .. math.max(1, L - db.levelsBelow) .. "-" ..
          math.min(MAX_LEVEL, L + db.levelsAhead) .. " (you are " .. L .. "). " ..
          "Set with /gsc levels BELOW AHEAD, e.g. /gsc levels 5 5 or /gsc levels 8 0.")
  elseif cmd == "delay" then
    local v = tonumber(rest)
    if v and v >= 3 then db.queryDelay = v end
    Print("Seconds between AH searches: " .. db.queryDelay .. " (minimum 3)")
  elseif cmd == "yield" then
    local v = tonumber(rest)
    if v and v >= 5 then db.yieldTime = v end
    Print("After another addon searches, wait " .. db.yieldTime .. "s of quiet (minimum 5)")
  elseif cmd == "maxping" then
    local v = tonumber(rest)
    if v and v >= 100 then db.maxLatency = v end
    Print("Scan pauses above " .. db.maxLatency .. "ms latency")
  elseif cmd == "autoshow" then
    db.autoShow = not db.autoShow
    Print("Auto-show with Auction House: " .. (db.autoShow and "on" or "off"))
  elseif cmd == "engine" then
    if rest == "own" then db.engine = "own" elseif rest == "eca" then db.engine = nil; ecaFailed = false end
    local E = EquipCompareAdv
    if type(E) ~= "table" then
      Print("Scoring: GearScout's own. Equip Compare Adv is not installed.")
    elseif ECAReady() then
      Print("Scoring for you: Equip Compare Adv " .. (E.VERSION or "?") .. ". Alts: GearScout. (/gsc engine own to switch)")
    else
      Print("Scoring: GearScout's own" .. (ecaFailed and " (Equip Compare Adv failed this session)" or "") ..
            ". /gsc engine eca to use Equip Compare Adv.")
    end
  elseif cmd == "tooltip" then
    db.tooltip = not db.tooltip
    Print("Upgrade lines on item tooltips: " .. (db.tooltip and "on" or "off"))
  elseif cmd == "alttips" then
    db.tooltipAlts = not db.tooltipAlts
    Print("Alt upgrade lines on tooltips: " .. (db.tooltipAlts and "on" or "off"))
  elseif cmd == "debug" then
    db.debug = not db.debug
    Print("Debug log: " .. (db.debug and "on" or "off") ..
          ". It's saved when you /reload or log out.")
  elseif cmd == "log" then
    local n = getn(acct.log)
    for i = math.max(1, n - 19), n do Print(acct.log[i]) end
    if n == 0 then Print("Log is empty. Turn it on with /gsc debug.") end
  elseif cmd == "clearlog" then
    acct.log = {}; Print("Log cleared.")
  elseif cmd == "dump" then
    if not lastHover then Print("Hover an item first, then /gsc dump."); return end
    table.insert(acct.dumps, lastHover.lines)
    while getn(acct.dumps) > 30 do table.remove(acct.dumps, 1) end
    Print("Saved tooltip of '" .. (lastHover.lines[1] or "?") .. "'. /reload to write it to disk.")
  else
    ShowHelp()
  end
end
