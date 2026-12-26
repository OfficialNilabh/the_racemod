THE ZONE FPV - RACEGOW 6 RACES
==============================

Six races for the game WITHOUT the race mod: RaceGOW 6, Track 1 to Track 6, three laps each.
They are made of nothing but gates, so they look right without the mod. They use the game's own
gates, laps, clock and Racing page. Fly them with a whoop.

INSTALL
1. Close the game.
2. Unpack the zip inside your Steam library folder: the folder that holds "steamapps".
   Usually C:\Program Files (x86)\Steam, or for example D:\SteamLibrary.
   (To find it: Steam > right click The Zone FPV > Manage > Browse local files, then go three folders up.)
   Say yes when Windows asks to merge folders.
3. Start the game, open the custom maps and pick "the_racemod". Pause > Racing.

You have the race mod already? Then you do not need this: the six tracks are in it, with their real frames.
You use another mod that has its own "override.cfg" in the game folder?
Then keep your file (do not replace it) and add this line under [autoload]:
   ZRaces="*res://mods/zone_races.gd"

MORE TRACKS
Put any track file from the race mod (Share, or its My Tracks folder) into mods\races. It shows up on the Racing page of the map.

GOOD TO KNOW
The game only loads races from its server, so one small script (mods\zone_races.gd) adds these files to its list.
Your times on these files stay on this PC.
The same races are also online: open "the_racemod" from the game's own custom map list and look at Pause > Racing.
Those come from the game's server and have its online leaderboard. They need no download from here.

REMOVE
In the game folder delete:
   mods\zone_races.gd
   mods\races
   custom_maps\the_racemod
   override.cfg   (or only the ZRaces line, if other mods use the file)

THE MAP
Kowloon Tsai Park, Hong Kong. Map data (c) OpenStreetMap contributors, Open Database License
(https://www.openstreetmap.org/copyright). Terrain: Mapzen / AWS open terrain tiles.
Scanned surfaces and plants: Poly Haven, ambientCG and 3dtextures.me (CC0).
