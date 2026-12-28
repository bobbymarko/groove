# Groove

A structured-workout trainer app for indoor cycling: load a workout, let it drive your smart trainer in ERG mode, and ride a pixel-art mountain-bike trail whose hills follow your intervals. Rides are saved as FIT files and can be posted to intervals.icu and Strava. Built with Godot 4.7 and GDScript; macOS first, cross-platform by design.

Source: https://github.com/bobbymarko/groove. Product owner: Bobby Marko. The code is written by Claude following the AI-native SDLC playbook: `intent.md` says why, `spec.md` says what (requirements, architecture, milestones, decisions), `Design.md` says how it looks.

## Download

Grab the latest macOS disk image from the [latest release](https://github.com/bobbymarko/groove/releases/latest), open it and drag Groove to Applications. From 0.0.18 the app is signed and notarized, so it opens without warnings. For 0.0.17 and earlier, clear the quarantine flag once if macOS refuses to open it:

```bash
xattr -dr com.apple.quarantine /Applications/Groove.app
```

Apple Silicon and Intel are both in the one app. macOS will ask for Bluetooth permission on the first scan.

Groove checks GitHub for new releases once a day and shows "Update to x.y.z" in the menu behind the rider's button on Home. On macOS that installs the update in place and relaunches; on Windows it opens the download page.

To try new features early, choose **Betas too** under Settings → About. Betas can have rough edges; choose **Releases** to stop getting them, and you move on to the next release when it is out.

A Windows x86_64 zip is on the same page: unzip, run `Groove.exe` with the `.pck` and `.dll` beside it, and pass SmartScreen with More info, Run anyway. It's unsigned and so far untested on real Windows hardware.

A Linux x86_64 zip is there when a release has one: unzip and run `./Groove.x86_64` with the `.pck` and `.so` beside it. Bluetooth goes through BlueZ, so the `bluetooth` service must be running. It is untested on real Linux hardware.

## What it does
- Ships with eight workouts (recovery, endurance, sweet spot, threshold, VO2, over-unders, Tabata, ramp test) and opens `.zwo`, `.mrc`, `.erg` and FIT workout files, and shows your planned workouts from the intervals.icu calendar by day.
- Controls a Bluetooth FTMS trainer (tested on a Wahoo KICKR CORE) and reads a heart-rate strap, reconnecting after dropouts.
- Ride HUD with the plan drawn as a single coloured "groove", live metrics, a coach who reads the workout's text cues, and keyboard shortcuts. In the realistic look, V (or the button beside Devices) changes the camera: first person, second person (from in front, looking back at you), third person (from behind), from the side, or from a drone above.
- A procedural world with seven scenes (Winter, Summer, Autumn, Spring, Desert, Birchwood, and an Apocalypse where zombies come for you on the hard reps), a day/night cycle that runs at four times real time, weather, tyre marks and dust.
- Imports GPX routes and rides them in the realistic look: a free ride where the trainer follows the real grade (hill feel adjustable, 50 % by default), or any workout on the route's hills. The scenery along the way (woods, fields, scrub, desert, snow, lakes and rivers) comes from OpenStreetMap land cover, looked up once at import, and the season of the day you ride. Deer, foxes, rabbits, raccoons and birds live in the realistic look's scenery, each in its own places, hours and seasons, and can be spotted along the way. In the realistic look the route is ridden on its true map: its real turns, real ground from elevation data, and woods, fields, lakes and rivers where the map has them, with bridges where the trail crosses water.
- Angels Landing in Zion comes with it: summit to the Grotto and back, on the real ground (virtual only: the real trail is closed to bikes).
- So does Mount Rainier: Paradise to Camp Muir over the snow, then down round the rest of the Skyline loop (virtual only).
- Records rides to FIT with power, cadence, heart rate and speed; summary with NP, IF, TSS, kcal and pizza slices; sharing to intervals.icu and Strava with a confirmation step; screenshots saved for manual posting.

## Mods
therealfrog maintains a mod loader for Groove: [groove-modloader](https://github.com/therealfrog/groove-modloader). It adds custom bikes, mounts (a horse, for one) and splash screens, packed as `.zip` mods, with installers for Windows, Mac and Linux.

## Running it
Requirements: macOS with Godot 4.7.2, a Rust toolchain for the Bluetooth extension, and a Bluetooth smart trainer for real rides (a simulator is built in).

```bash
tools/build-gdble.sh          # Bluetooth GDExtension, built from source once (the compiled libraries are not in git)
tools/build-phonon.sh         # coach voice extension for this Mac (a release fetches all platforms from CI: tools/fetch-phonon-ci.sh)
tools/fetch-quaternius.sh Pine_1 Pine_2 Pine_3 Pine_4 Pine_5 Rock_Medium_1 Rock_Medium_2 Rock_Medium_3 DeadTree_1 DeadTree_2 DeadTree_3 DeadTree_4 DeadTree_5 Bush_Common CommonTree_1 CommonTree_2 CommonTree_3 CommonTree_4 CommonTree_5 TwistedTree_1 TwistedTree_2 TwistedTree_3 Bush_Common_Flowers Grass_Common_Tall Grass_Wispy_Tall Flower_3_Group Flower_4_Group Mushroom_Common
tools/fetch-quaternius-un.sh Cactus_1 Cactus_2 Cactus_3 Cactus_4 Cactus_5 CactusFlowers_2 CactusFlowers_3 CactusFlowers_4 CactusFlowers_5 PalmTree_1 PalmTree_2 PalmTree_3 PalmTree_4 Rock_1 Rock_2 Rock_3 Rock_4 Rock_5 Rock_6 Rock_7 BirchTree_1 BirchTree_2 BirchTree_3 BirchTree_4 BirchTree_5 Willow_1 Willow_2 Willow_3 Plant_1 Plant_2 Plant_3 TreeStump WoodLog Grass Flowers BushBerries_1
tools/run-dev.sh              # launches a patched Godot copy that macOS lets use Bluetooth
```

On macOS, Godot itself cannot open Bluetooth without a usage description in its bundle, so `tools/make-dev-runner.sh` builds a patched copy in `build/GrooveDev.app` and `run-dev.sh` launches it. Details in `docs/dev-setup.md`.

Connectors are configured in Settings: an intervals.icu personal API key, and your own Strava API application (client ID and secret, callback domain `localhost`). Secrets are stored encrypted in the app's user folder and never leave the machine except to those services.

## Developing
```bash
tools/test.sh                                             # 91 headless unit tests
tools/shot.sh res://ui/screens/home_screen.tscn build/home.png          # render a screen to a PNG
tools/shot.sh res://ui/screens/ride_screen.tscn build/ride.png ride     # simulated ride with live HUD
tools/relaunch-dev.sh                                     # restart the dev app unless a ride is in progress
```

Layout: `core/` (workout model and parsers, telemetry, FIT), `devices/` (Bluetooth, FTMS, heart rate, simulators), `connectors/` (intervals.icu, Strava, upload queue), `scene/` (world, rider, weather, shaders, presets), `ui/` (screens, sheets, HUD, style), `tools/` (scripts), `tests/`.

Manual hardware test procedures are in `tests/manual.md`.

## Assets and licences
- Quaternius Stylized Nature MegaKit and Ultimate Nature Pack: CC0.
- "Animated Zombie" by Quaternius (via Poly Pizza): CC BY 3.0, attribution required and given here.
- Realistic-look textures (ground, rock, snow, bark, planks): photo-scanned PBR sets from Poly Haven and ambientCG, CC0, fetched at 1K by `tools/fetch-textures.sh` into `assets/textures/` (per-texture sources in `assets/textures/README.md`). Leaves: four ambientCG leaf sets (CC0), cut into one sheet by `tools/cut_leaves.gd`.
- Route scenery: map data © OpenStreetMap contributors, available under the Open Database Licence (openstreetmap.org/copyright), fetched through the public Overpass API.
- Route terrain: elevation from AWS Terrain Tiles (Registry of Open Data on AWS), built by Mapzen from sources including USGS 3DEP and NED, SRTM, GMTED2010, ETOPO1, Canada's CDEM, the EU-DEM (produced using Copernicus data and information funded by the European Union) and others; see github.com/tilezen/joerd/blob/master/docs/attribution.md.
- Angels Landing and Mount Rainier: the trails' lines and Rainier's building outlines © OpenStreetMap contributors (Open Database Licence); heights from USGS 3DEP and aerial pictures from USDA NAIP, served by the U.S. Geological Survey, public domain. Built by `tools/build_showcase.py`.
- Coach voice: Phonon 31m by Gradium (Apache-2.0), downloaded from Hugging Face on request in Settings, not shipped with the app; run through Gradium's phonon-godot extension (MIT or Apache-2.0), which also contains godot-rust (MPL-2.0) and Arm's KleidiAI kernels.
- Fonts: Departure Mono, Outfit and DM Sans (SIL Open Font License), and Pixel Operator (CC0).
- Icon sprite sheet, wordmark, coach portrait and menu background are Bob's.
- Rider: Quaternius Universal Base Characters (Superhero male), CC0, imported with `tools/import_character.py`.
- City bike (Winter swaps it for the fat bike): "Bicycle m." by Milionna, CC BY 4.0, attribution required and given here (https://sketchfab.com/3d-models/bicycle-m-f927bdf50ecd4848b89a8f0961270bc1); slimmed for the game with `tools/slim_bike.py`.

Project licence: MIT (see LICENSE). Full third-party notices in LICENSES.md, also shown from the Licence link in the app.
