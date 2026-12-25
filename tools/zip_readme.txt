THE ZONE FPV - RACE MOD
=======================

INSTALL
1. Close the game.
2. Unpack the zip inside your Steam library folder: the folder that holds "steamapps".
   Usually C:\Program Files (x86)\Steam, or for example D:\SteamLibrary.
   (To find it: Steam > right click The Zone FPV > Manage > Browse local files, then go three folders up.)
   Say yes when Windows asks to merge folders.
3. Start the game, open the custom maps and pick "the_racemod". Pause > Racing.

You already use another mod that has its own "override.cfg" in the game folder?
Then keep your file (do not replace it) and add this line under [autoload]:
   ZRaceMod="*res://mods/zracemod_boot.gd"

REMOVE
In the game folder delete:
   mods\thezone_racemod.pck
   mods\zracemod_boot.gd
   custom_maps\the_racemod
   override.cfg   (or only the ZRaceMod line, if other mods use the file)
Only switch it off: put an empty file named RACEMOD_DISABLED into "mods".

RANKED AND PRACTICE
Ranked: the built-in tracks with the track's own drone; the time goes on the board.
Practice: any track with any drone, no times. Tracks you build or edit are always practice.
Flying from the track builder: press B to go back to it.

SLOW PC
Set these in the game's settings BEFORE you open the map, the most useful first:
   Texture quality   Low or Potato  (needs about 1.2 GB less graphics memory, and far away things get simpler)
   Shadows           off
   3D Render scale   50 to 75 %
High looks exactly like before; every step below it is lighter.

SHARE A TRACK
Copy a share code in the builder, or Export the track to a file. The file runs with and without the race mod:
   with the mod      put it into the tracks folder (button on the Racing page)
   without the mod   put it into mods\races (needs The_Zone_Mambo_Races.zip)

YOUR TRACKS AND TIMES are kept in
   %APPDATA%\Godot\app_userdata\The Zone\racemod
Updating or removing the mod does not touch them.

THE MAP
Kowloon Tsai Park, Hong Kong. Map data (c) OpenStreetMap contributors, Open Database License
(https://www.openstreetmap.org/copyright). Terrain: Mapzen / AWS open terrain tiles.
Scanned surfaces and plants: Poly Haven, ambientCG and 3dtextures.me (CC0).
