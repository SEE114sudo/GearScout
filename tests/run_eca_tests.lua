-- GearScout + Equip Compare Adv integration tests.
-- Loads the REAL Equip Compare Adv code from a sibling folder, the way the
-- two addons sit side by side in Interface\AddOns:
--   AddOns\GearScout\         (run from here)
--   AddOns\EquipCompareAdv\
-- Run:  lua tests/run_eca_tests.lua

dofile("tests/mock_wow.lua")
local getn = MockGetn
local ECA_DIR = "../EquipCompareAdv/"

local probe = io.open(ECA_DIR .. "Core.lua", "r")
if not probe then
  print("Equip Compare Adv not found at " .. ECA_DIR .. " - skipping these tests.")
  return
end
probe:close()

local passed, failed = 0, 0
local function check(name, cond, detail)
  if cond then passed = passed + 1; print("  ok   " .. name)
  else failed = failed + 1; print("  FAIL " .. name .. (detail and ("  -> " .. tostring(detail)) or "")) end
end
local function Has(list, pattern)
  for i = 1, getn(list) do if string.find(list[i], pattern, 1, true) then return true end end
  return false
end

-- Character stats Equip Compare Adv reads for its "Overall" numbers.
function UnitDamage() return 40, 60, 0, 0 end
function UnitAttackSpeed() return 2.6, nil end
function UnitRangedDamage() return 0, 0, 0 end
function UnitArmor() return 1000, 1000 end
function GetDodgeChance() return 5 end
function GetParryChance() return 5 end
function GetCritChance() return 5 end

---------------------------------------------------------------------------
-- Fixtures: level 40 warrior
---------------------------------------------------------------------------
local OldHelm   = MakeItem("Old Helm", 101, { {"Old Helm"}, {"Head","Mail"}, {"200 Armor"},
                    {"+5 Strength"}, {"+5 Stamina"} })
local Sword     = MakeItem("Rusty Sword", 102, { {"Rusty Sword"}, {"One-Hand","Sword"},
                    {"10 - 20 Damage","Speed 2.60"}, {"(10.0 damage per second)"}, {"+3 Strength"} })
local Shield    = MakeItem("Wood Shield", 103, { {"Wood Shield"}, {"Off Hand","Shield"}, {"800 Armor"} })
local GreatHelm = MakeItem("Great Helm", 201, { {"Great Helm"}, {"Binds when equipped"},
                    {"Head","Plate"}, {"300 Armor"}, {"+10 Strength"}, {"+8 Stamina"},
                    {"Requires Level 38"} })
local SilkHood  = MakeItem("Silk Hood", 202, { {"Silk Hood"}, {"Head","Cloth"}, {"20 Armor"},
                    {"+10 Intellect"}, {"Requires Level 38"} })
local BigAxe    = MakeItem("Big Axe", 204, { {"Big Axe"}, {"Two-Hand","Axe"},
                    {"30 - 50 Damage","Speed 3.20"}, {"(25.0 damage per second)"}, {"+15 Strength"},
                    {"Requires Level 40"} })
-- A wand as these clients show it: the type on the LEFT of the slot line.
local Wand      = MakeItem("Glowing Wand", 212, { {"Glowing Wand"}, {"Wand"},
                    {"15 - 25 Fire Damage","Speed 1.50"}, {"(13.3 damage per second)"} })

MOCK.inventory = { [1] = OldHelm, [16] = Sword, [17] = Shield }
MOCK.bags[0] = { GreatHelm, SilkHood, BigAxe, Wand }
MOCK.listings[2] = { { item = GreatHelm, buyout = 30000 }, { item = SilkHood, buyout = 1000 } }
MOCK.listings[1] = { { item = BigAxe, buyout = 900000 } }

---------------------------------------------------------------------------
print("Running on " .. _VERSION .. " with Equip Compare Adv from " .. ECA_DIR)
for _, f in ipairs({ "Core.lua", "Stats.lua", "Profiles.lua", "Compare.lua", "Panel.lua", "Arrows.lua", "Options.lua" }) do
  dofile(ECA_DIR .. f)
end
dofile("GearScout.lua")
FireEvent("ADDON_LOADED", "EquipCompareAdv")
FireEvent("ADDON_LOADED", "GearScout")
FireEvent("VARIABLES_LOADED")
FireEvent("PLAYER_LOGIN")
FireEvent("PLAYER_ENTERING_WORLD")
Tick(3)
check("Equip Compare Adv " .. tostring(EquipCompareAdv.VERSION) .. " loaded and ready",
  EquipCompareAdv.char ~= nil and EquipCompareAdv.db ~= nil)

MOCK.chat = {}
SlashCmdList["GEARSCOUT"]("engine")
check("/gsc engine reports Equip Compare Adv", Has(MOCK.chat, "Scoring for you: Equip Compare Adv"), MOCK.chat[1])

print("Tooltips")
GameTooltip.added = {}
GameTooltip:SetBagItem(0, 1)
check("no duplicate GearScout line for you (Equip Compare Adv shows its panel)",
  not Has(GameTooltip.added, "GearScout:"), GameTooltip.added[1])

print("Auction House scan scored by Equip Compare Adv")
FireEvent("AUCTION_HOUSE_SHOW")
MOCK.chat = {}
SlashCmdList["GEARSCOUT"]("scan")
check("scan finishes", RunScan())
local r = GearScout.GetResults()
local byName = {}
for i = 1, getn(r) do byName[r[i].name] = r[i] end
check("plate helm listed", byName["Great Helm"] ~= nil)
check("scored by Equip Compare Adv", byName["Great Helm"] and byName["Great Helm"].engine == "eca")
check("carries its verdict", byName["Great Helm"] and type(byName["Great Helm"].verdict) == "string",
  byName["Great Helm"] and byName["Great Helm"].verdict)
check("two-hander compared against both hands", byName["Big Axe"] and
  byName["Big Axe"].slot == "Main Hand + Off Hand", byName["Big Axe"] and byName["Big Axe"].slot)
check("cloth intellect hood not listed for a warrior", byName["Silk Hood"] == nil)

print("Fallback when Equip Compare Adv breaks")
local realCompare = EquipCompareAdv.Compare
EquipCompareAdv.Compare = function() error("simulated failure") end
MOCK.chat = {}
SlashCmdList["GEARSCOUT"]("scan")
check("scan still finishes", RunScan())
check("user told once", Has(MOCK.chat, "Equip Compare Adv scoring failed"))
r = GearScout.GetResults()
check("results from GearScout's own scoring", getn(r) >= 1 and r[1].engine == nil, r[1] and r[1].engine)
local logged = false
for i = 1, getn(GearScoutAccount.log) do
  if string.find(GearScoutAccount.log[i], "Equip Compare Adv scoring failed", 1, true) then logged = true end
end
check("failure written to the saved log", logged)
EquipCompareAdv.Compare = realCompare

print("Switching engines")
SlashCmdList["GEARSCOUT"]("engine own")
GameTooltip.added = {}
GameTooltip:SetBagItem(0, 1)
check("own engine: GearScout line back", Has(GameTooltip.added, "GearScout: +"), GameTooltip.added[1])
SlashCmdList["GEARSCOUT"]("engine eca")
MOCK.chat = {}
SlashCmdList["GEARSCOUT"]("scan")
RunScan()
r = GearScout.GetResults()
check("eca engine restored after a failure", getn(r) >= 1 and r[1].engine == "eca", r[1] and r[1].engine)

print("Wand with its type on the left of the slot line")
SlashCmdList["GEARSCOUT"]("engine own")
GameTooltip.added = {}
GameTooltip:SetBagItem(0, 4)
check("GearScout recognises it as a ranged item", Has(GameTooltip.added, "(Ranged)"), GameTooltip.added[1])

print("")
print(passed .. " passed, " .. failed .. " failed")
if failed > 0 and not KEEP_RUNNING then os.exit(1) end
