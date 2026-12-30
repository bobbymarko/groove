# Development setup (macOS)

## Requirements

- Godot 4.7 or newer: `brew install --cask godot`
- A Bluetooth LE trainer for hardware milestones. Everything else runs on the simulated trainer.

## Bluetooth from the editor

The stock Godot.app has no Bluetooth usage description in its Info.plist, so macOS
blocks CoreBluetooth and the GDBLE extension cannot see any devices. Build a patched
copy once and run the project through it:

```bash
tools/make-dev-runner.sh
tools/run-dev.sh
```

The first launch asks for Bluetooth permission for "GrooveDev". Allow it. Output goes to
`build/run.log`. `build/` is ignored by git.

Opening the project in the normal Godot editor is fine for everything that does not
touch Bluetooth.

## Tests and screenshots

```bash
tools/test.sh                      # headless unit tests (tests/unit/test_*.gd)
```

To eyeball a screen without clicking through the app:

```bash
tools/shot.sh res://ui/screens/ride_screen.tscn build/ride.png ride
```

This goes through the dev runner with `open`, which matters: macOS applies the Bluetooth
usage description only when the app is launched through LaunchServices. Executing
`GrooveDev.app/Contents/MacOS/Godot` directly still crashes with a TCC abort as soon as the
Devices autoload touches the radio.

## Getting a change into main

`main` only takes pull requests. A code reviewer (Claude) looks at every new commit of a pull request within a few
minutes, writes what it found on the pull request and sets the `claude-review` check. Green: it can be merged. Red: push a
fix to the same branch, and it looks again. GitHub refuses pushes straight to `main`, so the commit that raises the
version for a release goes through a pull request too; release tags are not affected.

## Riding on the simulator

Open the project in Godot and press Play, or run `tools/run-dev.sh`. Pick a workout,
set FTP, press "Ride on simulator". Keys on the ride screen: Space pause/resume,
S skip segment, Up/Down bias ±1%, E toggle ERG, Esc end, T tuning panel, F fast-forward (dev only),
Left/Right orbit the camera around the rider in 15° steps, 0 resets it.

## Rides, FIT files, and uploads

Rides are journalled one sample per second to `user://rides/<timestamp>.jsonl` (that is
`~/Library/Application Support/Godot/app_userdata/Groove/rides/` on macOS) and encoded to a
FIT file beside the journal when the ride ends. Unfinished journals are recovered on the
next launch. Uploads are queued in `user://uploads.cfg` and retried on launch; the
intervals.icu API key is stored encrypted in `user://secrets.cfg`.

`tools/make_test_fit.gd` writes a synthetic ride for checking that a service accepts our
FIT files.

## Scene

`scene/ride_scene.gd` renders the 3D world into a 240 px tall SubViewport and draws it
through `scene/post/pixel_post.gdshader` (dither, palette quantization, outlines). All
mesh geometry is built in code by `scene/world/mesh_lib.gd` with flat normals and vertex
colours from `scene/palette.gd`; Godot front faces are clockwise, which `MeshLib.tri`
handles. Preview the scene standalone:

```bash
tools/shot.sh x build/scene.png scene            # perspective, demo telemetry
tools/shot.sh x build/scene_top.png scene top    # top-down debug view
tools/shot.sh x build/scene.png scene nocull     # debug: cel shader without culling
```

## Assets (Quaternius, CC0)

Props come from Quaternius's Stylized Nature MegaKit (standard edition, CC0). The importer
keeps only base-colour textures, downscaled to 512 px. The cel shader does not use the
textures' hues: it reads their brightness and blends between two palette shades chosen by
material name (`MeshLib.shades_for_material`), then drops snow on upward-facing surfaces.
That is how the foliage gets its green-and-white mix while staying inside the palette. To add
models for another season:

```bash
tools/fetch-quaternius.sh                          # downloads/caches the kit, lists models
tools/fetch-quaternius.sh CommonTree_1 CommonTree_2 Bush_Common_Flowers
```

Files land in `assets/quaternius/`. Load one with `MeshLib.load_prop("res://assets/quaternius/Name.gltf")`
and add it to the variant lists in `scene/world/terrain_streamer.gd`. Model names in the kit:
Pine_1–5, CommonTree_1–5, TwistedTree_1–5, DeadTree_1–5, Rock_Medium_1–3, Pebble_*, Bush_*,
Grass_*, Flower_*, Plant_*, Mushroom_*, RockPath_*.

## Rider model

`assets/mixamo/Ch42_nonPBR.fbx` (Mixamo, embedded textures) is imported natively by Godot and
posed every frame by `scene/rider/mixamo_body.gd`: bones are reset to rest, the hips are placed
on the saddle with a forward lean, and two-bone IK aims thighs/shins to the pedals and
upper arms/forearms to the grips. Mixamo's Left limbs sit on +X, the bike's left is -X, so
the Rider hands the +X pedal and grip to the rig's Left side. Debug views:

```bash
tools/shot.sh x build/rider.png scene closeup          # three-quarter close-up, no post
tools/shot.sh x build/rider.png scene closeup lean=0.8 # try a different torso lean
```

Every wild animal and what it does, up close (drag to look round, Space pauses, right arrow steps a frame):

```
tools/animals.sh          # or: tools/animals.sh rabbit
```

## Bluetooth extension

`addons/gdble/` is GDBLE (MIT), a Rust GDExtension over btleplug. The macOS arm64
library is built from source at a pinned master commit, because the 0.5.5 release does
not report a device that disconnects on its own (unplugged trainer, strap out of range):

```bash
brew install rust        # once
tools/build-gdble.sh     # clones, builds, installs addons/gdble/libgdble.macos.arm64.dylib
```

On Linux the same script installs `addons/gdble/libgdble.linux.x86_64.so` (it needs
`libdbus-1-dev` and `pkg-config` beside Rust). With that file in place, `tools/release.sh`
also exports the "Linux" preset to `build/Groove-<version>-linux-x86_64.zip`.

Linux and Windows don't need a machine of their own: the "GDBLE libraries" workflow
(`.github/workflows/gdble.yml`, started by hand from the Actions tab) builds both at the
same pinned commit, Linux on Ubuntu 22.04 so older distros can load it, and
`tools/fetch-gdble-ci.sh` puts them in `addons/gdble/`. The repository is public, so the
workflow's minutes are free; it never runs on ordinary pushes. The Android binary is
still the 0.5.5 release. It is the only native
code in the project and is only referenced from `devices/ble/ble_adapter.gd`. Everything
else in the device layer talks to the `BlePeripheral` abstraction, which `tests/fakes/`
implements in memory, so the FTMS handshake and reconnect logic are unit-tested.

## Coach voice

The coach's voice (R48) is Gradium's phonon-godot extension in `addons/phonon` (its
libraries are not in git). For this Mac alone, build it from source:

```bash
tools/build-phonon.sh
```

A release needs the universal Mac library, the Linux and Windows ones and the third-party
notices: start "Phonon libraries" (`.github/workflows/phonon.yml`) from the Actions tab, then
`tools/fetch-phonon-ci.sh`. Both pin the same phonon-godot commit. `Groove --headless --
voicecheck` (an exported build, through `open -W -n … --args` on the Mac) loads the model,
makes one line in the chosen voice, opens Settings' voice menu and prints how it went; `release.sh` runs it on the Mac build.

Without it the game runs as before and Settings says the voice is not available.
`tools/voice_bench.gd` downloads the model as Settings does, then times loading, a few coach
lines and the first audio (run it through the dev runner: `open -W -n build/GrooveDev.app --args
--path "$PWD" -s tools/voice_bench.gd`).

Device roles are assigned from services: a peripheral with the Fitness Machine service
becomes the trainer, one with the Heart Rate service becomes the heart-rate sensor.
Paired devices are remembered in `user://devices.cfg` and auto-connected on launch.

"ERG off" sends FTMS simulation mode with a fixed grade (0–8 %), so the trainer feels
like a hill and power follows cadence and gear.

## Verified hardware

| Device | Result | Date |
|---|---|---|
| Wahoo KICKR CORE ("KICKR CORE 3AA5") | FTMS control, power range 0–2000 W, ERG hold verified at 100/150/200 W, live power and cadence. Indoor Bike Data flags 0x0044 (speed, cadence, power). Cadence is the trainer's own estimate and reads ~0 when the cassette is turned by hand rather than pedalled. Remote disconnect + rescan reconnect verified. | 2026-09-02 |
| Wahoo TICKR ("TICKR 4D4A") | Heart Rate service, pairs and auto-connects | 2026-09-02 |

Home-screen render with fake intervals.icu planned workouts (no network):

```bash
tools/shot.sh res://ui/screens/home_screen.tscn build/home_calendar.png calendar
```

Scene preset renders, and the scene picker (`chosen=` starts it on that scene):

```bash
for p in winter summer autumn spring; do tools/shot.sh res://ui/screens/home_screen.tscn build/scene_$p.png scene look=16bit preset=$p; done
tools/shot.sh res://ui/screens/home_screen.tscn build/picker.png sheet scenes chosen=autumn
```

Ultimate Nature Pack models (OBJ, CC0) for the Desert and Birchwood presets:

```bash
tools/fetch-quaternius-un.sh            # list
tools/fetch-quaternius-un.sh Cactus_1 PalmTree_2
```

## Releases and betas

New work goes to `main`. A beta is `main` as it stands; when it has been ridden and holds up,
the same work goes out again as the release. If a release needs a fix while `main` has
unfinished work, branch from the release's tag, fix it there, and merge that branch into `main`
before publishing: `publish.sh` only takes a release that is part of `main`.

```bash
git switch -c version-0.0.21-beta.1 origin/main
tools/set-version.sh 0.0.21-beta.1        # commit, push, open a pull request, merge it once reviewed
git fetch && git switch --detach origin/main
tools/release.sh 0.0.21-beta.1            # builds, notarizes and checks
tools/publish.sh draft 0.0.21-beta.1 notes.md
gh workflow run ride-check.yml -f version=0.0.21-beta.1
tools/publish.sh live 0.0.21-beta.1
```

`main` only takes reviewed pull requests, also for the version. Release tags are not affected.

`publish.sh` marks anything with `-beta` as a GitHub pre-release, which only people who chose
Betas too in Settings are offered, and checks afterwards what everyone else is offered. The
release itself is the same steps with `0.0.21`; people on the beta are offered it as well.
