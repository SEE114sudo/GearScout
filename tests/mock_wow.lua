-- Minimal fake of the 1.12 WoW API, just enough to load GearScout and
-- drive it from tests. Runs on Lua 5.0 (stock client) and 5.1 (ClassicAPI).

local getn = table.getn or function(t)
  local n = 0
  while t[n + 1] ~= nil do n = n + 1 end
  return n
end
MockGetn = getn

-- On 5.0 handlers get no arguments (vanilla); on 5.1 they get (self, event, ...)
-- like a ClassicAPI client, so both code paths are exercised.
local MODERN = _VERSION ~= "Lua 5.0"

MOCK = {
  time = 100,
  level = 40,
  class = "WARRIOR", classLocal = "Warrior",
  name = "Tank", realm = "Octo", faction = "Horde",
  latency = 80,
  inventory = {},   -- [slotId] = item
  bags = {},        -- [bag][slot] = item
  listings = {},    -- [classIndex] = { { item = ..., buyout = ..., canUse = false? }, ... }
  queries = {},     -- log of QueryAuctionItems calls
  chat = {},
  frames = {},
  current = { total = 0, items = {} },
}

-- lines = { {left, right, rightRed, leftRed}, ... }
-- The required level is read from a "Requires Level N" line, like the server knows it.
function MakeItem(name, id, lines, quality)
  local req = 0
  for i = 1, getn(lines) do
    local _, _, lvl = string.find(lines[i][1], "^Requires Level (%d+)")
    if lvl then req = tonumber(lvl) end
  end
  return { name = name, id = id, quality = quality or 2, lines = lines, reqLevel = req,
           link = "|cff1eff00|Hitem:" .. id .. ":0:0:0|h[" .. name .. "]|h|r" }
end

local G = getfenv(0)

-- Generic UI object: any Capitalized method that isn't defined is a no-op.
function Stub(o)
  o = o or {}
  o.scripts = {}
  setmetatable(o, { __index = function(t, k)
    if type(k) == "string" and string.find(k, "^%u") then
      return function() return nil end
    end
    return nil
  end })
  o.SetScript = function(self, k, f) self.scripts[k] = f end
  o.CreateFontString = function()
    local fs = Stub()
    fs.SetText = function(self, t) self.text = t end
    fs.GetText = function(self) return self.text end
    return fs
  end
  o.CreateTexture = function() return Stub() end
  o.Show = function(self) self.visible = true end
  o.Hide = function(self) self.visible = false end
  o.IsVisible = function(self) return self.visible end
  o.IsShown = function(self) return self.visible end
  o.RegisterEvent = function(self, e)
    if not self.events then self.events = {}; table.insert(MOCK.frames, self) end
    self.events[e] = true
  end
  return o
end

local function TooltipLine(tt, i, side)
  local fs = Stub()
  fs.GetText = function()
    local l = tt.lines[i]
    if not l then return nil end
    if side == "Left" then return l[1] else return l[2] end
  end
  fs.IsShown = function()
    local l = tt.lines[i]
    return l and (side == "Left" or l[2] ~= nil)
  end
  fs.GetTextColor = function()
    local l = tt.lines[i]
    local red = l and ((side == "Left" and l[4]) or (side == "Right" and l[3]))
    if red then return 1, 0.12, 0.12 end
    return 1, 1, 1
  end
  return fs
end

function MakeTooltip(name)
  local tt = Stub()
  tt.lines = {}
  tt.added = {}
  for i = 1, 30 do
    G[name .. "TextLeft" .. i] = TooltipLine(tt, i, "Left")
    G[name .. "TextRight" .. i] = TooltipLine(tt, i, "Right")
  end
  local function load(self, item)
    self.lines = {}
    self.added = {}
    if item then
      for i = 1, getn(item.lines) do self.lines[i] = item.lines[i] end
    end
    return nil
  end
  tt.SetOwner = function() end
  tt.ClearLines = function(self) self.lines = {} end
  tt.NumLines = function(self) return getn(self.lines) end
  -- like the real client: returns hasItem
  tt.SetInventoryItem = function(self, unit, slot)
    load(self, MOCK.inventory[slot])
    return MOCK.inventory[slot] ~= nil
  end
  tt.SetBagItem = function(self, bag, slot) return load(self, MOCK.bags[bag] and MOCK.bags[bag][slot]) end
  tt.SetMerchantItem = function(self, i) return load(self, nil) end
  tt.SetLootItem = function(self, i) return load(self, nil) end
  tt.SetQuestItem = function(self, t, i) return load(self, nil) end
  tt.SetQuestLogItem = function(self, t, i) return load(self, nil) end
  tt.SetAuctionItem = function(self, kind, i) return load(self, MOCK.current.items[i].item) end
  tt.SetHyperlink = function() end
  tt.AddLine = function(self, text) table.insert(self.added, text) end
  return tt
end

---------------------------------------------------------------------------
-- Globals the addon touches
---------------------------------------------------------------------------
function getglobal(n) return G[n] end
function setglobal(n, v) G[n] = v end
tinsert = table.insert
UISpecialFrames = {}
SlashCmdList = {}

UIParent = Stub()
WorldFrame = Stub()
DEFAULT_CHAT_FRAME = Stub({ AddMessage = function(self, m) table.insert(MOCK.chat, m) end })
ChatFrameEditBox = Stub()
GameTooltip = MakeTooltip("GameTooltip")

function CreateFrame(kind, name, parent, template)
  local f
  if kind == "GameTooltip" then f = MakeTooltip(name) else f = Stub() end
  if name then G[name] = f end
  return f
end

function GetTime() return MOCK.time end
function date() return "12:00:00" end
function time() return 1000 end
function GetNetStats() return 0, 0, MOCK.latency end
function UnitName() return MOCK.name end
function GetRealmName() return MOCK.realm end
function UnitFactionGroup() return MOCK.faction end
function UnitClass() return MOCK.classLocal, MOCK.class end
function UnitLevel() return MOCK.level end
function IsShiftKeyDown() return nil end
function GetInventoryItemLink(unit, slot)
  local it = MOCK.inventory[slot]
  return it and it.link
end

-- Auction House. AuctionFrame is deliberately left undefined, like a
-- client where Aegis replaces the Blizzard AH window.
function GetAuctionItemClasses() return "Weapon", "Armor" end
function CanSendAuctionQuery() return 1 end
-- Filters like the server: required level window, usable now (class and
-- level), minimum quality; then hands back one page of 50.
local function UsableNow(a)
  return a.canUse ~= false and a.item.reqLevel <= MOCK.level
end
function QueryAuctionItems(name, minL, maxL, inv, class, sub, page, usable, quality)
  table.insert(MOCK.queries, { class = class, page = page, minLevel = minL, maxLevel = maxL,
                               usable = usable, quality = quality, at = MOCK.time })
  local matches = {}
  local all = MOCK.listings[class] or {}
  for i = 1, getn(all) do
    local a = all[i]
    local rl = a.item.reqLevel
    local ok = true
    if type(minL) == "number" and rl < minL then ok = false end
    if type(maxL) == "number" and rl > maxL then ok = false end
    if usable and not UsableNow(a) then ok = false end
    if type(quality) == "number" and quality >= 0 and a.item.quality < quality then ok = false end
    if ok then table.insert(matches, a) end
  end
  local items = {}
  for i = (page or 0) * 50 + 1, math.min(getn(matches), ((page or 0) + 1) * 50) do
    table.insert(items, matches[i])
  end
  MOCK.current = { total = getn(matches), items = items }
end
function GetNumAuctionItems(kind)
  return getn(MOCK.current.items), MOCK.current.total
end
function GetAuctionItemInfo(kind, i)
  local a = MOCK.current.items[i]
  local it = a.item
  local canUse = nil
  if UsableNow(a) then canUse = 1 end
  return it.name, "Interface\\Icons\\INV_Misc_QuestionMark", 1, it.quality, canUse,
         0, a.buyout, 0, a.buyout, 0, nil, "Seller"
end
function GetAuctionItemLink(kind, i) return MOCK.current.items[i].item.link end
function GetContainerItemLink(bag, slot)
  local it = MOCK.bags[bag] and MOCK.bags[bag][slot]
  return it and it.link
end

-- Items can carry .equipLoc and .subType; returned in the 1.12 order
-- on Lua 5.0 and in the modern (ClassicAPI) order on 5.1.
MOCK.itemsById = {}
function RegisterItem(it) MOCK.itemsById[it.id] = it; return it end
function GetItemInfo(id)
  local it = MOCK.itemsById[id]
  if not it or not it.equipLoc then return nil end
  if MODERN then
    return it.name, it.link, it.quality, 20, 18, "Weapon", it.subType, 1, it.equipLoc, "icon"
  end
  return it.name, it.link, it.quality, 18, "Weapon", it.subType, 1, it.equipLoc, "icon"
end

---------------------------------------------------------------------------
-- Test helpers
---------------------------------------------------------------------------
function FireEvent(e, a1)
  for _, f in ipairs(MOCK.frames) do
    if f.events[e] and f.scripts.OnEvent then
      this = f; event = e; arg1 = a1
      if MODERN then f.scripts.OnEvent(f, e, a1) else f.scripts.OnEvent() end
    end
  end
end

function Tick(seconds)
  MOCK.time = MOCK.time + (seconds or 0)
  for _, f in ipairs(MOCK.frames) do
    if f.scripts.OnUpdate then
      this = f
      if MODERN then f.scripts.OnUpdate(f, seconds or 0) else f.scripts.OnUpdate() end
    end
  end
end

function ChatHas(text)
  for i = 1, getn(MOCK.chat) do
    if string.find(MOCK.chat[i], text, 1, true) then return true end
  end
  return false
end

-- Runs the scan state machine until it finishes. The fake server answers
-- each search right after it's sent.
function RunScan(maxSteps)
  for step = 1, (maxSteps or 1000) do
    local before = getn(MOCK.queries)
    Tick(0.5)
    if getn(MOCK.queries) > before then FireEvent("AUCTION_ITEM_LIST_UPDATE") end
    if ChatHas("Scan complete") then return true end
  end
  return false
end
