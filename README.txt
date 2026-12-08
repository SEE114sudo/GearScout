GearScout 1.4 - Auction House upgrade finder for the 1.12 client (OctoWoW)

INSTALL
  Launcher: paste https://github.com/SEE114sudo/GearScout
  Manual:   put this folder at  World of Warcraft\Interface\AddOns\GearScout
            (GearScout.toc directly inside it). Restart the game.

USE
  - Hover gear in bags, vendors, loot, the AH or quest rewards: a GearScout
    line shows upgrade (green), downgrade (red) or "can't use", plus a blue
    line for each alt it would be an upgrade for.
  - Open the AH (Blizzard, Aegis or aux) and click "Scan AH".
  - "For: you" button cycles the scan target through your alts.
  - /gsc help  for all commands.

WORKS WITH EQUIP COMPARE ADV (recommended, optional)
  Equip Compare Adv by stealthzi: https://github.com/notforever-ship-it/EquipCompareAdv
  Install it the same way (paste that link into the launcher). When it is
  installed, GearScout uses it to score items for the character you are
  logged in on: your spec, hit caps, enchants, dual wield, and its verdict
  (BIG UPGRADE, SIDEGRADE...). Set your spec and weights with /eca.
  GearScout still scores alts itself, with /gsc weights.
  /gsc engine        - shows which scoring is in use
  /gsc engine own    - use GearScout's own scoring instead
  If Equip Compare Adv ever errors, GearScout switches to its own scoring
  for the rest of the session and notes it in the debug log.

ALTS
  Log in once on each alt with GearScout enabled. It remembers that
  character's level, class, stat weights and equipped gear. Only alts on the
  same realm and faction are offered. Stat weights for an alt are changed
  while logged in on that alt.

NETWORK SAFETY
  - One AH search at a time, at least 5 seconds after ANY addon's search
      (/gsc delay 8  to slow down)
  - While another addon (Aegis, aux...) is searching, GearScout waits
    until the AH has been quiet for 10 seconds   (/gsc yield 15)
  - Slow server answers make GearScout wait longer (up to +30s);
    no answer within 5s means it waits at least 20s more
  - Pauses while latency is above 600ms   (/gsc maxping 400)
  Tip: don't search in Aegis while a GearScout scan is running.

REPORTING A PROBLEM
  1. /console scriptErrors 1      (Lua errors pop up on screen)
  2. /gsc debug                   (turns on the debug log)
  3. Reproduce the problem. To report wrong scores, hover the item and
     type /gsc dump  (saves its tooltip text).
  4. /reload  or log out normally - this is when WoW writes saved files.
     A disconnect may not save them, so /reload right before you expect trouble.
  5. Send these files:
       WTF\Account\<ACCOUNT>\SavedVariables\GearScout.lua
           (debug log, tooltip dumps, character snapshots)
       WTF\Account\<ACCOUNT>\<Realm>\<Character>\SavedVariables\GearScout.lua
           (that character's settings and weights)
     plus a screenshot of any error popup and your list of addons and mods.

OFFLINE TESTS (optional, any Lua 5.0 or 5.1)
  cd GearScout
  lua tests/run_tests.lua
  lua tests/run_eca_tests.lua   (needs EquipCompareAdv next to GearScout)
