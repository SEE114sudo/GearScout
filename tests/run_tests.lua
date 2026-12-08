-- Offline tests for GearScout. Run from the GearScout folder:
--   lua tests/run_tests.lua
-- Works with Lua 5.0 (stock 1.12 client) and Lua 5.1 (ClassicAPI clients).

dofile("tests/mock_wow.lua")
local getn = MockGetn

-- On 5.1, remove the old 5.0 names so the addon's compatibility helpers
-- are actually exercised (a strict ClassicAPI build may not have them).
if _VERSION ~= "Lua 5.0" then
  table.getn = nil; math.mod = nil; string.gfind = nil
end

local passed, failed = 0, 0
local function check(name, cond, detail)
  if cond then
    passed = passed + 1
    print("  ok   " .. name)
  else
    failed = failed + 1
    print("  FAIL " .. name .. (detail and ("  -> " .. tostring(detail)) or ""))
  end
end

local function hoverBag(bag, slot)
  GameTooltip.added = {}
  GameTooltip:SetBagItem(bag, slot)
  return GameTooltip.added
end

local function Has(list, text)
  for i = 1, getn(list) do if list[i] == text then return true end end
  return false
end

---------------------------------------------------------------------------
-- Fixtures: a level 40 warrior "Tank", plus a level 30 priest alt "Healz"
---------------------------------------------------------------------------
local OldHelm   = MakeItem("Old Helm", 101, { {"Old Helm"}, {"Head","Mail"}, {"200 Armor"},
                    {"+5 Strength"}, {"+5 Stamina"} })                     -- 18
local Sword     = MakeItem("Rusty Sword", 102, { {"Rusty Sword"}, {"One-Hand","Sword"},
                    {"(10.0 damage per second)"}, {"+3 Strength"} })        -- 126
local Shield    = MakeItem("Wood Shield", 103, { {"Wood Shield"}, {"Off Hand","Shield"},
                    {"800 Armor"} })                                        -- 16
local RingA     = MakeItem("Copper Band", 104, { {"Copper Band"}, {"Finger"}, {"+4 Stamina"} }) -- 3.2
local RingB     = MakeItem("Iron Band", 105, { {"Iron Band"}, {"Finger"}, {"+10 Strength"} })   -- 20

local GreatHelm = MakeItem("Great Helm", 201, { {"Great Helm"}, {"Binds when equipped"},
                    {"Head","Plate"}, {"300 Armor"}, {"+10 Strength"}, {"+8 Stamina"},
                    {"Requires Level 38"} })                                -- 32.4
local SilkHood  = MakeItem("Silk Hood", 202, { {"Silk Hood"}, {"Head","Cloth"}, {"20 Armor"},
                    {"+10 Intellect"}, {"Requires Level 32"} })
local MightBand = MakeItem("Band of Might", 203, { {"Band of Might"}, {"Finger"}, {"+8 Strength"},
                    {"Requires Level 36"} })
local BigAxe    = MakeItem("Big Axe", 204, { {"Big Axe"}, {"Two-Hand","Axe"},
                    {"(25.0 damage per second)"}, {"+15 Strength"}, {"Requires Level 40"} })
local BadMace   = MakeItem("Cursed Mace", 205, { {"Cursed Mace"}, {"One-Hand","Mace"},
                    {"(30.0 damage per second)"}, {"Requires Level 37"} })
local CursedRing= MakeItem("Cursed Ring", 206, { {"Cursed Ring"}, {"Finger"}, {"+20 Strength"},
                    {"-10 Stamina"} })
local CritCloak = MakeItem("Cloak of Edges", 207, { {"Cloak of Edges"}, {"Back"}, {"30 Armor"},
                    {"Equip: Improves your chance to get a critical strike by 1%."} })
local RedBow    = MakeItem("Elven Bow", 208, { {"Elven Bow"}, {"Ranged","Bow", true},
                    {"(20.0 damage per second)"} })
local Potion    = MakeItem("Healing Potion", 209, { {"Healing Potion"}, {"Use: Restores 500 health."} }, 1)
local ElderRobe = MakeItem("Robe of the Elders", 210, { {"Robe of the Elders"}, {"Chest","Cloth"},
                    {"40 Armor"}, {"+20 Intellect"}, {"Requires Level 35"} })

-- Level window and quality fixtures for a level 40 warrior (window 35-45)
local FutureSword = MakeItem("Gleaming Sword", 213, { {"Gleaming Sword"}, {"One-Hand","Sword"},
                    {"(20.0 damage per second)"}, {"Requires Level 43"} })       -- 240
local TooHighSword = MakeItem("Runed Blade", 214, { {"Runed Blade"}, {"One-Hand","Sword"},
                    {"(30.0 damage per second)"}, {"Requires Level 47"} })
local OldCap    = MakeItem("Old Cap", 215, { {"Old Cap"}, {"Head","Mail"}, {"+20 Strength"},
                    {"Requires Level 10"} })                                -- 40: beats 18, but level 10
local WhiteBracers = MakeItem("Sturdy Bracers", 216, { {"Sturdy Bracers"}, {"Wrist","Mail"},
                    {"100 Armor"}, {"Requires Level 38"} }, 1)              -- white, 2.0
local Fillers = {}
for i = 1, 48 do
  Fillers[i] = MakeItem("Filler Sash " .. i, 300 + i, { {"Filler Sash " .. i}, {"Waist","Cloth"},
                        {"+1 Spirit"}, {"Requires Level 36"} })
end

-- Wands whose tooltip slot line GearScout doesn't recognise (as seen in
-- the user's saved data); the slot must come from GetItemInfo instead.
local Baton     = RegisterItem(MakeItem("Flaring Baton", 211, { {"Flaring Baton"}, {"??"},
                    {"(13.7 damage per second)"} }))
Baton.equipLoc = "INVTYPE_RANGEDRIGHT"; Baton.subType = "Wands"
local NewWand   = RegisterItem(MakeItem("Glowing Wand", 212, { {"Glowing Wand"}, {"??"},
                    {"(20.0 damage per second)"} }))
NewWand.equipLoc = "INVTYPE_RANGEDRIGHT"; NewWand.subType = "Wands"

MOCK.inventory = { [1] = OldHelm, [11] = RingA, [12] = RingB, [16] = Sword, [17] = Shield, [18] = Baton }
MOCK.bags[0] = { GreatHelm, SilkHood, RedBow, Potion, BigAxe, CursedRing, CritCloak, NewWand, FutureSword }

MOCK.listings[2] = { -- Armor
  { item = GreatHelm, buyout = 50000 },
  { item = GreatHelm, buyout = 30000 },
  { item = SilkHood,  buyout = 1000 },
  { item = MightBand, buyout = 20000 },
  { item = ElderRobe, buyout = 5000 },
  { item = OldCap, buyout = 100 },
  { item = WhiteBracers, buyout = 200 },
}
for i = 1, 48 do table.insert(MOCK.listings[2], { item = Fillers[i], buyout = 500 }) end
MOCK.listings[1] = { -- Weapon
  { item = BigAxe,  buyout = 900000 },
  { item = BadMace, buyout = 100, canUse = false },
  { item = FutureSword, buyout = 40000 },
  { item = TooHighSword, buyout = 10 },
}

-- Saved data from earlier logins: a priest alt on the same realm and
-- faction, and an Alliance character that must be ignored.
GearScoutAccount = { chars = {
  ["Healz-Octo"] = { name = "Healz", realm = "Octo", faction = "Horde", class = "PRIEST",
    classLocal = "Priest", level = 30,
    weights = { STA=0.6, INT=1.0, SPI=0.9, SPELLDMG=1.0, HEAL=0.7, MP5=2.0, RDPS=2 },
    gear = { [1] = { stats = { INT = 2 }, slotName = "Head", kind = "Cloth" } } },
  ["Ally-Octo"] = { name = "Ally", realm = "Octo", faction = "Alliance", class = "PRIEST",
    classLocal = "Priest", level = 30, weights = { INT = 1 }, gear = {} },
} }

-- Settings saved by 1.2 (3s delay, quality saved as white) must be updated.
GearScoutDB = { queryDelay = 3, minQuality = 1 }

-- Every search in the log must respect the spacing rules: ours at least
-- 5s after any search, and at least 10s after another addon's (class 4
-- in these tests).
local function CheckSpacing(label)
  local q = MOCK.queries
  local lastAny, lastForeign = -1000, -1000
  local worstAny, worstForeign = 999, 999
  for i = 1, getn(q) do
    if q[i].class == 4 then
      lastForeign = q[i].at
    else
      worstAny = math.min(worstAny, q[i].at - lastAny)
      worstForeign = math.min(worstForeign, q[i].at - lastForeign)
    end
    lastAny = q[i].at
  end
  check(label .. ": >=5s after any search", worstAny >= 5, worstAny)
  check(label .. ": >=10s after another addon's search", worstForeign >= 10, worstForeign)
end

local function TickUntilOurQuery()
  local n = getn(MOCK.queries)
  for i = 1, 100 do
    Tick(0.5)
    if getn(MOCK.queries) > n then return end
  end
end

---------------------------------------------------------------------------
print("Running on " .. _VERSION)
print("Loading addon")
dofile("GearScout.lua")
FireEvent("ADDON_LOADED", "GearScout")
FireEvent("PLAYER_ENTERING_WORLD")
Tick(3)
check("saved variables created", GearScoutDB and GearScoutDB.weights.STR == 2.0)
check("old 3s delay raised to 5s", GearScoutDB.queryDelay == 5, GearScoutDB.queryDelay)
check("old saved white quality switched to auto", GearScoutDB.minQuality == nil, GearScoutDB.minQuality)
check("level window defaults to -5/+5", GearScoutDB.levelsBelow == 5 and GearScoutDB.levelsAhead == 5)
local snap = GearScoutAccount.chars["Tank-Octo"]
check("own gear snapshot saved for alts", snap and snap.level == 40 and snap.gear[1]
  and snap.gear[1].stats.STR == 5 and snap.class == "WARRIOR")

print("Bag tooltips")
check("plate helm upgrade", Has(hoverBag(0, 1), "GearScout: +14.4 upgrade (Head)"))
local t = hoverBag(0, 2)
check("cloth hood: downgrade for you", Has(t, "GearScout: -17.6 vs equipped (Head)"), t[1])
check("cloth hood: upgrade line for priest alt, marked with its level", Has(t, "  Healz: +8.0 (Head, Lvl 32)"), t[2])
check("other-faction alt not shown", getn(t) == 2, getn(t))
check("plate helm: no alt line (priest can't wear plate)", getn(hoverBag(0, 1)) == 1)
check("red (unusable) bow", Has(hoverBag(0, 3), "GearScout: you can't use this"))
check("potion gets no line", getn(hoverBag(0, 4)) == 0)
check("two-hander vs sword+shield", Has(hoverBag(0, 5), "GearScout: +188.0 upgrade (Two-Hand)"))
check("negative stat, vs weaker ring", Has(hoverBag(0, 6), "GearScout: +28.8 upgrade (Finger)"))
check("Equip: crit line parsed", Has(hoverBag(0, 7), "GearScout: +20.6 upgrade (Back)"))
check("equipped wand gets a slot via fallback", GearScoutAccount.chars["Tank-Octo"].gear[18].slotName == "Ranged")
t = hoverBag(0, 8)
check("wand slot from GetItemInfo: compared to equipped wand", Has(t, "GearScout: +6.3 upgrade (Ranged)"), t[1])
check("wand kind from GetItemInfo: priest alt can use it", Has(t, "  Healz: +40.0 (Ranged)"), t[2])
check("gear above your level marked with its level", Has(hoverBag(0, 9), "GearScout: +114.0 upgrade (One-Hand, Lvl 43)"),
  GameTooltip.added[1])

print("Gear and weight changes")
MOCK.inventory[1] = GreatHelm
FireEvent("UNIT_INVENTORY_CHANGED", "player")
check("re-scores after equipping", Has(hoverBag(0, 1), "GearScout: same as equipped (Head)"))
MOCK.inventory[1] = OldHelm
FireEvent("UNIT_INVENTORY_CHANGED", "player")
SlashCmdList["GEARSCOUT"]("weight STA 2")
check("weight change applies", Has(hoverBag(0, 6), "GearScout: +12.0 upgrade (Finger)"))
SlashCmdList["GEARSCOUT"]("reset")
SlashCmdList["GEARSCOUT"]("tooltip")
check("tooltip toggle off", getn(hoverBag(0, 1)) == 0)
SlashCmdList["GEARSCOUT"]("tooltip")

print("Class proficiency (alts)")
local CE = GearScout.CanEquip
local function P(class, level, classLocal) return { class = class, level = level, classLocal = classLocal } end
check("priest can't wear plate", not CE(P("PRIEST", 60), { slotName = "Head", kind = "Plate" }))
check("warrior 40 wears plate", CE(P("WARRIOR", 40), { slotName = "Head", kind = "Plate" }))
check("warrior 39 can't wear plate", not CE(P("WARRIOR", 39), { slotName = "Head", kind = "Plate" }))
check("hunter 30 can't wear mail", not CE(P("HUNTER", 30), { slotName = "Chest", kind = "Mail" }))
check("rogue can't use 2H sword", not CE(P("ROGUE", 60), { slotName = "Two-Hand", kind = "Sword" }))
check("rogue uses 1H sword", CE(P("ROGUE", 60), { slotName = "One-Hand", kind = "Sword" }))
check("mage uses wand", CE(P("MAGE", 20), { slotName = "Ranged", kind = "Wand" }))
check("druid can't use libram", not CE(P("DRUID", 60), { slotName = "Relic", kind = "Libram" }))
check("shaman can't use off-hand weapons", not CE(P("SHAMAN", 60), { slotName = "Off Hand", kind = "Sword" }))
check("class-restricted item", not CE(P("MAGE", 60, "Mage"), { slotName = "Head", kind = "Cloth", classes = "Priest" }))
check("required level", not CE(P("PRIEST", 30), { slotName = "Chest", kind = "Cloth", reqLevel = 35 }))

print("AH with a replacement AH addon (no Blizzard AuctionFrame)")
MOCK.chat = {}
SlashCmdList["GEARSCOUT"]("scan")
check("refuses before the AH opens", ChatHas("Open the Auction House first"))
FireEvent("AUCTION_HOUSE_SHOW")
check("window auto-opens with AH", GearScoutFrame:IsVisible())

print("Scan for yourself, with throttling")
MOCK.chat = {}; MOCK.queries = {}
SlashCmdList["GEARSCOUT"]("scan")
check("scan finishes", RunScan())
local q = MOCK.queries
check("5 searches: weapons now/ahead, armor now (2 pages)/ahead", getn(q) == 5
  and q[1].class == 1 and q[2].class == 1 and q[3].class == 2 and q[3].page == 0
  and q[4].class == 2 and q[4].page == 1 and q[5].class == 2, getn(q))
check("now: levels 35-40 with the usable filter", q[1].minLevel == 35 and q[1].maxLevel == 40 and q[1].usable == 1)
check("ahead: levels 41-45 without it", q[2].minLevel == 41 and q[2].maxLevel == 45 and q[2].usable == nil)
check("auto quality at level 40 searches greens and up", q[1].quality == 2 and q[2].quality == 2, q[1].quality)
CheckSpacing("own scan")
local r = GearScout.GetResults()
local byName = {}
for i = 1, getn(r) do byName[r[i].name] = r[i] end
check("4 upgrades found", getn(r) == 4, getn(r))
check("sorted by gain: Big Axe first", r[1] and r[1].name == "Big Axe")
check("level-10 cap not listed (outside the window)", byName["Old Cap"] == nil)
check("level-47 sword not listed (outside the window)", byName["Runed Blade"] == nil)
check("white bracers not listed (below green)", byName["Sturdy Bracers"] == nil)
check("level-43 sword listed as a future upgrade", byName["Gleaming Sword"] and
  byName["Gleaming Sword"].future and byName["Gleaming Sword"].useLevel == 43)
check("current gear not marked future", byName["Great Helm"] and not byName["Great Helm"].future)
local helm = byName["Great Helm"]
check("duplicates merged at cheapest price", helm and helm.price == 30000 and helm.listings == 2)
SlashCmdList["GEARSCOUT"]("maxprice 10")
check("maxprice 10g hides the 90g axe", getn(GearScout.GetResults()) == 3)
SlashCmdList["GEARSCOUT"]("maxprice 0")

print("High latency pauses the scan")
MOCK.chat = {}; MOCK.queries = {}
MOCK.latency = 900
SlashCmdList["GEARSCOUT"]("scan")
for i = 1, 10 do Tick(1) end
check("no searches while ping is 900ms", getn(MOCK.queries) == 0, getn(MOCK.queries))
MOCK.latency = 80
check("resumes and finishes when ping drops", RunScan())

print("Another addon searches mid-scan")
MOCK.chat = {}; MOCK.queries = {}
SlashCmdList["GEARSCOUT"]("scan")
TickUntilOurQuery()                           -- our first search goes out
QueryAuctionItems("linen cloth", "", "", nil, 4, nil, 0, nil, -1) -- e.g. Aegis
FireEvent("AUCTION_ITEM_LIST_UPDATE")
check("scan still finishes", RunScan())
check("our page was asked for again", getn(MOCK.queries) == 7, getn(MOCK.queries))
check("results not polluted", getn(GearScout.GetResults()) == 4, getn(GearScout.GetResults()))
CheckSpacing("one foreign search")

print("Replay of the disconnect: another addon keeps searching mid-scan")
-- From the user's log: GearScout re-sent 5s after Aegis searched, then the
-- client was disconnected. Now Aegis searches every 4s for 40s.
MOCK.chat = {}; MOCK.queries = {}
SlashCmdList["GEARSCOUT"]("scan")
TickUntilOurQuery()                          -- our first search
local ours = getn(MOCK.queries)
for i = 1, 10 do
  QueryAuctionItems("", "", "", nil, 4, nil, 0, nil, -1)
  FireEvent("AUCTION_ITEM_LIST_UPDATE")
  for k = 1, 8 do Tick(0.5) end              -- 4 seconds
end
local sentDuring = getn(MOCK.queries) - ours - 10
check("GearScout sends nothing while the other addon is active", sentDuring == 0, sentDuring)
check("scan finishes once the AH goes quiet", RunScan())
check("results complete", getn(GearScout.GetResults()) == 4, getn(GearScout.GetResults()))
CheckSpacing("busy AH")

print("Replay of the logged stall: server silent 11s, then another addon searches")
MOCK.chat = {}; MOCK.queries = {}
SlashCmdList["GEARSCOUT"]("scan")
TickUntilOurQuery()
for k = 1, 22 do Tick(0.5) end             -- 11s, no answer from the server
QueryAuctionItems("", "", "", nil, 4, nil, 0, nil, -1)
FireEvent("AUCTION_ITEM_LIST_UPDATE")
local foreignAt = MOCK.time
check("scan finishes after the stall", RunScan())
local nextOurs
for i = 1, getn(MOCK.queries) do
  if MOCK.queries[i].class ~= 4 and MOCK.queries[i].at > foreignAt and not nextOurs then
    nextOurs = MOCK.queries[i].at
  end
end
check("waits >=20s after the stall before searching again",
  nextOurs and nextOurs - foreignAt >= 20, nextOurs and (nextOurs - foreignAt))
CheckSpacing("stall")

print("Scan for an alt")
MOCK.chat = {}; MOCK.queries = {}
SlashCmdList["GEARSCOUT"]("for Ally")
check("other-faction alt rejected", ChatHas("Unknown character"))
SlashCmdList["GEARSCOUT"]("for healz")
check("target set to alt", ChatHas("Scanning for: Healz"))
SlashCmdList["GEARSCOUT"]("scan")
check("alt scan finishes", RunScan())
q = MOCK.queries
check("one search per category for an alt", getn(q) == 2, getn(q))
check("alt window 25-35, no usable filter", q[1].usable == nil and q[1].minLevel == 25 and q[1].maxLevel == 35)
r = GearScout.GetResults()
byName = {}
for i = 1, getn(r) do byName[r[i].name] = r[i] end
check("priest: cloth hood (now) and robe (level 35) found", getn(r) == 2 and byName["Silk Hood"]
  and byName["Robe of the Elders"], getn(r))
check("robe marked for level 35", byName["Robe of the Elders"] and byName["Robe of the Elders"].future
  and byName["Robe of the Elders"].useLevel == 35)
SlashCmdList["GEARSCOUT"]("for me")

print("Quality and level settings")
SlashCmdList["GEARSCOUT"]("quality white")
MOCK.chat = {}; MOCK.queries = {}
SlashCmdList["GEARSCOUT"]("scan")
RunScan()
byName = {}
r = GearScout.GetResults()
for i = 1, getn(r) do byName[r[i].name] = r[i] end
check("/gsc quality white: searches whites", MOCK.queries[1].quality == 1, MOCK.queries[1].quality)
check("white bracers now listed", byName["Sturdy Bracers"] ~= nil)
SlashCmdList["GEARSCOUT"]("quality auto")
check("/gsc quality auto clears the setting", GearScoutDB.minQuality == nil)

SlashCmdList["GEARSCOUT"]("levels 30 0")
MOCK.chat = {}; MOCK.queries = {}
SlashCmdList["GEARSCOUT"]("scan")
RunScan()
byName = {}
r = GearScout.GetResults()
for i = 1, getn(r) do byName[r[i].name] = r[i] end
local anyAhead = false
for i = 1, getn(MOCK.queries) do if MOCK.queries[i].minLevel == 41 then anyAhead = true end end
check("/gsc levels 30 0: window 10-40", MOCK.queries[1].minLevel == 10 and MOCK.queries[1].maxLevel == 40)
check("no 'ahead' searches when ahead is 0", not anyAhead)
check("the level-10 cap is found with a wider window", byName["Old Cap"] ~= nil)
SlashCmdList["GEARSCOUT"]("levels 5 5")

MOCK.level = 10
MOCK.chat = {}; MOCK.queries = {}
SlashCmdList["GEARSCOUT"]("scan")
RunScan()
check("level 10: window 5-15, whites included (auto)", MOCK.queries[1].minLevel == 5 and
  MOCK.queries[2].maxLevel == 15 and MOCK.queries[1].quality == 1, MOCK.queries[1].quality)
MOCK.level = 58
MOCK.chat = {}; MOCK.queries = {}
SlashCmdList["GEARSCOUT"]("scan")
RunScan()
check("level 58: window capped at 60", MOCK.queries[2].maxLevel == 60, MOCK.queries[2].maxLevel)
MOCK.level = 40

print("Scan stops if the AH closes")
SlashCmdList["GEARSCOUT"]("scan")
Tick(0.5)
FireEvent("AUCTION_HOUSE_CLOSED")
local n = getn(MOCK.queries)
for i = 1, 10 do Tick(1) end
check("no more searches after close", getn(MOCK.queries) == n)

print("Debug log and tooltip dump")
SlashCmdList["GEARSCOUT"]("debug")
FireEvent("AUCTION_HOUSE_SHOW")
SlashCmdList["GEARSCOUT"]("scan")
RunScan()
local logged = false
for i = 1, getn(GearScoutAccount.log) do
  if string.find(GearScoutAccount.log[i], "Query class", 1, true) then logged = true end
end
check("searches logged with latency", logged and string.find(GearScoutAccount.log[1], "[80ms]", 1, true))
hoverBag(0, 1)
SlashCmdList["GEARSCOUT"]("dump")
local d = GearScoutAccount.dumps[1]
check("dump saved tooltip text", d and d[1] == "Great Helm" and d[3] == "Head  ||  Plate", d and d[3])

print("")
print(passed .. " passed, " .. failed .. " failed")
if failed > 0 then os.exit(1) end
