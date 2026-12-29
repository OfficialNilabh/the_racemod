THE ZONE FPV - RACE MOD
=======================

INSTALL
1. Close the game.
2. Unpack the zip inside your Steam library folder: the folder that holds "steamapps".
   Usually C:\Program Files (x86)\Steam, or for example D:\SteamLibrary.
   (To find it: Steam > right click The Zone FPV > Manage > Browse local files, then go three folders up.)
   Say yes when Windows asks to merge folders.
3. Start the game, open Offline and pick "the_racemod-1071". Pause > Racing.

The map lies where the game keeps its online maps, so the online version of it does not have to be downloaded again.
You installed an older copy, with the map in custom_maps\the_racemod? Delete that folder, it is not used any more.

UPDATE
You have the mod already? Download only The_Zone_Race_Mod_Update.zip (a few hundred KB) and unpack it into the same
folder as the first time, with the game closed. Say yes to replace the files. The newest update has all changes since
Ver 1.0 in it. The bottom of the Racing page says which version you have.

You already use another mod that has its own "override.cfg" in the game folder?
Then keep your file (do not replace it) and add this line under [autoload]:
   ZRaceMod="*res://mods/zracemod_boot.gd"

REMOVE
In the game folder delete:
   mods\thezone_racemod.pck
   mods\thezone_racemod_update.pck
   mods\zracemod_boot.gd
   custom_maps\the_racemod-1071
   override.cfg   (or only the ZRaceMod line, if other mods use the file)
Only switch it off: put an empty file named RACEMOD_DISABLED into "mods".

RANKED AND PRACTICE
Ranked: the built-in tracks with the track's own drone; your time goes on The Zone's online leaderboard,
under your Steam name.
Practice: any track with any drone, nothing goes online. Tracks you build or edit are always practice.
Flying from the track builder: press B to go back to it.

GUIDES (PDF)
Install and track builder: https://github.com/OfficialNilabh/the_racemod

SLOW PC
Set these in the game's settings BEFORE you open the map, the most useful first:
   Texture quality   Low or Potato  (needs about 1.2 GB less graphics memory, and far away things get simpler)
   Shadows           off
   3D Render scale   50 to 75 %
High looks exactly like before; every step below it is lighter.

SHARE A TRACK
Every track you make is a file with its name in the My Tracks folder. Share (Racing page or builder) shows it: send it.
A file someone sent you:
   with the mod      put it into your My Tracks folder (folder button on the Racing page); it shows up under "My tracks"
   without the mod   put it into mods\races (needs The_Zone_RaceGOW_6_Races.zip)

Or copy a share code in the builder and paste it in chat.
Tracks from players are for practice; leaderboards belong to the tracks that ship with the mod.

YOUR TRACKS are kept in
   %APPDATA%\Godot\app_userdata\The Zone\racemod\My Tracks
Updating or removing the mod does not touch them.

THE MAP
Kowloon Tsai Park, Hong Kong. Map data (c) OpenStreetMap contributors, Open Database License
(https://www.openstreetmap.org/copyright). Terrain: Mapzen / AWS open terrain tiles.
Scanned surfaces and plants: Poly Haven, ambientCG and 3dtextures.me (CC0).
