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
3. Start the game, open Offline and pick "the_racemod-1071". Pause > Racing.

The map lies where the game keeps its online maps, so the online version of it does not have to be downloaded again.
You installed an older copy, with the map in custom_maps\the_racemod? Delete that folder, it is not used any more.

You have the race mod already? Then you do not need this: the six tracks are in it, with their real frames.
You use another mod that has its own "override.cfg" in the game folder?
Then keep your file (do not replace it) and add this line under [autoload]:
   ZRaces="*res://mods/zone_races.gd"

MORE TRACKS
Put any track file from the race mod (Share, or its My Tracks folder) into mods\races. It shows up on the Racing page of the map.

GOOD TO KNOW
The game only loads races from its server, so one small script (mods\zone_races.gd) adds these files to its list.
With a connection the Racing page shows every online race of this map, 70 of them, these six first. All of those have the
game's online leaderboard. Without a connection you see the six from this zip, and your times on them stay on this PC.

REMOVE
In the game folder delete:
   mods\zone_races.gd
   mods\races
   custom_maps\the_racemod-1071
   override.cfg   (or only the ZRaces line, if other mods use the file)

THE MAP
Kowloon Tsai Park, Hong Kong. Map data (c) OpenStreetMap contributors, Open Database License
(https://www.openstreetmap.org/copyright). Terrain: Mapzen / AWS open terrain tiles.
Scanned surfaces and plants: Poly Haven, ambientCG and 3dtextures.me (CC0).
