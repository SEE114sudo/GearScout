-- GearScout: scans the Auction House for upgrades to your equipped gear.
-- Written for the 1.12 client (OctoWoW / Turtle-style), which runs Lua 5.0:
-- no '#' operator, no '%' operator (use math.mod), no string.match,
-- event handlers read the globals 'this', 'event' and 'arg1'.

local ADDON = "GearScout"
local ROWS = 14
local ROW_HEIGHT = 20

---------------------------------------------------------------------------
-- Default stat weights per class. Rough leveling-oriented starting points;
-- tune with  /gsc weight STAT VALUE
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
-- Tooltip parsing (English client text)
---------------------------------------------------------------------------
-- What each tooltip slot word means. Numbers are inventory slot IDs.
local SLOTS = {
  ["Head"]=1, ["Neck"]=2, ["Shoulder"]=3, ["Chest"]=5, ["Waist"]=6, ["Legs"]=7,
  ["Feet"]=8, ["Wrist"]=9, ["Hands"]=10, ["Back"]=15, ["Main Hand"]=16,
  ["Ranged"]=18, ["Thrown"]=18, ["Relic"]=18,
  ["Finger"]="RING", ["Trinket"]="TRINKET",
  ["One-Hand"]="1H", ["Two-Hand"]="2H",
  ["Off Hand"]="OH", ["Held In Off-hand"]="OH",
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
    for i = 1, table.getn(EQUIP_PATTERNS) do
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

-- Reads whatever is currently loaded into the scanning tooltip.
-- Returns stats table, slot word ("Head", "Two-Hand", ...), the
-- right-hand text on the slot line ("Shield", "Sword", "Cloth", ...),
-- and whether the game shows the slot/armor type in red (can't use it).
local function ReadTip()
  local stats, slotName, kind, unusable = {}, nil, nil, false
  for i = 1, tip:NumLines() do
    local left = getglobal("GearScoutTipTextLeft" .. i)
    local text = left and left:GetText()
    if text then
      if not slotName and SLOTS[text] then
        slotName = text
        if IsRed(left) then unusable = true end
        local right = getglobal("GearScoutTipTextRight" .. i)
        if right and right:IsShown() then
          kind = right:GetText()
          if IsRed(right) then unusable = true end
        end
      end
      ParseLine(text, stats)
    end
  end
  return stats, slotName, kind, unusable
end

local function PrepTip()
  tip:SetOwner(WorldFrame, "ANCHOR_NONE")
  tip:ClearLines()
end

---------------------------------------------------------------------------
-- Scoring
---------------------------------------------------------------------------
local db
local weights
local equipped = {}
local equippedDirty = true -- set when gear or weights change

local function IsRangedSlot(slotName)
  return slotName == "Ranged" or slotName == "Thrown"
end

local function Score(stats, ranged)
  local s = 0
  for stat, v in pairs(stats) do
    local key = stat
    if stat == "DPS" and ranged then key = "RDPS" end
    s = s + v * (weights[key] or 0)
  end
  return s
end

local function CanDualWield()
  local _, class = UnitClass("player")
  return class == "WARRIOR" or class == "ROGUE" or class == "HUNTER"
end

local function ScoreEquipped()
  equipped = {}
  for slot = 1, 18 do
    local e = { score = 0 }
    if slot ~= 4 and GetInventoryItemLink("player", slot) then
      PrepTip()
      tip:SetInventoryItem("player", slot)
      local stats, slotName, kind = ReadTip()
      e.score = Score(stats, slot == 18)
      e.slotName = slotName
      e.kind = kind
      e.link = GetInventoryItemLink("player", slot)
    end
    equipped[slot] = e
  end
  equippedDirty = false
end

local function EnsureEquipped()
  if equippedDirty then
    weights = db.weights
    ScoreEquipped()
  end
end

-- Returns gain over what it would replace, and a label for the slot.
local function Evaluate(slotName, score)
  local m = SLOTS[slotName]
  local eq = equipped
  local mhIs2H = eq[16].slotName == "Two-Hand"

  if type(m) == "number" then
    if m == 16 and mhIs2H then
      return score - (eq[16].score), "Main Hand"
    end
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
    if CanDualWield() and not mhIs2H and ohIsWeapon then
      base = math.min(eq[16].score, eq[17].score)
    end
    return score - base, "One-Hand"
  elseif m == "OH" then
    if mhIs2H then return nil end -- can't use an off-hand with a 2H equipped
    return score - eq[17].score, "Off Hand"
  end
  return nil
end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99GearScout|r: " .. msg)
end

local function Money(c)
  c = math.floor(c or 0)
  local g = math.floor(c / 10000)
  local s = math.floor(math.mod(c, 10000) / 100)
  local cc = math.mod(c, 100)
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

local function ClassDefaults()
  local _, class = UnitClass("player")
  return CopyTable(DEFAULT_WEIGHTS[class] or DEFAULT_WEIGHTS.WARRIOR)
end

---------------------------------------------------------------------------
-- Auction House scanning
---------------------------------------------------------------------------
local scan = { active = false }
local seen = {}     -- itemString -> entry
local display = {}  -- filtered + sorted entries
local offset = 0
local UpdateList, SetStatus -- forward declarations

local SCAN_CLASSES = { 1, 2 } -- auction categories: 1 = Weapon, 2 = Armor

local function AHOpen()
  return AuctionFrame and AuctionFrame:IsVisible()
end

local function StartScan()
  if not AHOpen() then
    Print("Open the Auction House first.")
    return
  end
  if scan.active then Print("Already scanning."); return end
  weights = db.weights
  ScoreEquipped()
  seen = {}
  scan.active = true
  scan.classPos = 1
  scan.page = 0
  scan.waiting = false
  scan.queryPending = true
  scan.processAt = nil
  SetStatus("Starting scan...")
end

local function StopScan(msg)
  scan.active = false
  scan.waiting = false
  scan.queryPending = false
  scan.processAt = nil
  if msg then SetStatus(msg) end
  UpdateList()
end

local function SendQuery()
  local classIndex = SCAN_CLASSES[scan.classPos]
  -- name, minLevel, maxLevel, invType, class, subclass, page, usableOnly, quality
  QueryAuctionItems("", "", UnitLevel("player"), nil, classIndex, nil, scan.page, 1, -1)
  scan.queryPending = false
  scan.waiting = true
  scan.sentAt = GetTime()
end

local function ProcessItem(i)
  local name, texture, count, quality, canUse, level, minBid, minInc, buyout =
    GetAuctionItemInfo("list", i)
  if not name or not canUse then return end
  if not buyout or buyout <= 0 then return end -- bid-only auctions are skipped
  if (quality or 0) < db.minQuality then return end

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
  local stats, slotName = ReadTip()
  entry = { name = name, link = link, itemString = itemString, texture = texture,
            price = buyout, listings = 1 }
  if slotName then
    local s = Score(stats, IsRangedSlot(slotName))
    local gain, label = Evaluate(slotName, s)
    entry.score = s
    entry.gain = gain
    entry.slot = label
  end
  seen[itemString] = entry
end

local function ProcessPage()
  scan.waiting = false
  local batch, total = GetNumAuctionItems("list")
  for i = 1, batch do ProcessItem(i) end

  local classes = { GetAuctionItemClasses() }
  local cname = classes[SCAN_CLASSES[scan.classPos]] or "?"
  local pages = math.max(1, math.ceil(total / 50))
  SetStatus("Scanning " .. cname .. ": page " .. (scan.page + 1) .. " / " .. pages)

  if (scan.page + 1) * 50 < total then
    scan.page = scan.page + 1
  else
    scan.classPos = scan.classPos + 1
    scan.page = 0
  end

  if scan.classPos > table.getn(SCAN_CLASSES) then
    offset = 0
    StopScan()
    SetStatus("Done. " .. table.getn(display) .. " upgrade(s) found.")
    Print("Scan complete: " .. table.getn(display) .. " upgrade(s) found.")
  else
    scan.queryPending = true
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

-- Read-only access to the current results (used by the offline tests).
GearScout = { GetResults = function() return display end }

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
frame:SetScript("OnDragStart", function() this:StartMoving() end)
frame:SetScript("OnDragStop", function() this:StopMovingOrSizing() end)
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

local scanBtn = MakeButton("Scan AH", 90, function() StartScan() end)
scanBtn:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 18, 16)

local sortBtn = MakeButton("Sort: Gain", 100, function()
  if db.sortMode == "value" then db.sortMode = "gain" else db.sortMode = "value" end
  offset = 0
  UpdateList()
end)
sortBtn:SetPoint("LEFT", scanBtn, "RIGHT", 6, 0)

local nextBtn = MakeButton(">", 30, function()
  if offset + ROWS < table.getn(display) then offset = offset + ROWS; UpdateList() end
end)
nextBtn:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -18, 16)

local prevBtn = MakeButton("<", 30, function()
  if offset > 0 then offset = math.max(0, offset - ROWS); UpdateList() end
end)
prevBtn:SetPoint("RIGHT", nextBtn, "LEFT", -4, 0)

local pageText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
pageText:SetPoint("RIGHT", prevBtn, "LEFT", -6, 0)

-- column headers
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

  r:SetScript("OnEnter", function()
    if not this.entry then return end
    GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(this.entry.itemString)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Score " .. string.format("%.1f", this.entry.score) ..
      "  (+" .. string.format("%.1f", this.entry.gain) .. " over equipped)", 0.2, 1, 0.6)
    GameTooltip:AddLine(this.entry.listings .. " listing(s), cheapest " .. Money(this.entry.price), 1, 1, 1)
    GameTooltip:AddLine("Click: search it in the AH.  Shift-click: link in chat.", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  r:SetScript("OnClick", function()
    local e = this.entry
    if not e then return end
    if IsShiftKeyDown() and ChatFrameEditBox:IsVisible() then
      ChatFrameEditBox:Insert(e.link)
      return
    end
    if scan.active then Print("Wait for the scan to finish."); return end
    if AuctionFrameBrowse and AuctionFrameBrowse:IsVisible() then
      BrowseName:SetText(e.name)
      AuctionFrameBrowse.page = 0
      AuctionFrameBrowse_Search()
    else
      Print("Open the Browse tab of the Auction House to search for " .. e.link)
    end
  end)
  rows[i] = r
end

UpdateList = function()
  BuildDisplay()
  local n = table.getn(display)
  if offset >= n then offset = 0 end
  for i = 1, ROWS do
    local r = rows[i]
    local e = display[offset + i]
    r.entry = e
    if e then
      r.icon:SetTexture(e.texture)
      r.name:SetText(e.link)
      r.slot:SetText(e.slot or "")
      r.gain:SetText("|cff33ff33+" .. string.format("%.1f", e.gain) .. "|r")
      r.price:SetText(Money(e.price))
      r:Show()
    else
      r:Hide()
    end
  end
  if db.sortMode == "value" then sortBtn:SetText("Sort: Value") else sortBtn:SetText("Sort: Gain") end
  local pages = math.max(1, math.ceil(n / ROWS))
  pageText:SetText(math.floor(offset / ROWS) + 1 .. " / " .. pages)
  if scan.active then scanBtn:Disable() else scanBtn:Enable() end
end

---------------------------------------------------------------------------
-- Tooltip comparison: adds "+12.3 upgrade" lines when you hover gear in
-- your bags, at vendors, in loot windows, in the AH and on quest rewards.
---------------------------------------------------------------------------
local function AppendComparison(tooltip, loadIntoTip)
  if not db or not db.tooltip then return end
  EnsureEquipped()
  PrepTip()
  loadIntoTip()
  local stats, slotName, kind, unusable = ReadTip()
  if not slotName then return end -- not equippable gear

  if unusable then
    tooltip:AddLine("GearScout: you can't use this", 0.6, 0.6, 0.6)
    tooltip:Show()
    return
  end

  local s = Score(stats, IsRangedSlot(slotName))
  local gain, label = Evaluate(slotName, s)
  if not gain then return end

  if gain > 0.05 then
    tooltip:AddLine(string.format("GearScout: +%.1f upgrade (%s)", gain, label), 0.2, 1, 0.2)
  elseif gain < -0.05 then
    tooltip:AddLine(string.format("GearScout: %.1f vs equipped (%s)", gain, label), 1, 0.3, 0.3)
  else
    tooltip:AddLine("GearScout: same as equipped (" .. label .. ")", 0.8, 0.8, 0.8)
  end
  tooltip:Show() -- resize the tooltip to fit the new line
end

-- Wraps one GameTooltip:SetXxx method. The original runs first, then the
-- same item is loaded into our hidden tooltip and scored.
local function HookSetter(name)
  local orig = GameTooltip[name]
  if not orig then return end
  GameTooltip[name] = function(self, a1, a2, a3)
    local r1, r2, r3 = orig(self, a1, a2, a3)
    AppendComparison(self, function() tip[name](tip, a1, a2, a3) end)
    return r1, r2, r3
  end
end

HookSetter("SetBagItem")       -- bags and bank bags
HookSetter("SetMerchantItem")  -- vendor window
HookSetter("SetLootItem")      -- loot window
HookSetter("SetAuctionItem")   -- AH browse list
HookSetter("SetQuestItem")     -- quest reward choices (NPC dialog)
HookSetter("SetQuestLogItem")  -- quest rewards in the quest log

---------------------------------------------------------------------------
-- Events & scan driver
---------------------------------------------------------------------------
local driver = CreateFrame("Frame")
driver:RegisterEvent("ADDON_LOADED")
driver:RegisterEvent("AUCTION_HOUSE_SHOW")
driver:RegisterEvent("AUCTION_HOUSE_CLOSED")
driver:RegisterEvent("AUCTION_ITEM_LIST_UPDATE")
driver:RegisterEvent("UNIT_INVENTORY_CHANGED")

driver:SetScript("OnEvent", function()
  if event == "ADDON_LOADED" and arg1 == ADDON then
    GearScoutDB = GearScoutDB or {}
    db = GearScoutDB
    db.weights = db.weights or ClassDefaults()
    db.minGain = db.minGain or 1
    db.maxPrice = db.maxPrice or 0
    db.minQuality = db.minQuality or 1 -- 0 poor, 1 common, 2 uncommon...
    db.sortMode = db.sortMode or "gain"
    if db.autoShow == nil then db.autoShow = true end
    if db.tooltip == nil then db.tooltip = true end
    weights = db.weights
    UpdateList()
    SetStatus("Open the Auction House and press Scan AH.")
  elseif event == "UNIT_INVENTORY_CHANGED" then
    if arg1 == "player" then equippedDirty = true end
  elseif event == "AUCTION_HOUSE_SHOW" then
    if db and db.autoShow then frame:Show() end
  elseif event == "AUCTION_HOUSE_CLOSED" then
    if scan.active then StopScan("Scan stopped: Auction House closed.") end
  elseif event == "AUCTION_ITEM_LIST_UPDATE" then
    -- this event can fire several times per query; wait for it to settle
    if scan.active and scan.waiting then scan.processAt = GetTime() + 0.3 end
  end
end)

driver:SetScript("OnUpdate", function()
  if not scan.active then return end
  local now = GetTime()
  if scan.processAt and now >= scan.processAt then
    scan.processAt = nil
    ProcessPage()
    return
  end
  if scan.queryPending and CanSendAuctionQuery() then
    SendQuery()
  elseif scan.waiting and not scan.processAt and now - scan.sentAt > 15 then
    scan.queryPending = true -- no reply, retry the same page
  end
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local function ShowHelp()
  Print("/gsc  - toggle window")
  Print("/gsc scan  - scan the AH (must be open)")
  Print("/gsc weights  - list your stat weights")
  Print("/gsc weight STAT VALUE  - set a weight, e.g. /gsc weight STA 1.2")
  Print("/gsc reset  - restore class default weights")
  Print("/gsc maxprice GOLD  - hide items above this buyout (0 = no limit)")
  Print("/gsc mingain N  - hide upgrades smaller than N points")
  Print("/gsc quality N  - minimum quality (0 grey, 1 white, 2 green, 3 blue)")
  Print("/gsc autoshow  - toggle opening with the Auction House")
  Print("/gsc tooltip  - toggle upgrade lines on item tooltips")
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
      Print("Usage: /gsc weight STAT VALUE. Stats:")
      local keys = {}
      for k in pairs(STAT_HELP) do table.insert(keys, k) end
      table.sort(keys)
      Print(table.concat(keys, ", "))
      return
    end
    if val == 0 then db.weights[stat] = nil else db.weights[stat] = val end
    equippedDirty = true
    Print(stat .. " weight set to " .. val .. ". Rescan to apply.")
  elseif cmd == "reset" then
    db.weights = ClassDefaults(); weights = db.weights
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
    db.minQuality = tonumber(rest) or 1
    Print("Minimum quality: " .. db.minQuality .. ". Rescan to apply.")
  elseif cmd == "autoshow" then
    db.autoShow = not db.autoShow
    Print("Auto-show with Auction House: " .. (db.autoShow and "on" or "off"))
  elseif cmd == "tooltip" then
    db.tooltip = not db.tooltip
    Print("Upgrade lines on item tooltips: " .. (db.tooltip and "on" or "off"))
  else
    ShowHelp()
  end
end
