# Groove scenery review · M4 Pro

## Reproducing the review

The gallery paths below refer to local review artifacts under the ignored `build/` directory. A fresh checkout can render the three stills checked after integrating `main` at `2bd7f0b`. Run these commands from the repository root on macOS after setup.

```sh
tools/profile.sh capture=sunrise quality=high preset=summer at=250 hour=8 scale=0.62 rain=0 warm=240
tools/profile.sh capture=downstream quality=high preset=summer at=420 hour=10 yaw=81 scale=0.62 rain=0 warm=240
tools/profile.sh capture=course quality=high route=course preset=autumn at=2000 hour=16 scale=0.62 rain=0 warm=240
```

Open the PNGs in `build/`. Look for a distinct tree line in the sunrise haze, lit crowns above shaded trunks on the far bank and a continuous trail on the autumn course. The measurements below document successive iterations before integration. Each comparison uses the previous iteration as its baseline unless specified otherwise.

## Eighth scenery pass

Open `build/tree-review/index.html` in the visual-audit worktree. Start with **Sunrise** at 250 m, 08:00 and **Downstream** at 420 m, 10:00. The latter looks 81° across the river. Drag the slider across the far trees. The other eight views check the effect at different hours, angles and weather conditions. The two eight-second clips use fixed 60 Hz simulation at 62% render scale. Pause at four seconds to compare the treetops in motion.

### What changed

A comparison with fog disabled showed two separate problems. The same bright layer of sunlit air covered every tree beyond the 96 m volume. Behind it, backlit foliage looked almost black. The new settings reduce low-angle glare and retain depth fog over the valley. These settings follow the sun and weather throughout Groove, so other low-sun views can change too.

Distant tree pictures now use the sun’s position relative to each trunk to light the side facing the sun. The outer leaves pass more light, while the interior still uses the shade baked into the tree picture. The extra transmission ramps up over 62 m after the detailed branches have faded out. It fades away in rain, at night and when the light comes from behind the rider. The change uses the existing texture samples and lighting pass.

### Live frame times

Godot 4.7.2, Metal Forward+, M4 Pro on AC, High, 3,023 × 1,715 viewport, VSync off and 67% fixed scale. The sunrise run starts at 209 m at 08:00, the downstream run at 386 m at 10:00. Both include 330 warmup frames and 45 settling frames. The starting cameras match, and the measured distances vary with frame rate.

| Ride | Metres | Median ms | FPS | p95 ms | p99 ms | Max ms | Over budget | Scale |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Seventh · sunrise | 220–282 | 12.70 | 79 | 15.13 | 16.53 | 18.02 | 7/1,000 | 67% |
| Eighth · sunrise | 220–277 | 11.81 | 85 | 14.10 | 15.10 | 26.70 | 2/1,000 | 67% |
| Seventh · downstream | 397–446 | 11.64 | 86 | 14.46 | 15.62 | 17.07 | 2/880 | 67% |
| Eighth · downstream | 396–439 | 10.51 | 95 | 13.04 | 13.99 | 14.74 | 0/880 | 67% |

The updated views met the 16.67 ms budget on 998 of 1,000 sunrise frames and all 880 downstream frames. One sunrise frame took 26.7 ms. These short runs do not establish a sustained speedup or guarantee 60 FPS during a full workout.

All 39 graphics tests passed on both runs, including the two new checks for low-angle sunlight and the return to rain or night. The full suite passed 250 of 251 tests initially and 249 on retry. The intermittent group-ride password test failed both times and the two-rider test failed on retry. Both also failed on the earlier comparison snapshot. The headless renderer still reports resources in use at shutdown. Chrome verified the ten scene selectors, slider, zoom controls and pause button. Each clip contains 480 frames.

## Seventh scenery pass

Open `build/river-review/index.html` in the visual-audit worktree. In **Rapids**, use **Channel 2×** to inspect the foam behind the boulders. In **Valley**, **Winter** and **Desert**, try **Ridgeline 2×** to see the silhouettes. All ten slider pairs use matching camera positions, lighting settings and 62% render scale.

Under **Across the bridge**, **Pause at the bridge** stops both rides at 3.9 seconds. The other two clips hold the camera over the creek and follow the winter trail. Each silent clip is eight seconds at 1600 × 900, rendered with fixed 60 Hz simulation for visual comparison. Frame times below come from separate live rides.

### What changed

- Three short drops break up the upstream slope. Each flattens out into a pool, preserving the water level under the bridge and at the river. The creek mesh has more rows near the drops. The crests bend across the stream and taper back to the original bank.
- The chunk worker uses the position and size of each boulder to calculate where the current splits and rejoins. It stores the result on the mesh. The shader uses those values for ripples, foam and refraction. Ripples travel faster over a drop, whitewater casts shorter reflection rays and shaded pools receive less sky light. This uses the existing water pass.
- The distant range now has lower foothills, higher crests and wider shoulders in the desert. The mesh stores each vertex’s height relative to its neighbours so snow, shadow and mist can collect in gullies. Tilted rock layers fade with distance. The number of mountain triangles stays the same.

### Live frame times

Godot 4.7.2, Metal Forward+, M4 Pro on AC power, High, 3,023 × 1,715 viewport and VSync off. Bridge runs start at 386 m at 11:00 looking 69° upstream. Meadow runs start at 209 m at 14:00 looking forward. Both use 67% render scale and 330 warmup frames. The summer workout uses the HUD, simulated trainer, automatic scaling and 950 warmup frames. Each run has 45 additional settling frames. The first sixth-pass workout is from the previous review. The final two runs were recorded back to back. FPS is the reciprocal of median frame time. The budget is 16.67 ms.

| Ride | Metres | Median ms | FPS | p95 ms | p99 ms | Max ms | Over budget | Scale |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Sixth · bridge | 398–456 | 13.44 | 74 | 16.13 | 17.10 | 19.03 | 17/880 | 67% |
| Seventh · bridge | 398–454 | 13.23 | 76 | 15.95 | 17.09 | 17.97 | 12/880 | 67% |
| Sixth · meadow | 219–288 | 11.95 | 84 | 14.06 | 15.08 | 16.26 | 0/1,200 | 67% |
| Seventh · meadow | 219–292 | 12.26 | 82 | 14.80 | 15.78 | 17.16 | 3/1,200 | 67% |
| Sixth · workout | 39–285 | 12.74 | 78 | 15.17 | 16.14 | 18.20 | 17/5,400 | 67 → 72 → 77 → 72 → 67 → 72% |
| Seventh · workout | 42–282 | 12.43 | 80 | 15.24 | 16.47 | 18.83 | 31/5,400 | 62 → 57 → 62% |
| Sixth · workout repeat | 41–284 | 12.56 | 80 | 15.53 | 16.77 | 77.01 | 67/5,400 | 67 → 62 → 57 → 52 → 57 → 62% |
| Seventh · workout repeat | 43–275 | 12.03 | 83 | 15.00 | 16.23 | 18.45 | 26/5,400 | 62 → 57 → 52 → 57% |

The bridge missed 12 frames and the meadow missed three at fixed 67% scale. The two updated workouts met the frame budget on 99.43% and 99.52% of frames. Both versions reached 52% scale during the back-to-back comparison, and the updated version finished at 57%. The earlier workout ranges differed substantially. The scaler trades image clarity for frame time, so the median FPS alone cannot establish a speedup. These short runs on AC power leave sustained 60 FPS on longer rides and battery power unverified.

### Verification

All 37 graphics tests passed, including four new tests for creek slope, flow around rocks, mesh data and the coastal horizon seam. The final full run passed 248 of 249 tests. The group-ride password test failed after unbanning a rider. Other runs saw intermittent failures in the ride preview test. The sixth-pass snapshot also failed two group tests in a separate run, including the password test. No group code changed. The HUD and headless runs still report resource leaks at shutdown. Chrome verified the ten comparison pairs, slider, keyboard shortcuts, zoom and bridge pause. All four clips contain 480 frames.

## Sixth scenery pass

Open `build/light-review/index.html` in the visual-audit worktree. Try **First light** with **Canopy 2×**, then **Roots at dusk** and **Gravel** with **Trail 2×**. Each view compares the same position, time of day and scale. The first two silent clips start at 642 m in the morning grove. The third follows the rock cut from 2,020 m. These eight-second, 1600 × 900 clips use fixed 60 Hz simulation and 62% render scale for visual comparison.

### What changed

- The lighting approximates light reflected from the ground using the biome, time of day and rain. It uses existing canopy and cloud samples to brighten woodland edges and cool enclosed shade. Sunlit leaves transmit more light. The additional daylight term fades out at night and in full rain. Low sunlight scatters more strongly in its own direction using the existing volumetric fog pass.
- Soil in sheltered hollows darkens and smooths. Uneven channels change the surface normal, colour and roughness along the trail. The marks fade with distance and favour one bank at a time.
- On inland procedural grass trails, loose stone clusters settle into the banks. Forked roots under nearby trees follow the trail profile and grade. Placement uses a separate random seed and excludes the bridge approach. These meshes leave the trail height, steering and physics unchanged.
- The bend in each long blade sits higher, with more droop near the tip. The two close grass rings keep matching shapes and their previous vertex counts.

### Live frame times

Godot 4.7.2, Metal Forward+, M4 Pro on AC power, High, 3,023 × 1,715 viewport and VSync off. Fixed runs start at 70 m at 14:00 in summer, with 320 warmup frames. Workouts use a simulated trainer and the HUD with 950 warmup frames. The separate grove ride starts at 590 m at 11:00 with 760 warmup frames. Each has 45 additional settling frames. Workouts and grove rides use automatic resolution. The prior samples come from the fifth review. Distances vary because the frame counts are fixed. FPS is the reciprocal of median frame time.

| Ride | Metres | Median ms | FPS | p95 ms | p99 ms | Max ms | Over budget | Scale |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Fifth · fixed | 78–134 | 11.67 | 86 | 14.14 | 15.08 | 17.34 | 2/1,000 | 62% |
| Sixth · fixed | 79–137 | 12.15 | 82 | 14.42 | 15.82 | 17.40 | 2/1,000 | 62% |
| Fifth · workout | 39–276 | 12.36 | 81 | 14.86 | 16.02 | 27.22 | 25/5,400 | 67 → 72 → 67 → 62 → 67 → 72% |
| Sixth · workout | 39–285 | 12.74 | 78 | 15.17 | 16.14 | 18.20 | 17/5,400 | 67 → 72 → 77 → 72 → 67 → 72% |
| Fifth · grove | 625–742 | 12.80 | 78 | 15.04 | 16.00 | 17.30 | 4/1,700 | 67% |
| Sixth · grove | 622–742 | 13.10 | 76 | 15.52 | 16.55 | 17.25 | 12/1,700 | 67 → 62 → 67% |
| Sixth · grove repeat | 622–737 | 12.51 | 80 | 14.87 | 15.96 | 17.37 | 4/1,700 | 67 → 72% |

The new workout met the 16.67 ms budget for 5,383 of 5,400 frames (99.69%). The grove met it for 1,688 of 1,700 frames (99.29%) and 1,696 of 1,700 frames (99.76%) on repeat. The runs cover short sections on AC power. Frame times vary across runs, and these numbers do not establish sustained performance for a long ride, battery operation or a group session.

All 245 tests passed on the final standalone run. The first two runs failed in the local group-ride password test. Godot continues to report resources in use at shutdown in the headless suite and workout harness. The local Mac export predates this pass.

### Repeat selected views

```sh
tools/profile.sh capture=light quality=high at=660 hour=8 scale=0.62 warm=240 rain=0
tools/profile.sh capture=roots quality=high at=675 hour=18 scale=0.62 warm=240 rain=0
tools/profile.sh capture=gravel quality=high at=2048 hour=14 scale=0.62 warm=240 rain=0
tools/profile.sh capture=wet quality=high at=658 hour=10 scale=0.62 warm=240 rain=1 soak
tools/profile.sh ride quality=high at=70 hour=14 scale=0.62 warm=320 frames=1000 rain=0
tools/profile.sh ride quality=high at=590 hour=11 warm=760 frames=1700 rain=0 scalelog
```

## Fifth scenery pass

Open `build/meadow-review/index.html` in this worktree. Start in the meadow, then look upstream from the bridge. The ten comparisons use matching camera positions, times of day and render scales. The two meadow clips start at 225 m. A third clip follows the autumn grove from 663 m. The 1600 × 900 clips use a fixed 60 Hz simulation step at 62% scale for visual review. Live performance is measured separately.

### What to look for

- The downhill woods open beyond the stone shelf. Fireweed and white umbels grow in pockets on the summer verge. Spring keeps its white flowers. The grass lies over in patches and the far leaf textures use softer mip levels. Flower placement has its own random sequence and leaves the track clear.
- Shorter trees lean across the creek. Shingle breaks up the waterline. Where the bed is visible, crossed ripples modulate the light reaching the stones. This reuses the water shader's normal samples.
- Broadleaf trunks bow between the root and fork. Broken limbs and branching roots break up the silhouettes. Tube meshes now pass their existing occlusion gradient to the bark shader. The extra darkness is strongest around branch sockets and root collars.
- Butterflies move around selected flower groups on dry, bright days. In autumn, leaves tumble from nearby broadleaf crowns. Both use small meshes in the existing vegetation batches, with vertex animation and no additional shadow casters. They fade out near the camera.
- On Mac viewports of at least 3,840,000 pixels the directional shadow atlas drops to 2048 pixels per side and its reach is capped at 86 m. High keeps four cascades. The canopy map handles the distance. Watch distant tree shadows in the grove for the tradeoff.
- The automatic scaler waits 20 seconds before retrying a step that reversed within six seconds. It can still recover to lower steps in the meantime. On Metal, three frames over 15 ms in a window of 120 delay the next increase to allow for the extra cost. Fast displays use measured headroom, with timed probes reserved for frame times close to the 60 Hz refresh interval.

### Live runs

Godot 4.7.2, Metal Forward+, M4 Pro on AC power, High, 3,023 × 1,715 viewport, VSync off. The fixed rides start at 70 m at 14:00 in summer. The workout uses the simulated trainer and HUD, with automatic scaling. The fixed runs warm up for 320 frames and the workouts for 950, followed by 45 settling frames. Each pair samples the same number of frames, so the distances vary. FPS is the reciprocal of median frame time. The budget is 16.67 ms.

| Ride | Metres | Median ms | FPS | p95 ms | p99 ms | Max ms | Over budget | Scale |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Fourth · fixed | 81–149 | 13.32 | 75 | 18.30 | 20.67 | 22.45 | 139/1,000 | 62% |
| Fifth · fixed | 78–134 | 11.67 | 86 | 14.14 | 15.08 | 17.34 | 2/1,000 | 62% |
| Fourth · workout | 45–286 | 12.30 | 81 | 15.83 | 17.18 | 20.42 | 110/5,400 | 57 → 52 → 57 → 52 → 47 → 42 → 47 → 52 → 57 → 52 → 57% |
| Fifth · first revision | 39–284 | 12.69 | 79 | 15.31 | 16.38 | 19.49 | 35/5,400 | 67 → 72 → 67 → 62 → 67 → 72 → 77% |
| Fifth · final workout | 39–276 | 12.36 | 81 | 14.86 | 16.02 | 27.22 | 25/5,400 | 67 → 72 → 67 → 62 → 67 → 72% |
| Fifth · grove | 625–742 | 12.80 | 78 | 15.04 | 16.00 | 17.30 | 4/1,700 | 67% |
| Fifth · crossing | 392–462 | 12.37 | 81 | 14.71 | 15.59 | 17.23 | 3/1,150 | 67% |

The last workout met the frame budget for 5,375 of 5,400 frames (99.54%). The two additional rides isolate the approach to the summer grove and the bridge with no workout HUD. All three use automatic resolution scaling. The test covers these sections on AC power. Long rides, battery power and group riding remain unverified.

All 242 tests passed on the standalone run. An earlier local group-ride status test timed out during clip capture. Godot continues to report resources in use at shutdown in the headless suite and workout harness. No shader or script errors appeared in the final review captures. The local Mac export predates this pass.

### Repeat the views

```sh
tools/profile.sh capture=meadow quality=high at=245 hour=14 scale=0.62 warm=240 rain=0
tools/profile.sh capture=brook quality=high at=419 hour=11 yaw=-69 scale=0.62 warm=240 rain=0
tools/profile.sh capture=wood quality=high at=659 hour=15 scale=0.62 warm=240 rain=0
tools/profile.sh capture=autumn quality=high preset=autumn at=687 hour=17 scale=0.62 warm=240 rain=0
tools/profile.sh ride quality=high at=70 hour=14 scale=0.62 warm=320 frames=1000 rain=0
```

## Fourth scenery pass

Open `build/ridge-review/index.html` in this worktree. Start with the grove at 647 m and the valley view 70 m later. The slider compares the same camera in the third and fourth passes. The clips follow the same ride from 677 m for eight seconds at a fixed 60 Hz simulation step, rendered at 62% scale and encoded at 1600 × 900. Use the live runs below to judge performance.

### The ride

- On inland procedural trails, broadleaf trees lean into the sunlight over the path. A second stand casts broken shadows from the slope. After the grove the downhill tree line recedes and a low shelf of rocks marks the edge. The separate random streams leave the alignment, elevation and grade of the trail intact. The placement rules exclude imported routes and coastal rides.
- The distant tree cards rotate around the trunk axis. The canopy map follows the leaning crown while contact shade stays at the roots. A projected canopy sample breaks up sunlight on the gravel. Moss follows the lower bark, and more fallen leaves collect on summer and spring verges.
- A shared gust travels through grass, shrubs, trees and distant meadow colour. The shader transforms the displacement into each plant's local frame so its random orientation no longer changes the wind direction.
- Lower morning fog density keeps nearer silhouettes readable. Haze varies with distance and relief on the far range, with more glow toward the light. Cloud undersides cool with optical depth. The trail shader eases the uniform cross-slope shading, picks out washouts and fades the narrow tyre impression before it becomes subpixel.

### Frame times

Godot 4.7.2, Metal Forward+, M4 Pro on AC power, High, 3,023 × 1,715 viewport, VSync off, simulated input with no radio and dummy audio. The two fixed runs start at 70 m in Summer at 14:00, warm up for 320 frames and cover slightly different distances. The workout starts at the beginning of the course and uses the automatic scaler. All runs include 45 settling frames before sampling. FPS is the reciprocal of median frame time. The budget is 16.67 ms.

| Run | Metres | Median ms | Median fps | p95 ms | p99 ms | Max ms | Over 16.67 ms | Scale |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Prior fixed | 82–152 | 14.26 | 70 | 16.47 | 17.36 | 18.50 | 37/1,000 | 62% |
| Updated fixed | 81–150 | 13.95 | 72 | 16.48 | 17.75 | 18.66 | 36/1,000 | 62% |
| Workout | 45–286 | 12.29 | 81 | 15.85 | 17.31 | 19.80 | 120/5,400 | 57 → 52 → 57 → 52 → 47 → 42 → 47 → 52 → 57 → 52 → 57% |
| Workout with revised scaler | 45–286 | 12.30 | 81 | 15.83 | 17.18 | 20.42 | 110/5,400 | 57 → 52 → 57 → 52 → 47 → 42 → 47 → 52 → 57 → 52 → 57% |

Results vary between runs. The first version of the new canopy and ground took 14.45 ms median with 65 missed frames in 1,000. Adding a second stand after thinning the grass raised that to 82 misses. The final settings keep the 25 cm grid, use 10 and 6 blades in the two nearest rings, and switch to middle-distance tree meshes at 24 m. The renderer skips empty tufts and thins overlapping sprays inside broadleaf crowns, keeping their outlines. Leaf and grass cards use less aggressive sharpening at distance. Cloud shadows update every six frames and pause in full rain.

The first workout changed scale ten times. The revised controller waits to accumulate its four seconds of headroom whenever two or more of the last 120 wall-clock frames took over 16.8 ms. This affects the fast upward step on macOS without a reliable GPU timer. The existing downward rule and timed probes for refresh-limited displays are unchanged.

The repeat changed resolution 10 times during the sample. It met the 60 fps budget on 5,290 of 5,400 frames (97.96%). These runs cover a short section of one workout on AC power. Sustained 60 fps on longer rides, battery power and in groups remains unverified.

All 235 unit tests passed on the standalone repeat. One intervening run failed a local group-ride password and reconnect test. The headless renderer still reports resource leaks at shutdown. All ten matched views completed on Metal. The earlier local Mac export predates this pass. The Phonon library is now available in this worktree.

### Repeat the camera positions

```sh
tools/profile.sh capture=grove quality=high at=647 hour=11 scale=0.62 rain=0 warm=240
tools/profile.sh capture=overlook quality=high at=717 hour=14 scale=0.62 rain=0 warm=240
tools/profile.sh capture=sunrise quality=high at=250 hour=8 scale=0.62 rain=0 warm=240
tools/profile.sh capture=soaked quality=high at=658 hour=10 scale=0.62 rain=1 soak warm=240
tools/profile.sh capture=clarity quality=high at=117 hour=14 scale=0.47 rain=0 warm=240
tools/profile.sh ride quality=high at=70 hour=14 scale=0.62 warm=320 frames=1000 rain=0
```

## Third scenery pass

Open `build/trail-review/index.html` in the visual-audit worktree. Keys 1–7 select matched views. Drag the divider to compare with the second pass. The page links to the earlier gallery. Both clips use a fixed 60 Hz simulation and a 62% render scale, encoded at 1600 × 900. The pan on the bridge is a review camera move. Gameplay retains its normal camera.

### What changed

- On the uphill side, the grass exclusion mask also exposes the stepped bedrock. Along creeks the same vertex channel marks the bed. Matching the outer vertices to the coarse mesh keeps the material boundary continuous. The banks have dark gravel, scattered rocks and small groups of plants. Foam follows the stream, and refraction fades at the frame edges.
- Fine soil and hollows break up the gravel and hold more water after rain. The shader skips the meadow and litter layers where gravel fully covers the trail. Roots are darker and more varied. Short and upright blades need fewer triangles, with the same silhouette on both sides of the transition between grass rings.
- The final sharpening pass adapts to the current render scale. In Mac viewports of at least 3,840,000 pixels the scene uses its canopy, contact and material shading without the additional screen-space ambient occlusion pass. Smaller viewports retain tier-dependent SSAO. The renderer-wide quality override from the second pass has been removed. Small plants hand off to simpler meshes at 24 m on High, and their shadow handoff starts earlier.

### Live results

High on an M4 Pro, Metal, AC power, 3,023 × 1,715 viewport, VSync off. Values are wall-clock frame intervals after warmup with audio and Bluetooth off. The fixed runs begin at the same starting point and travel different distances during the warmup and measurement windows. The workout screen uses the simulated trainer.

| Run | Metres | Median ms | Median fps | p95 ms | p99 ms | Max ms | Over 16.67 ms | Scale |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Prior fixed | 84–164 | 15.39 | 65 | 20.52 | 22.07 | 25.21 | 296/1,000 | 62% |
| Updated fixed | 82–157 | 14.71 | 68 | 18.91 | 20.72 | 46.67 | 207/1,000 | 62% |
| Grove | 634–720 | 12.25 | 82 | 15.89 | 17.44 | 20.06 | 24/1,240 | 52 → 47% |
| Workout HUD | 50–118 | 12.73 | 79 | 16.28 | 17.61 | 18.92 | 53/1,500 | 52 → 47% |
| Longer HUD | 48–292 | 12.49 | 80 | 15.49 | 17.04 | 18.94 | 82/5,400 | 52 → 47 → 52 → 57 → 62% |

In the longer run 5,318 of 5,400 frames (98.48%) met the frame budget. The ride crossed the opening grove and returned to higher resolution in the open. The 62% at the end was a trial step by the scaler.

The main gain at fixed scale was fewer missed frames. The automatic scaler still trades away fine detail. Test clarity in the HUD screenshot and the 40% comparison at full size. No run demonstrates a sustained lock at 60 fps. The earlier 2.39 s HUD stall remains unexplained.

All 231 tests passed on a standalone run, including mask continuity and matching grass geometry. A loopback multiplayer test failed once while running alongside the renderer. The checkout still lacks the optional Phonon voice library and emits resource warnings at shutdown.

### Repeat these views

The profiler's capture mode holds the rider stationary and writes a PNG under `build/`. The soak switch starts the ground wet on the first frame. The linked galleries and clips are local review outputs.

```sh
tools/profile.sh capture=brook quality=high at=419 hour=11 yaw=-69 scale=0.62 rain=0
tools/profile.sh capture=soaked quality=high at=658 hour=10 scale=0.62 rain=1 soak
tools/profile.sh capture=ledge quality=high at=2048 hour=14 scale=0.62 rain=0
tools/profile.sh capture=autumn quality=high preset=autumn at=687 hour=17 scale=0.62 rain=0
tools/profile.sh ride quality=high at=70 hour=14 scale=0.62 warm=320 frames=1000 rain=0
tools/profile.sh ride quality=high at=577 hour=10 warm=970 frames=1240 rain=0 scalelog
```

## Second scenery pass

Open `build/scenery-review/index.html` in this worktree to compare the first and second passes. Drag the divider or use 1–6 to select a scene. Press 7 to compare the same updated scene at 47% and 67% render scale. The two silent clips show 360 fixed simulation steps each. Live timings below use wall-clock frame intervals. The gallery and captures are local build outputs.

### What to look for

- **Grove at 656 m**. The inland strip alternates short stands and clearings. Broadleaf trunks lean into the canopy. Exposed roots follow the bank normal. The canopy and contact maps now govern where the grass thins and the scanned forest floor shows through. Check the tree bases on the right and the transition back to open grass.
- **Summer and desert at 1,052 m**. Two weathered ledges rise above the uphill verge. The cut, grass exclusion and loose stones share a placement rule. Look for any grass floating above the cliff face. The trail profile and downhill side are unchanged.
- **Creek at 403 m**. A short weathered fence on the approach shares the bridge mesh. The fence, groves and cuts are specific to synthetic strips. Mapped routes retain their original landforms and tree locations.
- **Winter at 2,048 m and coast at 430 m**. The far mountain ring has softer foreground shoulders and higher, sharper crests behind them. Low sunlight warms the lit slopes. Thin vegetation transmits extra light when viewed toward the sun.

### Where the frame time went

The updated grass shader reuses tuft noise for colour at the vertex stage. The finest twigs use a single tapered segment inside the leaves. Each plant group gets a visibility margin from the actual transforms and mesh bounds. Cloud updates cover two tiles a frame after the initial fill. On macOS, realistic rides use a shorter-range, single-blur SSAO pass and restore the project settings on exit. Look for noise in moving shadows or stale patches of cloud during turns.

### Second pass measurements

High on the M4 Pro using Metal on AC power, dry conditions, VSync disabled and a 3,023 × 1,715 game viewport. The first three samples use fixed 67% resolution. The others use the game’s scaler. The budget is 16.67 ms. The metres column gives the section actually sampled after warmup.

| Run | Metres | Median ms | FPS | p95 ms | p99 ms | Max ms | Over budget | Scale |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Summer · first pass | 2014–2061 | 16.04 | 62 | 18.61 | 19.87 | 26.60 | 199/600 | 67% |
| Summer · second pass | 2014–2061 | 15.77 | 63 | 19.90 | 21.10 | 23.48 | 201/600 | 67% |
| Summer · repeat | 2013–2057 | 14.93 | 67 | 17.88 | 20.00 | 21.20 | 85/600 | 67% |
| Grove | 638–727 | 12.81 | 78 | 15.38 | 16.47 | 17.84 | 11/1,240 | 52 → 47% |
| Rock cut | 1037–1125 | 13.20 | 76 | 15.73 | 17.11 | 18.56 | 21/1,200 | 57% |
| HUD · first run | 52–124 | 13.30 | 75 | 15.91 | 17.05 | 2385.25 | 31/1,500 | 52 → 47 → 42% |
| HUD · repeat | 57–130 | 13.47 | 74 | 16.26 | 18.13 | 23.34 | 52/1,500 | 47 → 42 → 40% |

The first fixed-scale sample of the update overlapped a short clip verification job. The repeat ran separately. Each sample is a short ride and includes streaming. Frame rates are reciprocal medians. The HUD run uses simulated trainer input. The gallery clips are rendered separately.

The grove and rock cut met the 16.67 ms target for 99.1% and 98.25% of sampled frames, respectively. The first HUD run had a single conspicuous 2.39 s stall. It did not recur in the repeat, whose worst frame took 23.34 ms. Its cause remains unknown. The HUD repeat hit the scaler’s 40% floor, so clarity and sustained frame pacing still need work. Neither fixed 67% nor automatic scaling demonstrated a locked 60 fps.

All 229 unit tests passed. The local checkout still lacks the Phonon voice extension and the headless test runner logs resource warnings at exit.

### Repeat the scenery checks

```sh
tools/profile.sh ride quality=high preset=summer rain=0 at=2000 scale=0.67 warm=300 frames=600
tools/profile.sh ride quality=high preset=summer rain=0 at=577 hour=10 warm=970 frames=1240 scalelog
tools/profile.sh ride quality=high preset=summer rain=0 at=982 hour=15 warm=930 frames=1200 scalelog
```

## First pass on visual-audit

Open `build/graphics-review/index.html` locally for five matched before/after views, two motion clips and three live captures. The generated gallery stays in this worktree's ignored build directory. The original review follows below as a baseline.

The terrain now shares vertices across triangles. Signed trail offsets keep grass out of the wheel line. The verge and gravel follow a shared width mask, and the track bends into curves. The near grass keeps its 25 cm spacing with fewer segments and a separate sparse flower batch where the tile grid permits it. The middle ring uses seven blades on High, handing off to cards near 20 m. The last shadow cascade ends at 120 m while the first three split distances stay fixed.

Tree profiles differ in crown width, fork height and bough distribution. The strip opens downhill before creeks and on selected bends. Map rides keep their land cover. They refine the horizon from 120 to 360 angular samples on the worker, refresh tile priorities every 4 m, and rebuild the ribbon asynchronously during normal riding. Crossfall and grade now inform the ribbon normals.

### Results after the changes

All three moving runs used automatic scaling on High. Each excludes warmup. The simulator HUD run used Groove's ride screen, simulated trainer, dry run and cadence_today workout. The other two used the standalone ride scene. Bluetooth and audio output were disabled. These short runs used the maximized Mac window on AC power.

| Run | Median ms | FPS | p95 ms | p99 ms | Max ms | Over 16.67 ms | Scale during sample |
|---|---:|---:|---:|---:|---:|---:|---|
| Summer | 13.30 | 75 | 15.95 | 17.02 | 18.41 | 21/1,400 | 57 → 52% |
| Autumn course | 12.91 | 77 | 15.62 | 16.70 | 17.85 | 15/1,500 | 57 → 52 → 47 → 52% |
| Summer with HUD | 13.18 | 76 | 15.66 | 16.73 | 18.04 | 17/1,500 | 52 → 47% |

At **fixed 67%** the updated Summer strip took 15.08 ms median and 17.37 ms p95 over 500 moving frames, with 57 over budget. The original took 16.83–17.71 ms median over two runs. The fixed-scale difference isolates scene changes better than comparing automatic runs. Splitting out flowers lowered the reported primitive count by about 40,000 at the cost of roughly 13 draws, with similar overall timing.

The automatic scaler now checks the last 120 wall-clock frame intervals on macOS when GPU timing is unavailable. It can trade sharpness for smoother motion even when mean frame time looks acceptable. In particular, review the 47% HUD capture at its original size. The gallery clips are fixed-step renders for visual inspection only. Neither the 12 ms fixed-scale stretch target nor a sustained locked 60 fps has been demonstrated.

### Repeat the moving profiles

```sh
tools/profile.sh ride quality=high preset=summer rain=0 scale=0.67 warm=300 frames=500
tools/profile.sh ride quality=high preset=summer rain=0 warm=950 frames=1400 scalelog
tools/profile.sh ride quality=high route=course preset=autumn hour=16 rain=0 warm=800 frames=1500 scalelog
```

Check the reported viewport size before comparing machines. The 226 headless tests passed, including coverage for signed offsets, shared grid seams, grade normals, isolated stalls and repeated frame misses. The checkout lacks the Phonon voice library and the headless runner logs resource warnings on exit.

## Original audit of main

Reviewed the first-person Realistic ride on main at `a7fbcec`. My first change would be to fix the grass along the trail and reduce wasted work on vegetation. Keep the current lighting, distant woods and sky. The full High scene already exceeds a 60 Hz frame in this test, so spend any initial savings on frame pacing.

## How a ride becomes a frame

- [RideScene](../scene/ride_scene.gd) builds a live 3D world in a SubViewport. The camera looks along the trail. The path, its edges and the next bend stay in view while fine detail at the bottom of the frame moves quickly.
- [TerrainStreamer](../scene/world/terrain_streamer.gd) builds 24 m strips, 16 ahead, with a fine trail grid and coarser ground on either side. A worker prepares arrays. The main thread attaches meshes and plant batches. [FarRange](../scene/real/far_range.gd) follows the camera from 2.4 to 9.3 km. Coastal rides also get a sea surface.
- Courses and routes with elevation terrain use [MapTerrain](../scene/world/map_terrain.gd). It cuts a trail ribbon into 64 m tiles out to 704 m, plants out to 448 m and fills the horizon to 7 km. Its tile queue, hairpins and distant redraws require their own tests. A plain strip benchmark misses these.
- [RealFlora](../scene/real/real_flora.gd) places seeded trees, rocks and understory. Near meshes give way to simpler ones and then to baked views lit from stored normals. [RealGrass](../scene/real/real_grass.gd) moves tiled MultiMeshes with the camera. High uses blades to 9 and 24 m and textured cards to 56 m. A scrolling field supplies height, trail distance, density and biome.
- [RealLook](../scene/real/real_look.gd) combines sky light, cascaded sun shadows, ambient occlusion, volumetric fog, exposure and AgX. [RealShade](../scene/real/real_shade.gd) adds canopy, ground contact and cloud shade. A tiled cloud panorama spreads work across frames. Godot TAA feeds MetalFX spatial scaling and a final sharpening pass. High starts at 67% linear scale and can reach 77% on macOS.

## Measurements

Godot 4.7.2, Forward+ on Metal, Apple M4 Pro with 20 GPU cores, AC power. The project maximized the window to 3024 × 1716 on the 3024 × 1964 screen. The 3D viewport reported 3023 × 1715 before scaling. At 67% that is about 2025 × 1149 internally. These are elapsed frame times with VSync requested off, simulated 210 W and 88 rpm, Bluetooth off, dummy audio, no HUD or coach. The Phonon voice library was absent. No trainer or recorded ride was involved.

Summer runs start at 2 km, 14:00. Timings exclude scene construction and warmup. Motion advances with elapsed time, so runs cover slightly different ground. FPS is the reciprocal of the median. Over-budget counts use 1000/60 ms. A frame over budget in this test is not necessarily a dropped display frame.

| Moving scene | Scale | Median ms | FPS | p95 ms | Frames over budget |
|---|---:|---:|---:|---:|---:|
| Summer High | 67% | 17.71 | 56 | 20.11 | 299/400 |
| Summer High, Medium grass | 67% | 14.79 | 68 | 17.31 | 46/400 |
| Summer High repeat | 67% | 16.83 | 59 | 19.19 | 224/400 |
| Summer High auto | 67% throughout | 16.97 | 59 | 19.69 | 591/1,000 |
| Summer High | 59% | 15.66 | 64 | 18.01 | 132/500 |
| Summer High, Medium grass | 57% | 13.17 | 76 | 15.41 | 3/600 |
| Summer Medium | 59% | 12.85 | 78 | 15.06 | 0/500 |
| Autumn course High auto, 16:00 | 67 → 62% | 16.98 | 59 | 19.58 | 286/500 |
| Coast High auto, 17:00, start 390 m | 67% throughout | 15.55 | 64 | 17.72 | 75/400 |

**For riding today, try Medium.** Its ceiling is 59% and it retained sun cascades, ambient occlusion and volumetric light in this run. The High plus Medium grass experiment requires a code change. It retained more distant detail and higher shadow reach while landing close to Medium performance. Both results are short samples.

Local evidence in this worktree is under the ignored `build/` directory. Open `build/review.html` to compare the captures. The local scripts `audit.gd`, `ride_test.gd` and `ridge.gd` extend the profiler for these tests. For example, from the worktree run

```sh
godot --resolution 1440x900 --disable-vsync --audio-driver Dummy -s build/ride_test.gd -- no-radio scalelog quality=high grass=medium scale=0.57 frames=600 name=retry
```

Omit `grass=medium` for stock High and omit `scale` to run the governor. The course uses `route=course preset=autumn hour=16` with cadence_today.zwo, 250 W FTP and 75 kg. The first baseline used scheduled weather and appeared dry. Follow-ups forced dry conditions.

### What costs time

Standing at the end of the first Summer run, the full scene took 17.98 ms median and 17.64 ms when repeated. The following are one-at-a-time diagnostics from the local copy of [the profiler](../tools/profile_real.gd). Differences include interactions between effects and ordinary run variance. Do not add them together.

| Standing test | Median ms | p95 ms |
|---|---:|---:|
| High, 67% | 17.98 | 21.05 |
| Grass hidden | 13.53 | 16.09 |
| All terrain MultiMeshes hidden, including grass | 9.20 | 11.62 |
| Sun shadows off | 15.57 | 17.94 |
| Ambient occlusion off | 16.05 | 18.36 |
| Volumetric fog off | 17.10 | 19.74 |
| Cloud steps zero | 16.86 | 19.02 |
| Bloom off | 17.01 | 19.70 |
| High, 50% | 14.88 | 17.32 |
| High, 75% | 19.13 | 21.41 |
| High, 100% | 23.49 | 25.98 |

Hiding grass removed about 510,000 reported primitives and 42 draws. The rest of the terrain batches accounted for another 540,000 and 400 draws. Switching from 67% to 50% saved about 3 ms yet still missed the p95 target. Preserve image clarity while testing geometry and shadow reductions.

## Changes in priority order

### 1. Keep the trail edge detailed and spend fewer vertices on the meadow

In Summer the near grass forms a bright, evenly leaning bank. Isolated blades poke through the packed track. Medium grass made the slope look patchy. The 67% experiment recovered roughly 2–3 ms compared with the two High rides, but changing the whole meadow loses detail where the eye is closest.

- Fix the edge first. Both terrain paths store **absolute** distance before linear filtering on a 1 m grid. If the path bisects two samples, both store 0.5 m and the centre reads 0.5 m instead of zero. This can put the reconstructed groove too high and admit tufts. Test signed lateral offset in the existing channel and take its absolute value **after** sampling in [the grass shader](../scene/real/real_grass.gdshader). On maps guard against sign jumps where the nearest segment changes at switchbacks. Limit individual blade spread into the wheel line too. Validate on diagonals, bridges and tight bends.
- Preserve the 0.25 m near spacing. Test 7–8 middle blades instead of 11, and a card transition near 20 m instead of 24 m. Match ground colour and coverage at the transition. Keep the shared root grid, fade and tile teleport logic. Check low sun and downhill views for bare bands before adopting it.
- Each near tuft submits 23 flower vertices in addition to 105 blade vertices, even though Summer selects only 6% for flowers. Test a separate sparse flower batch using the same deterministic placement. Compare vertex savings against additional draws. Also test smaller tiles for the middle ring to avoid processing unused corners. These are hypotheses, not measured savings.

### 2. Give each stretch a recognizable shape

Summer repeatedly presents a grassy uphill bank, a straight-sided trail and a downhill opening. The ridge and tree silhouettes read better at a distance than the repeated spacing of the foreground. Let bends, grade and creek crossings drive a sequence of enclosed woods, clearings and framed views. For instance, thin the downhill side just before a bridge and put a distinctive split tree on the far bank. Reuse the existing scatter budget and keep imported routes faithful to their cover data.

[RealFlora](../scene/real/real_flora.gd) currently generates four spruce and four leafy tree seeds for Summer. Vary crown asymmetry, limb heights and gaps within that same set in [PlantGen](../scene/real/plant_gen.gd). Give sheltered groups and exposed slopes different silhouettes. Bake the variants through the existing pipeline and compare their outlines across the 28 m and 64 m changes of detail.

The trail already has scanned gravel, roughness, a wandering rut and puddles. Vary the **width of wear** with curvature and drainage. Place existing stones on the outer bend and collect litter in sheltered hollows. Share a low-frequency mask between [ground](../scene/real/real_ground.gdshader) and grass. Keep geometry, tyre height and route grades consistent.

### 3. Improve the generated course skyline

The Autumn course has beautiful backlit trees but broad polygonal peaks behind them. [MapTerrain._build_far](../scene/world/map_terrain.gd#L664) uses 120 angular samples, one every 3°, versus 1,080 on the strip. At 4 km the map samples are about 209 m apart. The mesh can miss whole features already present in [CourseLand](../core/course/course_land.gd).

I swapped just the distant terrain mesh in a stationary Autumn course at 62% scale. Raising 40 radial intervals × 120 segments to 64 × 360 resolved an extra peak and a more natural saddle to the left of the sun. The original, denser and restored meshes measured 17.27, 17.17 and 17.02 ms median over 240 frames each. The change was inside run variation. Other batches were still settling, so treat this as a promising visual test.

**Keep generation off the main thread.** The dense test mesh took 76 ms to construct synchronously outside the timing window. Production rebuilds every 150 m on a worker after an initial synchronous build. Start with the original ring, queue refinement, and measure first appearance, worker contention with near tiles, GPU upload and silhouette changes across rebuilds. Try 40 × 360 first to isolate the angular improvement.

### 4. Protect frame pacing

The [scale governor](../scene/real/real_quality.gd) waits for a two-second smoothed cost above 17.7 ms. At a steady 17 ms it can therefore stay below 60 fps indefinitely. The 1,000-frame Summer run stayed at 67% even though 591 frames exceeded budget. Preserve the existing cooldown and probe backoff. Test a rolling over-budget fraction alongside the average on high-refresh displays. Account for timing jitter on a locked 60 Hz display and track streaming stalls separately. Avoid reallocating the viewport in response to isolated spikes.

The Autumn course reported 916 draws at the sampled frame versus about 570 on the Summer strip. These are different biomes and views. Instrument tile application, material batches and shadow passes before assigning the difference to map streaming. For the next rendering test keep the near shadows and compare a shorter last cascade or fewer distant shrub casters. Measure wet reflections separately on rain rides.

## Acceptance test

Use the existing R43 goal of 12 ms median at 67% High as a stretch target. For a practical 60 fps release check, aim for p95 under 15.5 ms and p99 under 16.67 ms in the **full ride**, then inspect every frame over 25 ms. Repeat the original view before and after each change. Compare fixed-distance captures as well as clips at riding speed, with no camera sway or blur.

Test at least ten minutes after warmup on power and battery. Include fast descents through a dense forest, wet ground, snow, coast, a generated switchback, an imported route with water and a group ride with the HUD. Log scale, p95, p99 and misses in short windows alongside chunk arrivals, far-ring changes and pipeline compilation. Run both maximized and fullscreen. These short scene-only tests cannot establish a sustained 60 fps guarantee.
