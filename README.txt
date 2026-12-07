GearScout - Auction House upgrade finder for the 1.12 client (OctoWoW)

INSTALL
  Put this folder at  World of Warcraft\Interface\AddOns\GearScout
  (GearScout.toc must be directly inside it). Restart the game.
  If it shows as out of date, tick "Load out of date AddOns".

USE
  - Hover gear in bags, vendors, loot, the AH or quest rewards: a GearScout
    line shows the upgrade (green), downgrade (red) or "can't use".
  - Open the AH and click "Scan AH" for a list of upgrades you can buy.
  - /gsc help  for all commands.

OFFLINE TESTS (optional, needs any Lua 5.0+ interpreter)
  cd GearScout
  lua tests/run_tests.lua
  The game ignores the tests folder; it isn't listed in the .toc.

IN-GAME TEST CHECKLIST
  1. /console scriptErrors 1   (shows Lua errors as popups) then /reload
  2. /gsc  -> window opens.  /gsc weights -> your class weights print.
  3. Hover a piece of gear in your bags -> GearScout line appears.
  4. Swap that item on, hover the old one -> numbers flip.
  5. Open the AH, click Scan AH -> status counts pages, list fills.
  6. Click a row (Browse tab open) -> AH searches that item.
  7. Close the AH mid-scan -> "Scan stopped" in the window.
