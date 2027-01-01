# Groove — design system

Working name: **Groove**. Source: Bob's "Groove UI System" board (design/reference/ui-inspo.png, 2026-09-03). Inspiration, not a component spec: we take the tokens, the tone and the shapes and keep our own layouts. The board's pixel font does not exist; we use Pixel Operator and Departure Mono (see Type). Code lives in `ui/hud/hud_style.gd` (tokens, controls) and `ui/hud/workout_colors.gd` (effort colours); change them there, not per screen.

## Tone
Night-sky navy over ink, one cyan for anything interactive, orange only for "active / focus", the workout zone ramp for effort. Big numbers, small labels. The realistic world behind, glass UI in front (see Glass).

The realistic look is the default everywhere, rides and menus alike (Bob, 2026-12-05); Pixel and Smooth remain in Settings but are on their way out. The pixel-era rules below (pixel faces, stepped corners, hairline borders on every panel) still describe those two looks; Glass overrides them wherever they disagree.

## Copy
As few words as the screen needs, and no more (Bob, 2026-12-05). Before adding any text, ask whether the control already says it; if it does, leave the text out.
- No caption on a control whose options name themselves (Live, Morning, Noon, Sunset, Night needs no "Time of day").
- No helper or explanatory lines under or beside controls. If something truly needs explaining, prefer a clearer option name over a sentence.
- Labels are a word or two; buttons are a verb or a noun; titles are short.
- Status and empty states: one short line, only when the user would otherwise be stuck.
- Cut adjectives, repetition and anything a user learns after one use.
- Never separator dots or bullets (`·`, `•`) between bits of text or in lists (Bob, 2026-12-05). Set the bits apart with space: a wider gap in a line, their own line in a list. No filler in their place either.

## Colour tokens
| Token | Hex | Use |
|---|---|---|
| Ink 950 | `#000c18` | text on cyan |
| Scrim | `#0c0a09` | the dark behind and over the menus (backdrop wash, sheet and lightbox scrims): black, a breath warm, never the blue ink |
| Navy 900 | `#012041` | header bands, sheet background |
| Ice 100 | `#f4f5f5` | text, icons |
| Cyan 400 | `#00b7f5` | primary buttons, selected tab, links, section labels, focus |
| Teal 400 | `#01b5cc` | endurance zone, secondary accents |
| Yellow 400 | `#feb801` | tempo zone, power icon |
| Orange 500 | `#ef6a01` | active state, current block, warnings |
| Red 500 | `#dc352d` | VO2 zone, heart rate, errors |
| Green (check) | `#3ccf6a` | connected / success |
| Panel | `#020e1f` @ 82 % | panel fill |
| Row | `#0b2a52` @ 75 % | list rows, buttons at rest |
| Border | `#6585a8` @ 35 % | 1 px hairline on every panel and input |

Derived: dim text is Ice at 60 %; disabled anything is 40 % opacity.

## Workout zones (the one effort palette)
| Zone | % FTP | Colour |
|---|---|---|
| Recovery | < 55 | `#174c8b` |
| Endurance | 55–75 | Teal 400 |
| Tempo / sweet spot | 76–89 | Yellow 400 |
| Threshold | 90–104 | Orange 500 |
| VO2 and above | ≥ 105 | Red 500 |
| Free ride | — | `#6b7a8c` |

Used by the plan graph, the ride trace, the block rows in the HUD and sheets, and the workout cards.

## The groove (timeline views)
The workout is not a row of blocks but one continuous path: height is target power, colour is the zone, steps between blocks are drawn as risers so the line never breaks. Under it a faint fill in the same colour. While riding, a white glowing marker (soft halo, hard centre) sits on the path at the current time; the path behind the marker brightens, the path ahead sits at 55 %. The rider's actual power runs as a 1.5 px ice line and heart rate as a 1.5 px red line, so "following the groove" is literal. Cards and sheets show the same path without the marker.

## Type
Two pixel faces (2026-09-04): **Pixel Operator** (CC0) for display sizes, 20 px and up, bold at weight 700+, sizes snapped up to its 16 px grid, never below 32 px; **Departure Mono** (OFL) for everything smaller: body, labels, units, buttons, sizes snapped up to its 11 px grid and never below 22 px. The app runs on a TV across the room: when in doubt, bigger. No antialiasing, no hinting, whole-pixel positioning.
| Role | Size | Weight | Case |
|---|---|---|---|
| Display | 48 | 900 | as written |
| Metric | 36–96 | 900 | digits |
| Title | 20–24 | 900 | as written (workout names) |
| Section label | 12 | 700 | UPPERCASE, Cyan (glass: sentence case) |
| Body | 14–15 | 500 | as written |
| Label / unit | 12–13 | 700 | lowercase units, uppercase for HUD units |
| Buttons | 13–18 | 700 | UPPERCASE |

## Spacing
The pixel faces carry generous built-in line height, so labels pull wrapped lines together (line spacing −3 UI, −4 display) and stacks use small gaps: 2 px between a card's graph, title and meta line, 6 px inside settings cards, 8 px between sheet sections.

## Shapes
- Corner radius 4 everywhere (6 on big buttons). Hairline border on panels, cards, inputs.
- Panel states: default (border), focus (cyan border), active (orange text or outline, no side bars), disabled (40 %).
- Buttons: **primary** cyan fill + ink text; **secondary** cyan outline + cyan text; **ghost** row-colour fill + ice text (HUD and toolbars); disabled 40 %.
- Segmented control: ink track, selected segment cyan with ink text.
- Cards: see Home. No outline and no coloured titles (Bob, 2026-12-25).
- Live metrics: icon (coloured by metric: power yellow, cadence cyan, heart red, speed/grade teal) + big number + small unit.
- Nav tabs: uppercase text, selected in cyan with a 3 px underline.

## Icons
Primary set: Bob's pixel sprite sheet `assets/images/groove-icon-sprite-sheet-8x4-transparent.png`, 8×4 cells of 256 px, each region trimmed to the glyph's bounds, full colour (never tinted): bluetooth, heart, signal, gear, pause, camera, sound, lock / check, warning, play, trash, bolt, rider, gauge, stopwatch / home, bike, history (bars), flag (route), mountain (badge), user, trophy, star / pizza, bottle, snowflake, thermometer, wrench, music, refresh, chevron-right. Fallback: single-colour SVGs in `assets/icons/` for glyphs the sheet lacks (chevron-left, close, share), tinted at runtime. `HudStyle.icon_texture(name)` picks.

## Glass
The UI is "liquid glass" (`HudStyle.glass`, `GlassPanel`, `ui/hud/glass.gdshader`): DM Sans, frosted panes that bend what is behind them at the rim, pill buttons, sentence case.
- **One pane deep.** A pane is a surface, placed on purpose: a home tile over the world, a side sheet, a ride HUD panel, a menu. What sits on a pane is items, not more panes: a settings group is its title and rows with a hairline between groups; a row in a list, a speech bubble, a segmented control's track are flat fills (`GLASS_ITEM`), never frosted glass. `GlassPanel` enforces this: a panel inside another becomes an item.
- **The exception is a layer on top**: a sheet over the home tiles, a dropdown or a modal over a sheet. Those are surfaces of their own (`surface = true`) and frost what is really under them (a `BackBufferCopy` before them).
- **Quiet edges.** A pane reads by its frost, not its outline: the rim highlight is soft (`GLASS_RIM`), button edges (`GLASS_PILL_RIM`) and input edges and dividers (`GLASS_LINE`) are faint white hairlines. Change these tokens, never per screen.
- **Items:** at rest a faint fill, lighter under the pointer, cyan fill and a cyan hairline when picked.
- **Menus** (`GlassMenu`): a dropdown is a small pane hung off its button; rows have no box until hovered; a cyan check and cyan text mark the current choice.
- **Edges against the screen.** A pane flush with the screen's edges (a side sheet) has square corners and a rim only on the side that opens onto the screen (`GlassPanel.set_radius`, `set_edges`).
- **Pictures run full bleed.** A card's graph or route profile runs edge to edge across its top with no backing of its own; only the text under it is padded (16 px). A pane outside a masked list clips it to its corners (`RoundClip`).
- **Menu text** is laid out at the pixel sizes and scaled 1.45× (never under 17 px); the ride HUD uses its sizes as given.

## Home
Laid out like the ride HUD and at its sizes, as given, not scaled (`HomeUI`). Margin 58 px. The world is the ground: nothing on Today has a pane.
- **Tabs** are words (21 px, weight 650), white for the open one, dim for the rest. Cyan is only for the main button.
- **Today**: day 21 px (orange only for Today), name up to 92 px at 800, figures 59 px with a dim 21 px unit, the groove 150 px tall across the full width of the foot.
- **Cards** (`HomeCard`): warm-black at 62 % (80 % under the pointer), radius 16, 200 px tall, four across. A 40 px white figure with a small dim unit, a white 20 px name, and the groove, ride trace or route profile along the foot. A server or route has its scenery (`assets/images/places`) behind the words. Day or "…" in the top right corner.
- **Shades**: Today is darker only at the sides, top and foot, where the words are; the other tabs have an even one.

## Sheets
The workout sheet is 940 px wide: graph, a three-column stat grid, then two columns with the coach's description at two thirds and the block list at one third, so nothing needs scrolling on a TV.

## Ride summary
The title over the world (what ended, the workout's name, date and FTP; Home on the right), then two panes side by side filling the rest of the page, the same height. The ride pane (wider, about 2.3 : 1) has the ride trace full bleed across its top, taking the spare height, and under it the numbers in five equal columns, each a small dim caption over its value and unit: the headline row large (time, average, normalized, TSS, distance), a hairline, then the rest smaller (max, intensity, work, energy, pizza; heart, heart max, cadence, on cadence). The other pane is what to do with the ride: Share (a checkbox per connected service), Screenshots (two to a row, filling their column), and the file's reveal button at its foot (the path is its tooltip).

## Ride HUD
Two to choose from in Settings → Look → Ride HUD: **Groove** (ours, the default) and **Zwift** (the glass panels, laid out the way Zwift riders know). Groove gives the world the screen: no panels, just the numbers that matter over a warm-black gradient falling from the top (330 px, 90 % → 70 % at a third → 32 % at two thirds → clear) and a shorter one rising from the foot under the workout graph. The top row hangs from one line, the tops of its capitals and figures 36 px down, 58 px in from each side.
- Left: the block's name in its zone colour (deep zones lifted until they read), the time left in it, what comes next (Next, its length, its watts), and the time left in the ride.
- Centre: your power, the largest thing on screen, its unit small and dim beside it; under it a gauge against the target (target ± 40 %, a green band at ± 5 %, a white dot that eases to your power) and the target as a caption (watts, the block's cadence, the bias when it is not 100 %).
- Right: cadence (white, green on target, orange off it) on the same baseline as the block's countdown, heart rate in pink under it.
- The coach speaks in subtitles: body type with a soft shadow, centred low above the controls, shown whole rather than typed.
- A free ride shows distance to go, the grade ahead and the time ridden in the left column, and no gauge. Speed is on the right, under heart rate, on every ride.

Four type styles, DM Sans, all sentence case:
| Style | Size | Weight | Used for |
|---|---|---|---|
| Hero | 157 | 820 | your power |
| Stat | 59 | 720 | the block's countdown, cadence, heart rate |
| Caption | 17 | 650 | the block's name, the target |
| Body | 21 | 520 | next, time left, units, the coach |

Lines in the left column are one rhythm: 19 px from a baseline to the next line's cap top, 17 px between the two body lines (they read as a pair). Text is placed by its cap top and baseline, not its line box.

## Retro vs smooth
Two tuning sliders set how much banding the world shows: **Colour steps** (posterize levels per channel, 6 to 64, default 32) and **Shading bands** (light steps in the cel shader, 2 to 12, default 6). Lower is chunkier and more 8-bit; higher is smoother. They live in Settings → Look with the live preview, and in the T overlay during a ride. Defaults are Bob's tuned values (2026-09-04): both at their maximum, i.e. the smooth end.

## Backgrounds
Home and the ride summary stand over a still moment in the realistic world (`MenuBackdrop`), not gameplay: a hand-picked shot of the place the next ride goes, each a scene at an hour of soft light with an animal at ease on the trail's verge, seen from the trail a few metres off. On Home the picture comes up out of the dark while the camera pivots gently into its view (about 6 s, settling softly); as it settles the page drifts up into place. Another place goes to dark and comes up the same way. The summary shows the same kind of shot already settled, under a 50 % wash of the warm-black scrim. A scrolling list leaves room past its last row, so it can scroll clear of its bottom fade. The ride HUD floats over the live world.

## Not yet
Bitmap font; motion language for panel transitions beyond the sheet slide; sound.

## Pixel stability

The world is rendered at a whole number of screen pixels per texel, never a fraction: uneven texel widths shimmer as things move. The camera's rotation (not its position, which perspective would betray) is snapped to the texel grid before each frame and the finished frame is nudged on screen by the leftover fraction, so motion stays smooth while the texels stay put. Geometry edges are anti-aliased inside the low-res frame (MSAA), which reads as "clean pixel art", not blur. See R35.
