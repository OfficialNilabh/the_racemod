# Real drone-racing track layouts, seasons 2025 and 2026

Collected 2026-12-15. Every folder holds the source diagram(s) as downloaded (PDF pages also rendered to PNG) and a `layout.json`.
Positions are in the units and frame stated in each `layout.json`. "Flown" counts numbered passes (an element flown twice has two entries).

## Kept tracks (transcribed)

| slug | name | organiser | year | class | footprint | flown | confidence | positions from | main diagram | source |
|---|---|---|---|---|---|---|---|---|---|---|
| `multigp_gq_2026` | 2026 Global Qualifier (AryFPV) | MultiGP | 2026 | 5inch | 150 x 70 ft build box (45.7 x 21.3 m) | 17 | positions high, order medium-low | published distances | `Ortho_grid_feet.png`, `Final-Track.png`, `build_ft_p*.png` | https://www.multigp.com/globalqualifier/2026-gq-track-verification/ |
| `multigp_gq_2025_spring` | 2025 Spring Global Qualifier "Ursa" | MultiGP | 2025 | 5inch | 200 x 100 ft (61 x 30.5 m) | 17 | positions high, order medium | published coordinates (survey CSV) | `2025-Ursa-Top-View-Ft.png`, `Ursa_survey_ft.txt`, `Ursa.png` | https://www.multigp.com/globalqualifier/2025-spring-gq-verification/ |
| `multigp_gq_2025_summer` | 2025 Summer Global Qualifier "Sagittarius" | MultiGP | 2025 | 5inch | about 175 x 90 ft (53.5 x 27.5 m) | 15 | positions high, order medium-low | published distances | `Sagitarius-Overhead.png`, `SagittariusLine.png` | https://www.multigp.com/globalqualifier/2025-summer-gq-verification/ |
| `multigp_champs_2026` | 2026 MultiGP Championship (Dallas) | MultiGP | 2026 | 5inch | about 405 x 223 ft (123 x 68 m) | 28 | medium | measured, 100 ft speed trap = 541 px | `Main-Sections-2.jpg` | https://www.multigp.com/2026-multigp-championiship-track/ |
| `multigp_champs_2025` | 2025 MultiGP Championship (USA BMX, Tulsa) | MultiGP | 2025 | 5inch | about 365 x 200 ft, SCALE ASSUMED | 26 | low | measured, scale assumed from gate width | `Main-Track-Sections.png` | https://www.multigp.com/multigp-championship-2025/2025-track/ |
| `fai_twg_2025_chengdu` | The World Games 2025 "panda" track | FAI / TWG 2025 | 2025 | 5inch | track about 85 x 60 m on a 107 x 71.5 m pitch | 46 (gates 1-44, 32a/b/c) | medium | measured, football pitch markings = 15.0 px/m | `diagram_p1.png` (from `top_night_path_numbers_2.pdf`) | https://www-2025.fai.org/worldgames2025-racetrack |
| `cdra_qualifier_2025_27` | CDRA Qualification Track 2025-26 and 2026-27 (same layout) | MultiGP / CDRA | 2026 | 5inch | 64 x 78 ft (19.5 x 23.8 m) | 7 | positions high, order medium | published distances | `diagram_p1..p3.png` | https://www.multigp.com/cdra/track/ |
| `dis_utt15_2026` | Drones in School UTT Track 15 (Nov 2026) | Drones in School | 2026 | whoop | 26 x 33 ft incl. start (7.9 x 10 m), half basketball court | 8 | medium | published distances | `diagram_p3.png`, `diagram_p4.png` | https://www.dronesinschool.com/virtual |
| `dis_utt16_2026` | Drones in School UTT Track 16 (Dec 2026) | Drones in School | 2026 | whoop | 27 x 28 ft (8.2 x 8.5 m), half basketball court | 8 | medium-low | published distances (one offset measured) | `diagram_p3.png`, `diagram_p4.png` | https://www.dronesinschool.com/virtual |

Footprints: (a) big field = the two championship tracks and the World Games track; the three Global Qualifiers are small 5-inch fields (46-61 m long).
(b) court-sized = `cdra_qualifier_2025_27` fits 32 x 19 m / 36 x 36 m as published; `multigp_gq_2026` (45.7 x 21.3 m) and the summer GQ are slightly too long and would need about 0.75 scaling.
(c) 6 x 6 m whoop room = nothing transcribed fits as published: the two Drones in School tracks need about 8 x 10 m (scale about 0.6-0.7); the RaceGOW tracks below fit easily but are not transcribed.

## RaceGOW (tiny-whoop home tracks) - diagram saved, flight sequence NOT transcribed

How the series is numbered: seasons are called RaceGOW1 ... RaceGOW6; inside a season the tracks are Track1, Track2, ... with a new track every two weeks.
RaceGOW5: Track1 10 Oct 2025, Track2 24 Oct, Track3 7 Nov, Track4 21 Nov, Track5 5 Dec, Track6 19 Dec 2025, Track7 2 Jan 2026, Track8 16 Jan 2026 (video publish dates on the IGOW channel).
RaceGOW6: Track1 25 Sep 2026, Track2 9 Oct, Track3 23 Oct, Track4 6 Nov, Track5 20 Nov, Track6 4 Dec 2026 (deadline 20 Dec 2026; season still running).
So 2025 = RaceGOW5 Track1-6; 2026 = RaceGOW5 Track7-8 and RaceGOW6 Track1-6.
Real size (rules document on racegow.com): every track is a PVC lattice with 24 in minimum gate size and "will fit in a 4 ft x 6 ft rectangle", up to 6 ft tall, built from 20 pipe sections; it may be scaled up as a whole.

| slug | track | year | class | footprint | what is in the folder | status |
|---|---|---|---|---|---|---|
| `racegow_2025_s5t3` | RaceGOW5 Track3 | 2025 | whoop | 4 x 6 x 6 ft at 24 in gates | official animated diagram `diagram.gif`, `key_frames.png` (18 highlighted planes), `layout.json` with empty `elements` | not transcribed |
| `racegow_2025_s5t5` | RaceGOW5 Track5 | 2025 | whoop | same | `diagram.gif`, `key_frames.png` (23), `layout.json` | not transcribed |
| `racegow_2025_s5t6` | RaceGOW5 Track6 | 2025 | whoop | same | `diagram.gif`, `key_frames.png` (23), `layout.json` | not transcribed |
| `racegow_2026_s5t7` | RaceGOW5 Track7 | 2026 | whoop | same | `diagram.gif`, `key_frames.png` (37), `layout.json` | not transcribed |
| `racegow_2026_s5t8` | RaceGOW5 Track8 | 2026 | whoop | same | `diagram.gif`, `key_frames.png` (34), `layout.json` with the 20-pipe structure on the lattice | structure transcribed (matches the local game map of "RaceGOW 5", cross-check only); flight sequence not transcribed |

The diagrams are animations: a green rectangle marks the next opening or fly-around plane and a red arrow draws the line. Turning each of the 18-37 highlighted planes into a lattice face plus direction needs a per-track camera calibration; it was not done, and nothing was guessed.

## Rejected / not found

- RaceGOW5 Track1, Track2, Track4 (2025): the animated diagrams on racegow.com/racegow5 returned HTTP 403 to every download attempt; only the YouTube videos (JxsYLneMV_E, vttIi2UANKk, YDY7uOv0V6Y) and VelociDrone tracks remain. No diagram saved.
- RaceGOW6 Track1-6 (2026): racegow.com/tracks shows only a photo of each PVC structure (saved in `_reference/racegow6_2026/`); the flight line exists only in the YouTube build/flythrough videos and as VelociDrone tracks "RaceGOW6 TrackN". No diagram, not transcribed.
- RaceGOW4: listed as a past season in the registration form, but racegow.com has no RaceGOW4 page (404); its dates could not be confirmed as 2025.
- MultiGP International Open 2026 (Main Stage / World Cup final, World Cup 2, All Skills, Tiny Trainer, Spec) and International Open 2025 (Main Stage, World Cup 1 and 2, All Skills, Spec): official top-down VelociDrone renders with a racing line but no gate numbers, no dimensions and no stated field size. Images kept in `_reference/multigp_io_2026/` and `_reference/multigp_io_2025/`; not transcribed. IO Whoopville: no diagram published (logo only).
- MultiGP Universal Time Trial: the UTT page lists only tracks 1-10 (2017-2020); none released or designated for 2025-2026.
- MultiGP Regional Series 2026, EU Champs 2025/2026, Whooptopia 2026: pages checked, no track sheet or map published.
- MultiGP 2025 GQ contest entries Leo, Libra, Scorpius, Aries: design-contest candidates, not official tracks (Ursa and Sagittarius were used).
- FAI Drone Racing World Cup 2025 (Riyadh, Turkey, Italy bulletins checked): tracks were published only inside the VelociDrone simulator, no course map. No 2026 World Drone Racing Championship map found.
- Drone Champions League, Street League, International Game of Whoop trick seasons, Japanese and European whoop leagues: searches returned no course map with stated sizes for 2025-2026.
- VRL / eSport tracks on multigp.com: simulator-only designs, not copies of real tracks.
- Internet Archive was offline during the search (HTTP 503), so removed pages could not be checked.

## Things to know before trusting the numbers

- The MultiGP GQ and CDRA sheets print stake positions, not gate numbers. Flight order and direction were read from the official renders (racing line / ribbon); loops and double passes are flagged in each `gaps` field.
- Championship and World Games maps are oblique renders: tall objects are displaced, positions are good to about 1 m, headings to about 25 degrees.
- `multigp_champs_2025` has no printed scale at all.
- Drones in School drawings are not to scale and the arrows end at oversized gate icons (1.5-3.5 ft ambiguity).
- "laps": 3 on the GQ tracks is the qualifying rule (fastest 3 consecutive laps), not a race length.
