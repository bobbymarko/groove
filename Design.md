# Groove — design system

Working name: **Groove**. Source: Bob's "Groove UI System" board (design/reference/ui-inspo.png, 2026-09-03). Inspiration, not a component spec: we take the tokens, the tone and the shapes and keep our own layouts. The board's pixel font does not exist; we use Pixel Operator and Departure Mono (see Type). Code lives in `ui/hud/hud_style.gd` (tokens, controls) and `ui/hud/workout_colors.gd` (effort colours); change them there, not per screen.

## Tone
Night-sky navy over ink, one cyan for anything interactive, orange only for "active / focus", the workout zone ramp for effort. Dark, quiet panels with a hairline border; big numbers, small uppercase labels. Pixel-art world behind, crisp vector UI in front.

## Copy
As few words as the screen needs, and no more (Bob, 2026-12-05). Before adding any text, ask whether the control already says it; if it does, leave the text out.
- No caption on a control whose options name themselves (Live · Morning · Noon · Sunset · Night needs no "Time of day").
- No helper or explanatory lines under or beside controls. If something truly needs explaining, prefer a clearer option name over a sentence.
- Labels are a word or two; buttons are a verb or a noun; titles are short.
- Status and empty states: one short line, only when the user would otherwise be stuck.
- Cut adjectives, repetition and anything a user learns after one use.

## Colour tokens
| Token | Hex | Use |
|---|---|---|
| Ink 950 | `#000c18` | page background, text on cyan |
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
| Section label | 12 | 700 | UPPERCASE, Cyan |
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
- Cards: image on top, title in Cyan, one line of dim body text, chevron on the right when it opens something; highlighted = cyan border. Today's planned ride gets an orange day subhead, not a bar on the card (Bob, 2026-09-04).
- Live metrics: icon (coloured by metric: power yellow, cadence cyan, heart red, speed/grade teal) + big number + small unit.
- Nav tabs: uppercase text, selected in cyan with a 3 px underline.

## Icons
Primary set: Bob's pixel sprite sheet `assets/images/groove-icon-sprite-sheet-8x4-transparent.png`, 8×4 cells of 256 px, each region trimmed to the glyph's bounds, full colour (never tinted): bluetooth, heart, signal, gear, pause, camera, sound, lock / check, warning, play, trash, bolt, rider, gauge, stopwatch / home, bike, history (bars), flag (route), mountain (badge), user, trophy, star / pizza, bottle, snowflake, thermometer, wrench, music, refresh, chevron-right. Fallback: single-colour SVGs in `assets/icons/` for glyphs the sheet lacks (chevron-left, close, share), tinted at runtime. `HudStyle.icon_texture(name)` picks.

## Sheets
The workout sheet is 940 px wide: graph, a three-column stat grid, then two columns with the coach's description at two thirds and the block list at one third, so nothing needs scrolling on a TV.

## Retro vs smooth
Two tuning sliders set how much banding the world shows: **Colour steps** (posterize levels per channel, 6 to 64, default 32) and **Shading bands** (light steps in the cel shader, 2 to 12, default 6). Lower is chunkier and more 8-bit; higher is smoother. They live in Settings → Look with the live preview, and in the T overlay during a ride. Defaults are Bob's tuned values (2026-09-04): both at their maximum, i.e. the smooth end.

## Backgrounds
Home uses `assets/images/menu-bg.png` (pixel night mountains) under a 45 % ink wash so cards stay legible. The ride HUD floats over the live world; panels stay translucent.

## Not yet
Bitmap font; motion language for panel transitions beyond the sheet slide; sound.

## Pixel stability

The world is rendered at a whole number of screen pixels per texel, never a fraction: uneven texel widths shimmer as things move. The camera's rotation (not its position, which perspective would betray) is snapped to the texel grid before each frame and the finished frame is nudged on screen by the leftover fraction, so motion stays smooth while the texels stay put. Geometry edges are anti-aliased inside the low-res frame (MSAA), which reads as "clean pixel art", not blur. See R35.
