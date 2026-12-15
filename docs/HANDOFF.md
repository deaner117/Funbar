# Sam and Dean Worldwide: handoff notes

This document is for the next developer or AI picking up the project. It covers what the app is,
how it is put together, how to build, test and ship it, what has been done so far (and why),
the gotchas found along the way, and what's next. `CLAUDE.md` at the repo root is the short
version.

---

## 1. What it is

A **social VR hangout for Meta Quest 3**: a mansion that two (up to four) friends in different
places join with a shared room code, see each other (head, body, realistic hands, name tag),
talk by voice and play together. The owners are Sam and Dean, and the mansion is named after them
("Sam and Dean Worldwide"). The project folder, Godot project path and Android package are still
called **hangout-mansion** / `com.homebrew.hangoutmansion` (renaming the package would install
as a separate app).

- Engine: **Godot 4.7.2** (GDScript only, no C#), **OpenXR**, mobile renderer, Jolt physics,
  90 Hz on Quest 3 (main._on_session_begun asks for it; the Debug page can switch to 72 or 120).
- No scenes, and almost no imported art: `main.tscn` is a single node with `main.gd`; **every
  mesh, material, texture and sound is generated in code** (boxes, rounded boxes, cylinders,
  tubes, MultiMeshes, procedural noise/pattern textures, synthesized audio), except the
  bartender, the hot tub guests, the hands and the sky panoramas (`models/`, see CREDITS.md).
  That keeps the repo small and everything editable as text.
- Multiplayer: a tiny **Cloudflare Worker relay** (`server/`), one Durable Object per room code,
  that forwards messages verbatim. All game logic runs in the headsets.

### Rooms (see the ASCII map at the top of `mansion.gd`)

| Room | Where (floor rect, metres) | Contents |
|---|---|---|
| Grand Hall | x -7..7, z -7..7, 6 m high | spawn, sofas, coffee table with the **throwable cake**, chandelier with glowing bulbs, welcome board, name sign |
| Game Room | north, z -19..-7 | air hockey, Connect Four, arcade cabinets, bar with stools/bottles |
| Gym | east, x 7..21 | basketball hoop, ball rack, scoreboard, bleachers |
| Lounge | west, x -21..-7 | recessed stone **fireplace with a real fire**, sofas, bookshelves full of books (the middle one is the secret room's door), card table, **jukebox** |
| Secret Room | x -21..-14, z -17..-7, 3.6 m high, behind the lounge's middle bookshelf and the games room's bar wall | a library on its west wall and a wine and whisky cellar on its east (`secret_cellar.gd`, history item 38), and a guest (`secret_guest.gd`, item 37); the bookshelf opens with code 69420 typed in the two-tone book (`secret_room.gd`, history item 24); a little marble temple front in its back wall leads to the stair tower |
| Stair Tower | round, centre x -17.5, z -19.7, inside radius 2.4 m, behind the secret room | a stone spiral staircase (34 steps, 668 degrees, walked as a smooth ramp) up 6.2 m to the upper hallway (`upstairs.gd`, history item 25) |
| Upper Hall | floor at y 6.2, over the lounge (x -18.7..-16.3, z -17.5..4.6) and along the Grand Hall's south side (to x 1.6, z 4.6..7) | a long hallway with a red runner, lamps, pictures and plants, ending in the arch onto the balcony and a sky panel set into its end wall |
| Balcony | over the patio door, x -2.2..2.2, z 7.38..9.58, y 6.2, on stone brackets | two Adirondack chairs looking out at the cornhole, angled toward each other, a **hookah** between them you can smoke (`hookah.gd`) |
| Patio | south, x -10..10, z 7..21 (outdoors, under one of nine skies) | sunken **pool** (water shader, ladder, floats), **fire pit** (stone ring, fire, marshmallow stand, woodpile), **gas BBQ** with meat, **drinks cooler**, umbrella tables, loungers, **string lights on wires**, two **outdoor speakers**, a **glass railing** with a 4.4 m opening (`PATIO_GAP`) to the lawn |
| Lawn | south of the patio, through a gap in the railing | **backyard games** on the lane down the middle, picked at a stand by the stepping stones, score on a board beside the lane (`src/games/lawn/`): **cornhole** (2 boards, red/blue bags), bocce, ladder ball, beer pong, beer darts, disc golf (three holes round the lawn); **hot tub** with steps and a **swim-up bar** (second bartender, `bt2`; tiki torches either side, steps down into its pit) on a deck at x 8, z 26 (`hot_tub.gd`), hedges, flowers, trees |

North is -z and east is +x. The floor is at y = 0 everywhere; the lawn is at y = -0.05.

---

## 2. Repository layout

The game's code is under `src/`, a folder per part of the game. Each script's `.uid` file sits
beside it (Godot's ID for it; move them together, with `git mv`). Scripts load each other by
path (`preload("res://src/...")`), so a script that moves needs every path to it changed.

```
project.godot, main.tscn (just a Node3D with src/core/main.gd), export_presets.cfg,
openxr_action_map.tres

src/core/          The frame of the game
  main.gd          Orchestrator: XR start, player rig (origin/camera/hands/body), movement,
                   menu, settings, networking, routing messages to modules, desktop screenshots
  kit.gd           Static helpers: layers, cached materials/meshes, add_box/rbox/cylinder/
                   sphere/label/omni, rounded-box mesh, tube mesh, catenary, MultiMesh,
                   procedural textures (tex/tmat), halo glow material, transform packing, the
                   safe lighting (no black squares on the Quest)
  net.gd           WebSocket client with reconnect/backoff, JSON + binary messages
  voice.gd         Mic capture -> 16 kHz mu-law packets -> relay -> AudioStreamGenerator on
                   each avatar's head
  room_cull.gd     Hides what's in rooms you can't see into (only through lined-up doorways)

src/player/        You and your friends
  hand.gd          The local XRController3D: grab/release, trigger presses via a laser from the
                   index finger, carrying the menu on the laser, Range grab (things fly in), throw
                   velocity, haptics; shows a HandModel whose fingers follow grip/trigger. With
                   the controller down, the tracked bare hand: gestures stand in for trigger,
                   grip, stick and menu (trigger_value/grip_value/stick_value)
  hand_model.gd    The skinned XR Tools hand (models/hands/xrtools, CC0) on the 26-joint OpenXR
                   skeleton, one flat skin colour, ending at the wrist in a capped band in the
                   player's colour. Posed by set_curl (controllers), pose_from_joints (tracking)
                   or apply_finger_code (a friend's tracking)
  avatar.gd        A remote friend: head + visor, torso, two HandModels (finger curls or bones
                   from the network), name tag, voice player

src/ui/            The menu and the laser widgets
  menu.gd          Wrist/face menu: Home (room code keypad, join/leave), Travel, Me (name,
                   colour), Music (songs, Prev/Play/Next, every zone's volume; Search songs
                   opens Songs, a page without a tab: search, results, the queue, album art, a
                   keyboard), Settings
                   (turning, speed, mute, passthrough, eye height, hand moving, range grab), Debug
                   (performance monitor, render scale, switches that turn costly things off),
                   Tune (sliders); its Grip bar moves it, by hand or on the laser
  tune_list.gd     Rows of Tune sliders and buttons in columns, scrolled: the menu's Tune page
                   and the big Tune panels use it
  tune_panel.gd    A big Tune panel of its own (3 columns, as long as its rows need, movable by its bar):
                   the rows a script sends to it with tune.use_panel; main.toggle_tune_panel
  button3d.gd      Laser-pressable 3D button
  slider3d.gd      Laser-draggable 3D slider (hand.gd drags it while the trigger is held)
  zone_control.gd  One row of zone controls (name, Vol -, level bar, Vol +, Mute), used on the
                   speakers, the jukebox, the games room's wall plate and the menu's Music page

src/debug/         Tools for finding what costs frames, and tuning on the headset
  debug.gd         The Debug page's switches (fires, smoke, lights, guests, MSAA...): local to
                   this headset, saved, hide things without touching layers or visible
  perf_overlay.gd  The performance monitor: a head-locked readout of fps, draw calls, CPU/GPU
                   ms and render resolution, with a 10 s graph
  tune.gd          Live tuning: scripts offer numbers (main.tune.add) for the Tune page's
                   sliders, to find values on the headset without rebuilding; not saved

src/house/         The building and its grounds
  mansion.gd       Builds every room, the patio, pool, string lights and grounds. Exposes
                   spawns, anchors (where games/props go), rooms (for "where's my friend"),
                   structure (nodes hidden in passthrough mode)
  facade.gd        The back of the house: a Greek temple front (columns, arches, pediment) and
                   the balcony over the patio door (BALCONY_Y, BALCONY_D, its brackets and
                   balustrade)
  upstairs.gd      The stair tower, the upper hallway and the balcony's chairs and colliders,
                   all static; floor_at() says how high the floor is under you (the spiral's
                   ramp)
  secret_room.gd   The secret room's bookshelf door, the two-tone book and its keypad, EXIT
                   (module sr)
  secret_cellar.gd The secret room's long walls (static, called by mansion._secret_room): a
                   library with a ladder (west) and wine racks and whisky cases (east)
  secret_desk.gd   The secret room's curved glass reception desk round the guest (static,
                   called by mansion._secret_room): a bevelled top and apron on three
                   crossed-crescent X legs and two twisted two-fluted spiral columns, on a
                   glass rail along the floor; its Shape (shape()) tells guest_poser.gd's
                   desk contact and secret_guest.gd's draw order where it is; one mesh,
                   one draw call
  illusions.gd     The optical-illusion artworks, drawn by one shader, and their plaques
  sky.gd           The sky (prefix "sky"): nine choices on a lectern on the patio, each setting
                   the background, the sun or moon and the ambient light; panoramas load on a
                   thread
  furniture.gd     The chairs you can grab and move; they stay where you leave them ("fu_")

src/hangout/       Things to do that aren't games
  props.gd         Throwable props and their fixtures (BBQ, cooler, woodpile, marshmallow
                   stand, cornhole boards) plus all their interactions (see section 5)
  firewood.gd      Firewood made from a seed: rounds, halves, thirds and quarters of many
                   sizes (mesh, convex shape, how it lies on a rack) and the one shared burn
                   shader (instance uniforms: burning, charred, ashen)
  fire.gd          A fire: logs with a glowing-ember shader, coal bed, GPU particle flames
                   (core and tongues), embers, spark bursts, smoke, flickering light, ground
                   glow, procedural crackle. heat_at(), contains(), stoke(), set_fuel(); hands
                   in it get sparks and haptics
  jukebox.gd       The jukebox, and the speakers round the house in zones (each zone's volume
                   and mute synced); each player's own songs, the shared queue, the
                   now-playing screen on the wall beside it
  music_library.gd Finds the player's own MP3s (Music folder and its subfolders, up to 3000),
                   reads their ID3 tags (cached in user://music_index.json), pulls out covers
  song_share.gd    Sends an own song's bytes to friends through the relay and rebuilds theirs
  album_art.gd     The album-art texture: the song's own cover, else iTunes Search (cached in
                   user://art), else a plain record
  hookah.gd        The hookah on the balcony (module hk): the hose's mouthpiece is a grabbable,
                   held to your mouth it bubbles, and taken away you breathe out smoke
  pool.gd          The pool's splashes (module pl): jump in and everyone sees spray and hears
                   it; the underwater tint over your eyes. The pool's floor (deep end and
                   ladder ramp) is mansion.gd's pool_floor(); swimming and climbing are main's
  dive_tower.gd    The diving tower at the pool's deep end: the 6 ft deck and springboard, the
                   20 ft platform, railings, and the two Ladder grabbables you climb by hand
  hot_tub.gd       The lawn hot tub: sunken cedar tub with steps you walk into (floor_drop:
                   main lowers your view by it), water (refracting only while you're in it),
                   steam, LED strips, bubbling sound, a solid lip, a swim-up bar (bar_anchor/
                   bar_config feed a second Bartender, prefix "bt2") with a sunken pit you can
                   walk down into from the lawn, tiki torches, two kegs and cardboard boxes
                   hiding the GUESTS button; "ht_" messages

src/characters/    The people who live here (all from models/, see CREDITS.md)
  bartender.gd     The bartender (models/bartender, a Rocketbox rig) at the arcade bar, and a
                   second one at the swim-up bar: looks at whoever is nearest, greets people by
                   name and serves drinks
  hot_tub_guest.gd A realistic guest sitting in the hot tub (models/hottub1, a Character
                   Creator rig): dressed for the tub and posed in code like the bartender;
                   looks at the nearest person; her face plays the model's own clip, blinks
                   and smiles at you; local only
  hot_tub_sitter.gd  A second guest (models/hottub3) sitting on the tub's lip with her feet in
                   the water; extends hot_tub_guest.gd; local only
  hot_tub_bather.gd  A guest on a bench (models/hottub4, a Mixamo rig): bikini painted on, one
                   arm on the lip; extends hot_tub_sitter.gd; local only
  secret_guest.gd  A guest standing in the secret room (models/npcobserver, a Character
                   Creator rig) playing the model's own posing clip, drawn and animated only
                   while the room can be seen; made by secret_room.gd; local only
  guest_outfit.gd  The secret room guest's sheer shirt, miniskirt and glasses: built in code
                   round her body, skinned to her skeleton, fitted on a worker thread; all of it
                   (see-through, net, sizes, colours, on the shoulders) on the Tune page
                   ("Guest outfit"); three outfits (the cellar's secret bottle changes them),
                   the owner's changes saved on the headset
  guest_makeup.gd  The secret room guest's makeup (foundation, eye shadow over and under,
                   blush, eyeliner, mascara, lipstick): her head's own shader, every amount and
                   colour on the Tune page ("Guest makeup")
  guest_poser.gd   Posing the secret room guest by hand from her big Tune panel ("Guest
                   pose": play / pause, a part and its bend / turn / tilt, reach), held to
                   real joint limits; "Guest breasts" and their gravity and jiggle (a
                   SkeletonModifier3D); saving key frames to user://guest_keyframes.jsonl and
                   loading them back; her desk contact (hands, fingers, elbows, breasts and
                   hips against the glass desk, in the same modifier) and "Hands on desk";
                   Curl and Spread for hands, fingers and thumbs, one finger at a time too
  guest_ghost.gd   A see-through copy of the secret room guest in a saved key frame's pose, to
                   pose the next key frame against (the poser's "Ghost" choice)
  guest_face.gd    The secret room guest's face: her 148 expression shapes named, plus the
                   tongue's and eyes', set from her panel ("Guest face"), kept in key frames;
                   ready-made expressions and your own saved ones; blinking and eye darts
  guest_anim.gd    Sequences for the secret room guest, played on her to preview (her panel,
                   "Guest animation"): key frames blended in, moves cut from her clip (steps,
                   turns, a spin, a knee raise, each side), and walks with leg IK; her node
                   carries her travel; kept in user://guest_sequence.json; mirrored key
                   frames, fidgets she picks at random, and baking a sequence to an Animation
  guest_look.gd    The secret room guest's eye contact: now and then, whatever she's doing, she
                   looks at a player in the room (eyes first, then her head), breaking off if
                   her animation turns her head away or down; a SkeletonModifier3D, run last
  gaze.gd          Where an NPC looks: newcomers first, then people, other guests and spots in
                   turn

src/games/         The games
  air_hockey.gd, connect_four.gd, basketball.gd
  gym.gd           The gym's LED scoreboard you run from a scorer's table, and its gravity panel
src/games/lawn/    The backyard games on the lawn (module `lg`, history item 62)
  lawn_games.gd    The stand that picks the game, the scoreboard, and the shared throwables'
                   networking (lg_o/lg_e/lg_s...)
  lawn_game.gd     Base of a game: Red v Blue score, names, rounds with cancellation, hooks
  lawn_thing.gd    A throwable (a rigid ball, or moved by its game's own simulation)
  cornhole.gd      Scoring for props.gd's boards and bags     bocce.gd   Open bocce
  ladder_ball.gd   Ladder and bolas (a two-ball rope simulation that wraps on the rungs)
  beer_pong.gd     Table, cups and rules from the owner's USA vs Vietnam game
  beer_darts.gd    Two cans and darts that stick        disc_golf.gd  Three holes round the lawn
src/games/arcade/  The arcade machines
  arcade_kit.gd    Shared pieces: cabinets with lit marquees, CRT-style SubViewport screens,
                   synthesized sound effects
  skeeball.gd      Alley-roll lanes        hoops.gd    Hoop Fever (basketball shooter)
  gallery.gd       Star Ranch Shootout     pinball.gd  Cosmic Carnival (pinball)
  maze.gd          Neon Nibbler (maze)     racer.gd    Turbo Streak (sit-down racer)

art/               The app icon and make_icon.gd, which draws it
fonts/             Cinzel and Hanalei Fill (OFL, with their licences); Kit.font() loads them
music/             The jukebox's songs
models/            The bartender, the hot tub guests, the secret room's guest (npcobserver),
                   the hands and the skies (see CREDITS.md)
models/strip_import.gd  Import script for the guest models: drops the parts they never
                   show, so they aren't in the APK (history item 28)
models/skies/      The sky panoramas (CC-BY, see CREDITS.md) and the panel's thumbs.jpg;
                   source/ (not in git) keeps the downloaded GLBs they came from
tests/_multi.gd    Two full players in one process (SubViewports with own worlds) against a
                   local relay; 269 checks across every system
tests/_imgdiff.gd  Diffs two folders of screenshots (culling on vs --nocull)
tests/_skythumbs.gd  Makes models/skies/thumbs.jpg from the sky_0..8 --shots views
server/            Cloudflare Worker relay (src/index.js, wrangler.toml, package.json)
addons/godotopenxrvendors/   Godot OpenXR Vendors plugin 5.1.0 (Meta loader); committed
build.ps1          Exports build/HangoutMansion.apk (debug-signed)
deploy.ps1         Installs and launches on the Quest over USB or Wi-Fi adb (-Build, -Log, -Wifi)
screenshot.ps1     Takes a screenshot inside the headset (Oculus metacam) and pulls it
vrstats.ps1        Streams the Quest runtime's own numbers (VrApi log) each second: fps,
                   stale frames, GPU busy and ms, CPU and GPU clock levels, foveation, and
                   SF, dynamic resolution's scale (-Csv to save a run)
```

Ignored and not in git: `.godot/`, `android/` (the Gradle build template is reinstalled by
build.ps1), `build/`, `tools/` (the Godot executables), `screenshots/`,
`server/node_modules`, `server/.wrangler`, `quest-ip.txt` (the headset's LAN IP), `local.env`
(local debug settings, see section 4) and
`models/skies/source/` (the downloaded skybox GLBs, 100+ MB).

---

## 3. Setting up a machine

1. **Godot 4.7.2 stable (standard, not .NET)**. Put `Godot_v4.7.2-stable_win64.exe` and
   `Godot_v4.7.2-stable_win64_console.exe` in `tools/`. The scripts expect exactly those paths.
2. **Export templates 4.7.2** installed in Godot (Editor > Manage Export Templates).
3. **Android export settings** (Editor Settings > Export > Android). On the original PC:
   - Java SDK: `C:\Program Files\Microsoft\jdk-17.0.20.8-hotspot\`
   - Android SDK: `C:\Users\deank\Development\AndroidSDK`. It needs platform-tools, build-tools
     and the platform API that Godot 4.7 asks for. `adb` is used from this SDK.
   - Debug keystore: Godot's default (`%APPDATA%\Godot\keystores\debug.keystore`, pass
     `android`)
4. **Quest 3 in Developer Mode**, with USB debugging allowed for the PC. Running
   `.\deploy.ps1 -Wifi` once over USB enables Wi-Fi adb and writes `quest-ip.txt`. Repeat it
   after the headset reboots.
5. **Node.js** (for wrangler) to run or deploy the relay.

---

## 4. Build, run, test, ship

```powershell
.\build.ps1                       # -> build\HangoutMansion.apk (~90 MB, debug)
.\deploy.ps1                      # install + launch (USB if plugged in, else Wi-Fi)
.\deploy.ps1 -Build -Log          # rebuild, install, launch, stream the godot log
.\screenshot.ps1                  # grab what the headset shows -> screenshots\*.jpg
adb logcat -d -s godot            # the app prints "Stats: fps, draw calls, ..." every 2 s
.\vrstats.ps1 [-Csv run.csv]      # the runtime's fps, stale frames, GPU, dynamic resolution scale
```

**Desktop (laptop) mode** has no XR. Use WASD and the mouse (click to capture), Q/E to turn,
Space to jump and M for the menu:
```powershell
tools\Godot_v4.7.2-stable_win64.exe --xr-mode off --path . -- --solo
```

**Screenshots of every area** are the quickest visual check after changing the mansion. They
include close-ups of the fire pit, BBQ, pool, string lights, fireplace, lawn and cake. There is
also a `hands` view with both HandModels in front of the camera, the left one open and the
right one in a fist:
```powershell
tools\Godot_v4.7.2-stable_win64_console.exe --xr-mode off --path . --resolution 1280x720 -- --solo --shots=<absolute dir>
```

**Culling check**: `--nocull` turns the room culling off. Render the shots both ways and diff
them; only animated things (water, fire, moving targets) should show red:
```powershell
tools\Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path . -s tests/_imgdiff.gd -- <shots dir> <nocull shots dir> <diff dir>
```

**Benchmark on the headset** (the headset doesn't need to be worn). `--bench` stands at fixed
spots (lawn, tub, patio, hall, gym) with culling on and off and logs "Bench:" lines. The
headset ignores launch arguments, so a file starts it there. The "prox_close" broadcast keeps
the headset rendering while it's off your head; "automation_disable" puts the proximity sensor
back to normal afterwards. The log buffer is small, so stream it to a file:
```powershell
adb shell run-as com.homebrew.hangoutmansion touch files/bench
adb shell am broadcast -a com.oculus.vrpowermanager.prox_close
adb shell am force-stop com.homebrew.hangoutmansion
adb logcat -c
adb shell am start -n com.homebrew.hangoutmansion/com.godot.game.GodotAppLauncher
adb logcat -s godot:* | Select-String "Bench"     # about 3 minutes, ends with "Bench: done"
adb shell am broadcast -a com.oculus.vrpowermanager.automation_disable
```
Wake the headset first if it's asleep (`adb shell input keyevent KEYCODE_WAKEUP`); otherwise the
app never renders and no "Bench:" lines come. To measure without the hot tub guest, also
`adb shell run-as com.homebrew.hangoutmansion touch files/noguest` (remove it afterwards);
`noguest1`, `noguest2` and `noguest3` leave out one guest each (bather, realistic guest, lip guest).
`noface` keeps the realistic guest but holds her face still (history item 27).
In play the guests start away (history item 16), but the benchmark brings them out.
Numbers at the tub vary a few fps from run to run with where the idle headset happens to
point, so compare runs taken back to back.

**Finding what costs frames in the headset**: menu > Debug. Turn on the Performance Monitor
(lower left of your view: fps, frame time, draw calls, CPU and GPU ms, render target size x
render scale, and a 10 s graph: green the fps, cyan the resolution as a share of the start,
dotted lines at 90 and 60 fps), walk to a slow spot, and turn the switches off one at a time
(see "Debug page" in section 5). The `Stats:` log line also carries the render size now.

**Meta's dynamic resolution** is on: the Meta plugin's project setting
`xr/openxr/extensions/meta/dynamic_resolution` defaults to true and project.godot doesn't set
it. The runtime recommends a smaller eye size when the GPU is saturated and frames drop, and a
bigger one (up to about 1.2x, per Meta's docs) when there's room; the plugin draws into that
part of the fixed render target each frame (`set_render_region`). Godot gives scripts no way to
read that region, so the performance monitor's resolution line and cyan graph don't move with
it; they show "dynres on/off" (this build's setting) instead, and the GPU ms still shows the
effect. To see the scale, run `.\vrstats.ps1` on the PC while playing: it reads the runtime's
`VrApi` log line once a second (`SF=` is the scale against the default size, yellow when it's
under 1; `Fov=` the foveation level; `Stale=` the frames it had to repeat; `App=` our GPU ms)
and multiplies SF by the render size from the game's `Stats:` line. To compare without it, put
`DYNAMIC_RESOLUTION=off` in `local.env` and rebuild: `build.ps1` adds the setting as false to
project.godot for that export only and puts the file back byte for byte afterwards. The app
reads it at startup, so there's no in-game switch, and the startup log says which it is
("Meta dynamic resolution: on/off"). Meta's advice is to profile with it off, since it moves
the numbers. Not yet watched on the headset: whether it engages with this app (MSAA, our
foveation off) and whether the runtime raises `Fov` first.

**Local debug settings (`local.env`)**: copy `local.env.example` to `local.env` (git ignores
it). `SPAWN` picks where you first appear: a travel room, a `--shots` view name from
`main.shot_views()` (`balcony`, `secret_room`, `hot_tub_in`...) or coordinates `x, z[, yaw]` /
`x, y, z, yaw` (degrees). `HOT_TUB_GUESTS=on|off` brings the guests out or sends them away from
the start; a room you join with people in it already has its own setting, and that wins.
`DYNAMIC_RESOLUTION=off` builds without Meta's dynamic resolution (read by `build.ps1`, above).
`TUNE_TAB=off` leaves the menu's Tune tab out (`main.tune_tab`, read before the menu is built;
the page is still built, so `show_page("Tune")` works, and the other tabs re-centre).
The mansion preset's `include_filter` packs `local.env` into the APK when it exists, so rebuild after changing it
(`.\deploy.ps1 -Build`). Desktop runs read it directly. Tests, `--shots` and `--bench` ignore
it. The startup log prints what it read (`local.env: ...`). A clean checkout has no
`local.env`, so it can't leak into someone else's build, but a build from this PC carries
whatever is in it.

**Two-player test** (run this after any gameplay or network change; it should print
`276 passed, 0 failed`):
```powershell
cd server; npx wrangler dev --port 8787      # in another terminal
tools\Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path . -s tests/_multi.gd
```

**Relay deploy** (only if `server/` changes): `cd server; npx wrangler login; npm run deploy`.
The live relay is `wss://hangout-mansion.usa-vs-vietnam-relay.workers.dev` (`DEFAULT_SERVER`
in main.gd). It runs on the owner's Cloudflare account, the same one used by their earlier
"USA vs Vietnam" beer-pong app.

**Playing with a friend**: both need the APK sideloaded. Both type the same room code in the
menu (Home page) and press Join.

---

## 5. How the systems work

### Player rig and movement (main.gd)
- `XROrigin3D` > `XRCamera3D` + two `XRController3D` hands (`hand.gd`, pose `aim`).
- The reference space is **Local Floor** (`xr/openxr/reference_space=2`). `_check_height()`
  lifts the view to 1.65 m only if the head starts below 0.25 m, which would mean the runtime
  fell back to a head-relative space. Settings also has Lower / Standing / Higher eye-height
  buttons.
- A floating `CharacterBody3D` follows the head. It collides with `LAYER_STRUCTURE` and
  `LAYER_BLOCKER` (the invisible box that stops you walking into the pool; `main._pool_gate`
  turns it off while you're in the air, in the pool or not yet clear of it). When it is blocked,
  the origin shifts back. The left stick walks (relative to where you look); the right stick
  snap- or smooth-turns around the camera.
- `travel(room)` / `place_at()` teleport. The spawn is the Grand Hall at (0, 0, 4).
- **Floors above the ground** (the spiral stairs, the upper hallway, the balcony): the body
  stays level and `main.floor_level` is the height of your feet. Each physics tick
  `main._vertical()` works it out from `_base_floor(body xz, floor_level)`, which is
  `Upstairs.floor_at` plus the hot tub's `floor_drop` and `Mansion.pool_floor` there (the
  pool's floor, and its ladder's ramp: see Pool in section 5): in the tower, a smooth ramp
  through the middle of each tread (`ramp`, on the highest turn at most 0.3 m above your feet,
  so a jump or a fall never lands on the turn overhead); out of the tower the top floor if
  you're upstairs and over its floor (`over_upper`: the hallway, or the balcony inside its
  railing), else 0. `_set_floor` raises the origin (and the body) by the change. The body
  stands at `floor_level - _drop` (the tub's drop lowers only the view, as it always did).
  `place_at(pos)` stands you on the floor nearest pos.y there, or on a top at about that
  height (a bar: `jump_*` shots), and `travel_to_friend` lands you on your friend's floor.
- **Jumping and falling** (history item 30): A or X (`Hand.jump_pressed`, from the
  `ax_button` action) or Space on the laptop calls `main.jump()`: an upward speed for
  `JUMP_HEIGHT` 1.35 m under `GRAVITY` 13 m/s² (0.91 s in the air on the flat), unless an arcade
  machine has the controls. In the air `_vertical` moves your feet along the exact arc for the
  tick's length (so it's the same at 72, 90 and 120 Hz), falls at most `MAX_FALL` 9 m/s, and
  stops rising with the eyes `HEAD_ROOM` under a ceiling (a ray up against structure and
  furniture: the hallway's and the tower's ceilings got colliders for it). You land on the
  highest support under the body: the floor, or a top on `Kit.LAYER_STAND` found by a ray
  down from your feet's last height (the Game Room's bar and high tables, the hot tub's
  counter, the balcony's railing, the air hockey table, the lounge's card table, the patio's
  umbrella table, the loungers and up their backrests, the cornhole boards; `Kit.add_stand`
  makes one). On your feet the ray looks 5 cm above them plus however far the body moved that
  tick (`_stride`), so you stay on a slope up to 45° at any speed. Only LAYER_STAND, not the structure layer: invisible
  blockers there have tops nothing should land on (the facade's columns' are 4 m up). The
  body walks through furniture, so you can stand in the bar and jump straight up onto it. On
  the floor, a floor dropping less than `STEP_DOWN` 0.25 m in a tick is followed (stairs, the
  tub's steps); more (off the bar, over the railing) and you fall. Landing only stops the
  fall: no dip or bounce, nothing moves your head that you didn't. You can still jump for
  `COYOTE` 0.12 s after walking off an edge. Friends see it through the pose sync (the head
  is the camera's global transform). The body is a capsule from 0.4 to 1.6 m over your feet,
  so anything a jump lifts its bottom over (the balcony's railing colliders are now as high as
  its handrail, 0.84 m) can be crossed in the air.

### Layers (kit.gd)
- Physics: STRUCTURE 1 (walls and floors; the body collides), FURNITURE 2 (balls and props
  bounce), BALL 4 (balls and props), UI 8 (laser buttons), BLOCKER 16 (the body only),
  STAND 32 (invisible tops to land on after a jump: only main's feet ray looks at it).
- Visual: VIS_INDOOR 1, VIS_OUTDOOR 2, VIS_ALL 3, VIS_BAR_FILL 4 (the swim-up bartender),
  VIS_SECRET 8 (the secret room and its temple front), VIS_UPPER 16 (the tower and hallway,
  lit only by their own lamps), and the ground floor's rooms: VIS_HALL 32, VIS_GAMES 64,
  VIS_GYM 128, VIS_LOUNGE 256 (`main._room_layers` gives a visual standing in one room, and
  touching no other, its room's layer in place of VIS_INDOOR at startup; a lamp in a room lights
  only its own room's layer plus VIS_INDOOR, see `main._split_lights`). Build indoor things on
  VIS_INDOOR as before: the swap is automatic. The **sun only lights VIS_OUTDOOR**,
  because it has no shadows and would otherwise shine through roofs. Set `Kit.vis_layers`
  before building outdoor things. Things that move between inside and outside (hands, props,
  fire) use VIS_ALL.

### Networking
- The relay assigns a **slot** (0 to 3). The **host is the lowest slot**. Every client JSON
  message gets `"s": my_slot` added, and `main._on_received` routes on the part of `"t"` before
  the `_` to `modules[prefix].handle(msg, from)`.
- Each module implements `handle()`, `full_state()` (the host sends it to joiners),
  `on_identity_changed(old, new)` and `on_peer_left(slot)`.
- Message types:
  - `hello` (name, colour)
  - `p` (pose at 15 Hz: `h`/`l`/`r` packed transforms; `g` is
    `[lgrip, ltrig, rgrip, rtrig]` 0..9 for finger curls; `fl`/`fr`, only for a tracked bare
    hand, are its 19 moving bones as base64, 3 bytes each: `HandModel.finger_code()`)
  - `ah_hold/ah_s/ah_goal/ah_reset/ah_full`
  - `c4_req/c4_s/c4_no/c4_reset`
  - `bb_b/bb_score/bb_reset/bb_full`
  - `jb_now/jb_z/jb_full` (the song on now, zones), `jb_q` (the host's queue), `jb_qa/jb_qr/jb_qc`
    (asks the host to add, remove, clear), `jb_skip/jb_end` (a song skipped, an own song ended:
    the host moves on), `jb_more` (the host asks a player for another of their own songs),
    `jb_need` (asks an own song's owner to send it)
  - `sky_s/sky_full` (the sky everyone sees)
  - `pr_b/pr_e/pr_full`
- Binary messages carry voice: `[slot, 1, seq lo, seq hi, mu-law bytes...]`, 60 ms per packet,
  and pieces of shared songs: `[slot, 2, hash u32, size u32, offset u32, bytes...]` (16 KB,
  little-endian, song_share.gd).
- **Authority**:
  - Air hockey: whoever's half the puck is on simulates it.
  - Connect Four: the host referees.
  - Basketballs and props: owned by whoever last grabbed them (the host owns untouched ones).
    The owner simulates and streams at 20 Hz while the object moves. Everyone else shows it
    kinematically and interpolates. If two players grab at once, the lower slot wins.

### Grabbing
`main.try_grab(hand)` picks the nearest node in group `grabbable` (each must implement
`grab_distance(p)`, `on_grab(hand) -> bool` and `on_release(hand)`) within 16 cm of the palm.
On release the throw velocity is the hand's smoothed velocity × 1.05.

**Range grab** (Settings > Range grab, saved as `comfort/range_grab`, `main.range_grab`, off at
first; history item 36): when `try_grab` finds nothing within reach, `hand.range_grab()` picks
up a free thing the hand aims at and flies it in.
- What it can take: grabbables with `range_grab` true, from `main.range_grabbables()`: the props
  (not the secret book, whose glow would give it away), the basketballs and the Connect Four
  tray discs. Not the menu's bar, ladders, chairs, the bookshelf door, mallets or hookah hoses.
  A new grabbable that is a free thing gets `var range_grab := true`.
- Aiming: the node's aim pose (the runtime's aim ray for hands, steady with a fist; the
  controller's aim), not the index-finger laser. `_range_pick` takes the one nearest the ray
  within `RANGE_CONE` (about 9°), 0.2 to 6 m away, not held by anyone (`hand`, `remote_held`),
  in sight (a ray on `LAYER_STRUCTURE`; the nearest three tried) and in play (`grab_distance`
  finite). Half a grip (over `AIM_GRIP` 0.15, under the press) is aiming: the list is gathered
  once as it starts and scanned every `AIM_EVERY` (3) ticks, and a faint warm line and a
  `Kit.halo_mat` glow (2 draw calls, only while aiming) show what you'd get.
- The grab: the thing is put in the hand (its middle just off the palm, toward where it was),
  `on_grab(hand)` is called there, so it's held, owned and sent exactly as a grab by hand is
  (props' `pr_b`, balls' `bb_b`) and a prop's `hold` is as if picked up in the hand. Then
  `Hand.Flight` (a child node with `process_priority` 100, so it runs after the owner script has
  put the thing in the hand) draws it from where it was to the hand with a cubic ease-out over
  0.22 s plus 0.03 s a metre (at most 0.4 s). Friends see it reach the hand through the
  usual stream (about 0.15 s of their smoothing). Let go mid-flight and it's thrown from where
  it is.

### Props (props.gd), all one module with prefix `pr`
- Built by `setup(mansion.anchors)` in a fixed order, so prop indices match on every headset.
  Each prop is a `RigidBody3D` (`Prop` inner class) with a home transform. Most props are held
  where you grabbed them; marshmallow sticks are always held by the handle, pointing forward.
- **Cake** (hall coffee table): hitting anything at more than 3 m/s → `splat` event: crumb
  particles, hidden for 3 s, then a fresh cake at home.
- **Drinks** (6 cans in the cooler): bring one to your mouth tilted → "Cheers!".
- **Meat** (BBQ: patties, sausages, steak): above the grate (`Grill` heat source) it cooks from
  raw to browned to charred, with grill marks and sizzle audio. Every headset works out cooking
  from the synced positions. Untouched meat stops at "nearly done".
- **Logs** (racks by the fire pit, 6 slots, and left of the lounge fireplace, 4 slots): see
  "Firewood" below.
- **Marshmallows on sticks** (stand by the fire pit):
  - The tip toasts with heat (white to golden to brown to black).
  - More than 3 s in strong heat (or over-toasting) → `ignite` (small flame particles).
  - Swinging the hand faster than 2.6 m/s → `out`.
  - Bringing the tip to your mouth (not burning) → `eat`, with a message rating the toast;
    a fresh marshmallow appears on the stick.
- **Cornhole bags**: the board collides as four pieces around a square hole. A bag dropping
  through → `hole` event, and everyone gets "<name>: in the hole!".
- Props landing in the pool float (buoyancy in `_pool_float`), and a burning marshmallow that
  goes into the water is put out.
- A **"Tidy up"** button on the cooler sends every prop that nobody is holding back home (one
  log per rack slot; the other logs go back to the pool).

### Backyard games (src/games/lawn/, module `lg`, history item 62)
- **One game on the lane at a time.** The stand (`lawn_games.STAND`, by the stepping stones)
  picks it for everyone (`lg_sel`); the others are put away: hidden and
  `PROCESS_MODE_DISABLED` (their bodies leave the physics world), cornhole through
  `props.set_cornhole()` (its two boards are merged on their own so they can be hidden; its
  bags hidden like spent logs). Only the game that's on runs any per-tick code.
- **Red v Blue, the host referees.** Each game is a `lawn_game.gd` with `scores`,
  `team_slot` (who last threw for each side: the names on the board) and a `status` line. Only
  the host's headset (`main.is_host()`) runs `referee()`, decides points and sends the game's
  `state()` (`lg_s`); everyone draws the board from it. Buttons on a guest's stand (New game,
  Return all) go to the host as `lg_c`. Cornhole and ladder ball score rounds with cancellation
  (`round_done`: once both sides have thrown a round only the difference counts; a side
  playing alone scores straight); ladder ball must hit 21 exactly.
- **Throwables** (`lawn_thing.gd`) work like the basketballs: whoever grabbed one last
  simulates and streams it (`lg_o`, with the game's own extra: a bola's second ball, a dart
  stuck, a disc's mode); `thrown`/`thrower` go with it, `still_for` is worked out on every
  headset from where it's shown, so the referee can wait for everything to lie still. A
  rolling ball of ours about to hit someone else's takes it over first (`_claim_near`), so
  bocce knock-ons work. `put_home` sends one back (the referee does it after a round).
  The thrower's headset judges what needs exact physics and sends it as an event (`lg_e`): a
  sunk pong cup, a dart in a can, a disc in the chains, a stroke, a lie, out of bounds.
- **Custom simulations** (things with `custom`, always kinematic, moved by `simulate`):
  - Bola: two points on a rope (4 substeps, position-based); a rope sweeping across a rung
    (`_catch`: the rung segment against the two triangles the rope swept) catches it; then each
    ball hangs from its own side of the rung on its share of the rope, and the rope slips only
    when one side pulls `SLIP` (2.5) times harder (a capstan), so off-centre catches fall off.
  - Dart: gravity, a little drag, nose into the wind; sticks where a ray from its tip hits.
  - Disc (`disc_golf._fly`): a spinning wing, nothing scripted. Lift and drag from its angle
    of attack (golf-disc numbers: CL 0.2 + 2.4a, CD 0.07 + 1.0(a + 3 deg)^2, at most 1.3; past
    20 to 34 deg its lift blends to a flat plate's, sin 2a), lift square to its path on its top's
    side (so a tilted disc curves that way: hyzer left, anhyzer right for a right-hand backhand),
    and a pitching moment (CM -0.02 + 0.2a, at most 0.12) that, as it spins, tips its axis
    sideways instead (gyroscopic precession, dn = torque h / (I w)): fast and flat (small a) a
    little drift right, slower (a grows as it drops) the fade left; a forehand spins the other
    way and mirrors it. Spin: rim speed half its speed (at least 20 rad/s), its sign from how
    the hand turned the disc about its axis as it let go (`held_step`, smoothed), else a
    backhand for that hand. A 15 m/s flat backhand goes about 44 m, 11 m/s about 18 m (the
    lawn is about 16 m long: throw soft). Then a skid to a stop; the chains catch it within
    27 cm of the pole. A disc waits 0.9 m over its lie (no stooping); a throw counts
    only from within 2.2 m of it.
- **Bocce is open**: no court. The pallino is thrown from anywhere (a ring on the grass shows
  where, `lg_e` "from"); the frame's scored as before, then every ball is gathered where the
  pallino lay (`_next_frame`, kept inside the hedges and off the tub deck) and the next frame is
  thrown from there. Past the hedges, on the patio or the tub's deck a ball is out (doesn't
  count); the pallino out spoils the frame. New game / Return all bring the balls back by the
  stand.
- **The scoreboard** is a table: a row per side, a cell per turn (a round, a frame, a hole, a
  pong turn's cups, a darts turn's points) filled left to right, the total at the end (cups
  left for pong). Each game records its turns with `add_turn` (`turns`, sent in its state;
  `round_done` records rounds) and can change the columns (`cells`, `columns`: 10, the
  latest shown when there are more; disc golf a column per hole with `headers`;
  `total_header`/`total_text`). It's drawn by a Node2D into a SubViewport (1536 x 816) only
  when something changes (UPDATE_ONCE) and shown on one unshaded quad: one draw call, fewer than
  the four Label3Ds it replaced. `board()` still gives it as text for logs and tests.
- **Beer pong** follows the USA vs Vietnam game: the cup is a hollow trimesh (both faces
  solid), the ball 2.7 g with bounce 0.9, friction 0.01 and drag 0.12 v^2, slowed to 60% off a
  cup's back lip (`_cup_give`), sunk once below the drink's surface inside the cup. Ten cups a
  side, two balls a turn, balls back, bounce shots (first touch the table) take two cups,
  redemption and three-cup overtime. Not ported: obstacles, power-ups, swatting, reracks.
- **Cost**: each game's fixtures merged; its moving parts drawn as MultiMeshes (bocce balls,
  bolas and ropes, darts, cups), so a game adds a handful of draw calls, plus the stand's
  buttons and labels and the board's one quad (its SubViewport drawn only when it changes).
- Testing on the PC: a scratch script with a pretend hand (`lawn.grab` / `let_go`) plays them;
  `tests/_multi.gd` `_test_lawn` checks the shared choice, a sunk cup and New game.

### Firewood (firewood.gd, props.gd, fire.gd; history item 20)
- Every log is made from a seed by `Firewood.spec()`: 30% rounds (8–12 cm), halves, thirds and
  quarters of 11–18 cm rounds, and big pieces split from 30–40 cm rounds: wedges (to the pith)
  and slabs (the heart split off). 34–48 cm long, tapered and slightly bent, with bark outside
  and pale split faces. A big piece is grabbed at its surface (`reach` from
  `Firewood.radius()`), not its middle line. `vol` is its size in "standard logs" (10 cm x 42 cm round = 1)
  and sets its mass and how much it feeds a fire. Collision is a convex hull, so split pieces
  lie flat and rounds don't roll like cylinders; friction 1, no bounce, and more damping while
  in a fire, so a log stays where it's put.
- All logs share one `ShaderMaterial`; `Firewood.set_burn()` sets per-instance uniforms, so
  each log is one draw call and charring costs no extra materials.
- **The racks**: the patio's is 1.7 m long with a stacked pile of split wood in it about
  0.5 m high (`_build_stack`: dozens of firewood meshes merged into one mesh with the logs'
  material, one draw call, and a box collider on top); the logs to take lie on top of the pile.
  The lounge's iron rack has them on its rails. Slots are as wide as the widest of their pool
  logs (`Firewood.bounds()`), so a rack fits as many as it can (about 9 on the patio, 3 in the
  lounge).
- A pool of 4 logs per slot. One per slot is out; the rest are hidden (`gone_until` =
  `RESERVE`). The host checks the racks every 0.5 s and puts a pool log on any slot that has
  been empty for 2 s (`_restock`, via `send_home`). So a fire can take as many logs as the
  players carry over, until the pool runs dry; burnt and lost logs go back to the pool.
- Burning is worked out by every headset from positions (`_burn_log`): a log in a fire's bed
  (`fire.contains()`: a circle for the pit, `bed_box` for the firebox) and not in a hand
  catches over `CATCH_S` (5 s), with a flare and sparks; anywhere else, held or fallen out, it
  goes out over `OUT_S` (3 s). While alight, `cook` counts burning seconds (synced in `pr_b`
  and `pr_full`): fully charred by `CHAR_S` (300 s), turning to ash and shrinking from
  `BURN_S` (600 s), and at `BURN_S + ASH_S` the owner sends `ash`: hidden for everyone and
  back in the pool. Lost logs (fallen through the world, far away) get `reserve`.
- Each frame props.gd adds up, per fire, the fuel (`burn * vol`, less as it ashes) and points
  along every burning log, and calls `fire.set_fuel(fuel, points)` on every fire (0 when
  nothing's on it).

### Fire (fire.gd)
- `Fire.new(size, light_energy, smoke)`. The patio pit uses (0.9, 1.9); the lounge fireplace
  uses (0.95, 2.4, false).
- It is built from:
  - Log and coal meshes with an ember `ShaderMaterial` (noise-driven char and pulsing glow).
  - GPU particles: flame tongues and a hot core, both using a procedural teardrop texture and
    **HDR colour ramps** (`GradientTexture1D.use_hdr`), plus embers, a one-shot spark burst
    and optional smoke.
  - A flickering, slightly wandering OmniLight and an additive ground glow.
  - A procedural crackle loop.
  - Collision on its own logs (cylinders on a `StaticBody3D`), so logs put on land on them.
    They're the fire's for good: they never burn away.
  - Outdoors (fires with smoke): every 4.6–10 s, sooner and bigger as the fire grows, a puff
    of sparks (`_rise`, one-shot) climbs 6–9 m into the sky. They're alpha-blended, not
    additive: additive orange was invisible against the bright sunset sky.
- `heat_at(p)` returns 0..1 and `contains(p)` checks the bed. Hands in the fire get sparks and
  haptic pulses. Fires are in group `heat`, alongside the BBQ's `Grill`.
- **Growing with fuel**: the flames and core rise from emission points (`EMISSION_SHAPE_POINTS`,
  an RGBF point texture): 24 round the middle plus the points `set_fuel` passes along the
  burning logs, so flames come off the logs wherever they are. The emitters are built
  `FLAME_ROOM` (5) times bigger than the bare fire needs and `amount_ratio` turns them up with
  fuel. `growth()` (`sqrt(1 + 0.5 * fuel)`) makes the flames taller and faster and the light
  brighter and wider; the glow, embers and smoke spread with the logs. Each flame fades a
  little as the fire grows so a big fire stays orange rather than white. `fuel` eases in
  quickly and dies down slowly. `heat_at` measures from the nearest point, so a spread-out
  fire is hot all over.

### Hands (hand_model.gd, hand.gd)
- **The mesh** is Godot XR Tools' full-detail hand (`models/hands/xrtools/hand_l.gltf`,
  `hand_r.gltf`, 3,052 triangles, CC0, made with MakeHuman): skinned on the 26 OpenXR hand
  joints (bones `Wrist_L` 0, thumb 1-4, index 5-9, middle 10-14, ring 15-19, little 20-24,
  `Palm_L` 25; bone b is OpenXR joint b + 1). It's drawn smooth in one flat skin colour
  (`SKIN`; the owner picked this over the realistic texture and over flat-shaded low poly).
  The glTF has no materials or textures. At rest the fingers point along -Z and the thumb up
  (+Y); the left palm faces +X, the right -X.
- The mesh stops open at the wrist (z 0.026) and the hand ends there: a band in the player's
  colour covers the edge and a shallow dome of the same colour closes its back, so you never
  see into the mesh (no coplanar faces). A skin wrist stub carrying on past the band was tried
  and the owner didn't like it.
- Everything hangs under `root`. On a controller `root` keeps `_ctrl_pose`: rolled a quarter
  turn so the back of the hand is up, then the old glove's roll (about 60°) so the palm faces
  in toward the grip, with the palm's middle on the HandModel node (at `GLOVE_OFFSET` in
  aim space).
- `set_curl(grip, trigger)` bends each finger joint about the axis across the finger (its
  direction × the palm normal). Grip curls the middle, ring and little fingers (and partly the
  thumb); trigger curls the index. Holding something keeps the hand at least 75% curled.
- **Hand tracking** (`pose_from_joints`, given the 26 joints in world space): `root` becomes
  top-level and is placed by the joints' **positions only**: `hand_frame()` of the wrist and
  the middle, index and little knuckles (-Z toward the middle knuckle, +Y the back of the
  hand) is worked out the same way for the tracked hand and for the mesh at rest
  (`_wrist_frame`), and one is put on the other. The joints' own orientations aren't used
  anywhere (the palm normal comes from the posed mesh, `palm_normal()`): taking the Quest's
  wrist axes as OpenXR's documented ones put the hand upside down. Each moving bone
  then turns from its parent the shortest way to point at the next tracked joint. Only
  directions are used, so the mesh keeps its proportions; `root` is scaled to the player's
  hand size (wrist to middle tip, 0.8 to 1.25, smoothed). Thumb roll comes from its parent.
- **Friends' tracked hands**: `finger_code()` packs the 19 moving bones' rotations from rest
  (axis × angle, 1/40 rad per step, a byte each) into 76 base64 characters, sent as `fl`/`fr`
  in the pose message; `apply_finger_code()` eases toward them. A hand without a code uses the
  `g` curls. `glove_transform()` is where the HandModel would have to be on a controller to
  show the hand where it is, so friends' copies are placed the same way either way.
- Skin tone is a constant (`SKIN`, light). `set_skin()` exists for the planned skin-tone
  setting.
- **Bare hands in `hand.gd`**: the hand counts as tracked when `/user/hand_tracker/left|right`
  has data that isn't from a controller and its wrist is valid (`hand_tracked`; tests set
  `fake_tracker`). Joints are kept in the XR origin's space (`_local`), so walking and turning
  don't skew them. Then:
  - `trigger_value()` is the pinch (thumb tip to index tip: 4.5 cm none, 1.5 cm full; or the
    runtime's own pinch), but 0 while the hand is closed;
  - `grip_value()` is how closed the hand is (middle, ring, little tips to the palm: 8.5 cm
    none, 4.5 cm full);
  - `grab_point()` is 2.5 cm off the palm joint;
  - a pinch that isn't pressing a button or used by a held thing starts a **drag**: the pinch
    point's offset from where it started (flat, along where you look; 1.5 cm dead zone, 8 cm
    full) is `stick_value()`, so the left hand walks and the right one turns, as the sticks
    do; a dot marks the start;
  - the left palm turned to your face (palm normal within about 57° of your head) and a
    pinch is the menu button;
  - the node is placed by the runtime's aim pose for hands (`hand_interaction_ext` is in the
    action map, pinch bound to `trigger`, grasp to `grip`); without one, a ray from about the
    shoulder through the pinch. Held things and Range grab go by it.
  - `main.hand_input()` is true in the headset or with a hand tracked, and `stick()`,
    `trigger()`, locomotion and the pose message read the hands through it.
- **The laser** (`hand._update_ray`, each physics tick, into `ray_from`/`ray_dir`; history
  item 36): with a bare hand it starts at the index knuckle (joint 7) and points along the
  finger's first bone (7 to 8). That direction is kept in the hand's own frame
  (`HandModel.hand_frame` of the wrist and knuckles) and held there while a pinch closes
  (`RAY_HOLD_PINCH`) or the trigger is down, so pinching to click doesn't pull the pointer down
  and dragging a slider or carrying the menu still steers with the hand. It eases toward the
  finger at 12/s, up to 60/s when it turns quickly, against tracking jitter. With a
  controller it points along the aim pose from the hand mesh's index fingertip (bone 9: about
  4 cm beside the aim line and 6 cm ahead of the aim pose). The laser and its dot are top-level
  meshes placed along that ray (`_place_line`).
- Project settings: `openxr/extensions/hand_tracking`, `hand_tracking_unobstructed_data_source`
  and `hand_interaction_profile` are on; the export asks for hand tracking as optional
  (`meta_xr_features/hand_tracking=1`, low frequency).

### Mansion building (mansion.gd)
- `_room()` builds the floor, ceiling and walls (with door gaps), plus baseboards, crown
  moulding, door casings and optional wainscot panels.
- Furniture helpers: `_sofa` (rounded frame, legs, seat and back cushions, throw pillows),
  `_table`, `_chair`, `_plant` (MultiMesh leaves), `_painting`, `_window`, `_floor_lamp`,
  `_table_lamp`, `_column`, `_umbrella`, `_lounger`, `row_books` (a MultiMesh of hundreds of
  books).
- **Materials**: `Kit.tmat(color, kind, per_m, rough)` gives a colour broken up by a procedural
  greyscale texture applied with world triplanar mapping. Kinds: planks, tiles, pavers, grain,
  bricks, plaster, carpet, fabric, grass, bark.
- **String lights**: catenary wires (`Kit.catenary` + `Kit.tube_mesh`) between six posts and
  four hooks on the house. Each bulb hangs on a drop wire in a socket with an emissive bulb and
  an additive fresnel **halo** (`Kit.halo_mat`), all MultiMeshes.
- **Pool**: the patio floor and the lawn are split into pieces around the hole. The basin is
  tiled, with a dark waterline band, underwater lights and an omni light. The water plane uses
  `WATER_SHADER` (moving normals, fresnel alpha, sparkles). There is also a ladder and two
  bobbing floats (`_process`).
- **Getting in and out of the pool** (history item 31): `pool_blocker` stops you walking in,
  but `main._pool_gate` turns it off while you're in the air, so a jump (off the edge, a
  lounger, the balcony) takes you in: `Mansion.pool_floor` puts the floor at `POOL_FLOOR`
  -1.3 m in the shallow end, water drag slows the fall, and
  `pool.gd` splashes for everyone (`pl_s`, bigger the faster you hit). In the water you can't
  jump (`main._in_pool`) and the basin's walls keep you in, but between the ladder's rails
  `pool_floor` is a ramp (eased, from `LADDER_FOOT` 0.9 m into the pool to `LADDER_TOP` 0.5 m
  out on the coping), so walking at the ladder climbs out, and walking down it from the
  coping takes you in (no splash). The blocker stays off until you're clear of it, so it never
  shoves you. The body's capsule starts 0.4 m over your feet and so reaches under the ground
  as you climb: the west wall's collider has a gap at the ladder, and the paving's and the
  ground's colliders a notch (`ladder_notch`; props still land there on a furniture-layer
  collider).
- **Deep end and swimming** (history item 32): the basin's floor is -1.3 m to z 13.6, slopes
  down to `DEEP_FLOOR` -3.8 m by z 15.0 (`DEEP_Z`), and stays there to the south wall. In the
  water `main._vertical` uses `_water_v`: a fall is slowed by quadratic drag (`WATER_DRAG`),
  and below the float line you rise back up (`BUOYANCY`, at most `RISE` m/s, never slower than
  0.15 m/s so you do arrive). The float line (`_float_feet`) puts your eyes `FLOAT_EYES` 0.1 m
  over the water whatever your height, so in the deep end you tread water and in the shallow
  end you stand where it's shallower than that. You swim by walking (the stick or roomscale).
  With your eyes under the water, `pool.gd` puts a tinted sphere round the camera (made the
  first time, after room_cull's startup sort, so it's never culled).
- **Diving tower** (`dive_tower.gd`, history items 32, 68), at the deep end: three
  springboards, 6 ft (`LOW` 1.83 m), 20 ft (`HIGH` 6.1 m) and 40 ft (`PEAK_Y` 12.19 m). The 6 ft
  deck (`DECK`) stands on the patio south of the pool; the 20 ft deck (`TOP`) over its east half
  reaches to the patio's east edge and runs north along the pool's east side as a walkway
  (`WALK`) to the 40 ft deck (`PEAK`), whose board points west over the deep end (the other two
  point north). Each deck (and the walkway's north end) stands on a concrete pedestal
  (`_pedestal`, a lofted mesh of rounded sections, merged): a slim column that sweeps out, a
  quarter ellipse from upright to level, into the deck's underside, mostly toward the pool, like
  the towers at a real dive pool, so the patio still sees past them. An invisible collider keeps
  you from walking under the 6 ft deck; each column has one up to head height.
  Railings (structure colliders, 1 m) are open only at the ladders and where the boards go out.
  Each ladder is a `DiveTower.Ladder` grabbable (its `grab_distance` is the nearest rail or
  rung; `foot` and `across` say where its rails are): the patio to 6 ft, 6 ft to 20 ft, and the
  walkway's north end to 40 ft (facing north). Rungs stop at the deck's lip; the rails go on up
  by `OVER` and bend over onto the deck, so there's something to hold as you step off between
  them. **Springboards** (`DiveTower.Springboards`, kept out of the merge): a jump from a board
  goes `BOUNCE_HEIGHT` 2.4 m up (a jump is 1.35), landing on one throws you back up at `REBOUND`
  0.5 of the speed you hit it (above `MIN_REBOUND` 2 m/s, so a bounce dies out), and each
  bounce dips the board on a pivot at its back (a few wobbles, then it stops processing) with a
  synthesized boing; `pool.bounce` sends it to everyone (`pl_b`). main's `jump()` and
  `_vertical()` ask `Springboards.at(p, feet)` which board you're on.
  **Climbing** (`main.climb_grab/climb_release/_climb_move`): grip a ladder and your hand
  stays put; moving the hand moves you the other way (at most `CLIMB_STEP` 0.2 m a tick), with
  no gravity, stick or turning while you hold on. Swap hands to go on; let go with your feet
  within `MANTLE` 0.4 m of the top and near its landing and you step onto it, otherwise you
  fall. Climbing down works the same way. The tops are LAYER_STAND, so jumping off is an
  ordinary jump; the splash scales with how fast you hit.
- Pass `--shots` and check the screenshots after layout changes. Coordinates are easy to get
  wrong.

### Audio
- Jukebox songs are synthesized on a `WorkerThreadPool` task into an `AudioStreamWAV`. Its
  `_exit_tree` waits for the task, because quitting mid-render hangs.
- **Speaker zones** (history items 18, 64, 66). The jukebox plays through speakers in four
  zones (`ZoneControl.ZONES`): **Patio** (two stand speakers by the back door), **Yard** (five
  on the grass: the back corners and the west end against the hedges, the east side past the
  hot tub deck, and one by the steps down from the patio), **Games Room** (four in the ceiling,
  with a volume plate on the wall by the door) and **Lounge** (the jukebox itself, two small
  speakers on the mantel, whose controls pop up over the clock when you're within 1.6 m, and
  four in the secret room's ceiling, so the lounge's volume and mute work those too). Every
  speaker's controls have Prev / Play-Stop / Next (`_transport`) with the zone's volume row.
  Builders in jukebox.gd: `add_speaker` (a stand, a now-playing label), `add_ground_speaker(pos,
  yaw, zone, near)` (tilted back, its controls popping up within `near` m: 2.6 for the one by
  the steps), `add_shelf_speaker`, `add_ceiling_speakers(ats, zone, vis, trim, unit, reach)`
  (one root per room, painted to match its ceiling), `add_zone_plate`, `add_zone_popup`; main.gd
  places them from mansion anchors. The drivers are real shapes, not grilles: `_woofer`
  (basket rim, metal frame ring, rolled rubber surround, cone, dust cap) and `_tweeter`, built
  from `_dish` (a surface of revolution from a profile), standing proud of the cabinet (a cone
  sunk into a solid box wouldn't show); the ceiling's are a shallow coaxial driver. All share
  `_cone_m`, `_rubber_m` and `_metal_m`, and each speaker (or room of ceiling speakers) is
  merged (`_merge`), so a speaker is about four draw calls.
- Each zone has a level 0..10 (6 at start) and a mute, shared like the song. Levels map on a
  log curve, `DB_MAX + DB_CURVE * log10(level / 10)`: +6 dB at 10, -4 at 6, -39 at 1, and
  level 0 is silent. `jb_z` sends one zone, and `jb_full` carries `zv`/`zm` for joiners. Vol + also unmutes.
- **One player** (history item 64). The song plays once, on `_player`; the speakers are only
  points it's heard from (`_speakers`: node, zone, trim, unit, reach). Each frame `_mix()` sets
  its volume from the speakers in earshot (each as loud as a 3D player of its own would be:
  zone + trim, unit / distance up to +3 dB, fading out over the last fifth of its reach; their
  powers summed) and puts it 2 m from your head toward them, weighted by loudness, with
  `panning_strength` the length of that mean direction (speakers all round: less pan). Godot's
  own attenuation and filter are off on it. Before, every speaker had its own player, started
  as you came into earshot, and a late one landed a little behind the rest: they echoed. It's
  also one MP3 decode instead of one per speaker. `speakers_heard(z)` counts a zone's
  speakers in earshot (the test reads it).
- **Muffling** (history item 66). A low-pass on the Music bus (after the spectrum analyser),
  set by `_mix`: each speaker in earshot has a cutoff, 20 kHz close up down to 3.5 kHz at its
  reach when it's in your room (room_cull's `_room_index`; outdoors is one room), 800 Hz and
  5 dB quieter when it's in another; the bus takes their loudness-weighted mix in log Hz, eased
  at 3/s, so leaving a room closes the music in and walking up to new speakers opens it out
  (Godot's own 3D players did a milder version by distance alone). `muffle_hz()` for the test.
- **Own music, the queue and album art** (history item 63). `jukebox.current` is the song on now
  as an entry: `id` (unique per play: slot.count), `o` (owner slot, -1 bundled), `b` (bundled
  index or -1), `h` (an own song's path hash), `n` (its bytes), `ti`/`ar`/`al`. Anyone plays a
  song now (`play_entry`, `jb_now`). The queue is kept by the host: others send `jb_qa/jb_qr/
  jb_qc`, the host applies them and sends the whole `jb_q`. When a song ends the host
  `_advance`s: the queue's first, else the next bundled song after a bundled one, else
  another shuffled song of the same player's (`jb_more` asks their headset). The host may not
  hear a friend's song (still arriving, or over 40 MB), so its owner sends `jb_end`. A full
  state with the same `id` doesn't restart the song (the host sends it to everyone when
  someone joins).
- An own song's owner reads the file, plays it and sends it (`share.send`), at up to 768 KB/s
  and only while the socket has under 64 KB waiting, so voice isn't held up. The owner also
  sends its songs in the first two queue places ahead of time. Friends keep songs in memory
  only (the one on, the next two and three more), and join at the time since it started.
  One that hasn't arrived 2.5 s in (a joiner, or a piece lost) is asked for with `jb_need`.
  net.gd's inbound buffer is 1 MB for the pieces.
- The library scan runs on a worker thread at startup (after the READ_MEDIA_AUDIO prompt on
  the Quest); tags are read by seeking frame to frame, so a cover in the tag isn't read. Files
  without tags are named from "Artist/Album/01 - Title.mp3" or "Artist - Title.mp3". In tests
  (`main.test_mode`) nothing is scanned until the test sets `music_dirs` and calls `rescan()`,
  and nothing is looked up online.
- Album art: one 256 px RGBA8 `ImageTexture` with mipmaps, shown on the wall screen beside the
  jukebox and on the menu's Songs page (Music > Search songs), changed only with `update()` (same size and format), so
  the materials never change after startup (history item 22). Decoding is on a worker thread.
  The online lookup sends "artist title" to Apple's iTunes Search API and keeps the 600 px
  picture (or a `.none` marker) in `user://art`.
- The fire crackle and the BBQ sizzle use the same procedural loop (`Fire.crackle_stream()`;
  the sizzle plays it at pitch 2.6).

### Sky (sky.gd, history item 19)
- `SKIES` lists the nine choices: Sunset (the original `ProceduralSkyMaterial` evening sky),
  Sunny day, Cloudy day, Forest, Savanna, Northern lights, City night, Starry night (a sky
  shader of our own, `STARS_SHADER`: stars on a per-cube-face grid, a faint milky way, a moon
  drawn where `LIGHT0_DIRECTION` points) and Nebula. Each sets `env.sky`, the sun's direction,
  colour and energy (main.gd's `sun`, which only lights `VIS_OUTDOOR`) and the ambient light.
- A panorama with a painted sun or moon gives its spot in the image (`uv`) and the azimuth to
  put it at (`az`, 0 = toward the house, 180 = over the yard); `_apply()` turns the sky by
  `env.sky_rotation` so the painted sun sits there and points the light from it. The
  `skysun_<i>` screenshot views look along the light: the painted sun should be dead centre.
- Panoramas (`models/skies/*.jpg|png`, 4096x2048) are VRAM-compressed without mipmaps (on the
  Quest a sky is always magnified, so mipmaps would only cost memory). Picking one loads it with
  `ResourceLoader.load_threaded_request` and keeps the old sky up meanwhile; only the current
  one stays in memory (about 8 MB). `set_sky(i, true)` loads at once (tests, screenshots).
- The panel is a lectern in the first arch right of the back door, between the columns
  (anchor `sky_panel`). A second one is set into a niche in the upstairs hallway's east end
  wall, by the arch onto the balcony (`add_wall_panel`, anchor `sky_panel_upstairs`,
  VIS_UPPER; the niche is cut in `upstairs._hall`). Both are built by `_board` and mark the
  same sky; `_buttons` holds all their buttons, the patio's nine first. Each costs 4 draw calls: the
  nine thumbnails are one mesh over one image (`models/skies/thumbs.jpg`, names baked in by
  `tests/_skythumbs.gd`), the Button3Ds are invisible hit areas, and two frames behind mark
  the current sky and the hovered one.
- The ambient light is global, so the night skies (ambient 0.3 instead of 0.45) make the
  indoors a little darker too.

### Debug page and performance monitor (debug.gd, perf_overlay.gd, history item 29)
- **Local only**: nothing on the page is sent to friends. The switches and the monitor are saved
  in `settings.cfg` (section `[debug]`), all on (monitor off) at first; the refresh rate and
  render scale aren't saved, so one that misbehaves is gone after a restart. `--shots` ignores
  the saved switches; `--bench` keeps them (the startup log lists any that are off).
- **The page**, top down: Refresh rate (72, 90, 120 Hz), Render scale (100, 85, 70%), then a
  grid of 4 cm toggles: Perf monitor first, then the switches (lit = on). The info line at the
  bottom says what's off and how many visuals and lights that hides.
- **Refresh rate**: `debug.set_refresh_rate(hz)` sets `OpenXRInterface.display_refresh_rate`
  and `Engine.physics_ticks_per_second` to match (as `main._on_session_begun` does with 90 at
  the start), if the headset offers it (`available_rates()`; a button it doesn't offer is
  greyed out, all of them on the desktop). The Quest 3 offers 72, 80, 90 and 120. 120 Hz is
  8.3 ms a frame against 90's 11.1; 72 is 13.9. `vrstats.ps1`'s FPS column shows the target.
  `reset()` goes back to 90. Not yet tried on the headset.
- **The switches** (`Debug.SWITCHES`), each with what it hides:
  - Fires: every fire's flames, core, embers, spark bursts, rising sparks, ground glow and
    flickering light (the pit, the fireplace), the tiki torches' flames, burning marshmallows.
    The logs and coals stay. Group `dbg_fire`.
  - Smoke, steam: the fires' smoke, the hot tub's steam, the hookah's wisp and every puff
    breathed out, the secret door's smoke. Group `dbg_smoke`.
  - Lamps, lights: every OmniLight3D (lamps, chandelier, fires, pool, tub, bar, jukebox,
    gallery...), not the sun.
  - String lights: the patio's bulbs, sockets and glows (MultiMeshes) and their two lights
    (`mansion.string_lights`); the wires stay.
  - Glow halos: every additive glow sphere (`Kit.halo_mat`, marked with meta `halo`): the
    string lights', the chandelier's, the door lamps', the torches'.
  - Multiplayer (key `guests`): the three hot tub guests, hidden and not posed, on this headset only
    (`hot_tub.set_debug_hidden`; `guests_on` stays shared).
  - Bartenders: both bartenders' models (`Bartender.visual()`); they still serve.
  - Tub refraction: the see-through water even on the deck (`hot_tub.no_refract`), so no
    screen read.
  - Pool water: the water plane, the floats and the underwater light (`mansion.pool_nodes`).
  - Splashes: the pool's splash spray (`pool.gd`). Not hidden but never made: with it off a
    splash makes no particles (it's still heard). Local, like the rest.
  - Live art: every optical-illusion painting shows its baked still (`mansion.art_still`).
  - Facade, cellar (key `facade`; it was "Facade detail"): the facade's carving
    (`mansion.facade_detail`: the merged meshes in `Facade.marble` and `Facade.accent` outside
    the back wall, and the balusters' MultiMesh), about 82k triangles and 5 draw calls, the most
    of anything outside. The flat stone skin with its arches, the doorway and the lettering stay.
    The balcony's floor and railing are part of the marble, so they go too (the chairs float;
    the floor still holds you). It also hides the secret room's books and bottles
    (`mansion.cellar_detail`, about 90k triangles in 2 draw calls; history item 38).
  - MSAA: not on/off but a level the button steps through, OFF, 2x, 4x, 8x
    (`Debug.MSAA_LEVELS`, the viewport's `msaa_3d`; `debug.set_msaa`, `cycle_msaa`). Saved as
    `msaa_choice`, only when it isn't the project's (the older `msaa_level` was saved every time
    and is ignored); on (`set_switch("msaa", true)`) and `reset()` mean the project's 2x
    (4x before history item 34). Godot
    drops a level the GPU can't do to the highest it can. In the owner's testing (dynamic
    resolution off) MSAA, the lamps and the hot tub guests were the three things that cost
    frames; everything else was minor.
  - Room culling: `room_cull.enabled`.
- **How things are hidden**: not with `layers` (room_cull.gd owns them) nor `visible` (the game
  shows and hides things itself, e.g. the tub light). A hidden visual gets
  `visibility_range_begin = 1e9`, so the renderer culls it before drawing (and culled GPU
  particles aren't simulated); a hidden light gets a distance fade that ends at 1 mm, so it's
  culled and lights nothing. Each node remembers which switches hide it (meta `dbg_off`) and
  its own values (`dbg_vrb`, `dbg_fade`), so overlapping switches (String lights and Glow halos)
  undo cleanly. Particles and lights made later (a puff, a marshmallow flame) are caught on
  `node_added`. A new costly thing: put it in a group or a list the switch reads.
- **The monitor**: a child of the camera, 0.8 m out, lower left, tilted to the eyes. One quad
  (its texture is the panel and the graph, drawn into an `Image` 4 times a second) and one
  label: 2 draw calls, no screen reads, a small alpha-blended area. It counts frames itself over
  each 0.25 s, so the fps is current (Engine.get_frames_per_second() only updates once a
  second). CPU and GPU ms come from `viewport_set_measure_render_time`, on only while the
  monitor is. The resolution line is `XRServer.primary_interface.get_render_target_size()`
  (per eye: OpenXR's recommended size times its render target multiplier) x the viewport's
  `scaling_3d_scale` = what the 3D is drawn at. Neither changes by itself: the target is fixed
  for the session and the scale only moves with the Debug page's Render scale (100, 85, 70%).
  Meta's dynamic resolution (on; section 4) draws into a varying part of that target, which
  scripts can't read: the label says "dynres on/off" and `vrstats.ps1` shows its scale. Not
  yet checked on the headset which values the Quest reports.

### Tune page: live sliders for any number (tune.gd, slider3d.gd, history item 30)
- To tune something on the headset without rebuilding each time, offer it up from its script:
  `main.tune.add("Section", "Label", obj, "PROP", lo, hi, step)`. `obj.PROP` must be a float
  `var` (not a const); the code's value at that moment is its default. The menu's Tune tab
  shows a row per entry, in the order added (buttons first, except rows added with `top`,
  which come before everything; `add_choice` offers a pick from names; history item 39): its
  name, - (a step), a slider over lo..hi, +
  (a step), its value (gold once moved) and Reset (back to the code's value). Six rows show at
  a time; with more, the column on the right scrolls them (^, a scrollbar to drag: a
  `Slider3D` stood on its end, v), and rows scrolled out are hidden (so not pressable). The
  bottom line lists every value that's moved (`PROP value`), and each change is printed
  (`Tune: Section / Label (PROP) = 0.365 (code: 0.350)`; `adb logcat -s godot`). The Quest's log
  drops old lines within minutes, so `tune.gd` also keeps every value changed so far in
  `user://tune.txt`: `adb shell run-as com.homebrew.hangoutmansion cat files/tune.txt` reads it
  (the APK is a debug export, so `run-as` works).
- **Moving the menu**: the plain bar under it (`menu.gd`'s `Grip`, a grabbable) takes
  the menu along with your hand while you hold it (grip, or a fist with a bare hand), kept
  upright, and leaves it where you let go: say beside a guest, to watch her while you tune.
  Or point the laser at the bar (its `GripHit`, a 32 x 5 cm target on `LAYER_UI`, off while
  the menu's shut) and hold the trigger or pinch: `hand.gd` keeps it as `_carry` and each tick
  hands the bar the point the same distance along the laser (`laser_move`); the bar keeps the
  spot it was taken by there, turns the menu's middle to face your eyes, upright, and eases
  after it at 18/s, until you let go (history item 36). The bar lights up while the laser is on
  it or it's held. A hand grabbing it takes over from a laser.
  Opening the menu again puts it back in front of you.
- **Not saved**: a restart goes back to the code's values. The owner reads the values off the
  page (or the log) and they go into the code; then take the `tune.add` lines out again, or
  leave them while it's still being tuned.
- **Sliders** (`Slider3D`, on `LAYER_UI` like `Button3D`): point at one and hold the trigger
  (or pinch); while it's held `hand.gd` keeps it as `_slider` and moves it to where the laser
  meets its plane (`drag_to`), even off its ends, until you let go. A press anywhere on the
  track jumps there.
- **Big panels** (`tune_panel.gd`, history item 41): `tune.use_panel(obj, "Name")` before
  obj's `tune.add` calls sends its rows to a panel of their own instead of the page: three
  columns, each section's name over its rows (never left at a column's foot), the columns as
  long as it takes to show every row at once (25 at least, 40 at most: `_fit_shown`; the panel
  grows taller, not wider, which would leave your view), scrolled a column at a time only past that, moved by its bar, shut with X. `main.toggle_tune_panel("Name", title)` opens or shuts it (made the first time;
  a page button calls it). Open, the guest's costs about 420 draw calls (each label and button
  is one; the menu's Tune page about 320); shut, nothing.
- On it now: "Her controls" (opens the secret room guest's panel: "Guest pose", "Guest
  face", "Guest animation") and "Guest outfit" (history items 38-41). An action can pass arguments and name its button
  (`tune.add_action(..., args, button)`); `hold_fidget` is kept for holding a fidget still while
  it's tuned. Set with it so far: the hot tub guests' fidget timings (`TEAL_TIMES`,
  `EDGE_TIMES`, `BATHER_TIMES`) and the swim-up bartender's resting pose (`hot_tub.gd`
  `bar_config`; history item 30), and before those (history
  item 30): the teal guest's
  eyelids, arms, lean, legs, smile (`SMILE_W` 0.25), lips (`MOUTH_OPEN` 0: the head shapes in
  `MOUTH`, 118/119 upper lip up, 120/121 lower lip down, 123 the upper lip's middle, 127 the
  jaw, are held at 0, so her lips stay together; found by where each shape moves her face, as
  the shapes have no names) and suit (`SUIT`, `TUBE_HEM_UP`); the red bather's legs (`LEGS`)
  and bikini (now yellow: `BIKINI`, and the cut's consts in `BIKINI_SHADER`); the edge guest's
  legs and arms (set in her `setup`: `SHOULDER_LIFT`, `SHOULDER_FWD`, `ELBOW_OUT`/`ELBOW_BACK`
  the arm's pole, `LEFT_/RIGHT_HAND_ALONG`, `HAND_OUT`, `HAND_TURN`, `_thigh_top`; the bather,
  who shares her hand code, keeps the declared defaults) and the shadow over her eyes
  (`EYE_SHADE` 0.05: her `Eye_Shadows` overlay came near white at 12%, which clouded her irises;
  it's black now). Every guest's legs read the leg settings declared in `hot_tub_guest.gd`
  (`LEFT_HIP` and the rest); `_tune_legs(section, ...)` puts all ten on the page again. On a
  bench (`_legs_on_bench`) the knee is its bend from straight; on the edge it's the shin's
  swing forward from hanging straight down.

---

## 6. History (what was done, in order)

1. **Initial build (2026-11-22)**. The owner asked for "a hang out mansion for my friends and I
   where we can go to different rooms and play different games or activities or just hang out
   areas... for two players in different places".
   - They picked "mixed reality", but a walkable mansion has to be fully virtual, so a "My room"
     passthrough toggle was added instead. It hides the `structure` nodes and keeps the
     furniture and games.
   - The original build had all the rooms, air hockey, Connect Four, basketball, the jukebox,
     voice chat, the menu and the relay. The relay was deployed to Cloudflare and the APK
     installed on the Quest 3.
2. **Grey screen on the headset**. The headset showed one flat grey-brown colour while the
   desktop render was fine.
   - Cause: `rendering/anti_aliasing/quality/msaa_3d` (MSAA) together with
     `xr/openxr/foveation_level=2`.
   - Fix: removed MSAA and set foveation to 1.
   - Diagnosed with headset screenshots (`screenshot.ps1`) and the Stats log line.
   - Also fixed the eye-height check: its threshold dropped from 0.6 to 0.25 m, because Local
     Floor works on this Quest.
3. **Detail pass (owner feedback from inside the headset)**. Their requests: more definition
   (not plain rectangles), a realistic and interactive fire, realistic human hands with left and
   right the correct way round, real wires for the floating patio lights and bulbs that look
   lit, backyard accessories (speaker with music, BBQ with meat, "things you'd find in a
   backyard"), and the rename to **Sam and Dean Worldwide**. They also asked to be able to
   throw the cake. What was built:
   - Kit gained rounded boxes, tubes, catenaries, MultiMesh, procedural textures, `tmat` and
     halos.
   - `fire.gd` was rewritten.
   - New `hand_model.gd`, with finger curls synced over the network.
   - New `props.gd` (cake, drinks, BBQ meat, logs, marshmallows, cornhole).
   - The mansion was rewritten with textures, trim and nicer furniture, plus the recessed
     fireplace, sunken pool, string lights, backyard and lawn.
   - The jukebox got outdoor speakers.
   - The test grew from 28 to 42 checks, all passing.
   - It first ran at 73 fps on the headset (488 draw calls). Static-mesh merging restored
     90 fps (56–124 draw calls).
   - The code was pushed to GitHub at https://github.com/deaner117/Funbar (branch `main`).
4. **Second feedback round (2026-11-22/23, branch `claude-updates-nov22-2026`)**. The owner
   asked for a gym scoreboard they can run themselves and a gravity panel, unique
   optical-illusion art, a detailed jukebox with real (licensed) music, lounge chairs that can
   be pulled out, more realistic Connect Four, "the dopest arcade" (at minimum real pinball and
   a Pac-Man-style game, plus skee-ball, a basketball shooter, a shooting gallery and racing), a
   physically attractive female bartender serving behind the bar, and more definition in the
   furniture, decor and lounge fire everywhere. What was built:
   - Gym scoreboard and gravity panel, `illusions.gd` art, the bubble jukebox with CC-BY music
     (CREDITS.md), movable chairs (`furniture.gd`), and a new Connect Four.
   - The game room became an arcade hall with original games (no copyrighted names, characters
     or mazes): `skeeball.gd`, `hoops.gd`, `gallery.gd`, `pinball.gd`, `maze.gd`, `racer.gd`,
     sharing `arcade_kit.gd` (cabinet builder, CRT screen shader, batched 2D drawing, sounds).
     Cabinet games set `main.controls_captured` so the sticks drive the game instead of walking.
   - `bartender.gd`: a rigged Rocketbox model (the only imported asset) posed in code. She
     breathes, looks at people, wipes the bar, greets people, and serves cocktail props.
   - Furniture pass: Chesterfield sofas and wingback armchairs, chandelier crystals, a marble
     fireplace with andirons, tools and a log basket, and decor on the lounge coffee table.
   - The test grew to 58 checks, all passing. Desktop draw calls: about 800 in the arcade view,
     about 510 in the hall. **Not yet checked on the headset** (it was offline).
5. **Headset check and hot tub (2026-12-02/03, branch `feature/hot-tub`)**.
   - The round-two build ran on the Quest 3 with no script errors. The owner walked every
     room and found it "smooth enough". Measured: about 70 fps (445–477 draw calls) looking
     from the hall through the open doorway into the lounge, and 86–90 fps (77–94 draw calls)
     inside the hall. The battery died before the other rooms were logged.
   - `hot_tub.gd`: a round cedar hot tub sunk into a deck on the lawn (the lawn is cut out
     under the deck, now `Kit.cut_rects`). The owner wanted to walk in, like real water, at a depth
     where sitting on a real chair puts the water at their chest. So there's no wall: as your
     head crosses the rim, `floor_drop()` lowers the rig (an offset on `origin.position.y`,
     applied as a delta so eye-height nudges still work) by 0.62 m to the tub floor. The water
     is 0.92 m deep: chest-high seated on a chair, waist-high standing.
   - The water refracts: its shader reads `hint_screen_texture` with an offset from the wave
     normals, so the bench, floor and friends' bodies wobble under it. **Unverified on the
     Quest**: screen-texture reads cost a copy of the frame while the tub is in view, and if
     multiview doesn't support it the water could render wrong. If so, fall back to a
     see-through alpha shader like the pool's.
   - JETS (foam, bubbles, sound) and LIGHTS (off, aqua, violet, rainbow) are shared
     (`ht_set`/`ht_full`). `seat_transform(i)` gives 8 bench spots for NPCs: the owner plans to
     supply character models (.glb preferred) to sit in the tub.
   - Its static meshes merge to about a dozen draw calls (38 in the desktop view of it).
     The test grew to 62 checks, all passing. **Not yet checked on the headset.**
   - Found while doing it: looking toward the house from outdoors draws every room behind the
     back wall (956 draw calls from inside the tub facing north; the arcade alone is ~800).
     Nothing culls the interior. Occluders or hiding indoor rooms when you're outside would fix
     it, and may explain the 70 fps doorway reading.
   - The refracting water was then checked on the Quest: about 89 fps at the tub, so the
     screen-texture read is fine.
6. **Tub v3, anti-aliasing, glass railing, z-fighting (2026-12-03, same branch)**.
   - The tub got three **steps** down at the front (west) in an alcove with tubular handrails,
     and a flat **solid cedar lip** with a furniture-layer collider, so a can put down on it
     stays. `floor_drop()` follows the steps.
   - Then, at the owner's request, it was made smaller and **rounded**: the sides are arcs of
     radius 1.35 m about (0, `ZC`) (about 2.7 m across; later 1.755 m, see 14), with curved benches on both sides so
     people sitting face each other (`seat_transform()` gives 6 spots); the stair alcove and
     the straight back under the bar stayed. The curved walls, benches, tile band, lip, cedar
     facing and the deck around them are `Kit.add_prism()` shapes (a polygon extruded, smooth
     normals on arcs, trimesh collider), and the water is `Kit.flat_mesh()` of the same outline.
   - Then the entry got a **step up and a sill**: from the deck you step up onto a cedar block
     (`STEP_TOP`), then over the front wall at lip height (`LIP_TOP`), which holds the water in,
     then down five treads. `floor_drop()` can now go up as well as down. The two handrails are
     each one continuous bent tube (`Kit.smooth_tube_mesh()`, parallel-transport frames with
     rounded corners): up from a deck post, over the sill, down along the treads, to the floor.
   - **Swim-up bar** at the east end: a stone counter at chest height for someone standing in
     the tub, three stools under the water, and a sunken service pit behind it whose floor is
     level with the tub floor. `bartender.gd` became configurable (`setup(anchor, cfg)`:
     prefix, walk range, serve point, customer zone, drink homes, visual layers), and main
     creates a second one, `modules["bt2"]`, from `ht.bar_anchor()` / `ht.bar_config()`.
     The arcade bartender's numbers are unchanged.
   - **Anti-aliasing**: MSAA 4x now works on the Quest *with foveation off*
     (`openxr/foveation_level=0`, `foveation_dynamic=false`). MSAA plus any foveation level is
     what caused the grey screen in item 2. Measured 85–89 fps against 86–90 before. Also,
     `Kit.tex()` now builds mipmaps for the procedural pattern textures, which stops shimmer on
     tiles, planks and carpet at a distance.
   - **Patio railing**: glass panels between slim white posts with a handrail (one transparent
     material, four panels), replacing the balusters. The opening to the lawn widened from
     2.8 m to 4.4 m (`PATIO_GAP`), and the BBQ and cooler moved west out of the way.
   - **Z-fighting**: added `--zfight`, a checker in kit.gd that gathers every flat face of
     boxes, rounded boxes, cylinder caps and labels before merging, and lists pairs of different
     materials in the same plane (within 1.5 mm) that overlap and aren't buried in another solid.
     It found 240; the fixes brought that to about 65, all undersides or specks a few cm wide.
     The main causes: door casings flush with the wall ends (now 1 cm into the opening, each
     room casing its own half), the welcome board's panel flush with its frame, the hall rug's
     two layers, plant soil level with the pot rim, air hockey markings, jukebox record and
     title strip, skee-ball and hoops cabinet panels, arcade button bezels, the fireplace soot
     linings, the back-bar LED strips and the swim-up counter's ends.
   - The test grew to 65 checks (swim-up bar serving, the entry step, My room hiding the structure), all passing.
   - Fixed: switching to My room (passthrough) threw "previously freed" errors and could leave
     walls showing, because `Kit.merge_static()` freed merged meshes but left them in
     `mansion.structure`. It now drops them from the list.
7. **Lawn frame rate: room culling and cheaper tub water (2026-12-03, same branch)**.
   - The owner's headset log showed 56–66 fps on the lawn by the tub steps, facing the house
     (850–970 draw calls), against 90 facing away (about 100).
   - `room_cull.gd`: the windows are opaque, so you see into a room only through doorways, and
     every doorway opens onto the Grand Hall. At startup it sorts each mesh, label and particle
     system under the mansion and the game modules into a room (by where it is then), as one
     unit each, or one per game per room so a game shows or hides whole. Whenever your head moves
     8 cm it works out the wedge of angles you can see a room through: the hall's back doorway
     from outside, then the hall's doorway into the room for a side room, or your own room's
     doorway from another room. Units outside the wedge get `layers = 0`. Doorways count as
     25 cm wider each side and units as 40 cm bigger (a bartender as big as her walk), to stay
     on the safe side. Lights are never hidden (with no shadows they shine through walls, so
     hiding one changes the next room's look), nor grabbables, nor anything made after startup.
     About 0.25 ms per update on desktop.
   - Checked by rendering all 51 `--shots` views with and without culling (`--nocull`) and
     diffing them (`tests/_imgdiff.gd`). Only animation differs (water, fire, the gallery
     targets). Draw calls: lawn facing the house 955 → 490, sitting in the tub 913 → 352,
     patio 598 → 324, hall 509 → 354, arcade back wall 924 → 601.
   - On the Quest the lawn spot still ran at 68 fps with culling. Hiding one kind of thing at a
     time found the cause: the tub's refracting water. It reads the rendered screen
     (`hint_screen_texture`), which with MSAA cost about 20 fps whenever the tub was anywhere in
     view. Now the water is a see-through version of the same shader (`#ifdef REFRACT`, tuned
     to the same colour) unless your own head is over the tub (`HotTub.head_over_water()`).
   - `--bench` (and the headset trigger file, see section 4) measures fixed spots with culling
     on and off. On the Quest everything is now 89–90 fps, e.g. the lawn by the tub steps
     60 → 90, in the tub facing the house 80 → 90, lawn west 86 → 90.
   - The test grew to 69 checks (culling from the lawn, in the gym and switched off; which water
     each player sees), all passing.
8. **Hot tub guest, proof of concept (2026-12-03, branch `claude-updates-dec03-2026`)**.
   - The owner supplied two models. `models/hottub1/realistic_female.glb` (Sketchfab
     "Realistic Female" by Biviyt, CC-BY-SA 4.0) is 82k triangles and 97 MB with 46 textures:
     far too heavy for the Quest. It is unused and kept out of the APK (`export_presets.cfg`
     exclude filter). `models/hottub2/person_2500_BaseMesh.glb` is a plain 5k-triangle standing
     base mesh with no rig, UVs or materials. It is the one in use.
   - `hot_tub_npc.gd` makes everything else in code, as one skinned mesh and one draw call:
     a 17-bone skeleton placed by measuring the mesh, skin weights (nearest bone by distance
     over limb thickness, blended across joints), a hair shell copied from the scalp plus a
     bun, and one shader that paints skin, a halter bikini, the face (eyes with iris and
     catchlight, lashes, brows, lips, blush) and hair. It paints from each vertex's rest-pose
     position, which is carried in UV/UV2. She sits at `HotTub.seat_transform(GUEST_SEAT)`
     leaning back, breathes, and turns her head to the nearest person within 4.5 m. She is
     local only, with no network messages. Arms raised onto the rim folded the shoulders badly
     (plain linear skinning), so her arms rest on her thighs.
   - Screenshot views `tub_guest`, `tub_guest_face`, `tub_guest_wide`. The test has 70 checks
     (the guest is rigged and looks at the nearest person), all passing.
   - On the Quest, back to back: with her, the tub spots ran 89.5–90 fps with culling on;
     without her (`files/noguest`), 83–89. So she costs nothing measurable.
9. **The realistic hot tub guest (2026-12-03, branch `hottub-realistic-guest`)**.
   - `hot_tub_guest.gd` puts the 97 MB model (`models/hottub1`, CC-BY-SA, see CREDITS.md) on
     the back-right seat by the bar (`HotTub.GUEST2_SEAT`). It's a Character Creator rig: 102
     named bones (`CC_Base_L_Upperarm_053` etc., looked up without the prefix and number),
     26 meshes, 82k triangles as shipped, all textures already 1024 px.
   - Dressed for the tub in code. The crop tee, denim shorts, heels and tongue are freed, and
     the underwear is recoloured teal as bikini bottoms. A matching bikini top is painted onto
     the torso's skin (`TOP_SHADER`): the body mesh is copied with each vertex's rest position
     in CUSTOM0 (its unused facial blend shapes are dropped), and the shader draws a band, cups,
     a centre panel and straps from it, around the bust's front-most point found in the mesh.
     The cups shade as smooth ellipsoids so they read as a moulded shell. The hair, scalp,
     brows and lashes change from blended to alpha-scissor with alpha-to-coverage, and the
     hair's converted specular-glossiness shine is turned down. What's left is about 20 meshes
     and 58k triangles.
   - Posed like `bartender.gd` (her one animation clip is the rest pose and is freed). Her
     elbows are placed on the lip itself: `HotTub.lip_point()` gives points on a ring about the
     middle, and she searches it for the spot one upper arm's length from her shoulder (elbow on
     the lip, 1.47 m out), then one forearm's length on toward the inner edge (wrist), with the
     hand draped over that edge. The benches were raised 12 cm (`BENCH_Y`) so her shoulders come
     up to the lip and her upper arms clear its inner corner. Her thighs slope a little down
     the bench, her shins reach just above the floor (or hang if they can't), and her feet turn
     up until the toes clear it (`HotTub.floor_height()`). She sits 8 cm forward of the seat's
     origin so her back clears the wall and the lip's overhang.
   - Both guests look around casually (`gaze.gd`). Someone who comes near gets a look first.
     After that, every few seconds she picks the nearest people (40%), the other guest or the
     bartender, or a spot out in front, and holds it for 2–6 s. The realistic guest shares each
     turn between her neck, head and eyes.
   - On the headset the owner found she "looks good and runs well". If she ever gets heavy,
     the hair (about 28k triangles in four layers) and teeth (about 5k) are the first things to
     cut, then merging her meshes into fewer surfaces.
   - Screenshot views `tub_guest2`, `tub_guest2_face`, `tub_guest2_side`, `tub_guest2_wide`.
     The test checks that each guest looks at someone who comes near, that the realistic one
     wears no shirt or shorts, and that her elbows rest on the lip and her toes clear the floor.
10. **A guest on the lip, feet in the water (2026-12-03, branch `hottub-realistic-guest`)**.
   - `models/hottub3/sayuri_dans_2k.glb` is "Sayuri Dans" by Vasian-Digital3D (Sketchfab,
     CC-BY 4.0, see CREDITS.md): a Character Creator rig like hottub1's, but authored at 2.9
     units tall, facing +z, with `_scaleCompensation` bones between every bone and its parent
     (skipped when the bones are looked up). 13 meshes, 92k triangles, 2k textures; one dance
     clip (freed). She already wears a frilled bikini, under a lace wrap skirt and sandals.
   - `hot_tub_sitter.gd` extends `hot_tub_guest.gd` (posing helpers, gaze, `_process`). The
     model is turned round and scaled 0.56 (about 1.63 m). The skirt and sandals are freed
     (about 67k triangles left), and the hair, lashes, bikini, scrunchie and charm become
     alpha-scissor with alpha-to-coverage.
   - She sits on the lip at `HotTub.edge_transform(SITTER_A, SITTER_R)`, front right, clear of
     the stair rail, where there's no bench under her feet. Her hip joints are 8.5 cm above the
     lip's top, her thighs go out over the inner edge and her shins hang into the water,
     each swinging slowly. She leans forward a little with her hands on her thighs. The arms are
     placed by a two-bone reach (`_reach`) with the upper arm rolled so the elbow bends the way
     it does in the rest pose. Each hand is turned (sharing the turn with the forearm's two
     twist bones) and then bent back to lie palm down. Propping herself on the lip was tried
     first, but her arms (0.44 m shoulder to wrist) are too short for that pose.
   - Screenshot views `tub_sitter`, `tub_sitter_face`, `tub_sitter_side`, `tub_sitter_back`,
     `tub_sitter_wide`. The test (now 74 checks) checks that she isn't wearing the skirt or
     sandals, that she looks at someone who comes near, that her hips are on the lip, that her
     hands are on her thighs, and that her feet are in the water and clear of the bench.
   - On the headset (benchmark, back to back) she cost 16–20 fps while in view: in the tub
     facing the steps, 71 fps with the guests against 87–90 without. The cause found: every
     guest texture (hottub1, 3 and 4: 72 of them) had been imported lossless
     (`compress/mode=0`), i.e. uncompressed RGBA on the GPU, because Godot only switches a
     texture to VRAM compression when the *editor* sees it used in 3D, and these were only ever
     imported headless. They are now `compress/mode=2` (ETC2/ASTC on the Quest), and hottub3's
     2k textures are capped at 1024 px (`process/size_limit`). Not re-measured yet: the headset
     was showing a Guardian dialog. **When you add a model, set its textures' import to VRAM
     compressed** (edit the `.import` files or reimport in the editor).
11. **The bather replaces the first guest (2026-12-03, branch `hottub-realistic-guest`)**.
   - `models/hottub4/realistic_character_model_14_anims.glb`: "Beautiful Realistic Undressed
     Girls - 14 Anims" by Polygonal Studios (Sketchfab, CC-BY 4.0, see CREDITS.md). It holds 15
     copies of one character, each with its own Mixamo rig (66 bones) and animation. One copy
     (`Armature_133`) is kept and the rest are freed at load. Per copy: body 20k triangles with
     one 2048x1024 texture, hair-and-face cards 9k (alpha-tested now), scalp. No eye bones.
   - `hot_tub_bather.gd` extends `hot_tub_sitter.gd`. Her Mixamo bones are looked up under the
     Character Creator names the other guests pose by (`ALIASES`), so `_bench_legs`,
     `_arm_on_lip` (now functions in hot_tub_guest.gd), `_reach` and `_hand_on_thigh` all work
     on her. She's turned to face -z from the way her toes point (the copies stand rotated).
   - She comes undressed, so `BIKINI_SHADER` paints a bikini on her skin: a triangle top with an
     under-bust band and halter straps, plus full-coverage bottoms. Each vertex's rest position
     is skinned on the CPU at setup (the mesh's bind pose isn't its rest pose) into CUSTOM0, with
     w = 0 for arm and head vertices so they're never painted. Landmarks are found in the mesh:
     the bust's front-most points, the crease under it (where the front is back to the
     ribcage's depth), the crotch, and the hips' width. The cups take smoothed normals and the
     skin under the tips is pushed in 1 cm so it reads as a moulded cup.
   - She sits on the left bench (`GUEST_SEAT`, where `hot_tub_npc.gd` sat; that script and
     models/hottub2 have since been deleted, item 28), her left arm up along the lip and her right hand on her
     thigh under the water. The test (75 checks) checks one copy, the bikini, her look, her
     elbow on the lip, her hand on her thigh and her toes. Screenshot views `tub_guest`,
     `tub_guest_face`, `tub_guest_wide`.
12. **A Greek facade on the back of the house (2026-12-03, branch `hottub-realistic-guest`)**.
   - `facade.gd` replaces the brick back wall and its windows with a pale stone temple front,
     43 m wide and 12 m to the cornice, 15 m at the top of the pediment. There's still one
     storey behind it, but it reads as three: an arcade of blind arches, then arched niches with
     small balustrades, then square attic panels, with belt courses between them. Six fluted
     Ionic columns (custom shaft mesh with entasis, lathe bases, boxes and cylinders for the
     capitals) carry a forward-standing entablature with "SAM AND DEAN WORLDWIDE" on the frieze
     and a pediment with an "S & D" medallion. The wings have pilasters and a roof balustrade
     with urns. No glass and no lights.
   - How it's built: the old wall (`_wall_x` at z 7.06, with the doorway) stays and is now the
     dark stone at the back of every arch. A 32 cm skin (z 7.08 to 7.40) stands in front of it,
     made of prisms (`Kit.prism_mesh`, turned to lie in the wall's plane) whose outlines go round
     the arches, so the arches have real depth and soffits. Everything else is in front of the
     skin, set 2 cm into it. It all stays at z > 7.02, so room culling counts it as outdoors.
     Five materials (ashlar stone with a new `ashlar` texture, marble, recess, a blue-grey
     accent) merge to a few meshes, and all the balusters are one MultiMesh. Draw calls are
     about the same as the brick wall: lawn facing the house 490 → 495.
   - The doorway is unchanged. It's the middle arch, with a carved fan over the door and a
     balcony above. Moved to fit the columns: the door lamps (onto the piers), the speakers
     (x ±1.95), the string-light hooks (onto the four middle columns) and the two posts by the
     house, and the side railings now start at the corner columns' pedestals (z 8.45).
     Invisible colliders cover the skin and the pedestals.
   - Screenshot views: `facade`, `facade_corner`, `facade_door`, `facade_column`, and
     `facade_roof`. A view can now take a fifth value, its eye height.
13. **Lettering and court lines (2026-12-03)**.
   - The first real fonts, in `fonts/` (OFL, see CREDITS.md), loaded with `Kit.font(file,
     weight, spacing)`. It caches them and wraps them in a FontVariation for a variable font's
     weight and for letter spacing. Both are imported as MSDF with mipmaps (in their `.import`
     files), so a label stays sharp at any size. Cinzel (Roman inscription capitals, weight 700)
     is used on the facade's frieze and medallion. Hanalei Fill (bamboo Tiki letters, with a
     dark outline) is on the hot tub bar's sign, which now says "Tiki Tub". Every other label
     still uses Godot's default font.
   - The gym's dashed lines were crooked: each dash was a box turned the wrong way round the
     arc. They're now curved flat strips that follow the arcs (`_dashed_arc`, `_dashed_line`,
     `_flat_strips` in mansion.gd), evenly spaced with a dash at each end, as one mesh. The
     three-point line is now 6.4 m out (it nearly touched the free-throw circle), with straight
     corner runs to the baseline. Screenshot views `gym_court` and `tiki_sign`.
14. **A roomier tub, seat heights, and beers on the lip (2026-12-03)**.
   - The round part is 30% bigger: `R` 1.35 → 1.755 m, with `Z_BACK` (the straight back
     under the bar) scaled to match. The steps and the front stayed where they were, so the
     lowest treads now reach into the round part. The realistic guest's arm-on-lip radii are
     now relative to `R`, and at the bigger radius her right hand rests on the lip beside the
     bar counter instead of in it.
   - Each seat has its own bench height: `SEAT_RAISE` (metres above `BENCH_Y`, one per seat)
     and `seat_height(i)`. The bench is built in one stretch per seat. The bather's seat
     (`GUEST_SEAT` 2) is 10 cm up (later 7 cm), so her shoulder sits above the elbow she has on
     the lip. Before, it was hunched up to the lip.
   - The bather's hand on her thigh was sinking up to 6 cm into it. Her `_thigh_top` is now
     0.15 (the wrist 15 cm above the thigh bone), which leaves a gap of about 1 cm.
   - The two glasses on the lip are now **grabbable beers** (`"beer"` props from
     `HotTub.beer_homes()`, added in main.gd after `ht.setup`). Each is a clear pint glass with
     amber beer, a foam head and a few bubbles, and "Cheers" works with it as with a can.
   - The test now has 78 checks. They skin the guests' meshes on the CPU to make sure the
     bather's hand doesn't sink into her thigh and the realistic guest's hands are clear of the
     counter (`_verts`, `_into_thigh` in `_multi.gd`). They also pick up a beer.
   - The close-up screenshot views were moved out with the guests. New views:
     `tub_bather_arm`, `tub_bather_hand`, `tub_guest2_bar` and `tub_beer`.
15. **Swimwear, fidgets, an order button, and art drawn only where you are (2026-12-03)**.
   - The realistic guest (`hot_tub_guest.gd`) now wears a **tube top**: a mesh of its own,
     built at setup by `_tube_top()` from her body's rest pose. Rings from the crease under her
     bust to 6.5 cm above it each follow the torso's convex outline, so the fabric bridges her
     cleavage instead of dipping into it. Up and down, each side follows the outermost
     straight-line envelope, so the fabric runs straight from the bust's fullest point to each
     hem. The hems are rolled in a little. Every tube vertex is skinned like the nearest torso
     vertex (same Skin, same skeleton), so it moves with her. The skin under it is painted the
     suit colour, in case it pokes through. Her old painted top had straps that stopped dead
     at her shoulders and an edge that broke up at the armpits. One draw call, about 1.3k
     triangles.
   - The bather's painted bikini (`hot_tub_bather.gd`) is about half the fabric now: triangle
     cups, a string band, halter strings that go up the sides of her neck and round the back,
     and string bottoms with small front and back panels. Every piece is a signed distance in
     the shader, so they all share one edge and one trim and join without seams. The cups no
     longer get the shiny moulded-shell shading that made them look different from the
     straps. The neck and shoulder bones are no longer masked out, which is what cut the
     straps off at her neck. The cups are centred `CUP_OUT` (2 cm) outside the bust's
     front-most point, because her nipples sit further out than that. They are `CUP_SCALE`
     (1.2) wider than the first cut, and their outer edge bows out by `CUP_BULGE` (1 cm) to
     follow the side of the bust.
   - The bather's arm on the lip was pointing almost straight back (its direction was 0.99
     backward). `_arm_on_lip(s, elbow_in, clav_back)` now takes how far onto the lip the
     elbow rests and how far back the collarbone swings. For her they are 4 cm and 0 (the
     realistic guest keeps 12 cm and 0.22), so her upper arm goes out to the side, about 45°
     back. Her seat came down 3 cm (`SEAT_RAISE` 0.07), so she sits a little deeper. A fourth
     argument, `wrist_in`, puts her wrist 6 cm out over the water (-0.06), so her elbow bends
     more and her hand dangles clear of the tub's edge instead of sinking into it. The test
     checks that her hand has no vertices in the lip or wall.
   - The bather's hand on her thigh has its own `_hand_on_thigh` in hot_tub_bather.gd. The
     sitter's version turns the palm back and bends the wrist to lay the hand flat, but on this
     rig (palms toward the legs in the rest pose) that left the hand on its edge with the
     wrist cocked. Now `_orient()` turns the hand straight to its target frame: the wrist
     nearly in line with the forearm, the palm down on the thigh, and the fingers on toward the
     knee. `_curl_fingers()` curls each finger a little, more toward the little finger. New
     view: `tub_bather_hand_close`.
   - **Fidgets** (`_fidget()` in hot_tub_guest.gd): every 4 to 11 s, one of the bench guests
     lifts a forearm off the lip and over the water, swishes a hand off her thigh through the
     water (the bather), or kicks a foot out. Each lasts about 2 s and eases in and out. The
     guest on the lip has her own (item 27). `fidgets = false` holds a
     guest still (the test does this for the resting-pose checks). `start_fidget(kind, side)`
     starts one at once. Screenshot views: `tub_fidget_arm`, `_thigh`, `_kick` and `_kick2`.
   - The **tub bartender serves only on request**: `order_button` in her config puts an ORDER
     A DRINK button (`Button3D`) on a stand on the counter (`order_at`, in the bar's frame).
     Pressing it sends `bt2_o` to the host, who queues the order and serves it if you're at the
     bar ("Come on up to the bar" if you're not). The arcade bartender still serves anyone who
     comes up without a drink. Screenshot view: `swim_bar_order`.
   - **Optical-illusion art only where you are**: the procedural shader costs a lot per pixel,
     and the Grand Hall's six are in view through the patio door from the whole back yard.
     `mansion._bake_art()` renders each one once at startup into a 256 px-high texture
     (SubViewport, orthographic camera, unshaded). Each canvas shows that still picture unless
     you're in one of its `live_in` rooms (by default the room it faces into). The lounge's
     painting over the fireplace is also live from the Grand Hall. The canvases are left out of
     `merge_static` so their material can be switched. The screenshot log now prints "n/14
     artworks live", and there's a `hall_from_patio` view.
   - The test has 81 checks: no drink until you order, then one; and the fidgets move a foot
     and a hand.
16. **Guests on request, and Hot Tub in the travel menu (2026-12-03)**.
   - The three guests (bather, realistic guest, the one on the lip) are still built at
     startup, but they start **away**: hidden and with processing off, so they cost no draw
     calls or posing. A **GUESTS** button on the back of the bar's bottle shelf (on the deck
     behind the Tiki Tub bar, facing the lawn) brings them out or sends them away for
     everyone. It's hot_tub.gd's `guests_on`, sent with jets and lights in `ht_set` / `ht_full`
     (`"g"`), so late joiners get it too. `set_guests(on)` sets it locally. The screenshot
     views bring the guests out, except `tub_guests_off` and `tub_guests_button`.
   - **Travel > Hot Tub** in the menu (six rooms now; "Go to my friend" moved to its own row
     below) puts you on the deck at the foot of the steps, facing the tub (`travel_spot()`).
     Screenshot view: `menu_travel`.
   - The bather's hand on her thigh is eased: the fingers barely bend (`FINGER_CURL`), and her
     thumb lifts out from under them instead of tucking in.
   - The test has 85 checks: the guests are away at the start, come out for both players when
     Alice presses GUESTS, and Travel > Hot Tub puts her by the steps.
17. **A culling fix for the lawn by the hot tub (2026-12-04, branch `fix/lawn-culling`)**.
   - From the hot tub deck facing north-north-east (a camera at x 5.6, z 24.7, yaw -0.35), the
     lawn north of the deck went dark with room culling on (it was hidden; the dark was what's
     under it). The cause: one lawn strip (x 2 to 11.35), left by cutting the grass round the
     pool and the deck, runs from the yard at z 23.5 under the whole house to z -50. Culling
     sorted each visual into the room under the centre of its bounding box, and this strip's
     centre (z -13) is in the games room. So it was hidden whenever the games room was out of
     view.
   - `room_cull.gd` now only sorts a visual into a room if its footprint lies within the room's
     floor grown by `SPILL` (0.5 m). Anything reaching further is never hidden. Only two of the
     811 visuals do: that strip, and one merged hall mesh 43 m wide that also spans the lounge
     and gym. Desktop draw calls are unchanged at the lawn, patio, lounge and wide yard views,
     and up 2 at the tub deck (the lawn, now drawn). Not yet measured on the headset.
   - Every `--shots` view was rendered with and without `--nocull` and diffed. Only animation
     differs now (water, the tub's steam, fire, guests, speech text).
   - The test has 86 checks: from the tub deck, nothing that reaches outdoors is hidden. It
     fails on the old culling (737 hidden) and passes now.
18. **Speaker zones and the Music page (2026-12-04, branch `ambience-updates`)**.
   - The owner asked for small speakers on the lounge mantel, one by the hot tub, one by the
     cornhole boards and four in the games room ceiling, with volume in zones: Patio (the two
     existing stand speakers), Yard (the new stands), Games Room (the ceiling) and Lounge (the
     jukebox and the mantel speakers). Walking up to a speaker gives that zone's volume and
     mute, and a new **Music** tab in the menu picks songs and sets every zone from anywhere.
     See "Speaker zones" in section 5.
   - Where you can't reach a speaker, the controls go elsewhere: the ceiling speakers' are on a
     wall plate inside the games room door (in-ceiling speakers are wired to a wall control in
     real houses too); the mantel speakers' pop up over the mantel clock.
   - The jukebox's Vol - / Vol + became the Lounge zone's row. Before, volume was per headset;
     now each zone's level is shared, like the song.
   - New screenshot views: `menu_music`, `speakers_mantel`, `speaker_mantel_close`,
     `speakers_ceiling`, `games_volume`, `speaker_tub`, `speaker_cornhole` and `yard_wide`.
     No new coplanar faces (`--zfight`: 54 overlaps before and after).
   - The `speaker_tub` view (the camera on the tub deck) is where the culling bug of item 17
     showed up.
   - The test has 97 checks: speakers per zone, only speakers in earshot play, a zone's volume
     and mute reach Bob, the Music page's song and mute buttons, the full state carries the
     zones, and the mantel controls pop up at the fireplace.
   - After the first headset try: level 1 was still too loud, so a level now maps on a log
     curve, `DB_MAX + DB_CURVE * log10(level / 10)` (+6 dB at 10, -4 at 6, -17.5 at 3, -39
     at 1), keeping the old top. The "CORNHOLE (down the steps)" sign floating between the
     patio and the yard is gone. The hot tub's jets sign now sits in front of its post (the
     post poked through its face). The teal guest's tube top is narrower: its top edge 2 cm
     lower, its hem 5 cm higher (`TUBE_TOP_DOWN`, `TUBE_HEM_UP` in hot_tub_guest.gd). New
     views `tub_panel` and `tub_panel_side`. Her stretch of bench is 2 cm higher too
     (`SEAT_RAISE[1]` in hot_tub.gd).
19. **Sky choices (2026-12-04, branch `ambience-updates`)**.
   - The owner downloaded eight Sketchfab skyboxes (GLB) and asked for a panel on the patio to
     pick the sky. See "Sky" in section 5.
   - Seven are CC-BY 4.0 panoramas on a sphere or faceted ball. The image was taken out of
     each (the GLBs are kept in the git-ignored `models/skies/source/`), flipped right way up
     (glTF stores them upside down) and the 8192 px ones scaled to 4096 x 2048. Credits are in
     CREDITS.md.
   - The eighth, `night_stars.glb`, is Minecraft's star field extracted from the game, so it
     isn't used; Starry night is our own shader instead.
   - The panel first had a Button3D (box and label) per sky: 22 draw calls. It's 4 now (see
     section 5).
   - New screenshot views: `sky_panel`, `sky_panel_far`, `sky_<0..8>` (each sky over the
     yard) and `skysun_<0..8>` (looking along each sky's light). `--zfight` still finds 54.
   - The test has 104 checks: the sky starts as Sunset, a panel press loads a panorama for
     both players with its sun in place, quick re-picks end on the last one, starry night,
     the full state, and back to Sunset.

20. **Firewood that burns (2026-12-04, branch `ambience-updates`)**.
   - The owner asked for logs of varied sizes and shapes, some split rather than rounds, that
     stay on the fire and burn, make it bigger, don't roll off, char black over about ten
     minutes and then go, with no upper limit on the fire, and that go out when they fall out
     of the pit or fireplace. See "Firewood" in section 5.
   - New `firewood.gd`. The lounge's decorative log basket became an iron rack of real logs
     (anchor `woodpile_lounge`). The pit has `bed_radius` 0.68 (inside the stones); the
     fireplace has a `bed_box` (the firebox, back wall to opening).
   - New screenshot views: `woodpile_lounge`, `fire_pit_close`, `fire_pit_side` and
     `fireplace_close` (the close ones drop logs from the pool onto the fire at several burn
     stages first, `Props.demo_logs`). Each log is one draw call. `--zfight` still finds 54.
   - The test has 111 checks: a log stays on the pit and catches for both players, feeds the
     fire, the rack restocks, taken out it goes out and the fire dies back, and a long-burnt
     log is charred, ashen, then gone for both and back in the pool.
   - Second pass: the patio rack became a 1.7 m stacked woodpile, big wedges and slabs from
     30–40 cm rounds were added, the fire's own logs got collision (logs land on them), and
     the pit sends puffs of sparks into the sky (new view `fire_pit_sparks`). Two particle
     traps found on the way are in Gotchas.
21. **Tiki bar updates (2026-12-04, branch `tiki-bar-updates`)**.
   - The owner asked for a small pile of cardboard boxes behind the bar that hides the GUESTS
     button until someone moves them, a tiki torch either side of the bar, and steps from the
     lawn down into the bar pit.
   - **Boxes**: four grabbable `"box"` props (props.gd, `add_prop` in main.gd after the beers,
     homes from `hot_tub.box_homes()`), stacked against the back of the bottle shelf. Each is
     one draw call: a SurfaceTool box with vertex colours (random card shade, darker sides,
     a strip of packing tape over the top and down front and back) on one shared material.
     The material needs `vertex_color_is_srgb`, or the card comes out pale.
   - Hand lasers only hit `LAYER_UI`, so a box can't physically block the button. Instead,
     every 0.25 s `hot_tub._guests_covered()` looks for a box in the zone in front of the
     button (`|x| < 0.42`, within 0.4 m of the shelf's back, below DECK_Y + 0.75) and sets
     the button's `collision_layer` to 0 while one is there. The boxes are networked props, so
     every headset works this out the same way. `press()` ignores collision, so tests and the
     menu can still press it.
   - **Torches** (`_build_torch`, `TORCHES`): a bamboo pole with dark joints, a canister and a
     cup, then `Fire.small_flame` and a halo sphere for glow. The pole merges with the tub
     (bamboo is one new material; the dark parts reuse the skirt's), so the pair cost about
     five draw calls.
   - **Pit steps** (`_build_pit_steps`, `PIT_STEPS`, `PIT_STEPS_Z`): the pit's -x wall (toward
     the house) is gone. The pit floor and back wall now run to the deck's edge, the deck has
     a stairwell hole there, and three 15.5 cm treads (the lip's darker wood) go down from the
     lawn to the pit floor (the steel guard rails along the sides were taken out). Blockers stop
     you walking off the deck into the stairwell from the side, so the way in is from the lawn
     at the deck's -x edge. `floor_drop` blends from the lawn down the treads to `FLOOR_Y`
     inside the stairwell and the pit. The pit's floor, walls and treads are on
     `LAYER_FURNITURE`, so props land on them (players don't collide with that layer).
   - **Kegs**: two grabbable `"keg"` props (15 kg, so they shove boxes and cans aside), homes
     from `hot_tub.keg_homes()` (`KEGS`): one on the deck beside the boxes, one in the pit's
     +x corner between the back bar and the counter. The bartender's walk there now stops at
     x 0.45 (was 0.6) so she doesn't stand in it. A keg is one mesh shared by both (props.gd
     `_keg()`): a stainless half-barrel turned with `_lathe` (chimes, two rolling bands, the
     domed top) and a black coupler with its handle, in vertex colours on one metal material.
   - New screenshot views: `tiki_boxes`, `tiki_torches`, `tiki_steps`, `tiki_steps_down`,
     `tiki_pit`, `tiki_kegs` and `tiki_pit_keg`. `--zfight` still finds 54 (the treads and the
     riser under the lawn's edge are set a few mm apart for that).
   - The test has 115 checks: the boxes hide the button from both players, moved aside they
     uncover it, a keg dropped into the pit lands on its floor for both, and the floor goes
     down the steps a tread at a time to the pit floor.
22. **Black squares through walls on the Quest (2026-12-04, branch `tiki-bar-updates`)**.
   - The owner saw black squares on the headset where a light was hidden behind something:
     the sun behind the facade, the fires behind a wall or railing, the middle of the pool and
     the hot tub (their underwater lights). Desktop screenshots never showed them.
   - The cause is in Godot's mobile light code (`scene_forward_lights_inc.glsl`, 4.7.2): the
     default specular (Schlick-GGX) takes `H = normalize(V + L)` in half precision (`hvec3`,
     16-bit on the Quest's Adreno) for every light in range, even one behind the surface. Where
     the light is straight behind what you look at, V + L is nearly zero, its squared length
     underflows, the normalize gives NaN and NaN x 0 light is still NaN: a black patch on the
     surface in front of the light. Square because each component underflows on its own.
     There's no project setting for the precision.
   - Fix: `Kit.on_node_added` (connected first thing in `main._ready`) runs
     `Kit.safe_lighting` on every visual as it enters the tree, models and later spawns too.
     Built-in lit materials that only use plain features (colour or texture, plain or
     triplanar UVs, vertex colours, alpha, emission: nearly all of ours) have their renderer
     material pointed at `Kit._std_shader`, a copy of Godot's own StandardMaterial3D code for
     those features (same uniform names, so the material's properties still drive it) plus
     `SAFE_LIGHT`, via `RenderingServer.material_set_shader` after `get_rid()` (which brings
     Godot's shader up to date, so it isn't put back unless a feature changes later). The rest
     (the GLB models' parts with normal maps and such) get `specular_mode = SPECULAR_DISABLED`
     (mobile already forces Lambert diffuse, so no half-vector is left). Run with
     `SAFELIT_DEBUG=1` to see which materials use `_std_shader` (magenta). Our own lit shaders get `Kit.SAFE_LIGHT`
     appended: a `light()` with the same Lambert + GGX, which Godot runs in 32-bit, with the
     normalize guarded (the pool water keeps its glints, skin its sheen). Shaders using rim,
     backlight, clearcoat, anisotropy or SSS get `specular_disabled` instead; the hot tub
     water asks for it itself (its glints came out too bright through `light()`).
   - A first version turned specular off on every built-in material; the owner missed the
     metals' gleam, so `_std_shader` brought it back. Desktop shots now match the original
     look to within a few percent (on the desktop Godot used Burley diffuse; ours is Lambert,
     as Godot already used on the Quest).
   - Toggling a feature on a material after startup (emission, transparency, a texture) makes
     Godot put its own shader back. The avatar's talking glow used to toggle emission; it now
     keeps emission on and fades `emission_energy_multiplier` instead.
   - The test has 116 checks: none of Alice's ~1400 materials is left on the default specular.
23. **Hot tub water and kegs (2026-12-04, branch `tiki-bar-updates`)**.
   - The refracting water now comes on when your head is over the tub's deck
     (`head_on_deck`: `DECK` grown by 10 cm, the stairwell and the bar's pit included), not
     only over the water, so the switch happens as you step up rather than as you get in. That
     costs the refraction's frame time (see Performance) whenever you're on the deck.
   - The see-through water (off the deck) is retuned to look like the refracting kind: 40%
     of a dark teal over what's under it, instead of half of a bright cyan that turned dark
     things underneath milky. Compare with the `hot_tub_in`/`tub_stairs` views.
   - Kegs are grabbed anywhere on them: their `grab_distance` is the distance outside the
     keg's cylinder (their origin is at the bottom, so the old distance-from-origin test meant
     reaching for the base).
   - Godot runs on the PC need `--xr-mode off` (scratch `-s` scripts and
     `tests/_imgdiff.gd` too), or Windows shows an "OpenXR was requested but failed to start"
     alert. It was popping up during this work.
   - The test has 117 checks: a keg is grabbed at its rim and side but not from 30 cm away, and
     the water changes at the deck's edge.
   - The refraction's offset is halved (0.03 of the wave normal, was 0.06): things under the
     water were too wobbly.
   - The swim-up bartender has a soft warm fill light (energy 0.5) under the counter's lip on
     her side, so her face isn't lit only from above (and teal from the tub) at night. Lights cast no shadows,
     so it would shine through the counter onto the tub: it lights only a visual layer of its
     own, `Kit.VIS_BAR_FILL` (4), which only she is on (`bar_config`'s layers). New view
     `swim_bar_night` (any view ending in `_night` is shot under Starry night). The test has
     118 checks: the fill lights her and nothing else of the tub's.
   - The pool ladder's two rails were polylines (`Kit.tube_mesh`), which showed seams at every
     bend. Each is now one `Kit.smooth_tube_mesh` (12 sides, corners rounded at 0.19 m) going up
     from a flange on the coping, over in an arch and down into the water, like the hot tub's
     handrails. New view `pool_ladder`.
24. **Secret room (2026-12-04, branch `secret-room`)**. `secret_room.gd` (module `sr`) and
   `mansion._secret_room()`.
   - The room: 7 x 10 m, 3.6 m high, north of the lounge (x -21 to -14, z -17 to -7) and behind
     the games room's bar wall. Empty for now: green plaster over dark panelling, a plank
     floor, one pendant lamp. `mansion.rooms["Secret Room"]`.
   - The way in is the lounge's middle bookshelf, now `secret_room.gd`'s (mansion builds only
     the two outer ones). The lounge's north wall and the room's south wall both have an opening
     (`Mansion.SECRET_DOOR`: centre x, width 1.9, height 2.95; `_room` takes a door as a
     `Vector3` for a plain opening with no casing), lined with a wooden jamb 1 cm proud. The
     shelf's back panel is 6.7 cm thick, reaches 3 mm from the wall and 5 cm past the opening
     each side, so nothing shows while it's shut.
   - It's locked until someone finds the **two-tone book** (navy with a crimson band). It starts
     in one of six free spots on the three bookshelves (`Mansion.BOOK_SLOTS`: the books leave a
     gap at each), picked at random on each headset; a joiner gets the host's. All three
     bookshelves' shelves collide, so it (or anything) can be put on any of them. Someone takes it opens it with the **trigger** while holding
     it (it turns to face you, held under its spine; let go of, it closes), and types **69420**
     then OK on the keypad in a hollow in its pages (laser and trigger with the other hand). The
     book is a prop, kind `book` (props.gd: `builders`, `event_handlers` and `half_size` let a
     module draw a prop kind and handle its events; open/shut are prop events).
   - Unlocked (`sr_unlock`): a hiss over a thunk, smoke out of the east side and the top, and
     the shelf springs open 0.06 rad. Then it's grabbable anywhere (`Door` in group
     `grabbable`): its angle follows the hand round the hinge (front west corner), 0 to 1.8
     rad, streamed by the holder (`sr_a`, 20 Hz). Pushed shut and let go, it latches and locks
     again (`sr_lock`). Let go while it's turning, it swings on (`fling`: slowing by `FRICTION`
     and `DAMP`; off its stop at `MAX_OPEN` it bounces back at `BOUNCE` of its speed; swung
     shut, it latches), streamed by whoever let it go. Any prop standing on its shelves (ours
     to move) goes round with it: the colliders turn, but a resting body wouldn't follow.
   - **EXIT**: a red button on the room's side of the doorway, east of it (laser and trigger).
     Locked, it unlocks the shelf (hiss, smoke) and swings it to about 85 degrees
     (`EXIT_PUSH`), so someone shut in without the book can get out.
   - The shelf turns, so its wood is a copy of the lounge's with object-space (not world)
     triplanar mapping, merged into one mesh; colliders (furniture, and a blocker for the body)
     turn with it.
   - Lights: the room is on its own visual layer, `Kit.VIS_SECRET` (8), and its lamp lights only
     that; `_isolate_lights` takes the layer out of every other light's mask. So the lamp
     doesn't shine through onto the lounge or the bar, nor theirs in. (Hands, avatars and props
     in there are lit by the ambient light only.)
   - `room_cull.gd` now treats rooms as a tree: the secret room opens off the lounge, and the
     doorways between two rooms go up to the room they share and down again. A room can have a
     gate (`sr.is_open`); while it's shut nothing is seen through it, either way, and a gate
     changing triggers a refresh.
   - Views `secret_shelf`, `secret_shelf_side`, `secret_shelf_gap`, `secret_book_shelf`,
     `secret_book_open`, `secret_cracked`, `secret_cracked_side`, `secret_open`, `secret_room`,
     `secret_room_back`, `secret_exit` (`sr.demo()` / `demo_book()` pose them, with the book on the
     door's third shelf). The test has 137 checks: locked and hidden, the book starting in a
     free spot and standing on an outer shelf, opening for both, a wrong code, the code, the
     crack, pulling it open, walking in, a book put back on the open shelf going round with it,
     pushing it shut, EXIT, swinging on when let go, and bouncing off the stop.

25. **Stair tower, upper hallway, balcony and hookah (2026-12-04, branch `secret-room`)**. The
   owner asked for an enclosed spiral staircase at the back of the secret room, its entry in
   the facade's Greek style, up to a hallway over the lounge and the Grand Hall that leads to
   the arch and balcony over the patio door; the balcony deeper, with two lawn chairs and a
   hookah on the floor between them. From mockups they chose the tower behind the secret
   room's north wall, the balcony on stone brackets but 2.2 m deep (later 2.7 m), Adirondack chairs side by
   side looking out at the cornhole, and a hookah you can use. `upstairs.gd` (static builders,
   called from `mansion.build()`), `hookah.gd` (module `hk`), `facade.gd` (the balcony).
   - **Temple front**: a passage through the secret room's back wall (`Upstairs.ROOM_DOOR`,
     1.1 x 2.4 m) with marble jambs and casing, two fluted Ionic columns on plinths, an
     entablature and a pediment (VIS_SECRET, so the room's lamp lights it).
   - **Tower**: a stone drum (centre `TOWER`, radius `R_IN` 2.4 inside) with a doorway at the
     bottom (into the passage) and one over it at the top. 34 wedge treads (18.2 cm rise)
     round a newel, 668 degrees from `PHI0` (112 degrees, just past the bottom door) to `PHI1`
     (60 degrees, short of the top door), then a 100 degree landing past the top doorway with
     a brass rail along its open edge. The first 12 treads are solid to the floor;
     past them a blocker stops you walking under the flight. A helical brass handrail on
     brackets and two wall lamps. Treads are visuals only: `floor_at()` gives the height
     (`ramp(u)`, u the angle unwrapped from PHI0), a smooth slope through each tread's middle.
     (It went ramp, then stepped like the hot tub's steps at the owner's request, which felt
     jarring on the headset, so back to the ramp.) The tower was widened from 1.9 m inside,
     29 treads over 650 degrees (21.4 cm rise, a 27 degree walking slope) to the numbers above
     (about 21 degrees), its axis moved 0.5 m north so the doorways stay where they were.
   - **Hallway** (VIS_UPPER): an L, run south (`RUN_A`, over the lounge's east side, from the
     tower to z 4.6) and run east (`RUN_B`, along the Grand Hall's south side to x 1.6). Floor
     5 mm over the Grand Hall's ceiling, plank floor, red runner, skirting and crown, six wall
     lamps (VIS_UPPER only), four gilt pictures, two plants (in the corners at the run east's
     ends; the one by the arch was in the way), and the second sky panel in a niche in the
     east end wall (`SKY_NICHE`; the wall is five pieces round it). The south wall has the arch
     (`arch_wall`, half-width `ARCH_HW` 1.01, springing at 7.55) onto the balcony, and the
     facade's recess wall has the same arch cut into it (`mansion._patio`).
   - **Balcony** (`facade.gd`): the second floor's middle opening is opened through, the slab is
     4.4 x 2.7 m (`BALCONY_D`, at first 2.2) on two scrolled stone brackets reaching 2 m out, with balusters and rails; blockers for the
     rails and for the facade either side of the arch. Two Adirondack chairs at x +-0.8
     (`CHAIRS_X`, `CHAIRS_Z`) facing south, each turned 30 degrees (`CHAIRS_TURN`) in toward
     the other (60 between them), in teal-painted wood (world-space texture, so they merge). Every board is a
     `plank_mesh`: edges rounded right over and ends rounded off in its own plane like a
     ski's tip (the legs only a little); seat slats 8 mm apart, back slats a few mm apart at
     the seat fanning to about 2 cm at their half-round tops, which follow a curve. Seen from
     above the back follows an arc (`BACK_R`, 0.9 m): the outer slats come forward and turn
     in, and the cross rail behind them is bowed to match. The chairs and hookah sit 25 cm
     further out than at first, with the deeper balcony.
   - **Hookah** (`hk`, anchor `hookah` between the chairs): glass base with water, brass
     stem, clay bowl with glowing coals, and two hoses (`hoses`, each a `Hose`: its port on
     either side of the stem, its mouthpiece, a `Tip`, grabbable, hung front and back), so
     two can smoke at once. Holding one, its end within `LIPS` (9 cm) of your mouth (`MOUTH`,
     under and in front of the eyes) you draw: the coals glow up and the water bubbles (with
     sound), for everyone (`hk_d`). Taken away (past `AWAY`), you breathe out a cloud half a
     second later, its size `cloud_size(draw time)`: in step with the time, from the smallest
     at `MIN_DRAW` (0.2 s) or less to the biggest at `FULL_DRAW` (20 s) or more (more and
     bigger particles, a longer, faster breath, a louder, lower sound; `hk_p` carries the
     size). Whoever holds a hose streams its mouthpiece (`hk_t`, 15 Hz); `hk_g`/`hk_r` take
     and let go (lower slot wins a tie); every hose message has its index `i`, and `hk_full`
     lists each hose's holder. Pulled past `DROP_AT` from the pipe it slips out of your hand;
     let go, it goes back to its hook. Each hose is one `smooth_tube_mesh` (it was
     `tube_mesh`, separate segments that showed breaks at every bend) along a curve that
     leaves the port straight out and goes straight into the mouthpiece, sagging with its
     slack and easing onto the floor.
   - **Floors**: `main.floor_level` (section 5, "Player rig"). `mansion.room_at` says
     "Stair Tower" and "Upper Hall".
   - **Culling** (`room_cull.gd`): rooms have a level (0 ground, 1 upper, -1 the tower, 2
     outdoors). Your eye is upstairs above `UP_EYE` (5 m); a visual is upstairs if its middle
     is above `UP_THING`. From upstairs nothing on the ground floor is drawn, and from below
     nothing upstairs, except through the tower. The outdoors is now a pseudo-room too: drawn
     from everywhere downstairs as before, but from the hallway only through the arch, and not
     at all from the tower. The hallway is two rooms, `Upper Hall` (run south) and
     `Upper Hall East` (the corner and run east, `EAST_RECT`), with the corner as the doorway
     between them, so from the run south almost nothing is drawn (184 draw calls, from 474).
     From the patio the run east is seen through the arch. `mansion.build` merges the two runs
     apart too (its region function adds " East"): one mesh across both was sorted into the
     run south and vanished from the balcony's view through the arch.
   - **z-fighting**: back to 54 (the hallway's slabs stop 5 mm short of the walls' outer faces,
     the passage's jambs 5 mm short of the room's face, the pictures' colour fields 2 mm proud).
   - Views: `secret_temple`, `tower_bottom`, `tower_up`, `tower_mid`, `tower_top`,
     `upper_hall`, `upper_hall_corner`, `upper_arch`, `balcony`, `balcony_hookah`,
     `hookah_hoses`, `hookah_held`, `hookah_puff`, `balcony_from_patio`, `balcony_from_lawn`,
     `upper_sky_panel`. A view's position with y over 0.5 stands you on the floor at that
     height.
   - The test has 158 checks; new: walking through the temple doorway, round and up the spiral
     (the floor rising smoothly to 6.2 m, never more than 6 cm a step), the upstairs sky
     panel picking for both, into the hallway, its wall stopping you,
     nothing downstairs or outdoors drawn from there, along to the balcony, its rail stopping
     you, Bob seeing Alice up there, the hallway seen from the patio through the arch and not
     from the lounge, travelling to a friend on the balcony, the hookah (grab, follow, Alice and
     Bob on a hose each drawing at once, the longer draw's cloud the bigger, the cloud size's
     range, both returning, slipping out when pulled too far), and travelling back down to
     the ground.
26. **Hand tracking and a new hand (2026-12-04, branch `hand-tracking`)**. The owner wanted
    full play with bare hands and found the capsule hand "globby" and blocky. They offered a
    Sketchfab hand of their own; it was compared with the Godot XR Tools hands (renders of
    open, fist and pointing poses, front and back) and the XR Tools full-detail mesh won on
    looks, skeleton (the 26 OpenXR joints), licence (CC0, against CC-BY) and having both hands.
    Of four styles (low poly faceted, low poly smooth, full detail smooth, the realistic
    texture) the owner picked full detail, smooth, flat skin colour.
   - `hand_model.gd` rewritten round the skinned mesh (see "Hands" in section 5). Each hand is
     now 3 draw calls instead of about 25 capsules and spheres.
   - Hand tracking: OpenXR hand tracking and the hand interaction profile on, Meta hand
     tracking optional in the export. `hand.gd` drives the model from the tracked joints and
     turns gestures into the inputs everything already reads (pinch = trigger, closed hand =
     grip, pinch-drag = stick, left palm to the face + pinch = menu).
   - Friends see tracked fingers bone by bone (`fl`/`fr`), and controller curls as before.
   - The test has 171 checks; new: fake hand trackers for Alice's hands (their joint axes
     deliberately turned half a turn), her model following the tracked index tip and her palm
     facing the right way, Bob seeing her fingers and hand, pinch as trigger, fist as grip
     and not a pinch, grabbing at the palm, pinch-drag walking and turning, letting go
     stopping, the palm-up menu, and losing the hands going back to the controller pose. The
     walking check found the pinch point skewed by the player's own movement (joints were
     kept in world space): they're kept in the origin's space now.
   - On the headset the first try put bare hands upside down, turning inside out as the
     fingers moved: the hand was placed by the wrist joint's axes, assumed to be OpenXR's
     (+Y out of the back of the hand). It's placed by joint positions only now. The pinch
     and fist thresholds are still to be tuned on the headset.
27. **Livelier hot tub guests (2026-12-04, branch `hot-tub-life`)**. The owner asked to use
    more of the guest models' expressions and animation.
   - What the models have: the realistic guest (`models/hottub1`) has an 18 s clip, a
     Character Creator facial performance (brows, lids, cheeks, lips moving as she listens,
     with small head moves) on top of a standing body animation, and 152 face shapes. The
     guest on the lip (`hottub3`) has the same rig but no face shapes; her clip is a 2 s
     dance. The bather (`hottub4`) has no face shapes and only standing dances. So only the
     realistic guest's face could be taken from the model; the others got more movement in
     code.
   - **Her face plays the clip** (`_face_setup`, `_face_update` in hot_tub_guest.gd), looped,
     on the head and the meshes that move with it (lashes, brows, tearlines, eye shadows; not
     the body skin, which has the same shapes but isn't moved by them). The AnimationPlayer is
     still freed; the clip's tracks are read straight from the Animation. Only its face shapes
     are used: half of its head motion was tried on top of the gaze, and on the headset the
     owner saw it as a constant small wobble, so it's gone. Her eyes and where she looks are
     still gaze.gd's.
   - **Blinks and a smile on top**: a blink every 2 to 6 s (shapes 16/17, 0.22 s) and a soft
     smile (66/67 at 0.45) while she looks at a person. Each face mesh numbers its shapes
     differently; the twins of a head shape are found by matching the clip's keys for it on
     each mesh (`_blinks`, `_smiles`). Past about 0.6 the smile and several other shapes
     show a dark patch on her cheeks, so keep weights moderate. Her face holds still beyond
     6 m (`FACE_RANGE`).
   - **Lids down to her irises** (history item 30): her upper lids never sit above the tops
     of her irises, so she doesn't stare (see that item).
   - **More fidgets**: the guest on the lip now has her own: kicks a foot up out of the
     water (`splash`), tucks her hair behind an ear (`hair`), or stretches both arms up over
     her head (`stretch`, about 3.4 s). The bather's hand on her thigh goes up to her hair
     too. `_fid_w()` gives how far into a fidget a guest is; `_reach_up` and `_hand_free`
     in hot_tub_sitter.gd lift a hand off the thigh. New views: `tub_fidget_hair`,
     `tub_sitter_hair`, `tub_sitter_stretch`, `tub_sitter_splash`.
   - **Arms that jumped**: the owner saw the realistic guest's arms jump a little sideways
     every few seconds. `_on_lip` stepped round the lip in 0.005 rad steps (9 mm there) to
     place the elbow and wrist, and as her breathing moved her shoulder the pick flipped a
     step. It now refines between the steps (a ternary search), so they move smoothly (at
     most 0.2 mm a frame, from 9). The bather's arm on the lip had the same jump.
   - **Hands hanging off the lip** (`_drape_hand` in hot_tub_guest.gd): they were stiff and
     open, palm down across the lip and sunk into it (about 70 vertices each in it). Now
     the wrist is 3 cm out past the lip's edge (`wrist_in` -0.07) and the hand hangs the way
     a relaxed hand does (the owner's reference photos): palm down in line with the forearm,
     which puts the thumb on her body's side when the forearm points forward and toward the
     middle of the tub when the arm lies out along the lip (the forearm's twist bones share
     that turn), then bent down at the wrist (`DROOP`, 1 rad), the fingers curled loosely
     toward the palm (`DRAPE_CURL`, more toward the little finger). No hand vertex is in the
     lip or the wall. A first try turned the palm to the tub wall and hung the hand straight
     down: it came out with the palm sideways and the thumb at the wall, which the owner
     called flipped over. `_palm_normal` (Index1 to Pinky1 crossed with the hand's length)
     was checked against her fingernails, in the rest pose (curled fingers skew that check).
   - **A wave as she lifts her arm**: in the "lip" fidget her hand comes back up at the
     wrist (`WAVE_FLEX`), fingers straightening a little, as if starting to wave, then droops
     again as she sets the arm down.
   - The bather's hand on the lip uses the same drape, her palm from her rest pose (the one
     that lays her hand on her thigh, `_palm_normal` in hot_tub_bather.gd) and her fingers
     relaxed her own rig's way (`_relax_fingers`).
   - **The bather's thumbs** (`_place_thumb` in hot_tub_bather.gd): left to the rig (a small
     turn away from the palm), the one on the lip tucked in behind her fingers and the one on
     her thigh lay against her index finger. Each thumb bone is now aimed along the forearm's
     line, out to the index finger's side and a little toward the palm (`THUMB_DIR`), the
     outer joints bent slightly (`THUMB_BEND`). On the drooped hand on the lip that leaves the
     thumb out level with the forearm while the fingers hang down, which is what the owner
     asked for.
   - **The bather's hands, second pass**: the owner found her fingers curled like a claw (the
     rig's rest bends them about 40 and 30 degrees at the first two joints) and her wrist on
     the lip kinked sharply down. `_curl_fingers` now sets each finger joint's bend outright
     (`FINGER_BEND`, about 20, 25 and 10 degrees, like the teal guest's) instead of adding to the
     rest, and her lip hand droops less (`BATHER_DROOP` 0.5 rad, via the guest's `droop` var):
     the wrist bend went from 65 to 37 degrees. Her feet point 10 degrees more (`TOE_POINT`)
     after `_bench_legs`, so her ankles aren't flexed (toes still 11 cm off the floor).
   - **The teal guest's thumbs** turn in about 4 degrees toward the rest of the hand
     (`THUMB_IN`, in `_relax_fingers`).
   - **Seats**: both bench guests' hips and thighs sank about 5 cm into the bench (464 and 278
     vertices, up to 5 cm deep). Their stretch of bench is now built lower (`SEAT_SINK` in
     hot_tub.gd, 5.5 cm) while they sit where they did (`seat_height`): 0 vertices in it.
   - **App icon** (same branch): `art/make_icon.gd` draws it (a marble Greek arched doorway
     glowing inside, "S&D" in Cinzel, on a twilight sky) into `art/icon.png` and the two
     adaptive-icon layers. It's `config/icon` and the Android launcher icons (export_presets.cfg),
     which ends the build's missing-icon complaint. Rerun the script (not headless) after
     changing it.
   - The test has 175 checks; new: the lip guest's three fidgets and the bather's hair, the
     realistic guest's face moving, blinking (8 meshes) and smiling at someone, her hands
     hanging off the lip's edge (palms down, thumbs to her body, curled, clear of it) and
     coming up as she lifts one, and the bather's thumbs out on their own along the forearm. (The face check comes after the lip guest's: its 2 s of
     waiting otherwise let the lip guest's first look run out.)
   - On the headset her face costs nothing measurable (8 meshes re-blended every frame within
     6 m; the head has 4,354 vertices, the brows 980). Benchmark back to back with and
     without `noface` (a file that holds her face still): in the tub facing the house
     50.0 against 49.7–50.2 fps, facing the steps 62.7 against 63.2, on the lawn by the
     steps 60.1 against 60.8–61.2. The tub spots are well under 90 fps either way: that's
     the three guests, as before (item 10), and the first round of each run varies more.
28. **A smaller APK (2026-12-04)**. The export preset ships every imported file, used or not,
    so unused files went: `hot_tub_npc.gd` and `models/hottub2` (the first guest) and
    `models/hands/low-poly_hand_with_animation.glb` (never loaded). `models/strip_import.gd`, an
    import script named in the three guest models' .import files, drops at import what their
    scripts used to free after loading: the teal guest's T-shirt, shorts, heels and tongue, the lip
    guest's skirt, lace and sandals, and the bather's 14 spare copies (only `Armature_133` stays).
    The lip guest's and the bather's animations aren't imported (both are posed in code; the
    teal guest's clip is kept for her face). Godot still extracts those parts' 18 textures next
    to the models, so the exclude filter in export_presets.cfg lists them. If a guest should
    wear one of those again, take it out of `strip_import.gd` and its textures out of the
    filter. The APK went from 232.8 to 212.7 MB. Most of what's left of the teal guest (53 MB)
    is her blend shapes.
29. **Performance tools: a monitor and a Debug page (2026-12-07, branch
    `performance-optimization`)**. The owner wanted to watch the frame rate and resolution while
    walking round, and to turn costly things off one at a time from the menu to find what's
    expensive (the tub area runs at 50–60 fps with the guests out, items 10 and 27). See "Debug
    page and performance monitor" in section 5.
   - **Menu**: a sixth tab, Debug (the tabs are narrower, 13 cm). The Settings rows crowded the
     tab buttons (about 7 mm between them); all Settings and Debug rows now come from
     `menu._row_y()`, the first starting 2.5 cm under the tabs, 5.2 cm buttons 6.8 cm apart, so
     everything fits with the hint at the bottom. Nothing had to move off the Settings page.
   - **Debug page**: Perf monitor On/Off, Render scale 100/85/70%, and thirteen switches in a
     grid of 4 cm buttons (lit = on), with a line saying what's off and how many visuals and
     lights that hides (or, with everything on, what the page is for). Later added: Facade
     detail, MSAA's levels (OFF, 2x, 4x, 8x) in place of on/off, and a Refresh rate row (72,
     90, 120 Hz; the game had always asked for 90), with the Perf monitor's On/Off row folded
     into one toggle at the head of the grid to make room.
   - **What the desktop shows** (draw calls, everything but MSAA and culling off, against the
     same view with everything on): patio 333 → 275, hot tub deck 172 → 128, lounge fireplace
     73 → 69. The draw calls aren't the whole story (the flames and glows are overdraw, the
     guests are posing and skinning, MSAA and the refraction are fill), so the headset's
     numbers are what count. **Not yet measured on the headset.**
   - New screenshot views: `menu_settings`, `menu_debug`, `perf` (the monitor after 3 s), and
     `dbg_patio_off`, `dbg_tub_off`, `dbg_fireplace_off` (every switch but MSAA and culling
     off, from the `patio`, `hot_tub` and `fireplace` spots: compare them), and
     `facade_lawn` / `dbg_facade_off` (the house from the lawn, with and without Facade detail).
   - The test has 194 checks; new: Fires off from the menu hides all of Alice's fire parts and
     none of Bob's, and on brings them back; Lamps off fades every light but the sun; the fire
     lights stay off while Fires is off after Lamps is back on; String lights and Glow halos
     overlapping; Smoke off hides a hookah puff made afterwards; live art; the guests hidden for
     Alice while still out for Bob; bartenders, pool, refraction and MSAA off and back; the
     culling unchanged by it all; Bob's switches untouched; the monitor measuring and turning
     off.
   - **Meta's dynamic resolution** turned out to be on already (the Meta plugin's setting
     defaults to true), which the monitor can't see (section 4). Added `vrstats.ps1` (the
     runtime's `SF=` scale and stale frames from the VrApi log), "dynres on/off" on the monitor
     and the `Stats:` line, and `local.env` `DYNAMIC_RESOLUTION=off` for a build without it.
   - The owner's first headset results (dynamic resolution off): the lamps and lights, MSAA and
     the hot tub guests are what cost frames; the rest is minor. The guests stay (their switch
     is the way to drop them). MSAA became a level (OFF, 2x, 4x, 8x) and a Facade detail switch
     was added (the facade's carving, about 82k of the ~510k triangles drawn from the lawn).
   - With dynamic resolution on, the runtime had the GPU at its top level (5) while lowering
     the scale to 0.6-0.7: the clocks were already maxed. Godot can ask for faster clocks
     (`OpenXRInterface.set_cpu_level` / `set_gpu_level`, XR_EXT_performance_settings), but
     with the GPU at 5 there's no more to give; it might matter with dynamic resolution off.
30. **Jumping (2026-12-07, branch `jump`)**. The owner wanted A / X to jump, high enough to
    get up on the Game Room's bar and tables and the hot tub's bar, and over the balcony's
    railing to drop down to the patio. See "Jumping and falling" in section 5.
   - **Vertical motion moved into main**: `_vertical()` each tick replaces the plain
     `_set_floor(Upstairs.floor_at(...))`, and `floor_level` became your feet's height (the hot
     tub's drop included). The hot tub no longer moves the origin itself (its
     `_physics_process` and `_applied` are gone): main adds `floor_drop()` to the floor, so a
     jump into or out of the tub follows one smooth arc instead of the tub's step happening
     mid-air. The body still stands at the old height in the tub (`floor_level - _drop`), so
     the tub's blockers work as before.
   - **What you can stand on**: new `Kit.LAYER_STAND` (32), seen only by main's ray down. Tops
     on it: the Game Room's bar (1.11 m, `mansion._bar`), its three high tables (1.10 m discs,
     `_stand_disc`), the swim-up counter (`hot_tub._build_bar`, 0.48 m over the lawn, 1.1 m over
     the tub's floor) and the balcony's railing (its colliders are on STRUCTURE and STAND).
     Other furniture (sofas, the arcade cabinets, the air hockey table) is still walked through.
   - **The balcony**: its railing's colliders were 1.4 m high; now 0.84 m, the handrail's
     height (`Upstairs.RAIL_H`), so a jump clears them. `Upstairs.floor_at` used to give the
     top floor anywhere once you were up there; now only over the hallway or the balcony
     inside its railing (`over_upper`, `BALCONY_RECT`), so past the railing you fall the 6.2 m
     to the patio (about 1 s, at most 9 m/s; a jump over the railing is 1.6 s in the air, up and down). `travel_to_friend`'s wall check moved from
     1 m to 0.6 m over the floor so it still sees the lower railing.
   - **The swim-up counter**: the blocker under it was 2.5 m high, filling the space you'd
     stand in. Now it stops 0.4 m over the counter (the body of someone standing on it clears
     it, someone in the water doesn't), and a 4 cm one, 2.5 m high, runs along the pit side so
     nobody walks off the counter into the bartender's pit (people in the pit reach 4 cm less
     far over the counter).
   - **Ceilings**: the hallway's and the tower's ceilings got structure colliders so a jump
     up there stops with the eyes 15 cm under them (the hallway is 3 m high; the jump would
     have put your eyes at 2.95 m). Thrown props now bounce off them too.
   - New screenshot views: `jump_bar`, `jump_table`, `jump_tiki`, `jump_rail` (standing on
     each). A view's y now also stands you on a top at about that height.
   - The test has 214 checks (15 new): the jump's height and time the same at 72, 90 and 120 Hz;
     A jumps, Bob sees Alice go up, no second jump in the air, none while an arcade machine has
     the controls; a running jump onto the bar, walking along it, Bob seeing her up there,
     dropping off its front; onto a high table and off; from the water onto the tiki counter,
     not into the pit, back into the water; stopped by the balcony's railing, then over it and
     down to the patio in one smooth fall; stopping under the hallway's ceiling.
   - **Not yet tried on the headset**: how the jump and the 6 m fall feel (comfort), and
     whether 1.35 m is too floaty or too much. The constants are at the top of main.gd.
31. **More to jump on, and into the pool (2026-12-07, branch `jump`)**. The owner wanted to
    jump onto the cornhole boards, the patio table and loungers, the card table and the air
    hockey table, to jump into the pool and climb out by its ladder; a diving board with its
    own ladder is next. See "Jumping and falling" and "Getting in and out of the pool" in
    section 5.
   - **New tops** (`Kit.add_stand`, which `_stand_disc` now uses): the air hockey table (0.8 m,
     the whole table), the card table (0.75 m), the patio's umbrella table (0.76 m; standing on
     it your head is in the umbrella), each lounger's pad (0.42 m) and its 37° backrest, and
     each cornhole board (on the board node, so it slopes with it). A bare-hand jump gesture
     isn't wanted.
   - **Slopes**: the feet ray looked 5 cm up, so a quick step up the backrest (more than 5 cm
     rise in a tick) dropped you through it. It now also looks up by the tick's stride.
   - **The pool**: `Mansion.pool_floor`, `pool_blocker` and `main._pool_gate`, the ladder's
     ramp and the collider gap and notch for it, water slowing the fall, no jumping in the
     water, and `pool.gd` (module `pl`): a crown of white spray, drops and foam (GPU
     particles, made per splash and freed) and a synthesized splash. A splash is sent by the
     one who jumps in.
   - New screenshot views: `pool_in` (standing in the pool facing the ladder), `pool_splash`,
     `on_lounger`, `on_air_hockey`, `on_cornhole`.
   - The test has 231 checks (17 new): onto each new top, up the backrest and off, onto a
     cornhole board and up its slope; the pool's blocker stops a walk in, a jump takes you in
     and to its floor with the water slowing you, a splash Bob sees too, Bob seeing you
     standing in the water, no jumping out, the wall holding you, up the ladder and out in an
     even climb, the blocker back once you're out, and walking in down the ladder; the Debug
     page's Splashes off (no spray or particles for Alice, Bob still sees it) and back on.
   - **Debug switch "Splashes"**: off, `pool.gd` makes no spray at all (`spray_on()` reads
     `debug.on["splashes"]`; no particles are made, rather than hidden), but the splash is
     still heard. The Debug page's switches now fill a 5 x 3 grid.
   - **Not yet tried on the headset**: how the ramp up the ladder feels (it's a walk up a 45°
     slope, not a climb with your hands), the splash's look and sound, and the view with your
     eyes 0.3 m over the water.
32. **Diving tower and a deep end (2026-12-07, branch `diving-board`, made from `jump`)**. The
    owner asked for two heights, 6 ft and 20 ft, a ladder from the ground to the low one and
    another from it to the high one, climbed by hand, and a deep end you sink into and float
    up from. See "Deep end and swimming" and "Diving tower" in section 5.
   - `dive_tower.gd` (new): the tower, springboard, railings and the `Ladder` grabbables.
   - main.gd: climbing (`_climb`, `_climb_anchor`, `climb_grab`, `climb_release`,
     `_climb_move`), swimming (`_water_v`, `_float_feet`; `WATER_SINK` is gone).
   - mansion.gd: the deep end (`DEEP_FLOOR`, `DEEP_Z`, a sloped floor box, walls 3.8 m deep
     except the shallow north one), lane lines split, the underwater light moved deeper.
   - pool.gd: the underwater tint.
   - New screenshot views: `dive_tower`, `dive_ladder`, `dive_top`, `dive_board`, `pool_under`.
   - The test has 242 checks (11 new): letting go halfway down a ladder drops you, up the low
     ladder and onto its deck (Bob sees her there), back down, up both ladders to the
     platform, off it into the deep end (under, then floating with eyes 0.1 m over the water,
     Bob sees the splash), no jumping out of the water, swimming to the shallow end, and off the
     springboard.
   - **Not yet tried on the headset**: the climb (hand speed, `CLIMB_STEP`, the mantle at the
     top), comfort of the 6 m drop, the sink and float timing (about 4 s from the platform),
     and the underwater tint.
33. **The teal guest's lids (2026-12-07, branch `QOL-improvements-dec-7`)**. The owner found
    the hot tub guest in teal (`hot_tub_guest.gd`) unsettling when her eyes turned down: her
    lids stayed fully open, showing white over her irises. Her head aims at what she looks at
    from its pivot, below and behind her eyes, so up close her eyes end up turned down in
    her head, and the clip sometimes opens her lids wider too. The rule: her upper lids are
    always at least down to the tops of her irises (a touch over).
   - `_lid_setup` finds, per eye, the middle of the upper lid's edge (the head vertex nearest
     the eye that the blink moves most, within a tenth of the eye's radius of its middle;
     vertex 3483 on her left), how each shape the clip moves shifts it (read once from the
     head mesh's blend shapes, about 40 ms), and the eye's centre and radius.
   - Each frame `lid_floor` puts the edge where the clip's shapes have it, with her head as
     posed, and the top of the iris where her eye now points (`IRIS` rad from the eye's
     centre line), and gives the least blink weight that brings the edge `LID_OVER` (a share
     of the eye's radius) over it, at most `LID_MAX`. `_face_update` uses that or the clip's
     weight, whichever is more, with a blink on top. Looking up or ahead it usually does
     nothing. First set from close-ups (0.35, 0.02, 0.7); the owner then set them on the
     headset with the Tune page: **`IRIS` 0.28, `LID_OVER` 0.03, `LID_MAX` 0.7** (consts again,
     off the page).
   - New screenshot view `tub_guest2_eyes`: her face from half a metre, a little above her
     eyes, zoomed in (the other guests' fidgets held off). Before the rule it showed white
     over both irises.
   - **Tune page** (the owner's ask, to set these on the headset and reuse for later tuning):
     `tune.gd`, `slider3d.gd`, a seventh menu tab (the tabs narrowed to 11.2 cm), and slider
     drags in `hand.gd`; see "Tune page" in section 5. New screenshot view `menu_tune`.
   - Then (the owner's next ask) on the Tune page: the teal guest's shoulders, elbows and lean,
     to make her look more comfortable, and the red bather's hips and knees, each leg on its
     own; the page scrolls past six rows; and a grab bar under the menu to move it.
   - The test has 205 checks (6 new): with her eyes on a spot close in front and above them,
     both lids are over their irises, which the clip alone would leave 15% of the eye's
     radius above them; the Tune page lists the guests' numbers, + steps one, the slider's end
     gives its top and her elbow moves, Reset goes back; the bather's knee moves her foot;
     eleven rows scroll six at a time (v, and the scrollbar to its end); and the grab bar
     carries the menu upright.
   - Set on the headset and saved: the red bather's legs (`hot_tub_bather.gd`'s `LEGS`) and the
     teal guest's arms and lean (`ARM_SHRUG` 0.06, `ARM_BACK` 0.35, `ARM_ELBOW_IN` 0.1,
     `ARM_WRIST_IN` -0.055 as consts, `LEAN` 0.1). Then leg sliders for the other two guests (one
     shared leg code for all three), and `user://tune.txt`, since the Quest's log had dropped the
     values before they were read.
   - Then: the other two guests' legs set (read from `user://tune.txt` on the headset, which
     worked) and off the page, the teal guest's lean a const again. **Settings > Hand moving**
     (On/Off, saved as `comfort/hand_moving`; `main.hand_moving`): off, `hand.gd` starts no
     pinch-drag, so bare hands no longer move or turn you (the owner kept moving by accident
     after setting the controllers down); pinching buttons, the menu and grabbing still work.
     The mic's level bar moved up beside the voice chat buttons to make room. Later
     (2026-12-10) **Settings > Hand menu** beside it (On/Off, `comfort/hand_menu`,
     `main.hand_menu`): off, a bare hand can't open the menu (the left palm-up pinch is a plain
     pinch, and `hand.gd` drops the headset's own hand menu gesture, which arrives as
     `menu_button` while `hand_tracked`), so only a controller's menu button opens it; a hand can
     still shut it (`_hand_menu_ok`). The owner kept opening it and changing settings by
     accident. Settings' rows are 6 cm apart from right under the tabs (`SETTINGS_STEP`,
     `SETTINGS_UNDER`) to fit the seventh. Next on the Tune
     page: the teal guest's smile, lips and suit, the red bather's bikini, the edge guest's
     hands, and the edge guest's eyes made clear (her `Eye_Shadows` veil black instead of near
     white). New screenshot view `tub_sitter_eyes` (as `tub_guest2_eyes`, for the edge guest).
   - Then those set on the headset too (smile 0.25, lips kept together, a bluer teal, a yellow
     bikini, the edge guest's arms and eye shadow), and the Tune page empty again.
   - New fidgets: the edge guest leans well forward for 4.5 to 6.5 s (`hot_tub_sitter.gd`:
     `LEAN_HIP`, `LEAN_SPINE`, her hands sliding `LEAN_SLIDE` down her thighs); the teal guest
     crosses her arms in the water for 6 to 9 s (`_hug`: each arm from its rest pose by
     `_reach`, now in `hot_tub_guest.gd` with `_roll`, wrists to `HUG_TOP`/`HUG_UNDER`, hands
     round the other forearm, blended bone by bone from the pose on the lip; her `L_/R_Breast`
     bones pressed in and up by `HUG_SQUEEZE`, and the tube top, skinned to the nearest body
     vertices, follows). `FIDGET_LONG` holds the long fidgets' lengths. New screenshot views
     `tub_sitter_lean`, `tub_guest2_hug`, `tub_guest2_hug_side`.
   - The Tune test now checks the page's workings on its own probe numbers (what's on offer put
     aside), plus Hand moving and the two new fidgets. Three checks were loosened to accept the
     values set on the headset (the owner's call): the edge guest's kick need only lift her foot
     1.5 cm (her left shin swings back 24.5 degrees, so it lifts 2 to 6 cm, by where the swing
     is), her toes may come within 1 cm under the bench's top, and the teal guest's smile need
     only pass 0.2 (it's 0.25).
   - Then the new fidgets on the Tune page: **buttons** (`tune.add_action(section, label,
     target, method)`: a row with "Start / stop" before the numbers) that start a fidget and
     hold it at its fullest (`hold_fidget`, `_fid_hold`), pressed again let it finish; the edge
     guest's lean in degrees (`LEAN_HIP`, `LEAN_SPINE`, `LEAN_HEAD`, `LEAN_SLIDE`) and the teal
     guest's crossed arms (`_tune_hug`: shoulders, upper back, elbows, each wrist's spot, finger
     curl, each hand's roll, wrist bend, chest). 208 checks.
   - The first headset values for both saved as the defaults (the sliders stay), plus two more
     sliders: the teal guest's waist bend while her arms are crossed (`HUG_WAIST`) and the edge
     guest's height on the ledge (`SEAT_H`, was a const), and her own height while she leans
     (`LEAN_SEAT_H`: `_pose` eases from one to the other by the lean's weight). Then the last values saved as consts
     (the edge guest sits at 0.07 m, 0.05 m while leaning) and the sliders and buttons taken
     off. With them the fidget check fails (her wrists no longer cross, the lean's slide is
     about 0) and `_test_tune` stops at its fidget buttons (none left). The owner chose to drop
     that fidget check and the buttons' check.
   - Then fidget timing on the Tune page: a fidget now eases in, holds and eases out for set
     times (`FIDGET_TIME`, `FIDGET_TIME_SHORT`: the old random lengths' middles, now without
     the randomness), each guest's own on the page with a Play button; and the bartenders'
     resting pose sliders. `_test_tune` checks both instead (still 208 checks).
   - Then those values saved and the page cleared: each guest has her own timing table
     (`TEAL_TIMES` in hot_tub_guest.gd, `EDGE_TIMES`, `BATHER_TIMES`; her setup sets
     `_fid_times`), and each time a fidget starts each of its three phases is stretched or
     shortened by up to 30% (`FIDGET_VARY`). The swim-up bartender's pose is in `bar_config`
     (the indoor one keeps the defaults). `_test_tune`'s first two checks (the fidget and
     bartender sliders) went with them, and the "fidget more" check now holds each fidget
     (`hold_fidget`) and waits for its slowest possible ease-in (`_fid_in`) before measuring,
     as the random timing made a fixed wait flaky. 206 checks.
   - Eye colours: the teal guest's eyes are a soft hazel and the bather's a soft grey-blue,
     recoloured in their shaders (`IRIS_GLSL` in hot_tub_guest.gd: inside the iris's disc on
     the image, the colour takes the hue and saturation of `TEAL_EYES` / `BATHER_EYES`, the
     pattern's light and dark scaled to their brightness, darker at the rim). The teal guest's
     eyes and corneas use `IRIS_SHADER` (the corneas, opaque and a little larger, are what
     shows); the bather's eyeballs are painted on her body's image, so her body shader does it
     (the face and hair image has only the sockets). Set on the headset with the Tune page,
     then the page cleared. (First tried as recoloured copies of the images, made offline; the
     shader replaced them so the colours could be tuned live.)
   - (Screenshots: any hot tub view taken just before `menu_tune` leaves the menu low in its
     shot; on its own it's right. Not looked into.)
   - **Not yet tried on the headset**: the Hand moving switch, the new fidgets, dragging a slider and the grab
     bar with real hands (the test drives them directly).
34. **Code review and lossless optimizations (2026-12-08, branch `code-review-dec-8`)**. The
   owner asked for a top-to-bottom review, and for anything that makes the lights, the hot tub
   guests, the tub's refraction or MSAA cheaper without changing how things look or work.
   Measured with scratch scripts on the PC (light census, guest timings, screenshot diffs).
   - **Lights split indoor / outdoor** (`main._split_lights`): every light was on both the
     indoor and outdoor layers, so an indoor lamp lit the lawn and the facade through the walls
     wherever its range reached (for nothing: the walls hide it, and there are no shadows).
     Each light now keeps only its own side's layer. The lit area summed over every light fell
     from about 1.68M to 0.77M m², and meshes with more than 8 lights in reach from 49 to 12.
     The `--shots` views are unchanged, except a faint glow from the hall's chandelier that
     had reached the balcony through the wall.
   - **Hot tub guests' hands on the lip** (`hot_tub_guest._on_lip`): a brute-force search
     (0.005 rad steps, then refining) became an exact solve (the lip is a circle, so where a
     reach sphere meets it is one `acos`), falling back to the old search (`_on_lip_search`) in
     the rare case it has no single answer. The guests' scripts went from about 2.7 to 0.9 ms
     a frame on the PC, the poses the same.
   - **Buttons sleep**: all ~260 `Button3D`s ran `_process` every frame; now only while hovered
     or flashing after a press.
   - **Remote props** skip moving when already at their last received spot; **the jukebox's
     light** is hidden while it's silent (at zero energy the renderer may still count it
     against nearby meshes' 8-light limit).
   - Then four the owner OK'd though they could change the look a little:
     - **Matte lighting** (`Kit.SAFE_LIGHT_MATTE`, for built-in materials with roughness 0.7 or
       more and metallic 0.1 or less): from lamps, the diffuse plus a flat sheen (MATTE_SHEEN
       times Schlick's Fresnel for the view) in place of the GGX highlight; from the sun, the
       full GGX. Plain diffuse (tried first) left the dark ceilings and green walls visibly
       darker, and dropping the sun's specular darkened the lawn and paving. With the sheen at
       0.075 (0.05 to 0.3 tried) the indoor views match the old ones to under 1/255 on average.
       Also no risk of black squares: the sheen needs no half vector. (Considered: running the
       full GGX at half precision for these. Not needed once they don't run it for lamps.)
     - **Each room's own lamps** (`main._room_layers`, `_split_lights`): what stands in one
       ground-floor room is lit only by that room's lamps (plus anything on VIS_INDOOR: what
       spans rooms, moves, or is made later). Light-instance pairs 2231 to 1916, lamp light
       reaching other rooms' things 63,600 to 5,100 m², and meshes with more than 8 lamps in
       reach 12 to 0. That last fixed the bar: the games room's merged meshes had 13 in reach,
       the renderer dropped some, and the bar's own warm lamp was among them; it now shows.
       Otherwise the screenshots barely change (the chandelier no longer lights the far side
       of a wall).
     - **MSAA 2x** (was 4x; `project.godot`). The Debug page's level is now saved
       (`msaa_choice`) only when it isn't the project's, so a headset that never picked one
       follows the project (the old `msaa_level` was saved every time and is ignored).
     - **The teal guest's face** is set every other frame (`FACE_EVERY`), its timers still
       every frame.
   - The two untracked `.uid` files (`pool.gd.uid`, `dive_tower.gd.uid`) were never in any
     commit: Godot wrote them on the first project scan after the `jump` and `diving-board`
     branches had been committed, so they need committing once.
   - Docs and comments: main.gd's header (rooms, skies, every command-line flag), this file's
     check count, the imported art, the hand moving setting, avatar.gd's hands, a misplaced
     comment in hot_tub.gd.
35. **Scripts sorted into folders (2026-12-08, branch `reorganize-files`)**. The owner found all
   the scripts in one folder hard to look through. They moved (with their `.uid` files, by
   `git mv`, so `git log --follow` keeps their history) into `src/`, a folder per part of the
   game (section 2). Names unchanged. Every `preload` path, `main.tscn` and the tests were
   updated; assets, tests, the PowerShell scripts and the project files stay where they were.
   Checked by loading every script and rendering every `--shots` view against the shots from
   before the move. Other branches that add `preload` lines need the new paths when they are
   merged (the paused `detect-test`).
36. **The laser from the index finger, the menu on the laser, Range grab (2026-12-09, branch
   `claude/range-grab-7ec431`)**. Three hand changes the owner asked for:
   - **The laser came out of the wrist** with bare hands (Meta's aim pose for hands starts
     there), which looked strange. It now starts at the index knuckle and points along the
     finger, held through a pinch so the click doesn't move it, and smoothed (section 5,
     Hands, "The laser"). With a controller it starts at the hand mesh's index fingertip, along
     the controller's aim. Everything else (held things, the old fallback aim) still goes by
     the node's aim pose.
   - **The menu rides the laser**: point at its bar and hold the trigger or pinch (section 5,
     Tune page, "Moving the menu"). The bar has a laser target (`GripHit`) and lights up.
     The menu is the only window with a bar (the Tune page is one of its pages).
   - **Settings > Range grab** (On/Off, saved, off at first): the grip or a fist at nothing near
     picks up a free thing you aim at, up to 6 m off, and it flies to the hand along an
     ease-out; half a grip shows what you'd get (section 5, Grabbing). The grab itself is the
     ordinary `on_grab`, so ownership and messages are as before. The Settings rows were 5.8 cm
     apart (was 6.8) so seven fit; merged into `secret-room-guest` (2026-12-10) with its Hand menu
     row, nine rows fit as 4.2 cm buttons 4.7 cm apart (`SETTINGS_H`, `SETTINGS_STEP`). The big
     Tune panels (`tune_panel.gd`) ride the laser by their bar too.
   - Cost: a few vector sums per hand per tick for the laser; nothing for Range grab unless
     it's on and you're half gripping (a scan of the free things every 3 ticks, one ray,
     2 draw calls); the bar's `_process` sleeps unless lit or moving it.
   - `tests/_multi.gd` `_test_reach` (16 checks): the laser from the knuckle along the finger
     and held through a pinch that bends it, carrying the menu by its bar (follows, faces you,
     upright, stays when let go), Range grab off by default, aiming, the flight, owning it and
     Bob seeing it held, letting go. Checked solo (15 of them, all but Bob's); the two-player
     run itself not yet.
   - **Not yet tried on the headset**: how the finger laser feels (the hold threshold, the
     smoothing), whether a pinch on the 2.4 cm bar is easy to hit, the controller laser's
     start on the fingertip, Range grab's cone and flight time, and the half-grip hint with
     a controller's grip and a half-closed bare hand.
   - **The controller laser moved with a click** (owner, 2026-12-10): it started at the hand
     mesh's index fingertip, which the trigger curls round it (10.7 cm), so pulling the trigger
     slid the laser off small buttons. It now starts where that tip is with the finger up
     (`_tip_at`, kept in the hand's frame while `hand_model.index_curl()` is under `TIP_UP`).
     `_test_reach` checks it.
37. **A guest in the secret room (2026-12-08, branch `secret-room-guest`)**. The owner added a
   Character Creator model, `models/npcobserver/character_model_1k.glb` (Sketchfab, CC-BY 4.0,
   see CREDITS.md), and asked for her in the secret room only, there only once it's opened and
   gone again once you're out of sight of its door. They mean to animate her beyond her own
   clip, so she keeps every bone, part and working blend shape. `secret_guest.gd`, made by
   `secret_room.gd` at `GUEST_POS`, in the west half facing the doorway.
   - **What the model has**: 21 skinned meshes (about 55,000 triangles; teeth and tongue
     included), a 102-bone rig, 1k textures, 148 facial blend shapes on most meshes and one
     22.5 s clip (1,569 tracks): a standing routine of weight shifts, a turn side-on with a look
     back over the shoulder, arms out and a stretch overhead, wandering up to about 25 cm. None
     of the clip's blend shape tracks moves (the face holds still, every shape at 0.06 or less),
     her mouth stays shut, and 92 of its bone tracks hold their bone at rest.
   - **The model file**: as downloaded it was 107 MB, over GitHub's 100 MB file limit. 592 of
     its 1,399 morph targets move nothing (every delta zero: most of the body, arm, leg and nail
     meshes' 148), so a node script rewrote the GLB without them (69 MB): the same model, with
     each kept target named `morph_<n>` by its original number (`mesh.extras.targetNames`), so a
     shape has the same name on every mesh it moves (16/17 shut the eyes, 66/67 smile, 118, 119
     and 127 part the lips, as on the teal tub guest). The download is kept, out of git, in
     `models/npcobserver/source/` (with a `.gdignore`, so Godot skips it).
   - **At import** (`models/strip_import.gd`, named in her .import): only the clip's tracks that
     never change go (all its blend shape tracks and the bone tracks at rest), 76 bone tracks
     left; left in, they'd pin her face and those bones every frame, so code couldn't move them.
     Her imported scene is 27 MB (it was 46 MB). Her textures' .import files were set to VRAM
     compression like the guests' (they were lossless, about 4 MB each in memory).
   - **In game**: 21 draw calls; hair, lashes and lace alpha-scissored with alpha-to-coverage
     (they were blended with a depth pre-pass: two draws each), the opaque parts back-face
     culled, no shadows, all on `VIS_SECRET` (the room's lamp lights her). The clip is advanced
     by hand only while her body is on a layer (room_cull hides the secret room while the
     bookshelf is shut or out of line with your head) and the Debug page's "Multiplayer" switch
     (the tub guests') is on; that switch hides her too. It's two copies of the clip,
     crossfading 0.8 s at each loop (it ends 6 cm and a few degrees off its start). To animate
     her further, set her blend shapes, or pose bones after `_ap.advance` in `_process`. In
     `--shots` she stands still at the clip's start, so culling-on and `--nocull` shots match
     (new view: `secret_guest`). An invisible post (`LAYER_BLOCKER`) kept you from walking
     through her; removed 2026-12-09 at the owner's request, to look at her poses up close.
   - Checked with a scratch script: hidden and still from the lounge with the shelf shut and
     from the Grand Hall, and with Multiplayer off; shown and moving with the shelf open, from
     inside with it shut, and from the stair tower. Not yet measured on the headset: her face
     meshes keep their blend shapes, so check the cost of the skinning with the perf overlay in
     the room, Multiplayer on and off.
38. **The guest's outfit, and the secret room's library and cellar (2026-12-08, branch
   `secret-room-guest`)**. The owner asked for a miniskirt, a suit jacket and glasses on her,
   "like a professional business person or librarian", with control over them from the Tune
   page and ready to move with her through the poses and animations to come; and for the room
   to be lined with a wall-to-wall bookshelf on one long wall and a wine and whisky cellar on
   the other, bottles lying in racks as they're kept, or in glass display cases.
   - **The outfit** (`guest_outfit.gd`, made by `secret_guest.gd`): built in code in her bind
     pose and skinned to her own skeleton, so it follows her clip, any bone posed later and any
     new clip with nothing to do per frame. A first try with a suit jacket (rings round her
     body, lapels, a collar) came out too thick and its collar misbehaved; the owner asked for
     sheer fabric that follows her body, so it's now a long-sleeved shirt:
     - **The shirt** is her own body and arm skin lifted off it: their triangles, cut cleanly
       (each clipped to an inside-the-shirt field) at the hem, the neckline (a V or a scoop in
       front; over the shoulders cut by x, since a cut by height along their nearly level top
       came out ragged) and the cuffs (by distance along the arm), moved out along their
       normals by the ease. Each vertex keeps the bones and weights of the skin under it.
       "Stretch over hollows" pulls it toward her convex outline at each height, so it runs
       across between and under her breasts instead of into them.
     - **The skirt** is rings that follow her convex outline at each height plus an ease,
       straightened up and down between her fullest points, flaring toward the hem; each vertex
       is weighted like the nearest 6 vertices of her hips and legs. Rings take in her skin a
       ring's spacing above and below (else the straight fabric between two rings cut into the
       slopes).
     - **The fabric** is one see-through shader for both (vertex colour green says which):
       opacity and a diamond net (hole size, cells per metre, from none to fishnet; faded to
       its average where a cell is a pixel or two, so it doesn't shimmer), back faces culled
       so it's one layer of blending over her. Its inside (back faces) is a pass of its own
       (`_inside_mat`, the outside's `next_pass`, 25% darker), added 2026-12-10: culled, the
       fabric vanished wherever you saw its inside (down the neckline, up the hem). Her lace
       and hair are alpha-to-coverage, which draws them with the see-through things, so
       `render_priority` orders them: the outfit's inside, lace, the outfit, then hair and
       lashes (else the lace drew over the skirt from behind; the inside goes first so the
       outside covers it, as there's no depth between them, and the lace shows inside the
       skirt). The glass desk's "behind her" priority is below them all.
     - **The glasses** ride her head bone alone; their temples follow the side of her head.
       Their lenses go from square to oval ("roundness": the outline's superellipse power) and
       the frame goes as far round them as "frame round lens" says (all, the top half
       browline-style, or rimless). The frame is its own opaque mesh, the lenses a faint
       see-through one.
     4 draw calls (3 before the inside pass), about 9,000 triangles. Every size, position, colour, opacity and net is on
     the Tune page under "Guest outfit" (`look` and `TUNE`; on/off at 0/1); colours, opacity
     and net change at once, shapes refit on a `WorkerThreadPool` task (about 0.2 s on the PC)
     and swap in when done, so neither startup nor a slider hitches; `--shots` and tests dress
     her at once. Gotcha found on the way: a `PackedInt32Array` taken out of a Dictionary is a
     copy, so appending to it there did nothing (the lookups came back empty and every vertex
     went to the head bone).
   - **The library** (`secret_cellar.gd`, west wall): 11 bays, 9 rows of books (about 1,900, one
     MultiMesh of a box with only its spine, top and sides: 8 triangles each), now and then a gap
     or a pile lying flat, a cornice, a brass rail and a library ladder (its foot is solid).
   - **The cellar** (east wall), south to north: rack, case, rack, case, rack. The racks are
     diamond bins (since item 44; they were square cubbies from the floor) from 0.93 m, over a
     panelled cupboard, up to 2.3 m, with a pile of 1 to 3 wine bottles in most bins, neck out
     and tilted up 3 to 5 degrees, in dark green, brown and black glass with coloured foils
     (some clear, white or rosé), and big bottles standing on two shelves above. The cases are
     cupboards with stone tops under glass: four glass shelves of spirits in four shapes (tall,
     square, decanter, gourd), each with its label, cap and its spirit to a random level,
     backlit by an emissive panel (no extra lamp). Every bottle is in one static mesh with one
     shader (vertex colours; UV.x says glass, label or foil): about 50,000 triangles, 1 draw
     call. The glass panes are one see-through MultiMesh.
   - **Cost and switches**: the woodwork merges with the room (per material); the walls add 9
     draw calls in all when in view. Books and bottles go with the Debug page's "Facade, cellar"
     switch (`mansion.cellar_detail`; the button was "Facade detail"). From the lounge with the
     shelf shut nothing new is drawn (the new pieces count as culled); with it open, 9 more draw
     calls. `--zfight` still lists the same 54. New views: `secret_library`, `secret_ladder`,
     `secret_cellar`, `secret_case`, `secret_rack`.
   - Noticed, not changed: looking east from inside the secret room draws about 290 draw calls of
     things beyond its east wall (`secret_cellar` view: 293 with the cellar left out), against 36
     looking west. Worth a look with room_cull and the perf overlay on the headset.
39. **Posing the secret room guest by hand, and key frames (2026-12-08, branch
   `secret-room-guest`)**. The owner wants to make new animations for her: a play / pause for
   her clip, sliders at the top of the Tune page to move her limbs and bones, and a way to save
   a pose as a key frame to build animations from or to (`guest_poser.gd`, made by
   `secret_guest.gd`; its header says how to use it).
   - **Controls** (section "Guest pose", at the top of the page): Play / pause; Save key frame;
     "Part to move" (29 parts: whole body, pelvis, waist, chest, upper chest, neck, head, jaw,
     eyes, and each side's collarbone, upper arm, forearm, hand, fingers, thumb, thigh, calf,
     foot, toes); Bend, Turn and Tilt (degrees from the paused pose: on her body, head and jaw
     about her own x, y and z as she stands; on her arms and legs about their own axes, see
     "Own axes" in item 56); Load next (the saved key frames in turn); Reset pose; Body up, ahead and
     left (moves her hips, so the legs too: to crouch, bend her legs as well).
   - **How**: paused, her clip doesn't advance (the AnimationPlayer is advanced by hand), so
     bones set from code stay. A part's rotation is applied in her frame with each bone's
     parent as it was when paused (new local = parent⁻¹ · offset · parent · old local), so a
     child keeps its own offset and rides along when its parent moves. Moving a pose slider
     pauses her; Play drops the changes. Her outfit is skinned, so it follows.
   - **Key frames**: `user://guest_keyframes.jsonl`, one JSON line per key frame, kept across
     runs (and reinstalls): every bone's local rotation and position (rounded to 5 places), the
     changes as named parts and degrees, the body offset, and her clip and the time it was
     paused at. Read on the PC with `adb shell run-as com.homebrew.hangoutmansion cat
     files/guest_keyframes.jsonl`. Playing them as sequences: item 40.
   - **Tune page additions** (`tune.gd`, `menu.gd`): `add(..., top)` and
     `add_action(..., top)` put a row at the top, with the other top rows in the order added
     (buttons and numbers mixed; `tune.rows()` gives the page's order); `add_choice` offers a
     pick from a list of names (shown in place of the value, smaller); `relabel_action`
     renames a button's row in place (the key frame count). After a button, the page refreshes.
40. **Animating the secret room guest from key frames (2026-12-08, branch
   `secret-room-guest`)**. The owner asked what turning key frames into animation needs, to
   have it built ahead of time to preview with, to be able to move her across the floor
   (stepping and turning), and for walks and turns taken from her own clip
   (`guest_anim.gd`, made by `secret_guest.gd`; its header says how to use it).
   - **Her clip has no walk cycle.** Traced (hips, facing, both feet every 0.1 s), its 22.5 s
     hold one step ahead with the right foot (0.0-1.7 s), one back (2.1-3.5), a 120 degree
     turn right (3.5-5.3), a half turn left (6.3-8.1), another turn right (9.6-10.8, not used),
     a knee raise (11.2-13.1) and a full spin right (13.7-16.3). Those are the moves (MOVES),
     each also mirrored for the other side. A walk is made in code instead.
   - **Controls** (section "Guest animation", below "Guest pose"; now on her own panel, item 41):
     Play / stop (the sequence, from her spot); Add (a key frame, a move or Walk) and Add step;
     Blend in, Hold (key frames), Speed (moves, walks), Upper body (a move's: her waist up
     holds her pose, or does the clip's), Walk ahead (m, back if below 0), Walk turn (deg, + is
     to her left; with 0 m she turns on the spot); Remove (the last step); At the end (stop or
     loop). Stopped or done, she stays paused as she is, so the poser can change or save that
     pose; touching the poser stops a sequence; the poser's Play takes her home.
   - **Her root bone's turn is unreliable**: CC_Base_BoneRoot carries her drift over the floor,
     but its yaw only ever turns one way (|yaw|), her hips making up the difference. So where
     a pose "stands" her is worked out instead: between her ankles, facing her hips' way.
     While a sequence plays every pose is moved by that bone to stand at the skeleton's
     origin, and the travel goes to her node: key frames are postures wherever she is (their
     clip drift dropped), moves and walks end with her somewhere else.
   - **Mirroring**: each bone takes its twin's turn from rest, reflected (skeleton x to -x,
     quaternion (x, -y, -z, w)), times its own rest, so the bones' own axes don't matter.
   - **Walks**: a path (an arc turning her by the turn as she goes the distance), steps of at
     most 0.35 m or 45 degrees alternating feet (the first on the side she turns to, else the
     right), then one bringing her feet together. Planted feet stay where they are in the world;
     a stepping foot lifts 6 cm. Each leg reaches its foot by two-bone IK (knee forward), her
     hips dip and sway over the standing foot, her arms swing 8 degrees; the rest holds her pose.
   - Tested on the PC (a scratch script, deleted): every move's travel and turn, the mirrored
     steps' feet, walks straight, on the spot, round an arc and backwards (planted feet slide
     under 6 mm), IK on target, key frames reached and not moving her, looping, home. Rendered
     part way through to check the walk's look.
   - **Her skeleton is in centimetres** (the model scales it by 0.01). The poser's Body sliders
     were moving her by centimetres, not metres: fixed (`guest_poser._unit()`).
   - Not built yet: baking a sequence into an `Animation` for good (bone tracks plus her node's
     travel) for her to play in the app. The key frames file and `user://guest_sequence.json`
     hold everything needed; run the same code on the PC to bake it. She walks through walls
     and furniture, and room_cull sorted her into the secret room at startup, so keep her
     walks in there.

41. **The secret room guest's own Tune panel, her face, tongue, neck and breasts (2026-12-09,
   branch `secret-room-guest`)**. The owner asked for her controls on a big panel to move
   around, apart from the menu, showing more at a time; then her facial expressions, and the
   tongue, neck and breast bones to move.
   - **The panel** (`tune_panel.gd`, its rows a `tune_list.gd` shared with the menu's Tune page,
     whose own row code moved there): 1.65 x 1.06 m, two columns of 15 rows, section headers,
     scrolled, a bar under it to move it (menu.gd's `Grip`), X to shut. "Her controls" on the
     menu's Tune page opens it 1.1 m in front of you. `tune.use_panel` sends a script's rows
     to it (secret_guest.gd sends the poser's, the face's and guest_anim's). Screenshot view
     `secret_guest_panel`.
   - **New parts** (`guest_poser.gd`): Breasts (both), L/R breast, Upper neck (NeckTwist02),
     Tongue (its three bones, each turned by the same, so it curls) and Tongue tip (the last
     two).
   - **Her face** (`guest_face.gd`, section "Guest face"; expressions added in item 42): "Shape" picks any of 169 shapes and
     "Its amount" sets it; quick sliders for Blink, Smile, Mouth open, Brows up, Frown, Pucker
     and Tongue out; Reset face. Key frames save the shapes (`"face"`), Load next shows them,
     a sequence's key frame steps blend them; her clip's Play drops them.
   - **Naming the shapes**: Sketchfab's glTF dropped the morph names (`morph_<n>`). Her skin,
     nails and lashes were one mesh, so they share CC's "Extended" numbering (148); the
     tongue, eyes and the overlays round the eyes number their own. Named by measuring where
     each moves her face (side, region, direction) and rendering the doubtful ones; the
     overlays' shapes were matched to the face's by how the head's nearest vertices move. Names
     past the obvious ones (blink, smile, brows, frown, pucker, cheek puff, mouth sideways) are
     best guesses. Each shape is set only on the meshes it really moves (`MOVED`): most move
     only the head, so her arms' 4700 vertices aren't blended for nothing.
   - **Her jaw opens by its bone**: shape 127 only reshapes her chin, so "Mouth open" also
     bends the Jaw part (up to 22 degrees, `guest_poser.open_jaw`), which pauses her clip.
   - Tested on the PC (a scratch script, deleted): the new parts, every shape reaching a mesh,
     the sliders, the face saved, loaded and blended by a sequence, a face slider stopping a
     sequence, Play and Reset face. Rendered each quick slider. Not yet on the headset.

42. **Expressions, your own, blinking and eye darts for the secret room guest (2026-12-09,
   branch `secret-room-guest`)**. Asked whether whole expressions would be easier than 148
   shapes, and how to make fidgets and sequences without too much work, the advice was: work
   with expressions (presets, plus saving your own), let blinking and eye darts run by
   themselves, use few key frames per fidget and mirror them, mix fidgets with a random picker,
   and bake what's final. The owner asked for the first three (`guest_face.gd`'s header says
   how they work):
   - **Her model has no expressions of its own** (only the raw shapes; her clip doesn't move her
     face), so PRESETS are 12 made from the shapes and checked in renders: Happy, Laugh, Smirk,
     Wink, Kiss, Surprised, Shy, Flirty, Thinking, Sad, Annoyed, Sleepy. "jaw" in one opens her
     jaw by its bone. With her jaw open her tongue sat over her lower teeth: the open ones add
     "Tongue in" (t10; "Tongue back", t28, didn't help).
   - **Yours**: "Save as mine" (user://guest_expressions.json); `tune.set_names` changes a
     choice's names in place (a new `tune.add_choice` would move the row to the end).
   - **Blinking** sets the blink shapes' mesh values over the face's weights (`_blink_v`), so key
     frames never save a blink. **Eye darts** turn the eye bones about her head's axes (their
     parent's rest frame); the turn is taken off before her clip's step and put back after, so
     it can't pile up.
   - The Brows up, Frown and Pucker quick sliders went (Surprised, Sad and Kiss cover them).
   - Tested on the PC (a scratch script, deleted): presets' shapes exist, amounts, switching,
     shapes set by hand kept, jaw opening and shutting, saving, reloading and deleting yours,
     blinks over the weights and stopping when paused, darts under 3 degrees and undone exactly.
   - Then the owner asked for those three sliders back (done), a bigger panel (3 x 18 rows) and
     the rest of the advice: item 43.

43. **Mirroring, fidgets and baking for the secret room guest (2026-12-09, branch
   `secret-room-guest`)** (`guest_anim.gd`'s header says how to use them).
   - **Mirroring**: "Mirror pose" (poser) flips her pose and face left to right where she
     stands; "Key frames mirrored" adds key frame steps that play mirrored. The face's twins
     (`guest_face._twin`) come from the shapes' names with L / R and left / right swapped.
   - **Fidgets**: kept copies of the sequence (user://guest_fidgets.json). While her clip plays,
     `secret_guest._process` calls `anim.idle_tick`, which now and then starts one at random;
     its run ends with a "back" step blending to her clip's pose at the time it paused (bones the
     clip doesn't move to how they were), her face as it was, and her spot, then
     `poser.resume()` runs her clip on. A fidget that walks glides back over 0.8 s, so keep
     fidgets on the spot or walk her back in them.
   - **Baking** ("Bake it"): the sequence played through at 30 fps in one frame and kept as an
     Animation: a rotation track per bone (one key if it doesn't move), positions where they
     move, her travel on her root bone (from where the sequence started, folded, so it plays
     wherever she stands), and blend shape tracks for her face (the face's keys on her head
     mesh's `morph_<n>`, the tongue's and eyes' on theirs; `guest_face.mesh_of` / `key_of`).
     Saved as user://guest_baked/baked_<n>.res and offered as a fidget; copied into
     `models/npcobserver/baked/` (the command is printed) it's on every headset. Baked ones are
     sampled onto her by guest_anim like any step, not played by her AnimationPlayer: once a
     face or tongue track is in its library, the mixer would likely keep writing those (as 0)
     while her clip runs, fighting the face's sliders and blinking.
   - A choice of one name ("(none yet)") made a slider's range 0: `tune_list` guards it (it
     was setting a NaN transform).
   - Tested on the PC (a scratch script, deleted): twins, Mirror pose (her right hand to the
     raised left's height, her feet not moving, the smile to her right), a mirrored key frame
     step, a fidget started by itself and coming back to her clip's pose, face and spot, a
     baked sequence (length, face tracks, a 0.6 m walk on her root bone) played as a fidget.
     Not yet on the headset; the 420 draw calls of the open panel may cost frames there.

44. **Fewer, round bottles in the secret cellar (2026-12-09, branch `secret-room-guest`)**. The
   owner found the racks too full: about 60% fewer bottles lying, in bigger cubbies, some plain
   wood panelling instead of racks from the floor up, and round bottles if that isn't much
   dearer (`secret_cellar.gd`).
   - The racks now stand on panelled cupboards as high as the display cases' (0.93 m, so their
     tops line up), four raised panels a run with a dark groove round each (it shows in the dim
     room; the groove reuses the walls' dark material, no new draw call). Cubbies 15 cm (were
     11.8): 9 rows of 13 or 14 instead of 18 of 17 or 18, about 340 bottles instead of 880
     (61% fewer).
   - Round: the bottles' lathe has 12 sides (`Bottles.ROUND`; the wine bottles had 6, the round
     spirits 8 or 10). All the bottles are still one mesh and one draw call, so round costs
     only triangles: with fewer bottles the total went down a little (74,856 to 71,744).
   - Draw calls the same (300 from the room's middle); no new coplanar faces (`--zfight` 54).
     New screenshot view `secret_cellar_rack` (one rack close up).
   - Then still too many: the cubbies became diamond bins 80% bigger (`BIN` 0.27 m a side, so
     0.38 m corner to corner; slats at 45 degrees as wine racks have, meeting the rack's foot
     with a corner in the middle of the run; the ones rising left stand 3 mm back so their
     fronts don't meet where they cross). The bottles lie in a pile in the bin's V (0 to 3,
     each touching the slats or the bottles under it), one now and then in the flat-floored
     half bins along the foot, none in the bins cut off by the run's ends. About 160 lying
     (from 880 at first, 82% fewer); bottle triangles 50,104. The slats are boxes turned in
     the wall's plane, merged with the woodwork like the rest: draw calls unchanged.

45. **Editing key frames, and the panel's doubled section (2026-12-09, branch
   `secret-room-guest`)**. The owner asked how to delete or edit key frames, and found a section
   twice on the Guest panel (scrolled down).
   - The doubled section: guest_anim re-registers its "Add" choice when a key frame is saved
     (to list it), and `tune.add` gave a re-added row a new place at the end, so a panel (rows in
     the order added) started a second "Guest animation" with it, past the last column. Now
     `add` and `add_action` keep a replaced row's place.
   - Key frames: "Load previous" beside "Load next"; "Replace with this" overwrites the key
     frame loaded with the pose now; "Delete key frame" deletes it, the ones after move up a
     number, and `guest_anim.key_deleted` drops the steps that used it from the sequence and
     your fidgets (a fidget left with no steps goes) and renumbers the rest. Baked animations
     don't use key frames, so they keep.
   - The panel is 21 rows high (was 18) so the 3 new rows fit without scrolling; about 510
     draw calls while it's open.
   - Checked in a scratch test in the real scene (save 3, delete the 2nd, the sequence and
     fidgets renumbered, replace, load previous, the panel's rows unchanged) and a screenshot.

46. **Moving her body parts: Move, Size, reaching and the squeeze (2026-12-09, branch
   `secret-room-guest`)**. The owner wanted to move a part, not only turn it, with what's joined
   to it following: say elbows down at her sides, forearms up so her hands are near her chest,
   then the elbows squeezed in, her chest and breasts giving to it (`guest_poser.gd`).
   - "Move left / up / ahead" (cm, her axes) and "Size" (%) for the part picked. On most parts
     Move shifts the bone (children follow). On a hand or foot it's a reach: the arm or leg
     bends to put it there (an exact two-bone solve: bend the elbow to the length needed, then
     turn the limb about the shoulder; the hand keeps the way it faces; too far, the limb goes
     straight). On a forearm or calf it swings the elbow or knee toward the moved spot, the
     hand or foot staying put: the "squeeze my elbows in" control. The elbow's axis comes from
     its bend, or the last one, so a straight arm still bends the right way.
   - "Guest squeeze" (6 rows): as an elbow comes nearer her middle than "Starts" (16 cm, full 4
     cm nearer; her elbows hang about 17.6 cm out), that side's breast goes together (2.5 cm),
     forward (1.5), up (1.2) and fuller (10%), along her chest's axes. Only the change from the
     paused or loaded pose is added (each elbow's distance then is kept), so loading a squeezed
     key frame doesn't double it. Her rig has no side-of-ribcage or belly bones (the rib bones
     are the breasts' roots, and moving the spine would move everything above it), so the
     breasts are what gives. Head-on it's subtle (mostly forward); the sliders go to 5 cm, 30%.
     Removed again (item 47): it didn't look the way the owner hoped.
   - Everything is worked out again from the paused pose on each change (`_pose_all`: turns,
     body, moves and sizes, reaches, squeeze), so nothing builds up; only while posing.
   - Sizes are kept: key frames save a bone's scale ("s", when not 1) and the moves and sizes
     made; Load restores them; guest_anim blends scale in sequences, mirrors it (each bone
     takes its twin's), brings it back after a fidget, bakes scale tracks and plays them.
     Play (her clip) puts every bone back to its rest first: her clip turns bones but moves
     and sizes none bar her hips, so a moved or sized bone would otherwise stay so.
   - The panel was 24 rows high for the 10 new rows (about 620 draw calls while open), and
     screenshot views `secret_guest_squeeze` and `_off` showed it (both gone with it, item 47).
   - Checked in a scratch test in the real scene (18 checks: the hand reaching exactly, the
     shoulder staying, bone lengths kept, the hand's facing kept, the elbow swinging in with the
     hand still, too far going straight, Reset, the squeeze and Squeeze 0, Size, a key frame
     keeping sizes and moves, Play and Load, a sequence playing a size). Not on the headset.

47. **No squeeze; her default face, and her mouth moving (2026-12-09, branch
   `secret-room-guest`)**. The owner found the squeeze not what he'd hoped and asked to remove
   it, and for her face by default, her clip playing too, to be Happy at 0.5 with her mouth
   going between shut and 0.3 open.
   - The squeeze is gone (its rows, code and the two screenshot views); Move, Size and reaching
     stay. The view `secret_guest_reach` (hands at her chest, elbows swung in, from
     `poser.demo_reach`) took their place. The panel is 22 rows high again (3 x 22).
   - `guest_face.DEFAULT` (Happy, 0.5) goes on at the start, with her clip's Play and with
     "Reset face" (was: every shape 0; Expression amount 0 is a bare face).
   - "Mouth moving (while her clip plays)" (on): her mouth eases to a new opening between 0 and
     `MOUTH` (0.3) every 0.5 to 1.8 s (0.15 since; the owner turned it down): the "Mouth open" shape (f127, over her face's own, never
     in its weights, as the blink) and her jaw bone turned the same way as the eye darts
     (before_clip / after_clip; her clip has no jaw track). `face.quiet()` takes darts and mouth
     off when she's paused to pose or a sequence or fidget starts, so they're never kept in a
     pose (this also stops a dart being kept in one, which could happen before).
   - Checked in a scratch test with her clip running (the default face, 6 s of her mouth
     between 0.02 and 0.17 and her jaw with it, nothing in her weights, all off when paused,
     Play and Reset face back to Happy 0.5) and screenshots. Not on the headset.

48. **Real joints, whole breasts and gravity; no walk-through post (2026-12-09, branch
   `secret-room-guest`)**. The owner found the free controls gave unrealistic poses and
   stretched joints, wanted each joint to move only as a real one does, and wanted the breasts to
   move as a whole (a push-up bra's cleavage) and to hang with gravity as she leans; and to walk
   into her to look closely. He approved scratch before/after shots first.
   - Her mouth's opening while her clip plays went down to 0.15 (`guest_face.MOUTH`).
   - Her invisible post (`secret_guest._blocker`, `LAYER_BLOCKER`) is gone: you can walk
     through her.
   - Joint limits (`guest_poser.LIMITS`, `limit()`): 53 joints. Elbows, knees, fingers (2 and 3),
     thumbs (2 and 3) are hinges (a range from straight to most bent, a twist, and a few
     degrees' lean off the line: an elbow's carrying angle, her rig's fanned fingers); the
     spine, neck, head, collarbones, shoulders, hips, wrists, ankles, toes, thumb and finger
     bases are ball joints (a range each way from her rest pose, an ellipse between, and a
     twist). Measured "as if its parent stood at rest", so a turned upper arm carries the elbow's
     hinge with it. Her rest pose is a relaxed stance (arms down, palms in), not a T-pose.
     Only joints touched are held (`_pose_all`: parts turned and limbs reached), so her clip and
     loaded key frames aren't changed; her clip was checked to sit inside every limit at six
     points through it.
   - Nothing stretches: "Move" became "Reach" (hands, feet, forearms and calves only, the IK as
     before); Size is gone (key frames' saved scales still load).
   - Breasts: moving a breast bone already carries the whole breast and her shirt (its skin
     weights are broad); what looked wrong was turning it, which pivots near the tip. Now a
     Breasts / L / R breast turn pivots `PIVOT_BACK` (9 cm) behind the bone, at her chest wall, and
     stops at 25 deg. "Guest breasts": Together, Up, Forward (cm), Push-up (0 to 1: 2.2 cm in,
     2 up, 0.8 forward, 7% fuller) and Fullness (%), in her chest's axes; each breast's rib root
     takes half the move, so the side of her chest gives with it (`_breasts`, `move_breast`).
     Saved in key frames as "breasts" (the bones hold them anyway).
   - Gravity ("Gravity (always on)", 0 to 2): a `SkeletonModifier3D` (`GuestPoser.Gravity`) on
     her skeleton, so it acts on whatever she's doing (her clip, a sequence, a fidget, a baked
     animation, a pose) and is never stored: the skeleton puts its poses back after its
     modifiers, so key frames, Mirror and Bake never see it. Her breasts swing toward the floor
     about her chest wall by 0.45 of her chest's tip from upright (at most 40 deg) and sag 2 cm
     that way. Only while she's seen (`poser.seen()`, from `secret_guest._process`). (Changed
     in item 50: the swing pushed them toward her head when she bent over.)
   - The panel is 24 rows high (3 x 24) for the new section; about 620 draw calls while open.
   - Checked in a scratch test (15 checks: the elbow folding one way and stopping straight, it
     leaning 10 deg at most off its hinge, the knee folding back only, her head and wrist
     stopping, no bone changing length under extreme asks, Reach ignoring other parts,
     Together, Up, Push-up, a breast tip moving the whole breast, a key frame holding no
     gravity) and before/after screenshots. Not on the headset.

49. **A ghost of a key frame to pose against (2026-12-09, branch `secret-room-guest`)**. The
   owner wanted to see a chosen key frame while posing the next, to keep the step between them
   right (not jumping, moving the right amount).
   - "Ghost (a key frame to pose against)" in Guest pose: Off or a saved key frame (the list
     follows saves, replaces and deletes; deleting its key frame turns it off).
   - `guest_ghost.gd`: her model again (made the first time it's shown, then kept), with only
     her skin (head, body, arms, legs: 4 draw calls) in an unshaded cyan that's faint inside and
     bright at its outline, drawn after her outfit (priority 10), writing no depth, and shrunk
     6 mm along its normals: where she and the key frame match it's inside her and unseen (no
     flicker), so what shows is where they differ. Posed once from the key frame's bones; no
     gravity on it (key frames hold none), so leaning, her breasts differ a little from it.
   - Made after startup, so room_cull doesn't know it: `poser.seen()` hides it while she isn't
     seen. On `VIS_SECRET`.
   - Its `.uid` came from a headless editor scan (`--editor --quit`), which also rewrote
     project.godot to match the last commit (it had shown as changed, with no setting in it
     that differed).
   - Checked in a scratch test (9 checks: the choice listing key frames, shown in key frame
     1's pose while she's moved, 4 meshes, standing where she does, hidden when she isn't
     seen and when Off, off when its key frame is deleted; the PC's key frames file put back)
     and a screenshot. Not on the headset.

50. **Gravity that hangs, whole breasts, and jiggle (2026-12-09, branch `secret-room-guest`)**.
   The owner found gravity pulled her breasts sideways-forward (toward the room's door) when she
   bent at the waist, and the nipples moving more than the rest of the breast; and asked for a
   jiggle when her upper body moves, with a slider, that animations get by themselves.
   - Gravity's swing is gone. It turned each breast toward the floor in her chest's frame, but
     her model has her standing sag built in (toward her feet), so as she bent over that undid
     the sag and pushed them toward her head, which is ahead of her then. Now each whole breast
     drops straight toward the floor, `GRAV_SAG` (4 cm) times how far her chest has tipped
     (1 - cos: 4 cm bent double, nothing upright).
   - Whole breasts: her model hangs each breast on two bones: the breast bone (its middle and
     nipple, weight 1) and its rib root (about a third of the rest: underside, outer side and the
     side of her chest). `move_breast` moved them half and half and turned only the breast bone,
     so the root's third lagged. Now it moves and turns the rib root, the breast bone with it,
     so every part of the breast goes together (Breasts / L / R breast turns go through it too).
     `weight_breasts` (at load, before her shirt copies her weights, and on the ghost) also
     tops up the breast-and-root share over each mound (`MOUND*`), though her weights were
     mostly fine already: the map showed it only changes the mound's edge.
   - Jiggle ("Jiggle (always on)", 0 to 3, in Guest breasts): in the same modifier, each
     breast is a weight on a spring (`JIGGLE_HZ` 2.6, `JIGGLE_DAMP` 0.2, at most `JIGGLE_MAX`
     3 cm) hung, in the world, where her pose has it, so any move of her upper body (her clip,
     a sequence, a fidget, a walk, a baked animation, a slider) leaves it lagging and bouncing
     back; nothing to add to key frames. Up to 6 substeps a frame; starts at rest when she's
     seen again or jumps 30 cm (a teleport, Play). Never stored, like gravity.
   - Checked in a scratch test (gravity straight toward the floor bent at the waist, the whole
     body tipped, turned 70 and bent; nothing upright; the spring lagging 2.8 cm after a 3 cm
     jump, overshooting, about 2.5 bounces a second, settled in 1.6 s), the earlier joint,
     breast and ghost tests again, and screenshots. Not on the headset.

51. **Makeup (2026-12-09, branch `secret-room-guest`)**. The owner asked for simple makeup
   (eye shadow over and under the eye, foundation, blush, eyeliner, mascara, lipstick) with
   sliders beside the outfit's. `guest_makeup.gd` (made in `secret_guest.setup` right after
   `_dress`, its rows added after the outfit's, under "Guest makeup"):
   - Her head's material becomes our own shader: her skin texture and normal map as before
     (`specular_disabled`, as `Kit.safe_lighting` left her skin), plus the makeup. Her head's
     mesh is rebuilt once at load (blend shapes, material and name kept) with each vertex's
     rest position in CUSTOM0, so the shader knows where on her face each pixel is as she
     stands at rest: the makeup stays put through blinks, expressions and poses, and its edges
     are as sharp as the sliders say (her head is only 4,354 vertices).
   - Eye shapes: each eye's opening measured off her eye occlusion meshes (`EYE_*`: a line
     through its corners and the lid margins bowing above and below it). Eye shadow is an oval
     up from the upper margin (and down from the lower), deepest at the lashes; eyeliner a
     band on the margin, thicker toward the outer corner, with a wing (length and lift) and a
     lower-lid share. Blush is a tilted soft oval on her cheekbone (`CHEEK`), foundation an
     oval over her face evening its colour toward a tone while keeping its light and dark.
   - Lips: where her skin texture is red (green to red ratio, `LIP_RATIO`) inside a box round
     her mouth in its UVs (`LIP_BOX`), so the lipstick follows her own lip line.
   - Mascara: her lashes' cutout threshold drops (0.4 to 0.12: thicker) and they darken.
   - Colours are hue, saturation and brightness; sizes in metres. Not saved (write settled
     values into `look`). Cost: no draw calls (her head is still one), a few sums per pixel
     on it, nothing per frame.
   - Checked with close screenshots (none, the defaults, everything at 1), the earlier tests,
     `--shots` and `--zfight` (54). Not on the headset.
   - The owner then set its values on the headset; they're in `look` now (read from the
     headset's user://tune.txt). Eyeliner thickness was lost: the Tune page showed any value
     with a 0.0001 step as "0" (`tune.text`'s tolerance was the step itself; fixed), so it's
     still 0.0012 until the owner reads it off again.
   - 2026-12-10, from the headset again: blush 0.55, its size 1.6, eyeliner thickness 0.0015;
     and her shirt's "on the shoulders" 0.82 (`guest_outfit.look`).

52. **Her shirt's shoulders, and off the shoulders (2026-12-09, branch `secret-room-guest`)**.
   The owner found the shirt stretched over her shoulders and wanted it to cover them like the
   rest, plus a slider for how far down her shoulders it sits (neck to armpits).
   - The stretch was the net's pattern: its rows went by height, and over the nearly level tops
     of her shoulders height hardly changes, so its cells smeared into stripes. Now the body's
     rows go by the length of her outline from the hem at each angle round her (`arcs` in
     `_shirt`); and her arm mesh, which reaches over her shoulder, measures "along the arm"
     on past her shoulder joint (negative) instead of stopping at it.
   - Covering them: the old cut by x (`NECK_SIDE`, bare from her neck out to the neckline's
     width) is gone; the scoop's dip only applies to what faces ahead from her neck
     (`NECK_Z`), so over her shoulders the shirt comes up to her neck. Her neck's base and the
     tops of her shoulders by it are her head's mesh, so its triangles below `NECK_MESH` are
     in the shirt now too (any triangle reaching below it: its big ones run on up her neck).
     "Shirt: stretch" fades out toward `STRETCH_TOP` (1.47): above it, it held the shirt off
     the slope to her neck in flaps.
   - The neckline's back height (`NECK_TOP`, 1.555) holds only round her neck (`NECK_R`) and
     climbs `NECK_RISE` beyond it: her model stands with her shoulders a little hunched, so
     their backs reach 1.57 to 1.58 and a level cut there left them bare (the owner saw gaps
     on the headset; the old cut by x had hidden this).
   - "Shirt: on the shoulders" (`shoulders`, 0 to 1, default 0.82 (the owner's), was 1; the owner's way round, 1
     covered): below 1, a level cut that comes down from `OFF_TOP` (1.6) to her armpits
     (`ARMPIT` 1.435) across her chest and back; on her arm it runs from her armpit up to the
     top of her arm `SH_RING` (8 cm) out from her shoulder joint, so at 0 it's a band round
     her chest and upper arms. At 1 there's no cut.
   - Checked with screenshots from the front, above, the side and behind at 1, 0.5 and 0 (and
     with her skin hidden, the shirt skinned on the CPU, to find the gaps). Not on the headset.

53. **Changing a step in the middle of a sequence (2026-12-10, branch `secret-room-guest`)**.
   The owner had to remove steps from the end back to one to change it. Now (`guest_anim.gd`,
   "Guest animation"):
   - "Step" picks one (Step 1... or "End", after the last; `at`). Picking a step puts its
     numbers in the controls (Add's choice, Blend in, Hold, mirrored, Speed, Upper body, the
     walk's; `_load_step`), so they can be changed.
   - "Replace it" puts the controls' step in its place (`replace_step`); "Add step" now adds
     before the step picked (at End, after the last, as before), the picked one staying
     picked; "Delete it" deletes the picked one (at End, the last: the old "Remove", which is
     gone); "Play from it" plays the sequence on from there (`play_from`).
   - The Replace row says which step is picked and what it is now. Deleting a key frame keeps
     the pick in range.
   - Her panel is a row taller (`tune_panel.SHOWN` 25) so all of it still fits unscrolled.
   - Checked in a scratch test (adding at End, picking loads its numbers, replacing changes
     only that step, adding before it, deleting it and at End, playing from it; the saved
     sequence restored after) and a panel screenshot. Not on the headset.

54. **Stronger gravity and jiggle by default (2026-12-10)**: the owner asked for 1.3 times the
   gravity and 1.5 times the jiggle, so their sliders now start at 1.3 and 1.5
   (`guest_poser.gravity`, `.jiggle`; the GRAV_* and JIGGLE_* constants are as they were).

55. **A glass reception desk, the guest behind it, and full-length cellar bottles (2026-12-10,
   branch `secret-room-guest`)**.
   - The desk (`src/house/secret_desk.gd`): a curved counter round her, part of a ring about
     `CENTRE` (-15.0, -13.1) from `INNER` 1.45 to `OUTER` 2.1 m (0.65 deep), its top at 1.0 m
     (`TOP_Y`). It starts at the cellar's middle rack (`START`, its end cut square 1 cm off the
     rack's front, short of the bottles' necks) and sweeps out into the room and round to a
     half-round open end to the north-west (`END`, 125 degrees from south), the way in for
     her. The walk from the bookshelf door along the library to the tower stays about 3.2 m
     wide. All glass (the owner wanted to see her through it): a 3 cm top bevelled all round
     and an apron band under its edge; three X legs along the curve (`LEGS`), each two
     crescent-shaped blades of 3 cm glass crossing (each a bowed cubic middle line,
     `BLADE_MID`, given a width, `BLADE_W`, flaring to `BLADE_W_END` at floor and top; 1.4 cm
     apart), after the owner's reference pictures of sculptural table legs; in each gap
     between them a two-fluted spiral column (an oval, two-lobed cross-section, `LOBES`, wider
     at foot and head, `FLARE`, a `TURNS` twist; the owner asked for "futuristic" ones in place
     of balusters); and a glass rail along the floor under them all, tying them together
     (`RAIL_W`, `RAIL_H`; the legs and columns stand `SINK` into it). One mesh, one shader by
     vertex colour: the top's and the rail's faces clear with a Fresnel rim (the owner wanted
     the rail like the top), the legs' and columns' faces as thicker, slightly frosted glass,
     alike from every side (at first the flat blades looked far clearer than the round
     columns), green cut edges; `Kit` adds its safe light(). About 7,100 triangles, one draw.
     (A first blade outline crossed itself, so Godot's triangulation gave up and only its
     edges drew; check `triangulate_polygon` isn't empty when changing `BLADE_MID`. Its ends
     were then cut square to the line, so the heads stuck up in a point under the top: now the
     line runs on `END_RUN` past each end and the outline is cut level at the floor and the
     top, `Geometry2D.intersect_polygons`, for flat feet and flat heads the top sits on.) Colliders (ten boxes along the curve and the end's cap,
     structure and furniture) and tops to jump onto. In `mansion.cellar_detail`, so the Debug
     page's "Facade, cellar" switch hides it. (Earlier the same day: plain panes, then a
     straight desk on a plinth with turned balusters; the owner asked for a larger curved
     desk round her.)
   - Her see-through clothes, hair and lashes (render_priority 0 to 2) and the glass all draw
     after the opaque things, by priority then by their middles' distance; the desk's middle is
     far from hers, so its glass drew under her clothes even in front of them. So
     `secret_guest._order_glass` (every 4 frames while she's shown) gives its material priority
     3 while the flat line from your eyes to her crosses the desk (`Shape.between`), else -1
     (from inside the curve or past its open end, it's behind her).
   - The guest (`secret_room.GUEST_POS` (-15.575, -12.104), `GUEST_YAW` -30 degrees): inside the
     curve, 30 cm in from its inner edge a third of the way round from the rack, facing out
     (south-west) toward the room and the bookshelf's doorway.
   - Her desk contact (`guest_poser.gd`, run by the Gravity modifier while she's seen, so on
     any clip, sequence or pose, never in a key frame; `desk` is `SecretDesk.shape()`, set by
     secret_room.gd: `top`, `inside`, `edge_near`, `clear`, so it can be any shape; "Desk
     contact (always on)" turns it off): her front (hips, belly, thighs, knees; `FRONT`) is
     kept off the desk's edge on her side (the inner or outer curve) by moving her hips (only where
     there's glass: the top's edge, and the apron 7 cm in under it; lower, her legs go under it); a hand coming down on
     the top (within `NEAR` over it, or up to `THROUGH` into it; deeper, she's reaching under
     it) turns palm-down (unless palm-up), its fingers straighten, its palm is put back at its
     height or on the glass (`PALM_H`), higher if a knuckle's through, and each finger is
     lifted off the glass by its knuckle; an elbow on it rests there (the arm swung about the
     shoulder-to-hand line, the hand staying put); a breast on it is lifted onto it and
     squashed along its bone's axis out of her chest (`BREAST_R`). The limb solver is now
     `_two_bone` (Reach and the contact share it).
   - "Hands on desk" (her pose section): leans her forward (`LEAN`, more each try until her
     hands reach) and sets her hands' reaches to put her wrists just over the glass in front
     of her, a shoulder's width apart; the contact lays them flat (at the edge nearest her hips, its normal
     there). A pose to start from.
   - The cellar's lying bottles were only their last 13 cm (shoulder, neck, foil; open behind),
     so they looked short and stubby: now the whole 30 cm bottle, a rounded base and a paper
     label (colour from the bottle's spot, so the racks' layout is unchanged); about 64,000
     bottle triangles (was 50,000).
   - Checked: a scratch test (her hands on the desk, pushed 20 cm into it, a deep lean with
     her hips pushed 35 cm forward: palms on or over the glass, fingers over it, breasts not
     through, her front off the edge, on the curved desk too), the gravity, ghost and sequence tests, `--zfight`
     (54, unchanged), shots `secret_room`, `secret_guest`, `secret_desk_side`,
     `secret_desk_lean` (new), `secret_rack`, `secret_cellar_rack`. The joint test's elbow
     check fails at 165 against its 165 limit with her clip paused at 0.33 s, the same with
     her old spot, so not from this. Not on the headset.
   - The temple front round the stair tower's doorway (`upstairs._temple_front`, there since
     it was built): the room's chair rail stands 6 cm off the wall and ran to the opening's
     edge, under a casing only 5 cm deep, so its end showed across the casing on both sides;
     the casing is now 7 cm deep. The raking cornice was two boxes that crossed at the apex
     and stuck out over the peak; it's now one mitred chevron (`Facade._slab`). Shots
     `secret_temple` and `secret_temple_side` (new).
56. **Finger controls and three desk fidgets (2026-12-10)**: the owner found the guest's hands
   hard to pose with Bend / Turn / Tilt (fingers only curl toward the palm or splay a little)
   and wanted each finger on its own, plus fidgets of her own at the desk.
   - **Curl and Spread** (guest_poser.gd, rows under Tilt): on a hand, "fingers", "thumb" or
     the new single-finger parts ("index", "middle finger", "ring finger", "pinky", each
     side). Curl turns each joint about its own hinge axis toward the palm (`CURL_SHARE`: the
     last joint 0.8), worked out once from the rest pose (`_setup_curl`: the axis across the
     finger in the palm's plane); Spread turns about the palm's normal, signed so plus is
     toward the thumb, and on "fingers" it fans them (`SPREAD`: index 1, middle 0.15, ring
     -0.6, pinky -1). They run after the reaches, before the joint limits, and are kept in key
     frames (`_fing`, "<part> curl, spread" in the edits). Bend / Turn / Tilt on a finger or
     thumb do nothing now and say so.
   - **Desk fidgets** baked into `models/npcobserver/baked/` (loaded at startup as fidgets on
     every headset, as any baked file there): `desk_hands_lean` (onto both straight arms, a
     little wider than her shoulders, looks up at you, then bends further at her hips),
     `desk_elbows` (down onto her forearms, back arched, then her chin on her right fist, a
     glance aside), `desk_side_lean_right` / `_left` (mostly upright, one shoulder rolled
     forward and that arm straight out to the glass, her hip popped the other way with that
     hand on it). Made by `tests/_desk_fidgets.gd` with the poser's own controls: it poses
     her, plants hands and elbows with Reach, saves key frames, plays them as sequences and
     bakes them (keeping this PC's own key frames, sequence and baked files as they were).
     The owner's direction (with reference photos): her back straight or arched in, not
     rounded, her shoulders and head up; one leg straight. So she leans by `_hinge`: "Whole
     body" tipped at her hips, her lower back arched in, her upper back straight above it, her
     neck and head lifted to keep her face toward you. `_legs` holds her legs under her
     whatever her body does: her left knee straight (175 degrees, her weight on it, its foot
     flat), her right relaxed (150, its foot 6 cm behind on its toes), each ankle where it
     stood across her (a third of a sideways Body move slants the legs, popping her hip), her
     body raised or lowered to keep her left ankle at the floor. The searches pick how far
     in her hands go and how far back her hips go for straight arms (`_straight_arms`), the
     hip bend for her elbows on the glass (`_fit_elbows`: 65 degrees), and the hand's spot
     and sway for the side lean (12 degrees, arm 176). The desk stays 1 m high: lower (0.9
     was tried) helps the straight-arm lean but makes the elbow lean fold further and leaves
     the side lean's hand 8 cm short of the glass standing upright (her hips are at 1.05 m).
     The desk contact lays her hands flat as they play; checked part way into each: palms 2
     to 3 cm over the glass, elbows on it. Rerun it after changing her rig, the desk or her
     spot, then rebuild.
   - **Her arms push her breasts aside** (`guest_poser._arm_breast`, in the gravity modifier
     after gravity and jiggle, before the desk): each breast a ball (`BREAST_R` 6 cm, its middle
     `BREAST_AHEAD` 1.5 cm ahead of its bone), each upper arm and forearm a capsule (`ARM_R`
     4.5 and 3.5 cm), the breast moved off by the overlap (`ARM_PUSH` 5 cm at most). Standing,
     her arms stay 16 cm or more from them, so it only acts in poses like the elbows one (her
     arms had been 2 to 3 cm into them). That pose also pulls her elbows wider
     (`ELBOW_OUT` 30 cm in the generator; 60% of it for the chin's arm). A few distance checks
     a frame, while she's seen.
   - **Thumbs**: a hand coming down flat on the desk had its thumb straightened to her rest pose,
     which lays it along the index finger, so it pointed ahead under it; the desk contact now
     swings it out (`THUMB_OUT` 25 degrees, Spread's axis: about 45 degrees off the index finger,
     its tip 8 mm over the glass). The chin fist's thumb stuck out past her knuckles (Curl and
     Spread swing a thumb about its own knuckle, so no setting wraps it): the generator now poses
     its bones (`_fist_thumb`): its end joints bent till it's the right length, its base turned
     to put its tip on the outside of the middle finger's middle bone and rolled to lay its last
     joint by the index finger's. Close-ups: `secret_fidget_lean_hand_l` / `_r`,
     `secret_fidget_chin_hand_r`, `secret_fidget_chin_side_hand_r` (8 degree view at the hand),
     `secret_fidget_lean_hands`, `_elbows_hands`, `_chin_hands`, `_side_hands` (wider).
   - **The elbows pose's hands** lie flat side by side (they used to meet inside each other):
     `_fit_flat` searches the wrists' spacing and the fingers' turn in for the least wrist bend
     with every bone of one hand 3 cm (`HANDS_GAP`) from the other's: 8 cm out each side,
     turned in 25 degrees, 3.8 cm apart. The chin pose's left hand keeps that place.
   - **Sway**: the hands lean and the side leans rock her shoulders gently, twice each way, after
     she first settles (`_sway_keys`: chest and upper chest twisted 4 and 3 degrees, the
     collarbones 4 more, her head turned back to stay on you, her hands re-planted), to set
     her breasts moving; about 3 cm fore and aft at the shoulders, 3.4 s added to each.
   - **Changing a baked fidget on the headset**: each baked file keeps the key frames and steps
     it was made from (its `source` meta, set by `guest_anim.bake`; the left side lean now has
     real mirrored key frames, not mirror flags). Tune, Guest fidgets: pick it, "Edit it" (its
     key frames are added after yours and the sequence becomes its steps); pick a step and she
     shows its key frame; change her (Guest pose rows), "Replace with this", "Play / stop";
     "Bake it" (labelled "remakes <name>") saves `user://guest_baked/<name>.res`, which plays
     in place of the project's on that headset, and prints the adb command to copy it into
     `models/npcobserver/baked/`. "Delete it" on it goes back to the project's. Your own
     fidgets: "Edit it" loads their steps, "Keep as fidget" puts them back. Rerunning
     `tests/_desk_fidgets.gd` overwrites the project's fidgets (not those in `OWNERS`, below).
     The PowerShell `>` in that adb command corrupts a binary file: run it through `cmd /c "..."`.
   - **Edit it, again** (owner, 2026-12-10: every "Edit it" added the fidget's key frames again,
     so the list only grew): a baked fidget's key frames in your list are marked as its copies
     (`fidget`, `fidget_key` in each, kept by "Replace with this", left out of a bake), and
     "Edit it" takes you back to them, your changes kept (`guest_anim._copies_of`; key frames
     from before the marks are found as the sequence's, if it's that fidget's steps, or as the
     last run exactly like its own). "Edit it, from the start" puts them back as its file has
     them, still adding none. Which fidget you're changing is saved in `guest_sequence.json`
     (`editing`, `editing_own`), so "Bake it" still remakes it after a restart or a redeploy
     (before, it then made a new `baked_n`).
   - **Remove duplicates** (Guest pose, `guest_poser.remove_duplicates`): key frames that look
     the same as another (`_look`: all but the number, when and from where it was saved, and
     the marks) become one, the rest numbered again, and the sequence's and your fidgets' steps
     follow (`guest_anim.keys_used`, `keys_renumbered`), so nothing plays differently. Kept
     apart: a baked fidget's marked copies (one per fidget and key frame), and the ones a step
     uses from the marked ones, so changing one never changes another; an unused copy goes into
     whichever is kept. The owner's headset list (2026-12-10) goes from 33 to 21.
   - **The owner's own fidgets** (2026-12-10): `models/npcobserver/baked/desk_elbows.res` is the
     owner's, changed and baked on the headset (their breasts lifted and fuller: it has
     position tracks on the rib roots and scale tracks on the breasts, 116 tracks) and copied in.
     `tests/_desk_fidgets.gd` lists such fidgets in `OWNERS` and doesn't save over them (unless
     run with `--all`). To make another headset bake the standard: copy it from
     `files/guest_baked/<name>.res` on the headset (adb exec-out run-as ... cat, binary-safe:
     Git Bash, or `cmd /c` in PowerShell, not PowerShell's `>`), check it loads (length,
     tracks, its `source` meta, no NaN keys), put it over the project's and add it to `OWNERS`.
   - **Axis lines** (owner, 2026-12-10: on a hand, Turn and Tilt seemed to turn it the same way):
     while she's paused, the part picked shows, from its joint, a line for each turn slider
     (Bend red, Turn green, Tilt blue; their rows say so) along the axis that slider turns it
     about now, with a curved arrow the way a positive value turns (`guest_poser._update_axes`,
     "Axis lines on the part, paused" turns them off). Not on fingers or thumbs (Curl and Spread
     move them). Drawn over her (no depth test), 12 to 30 cm long by the part's bone, one
     ImmediateMesh (about 700 triangles) drawn again only when the part, its turn or where she
     stands changes. The three sliders are one Euler turn (YXZ), so Bend's axis turns with Turn
     and Tilt's with both (and at Bend +-90 Tilt's lies on Turn's). Where a joint's limits hold it
     (`_free`: the part's turn and limits worked out at its value and 2 degrees on), a line
     shows the way that slider does turn it, greyed if it turns it less than half as far. The
     owner's case: the right hand at Turn 118, Tilt 159 (key frame 15) is far past the wrist's
     range (75 to 85 degrees one way, 30 the other, 60 of twist), so Bend and Tilt only twist it
     about the forearm, as Turn does the other way: the grey lines lie along the green one.
   - **Own axes for arms and legs** (owner, 2026-12-10: to get a hand to turn as expected they had
     to push Bend far over first): the sliders were about her body's x, y and z, so what each did
     to a joint changed with where the limb pointed (a hanging hand: Turn twisted it; a hand
     ahead on the desk: Turn swung it side to side, the wrist's smallest range). Her
     collarbones, upper arms, forearms, hands, thighs, calves, feet and toes (`OWN_AXES`) now
     turn about their own axes as paused, the ones their joint limits use (`_own`, set up in
     `_setup_limits` from each limit's front e1 and side e2, or a hinge's bend and lean, in the
     bone's own frame; `_own_axes`, `_turn_of`): Bend swings it toward its front (a hand toward
     its palm, an arm or thigh forward, an elbow or knee bending, a foot or toes up), Tilt
     sideways (a hand toward its thumb, an arm or leg out from her side), Turn twists it along
     its length. Bend and Tilt are one swing (their sum as a rotation vector, so neither changes
     the other's way), after the twist. Left and right mirror (the twist's axis points back up
     the limb on one side; the axis lines draw it down the limb anyway, the curved arrow the
     right way). Her body, head, jaw, eyes and breasts keep the YXZ Euler turn. 0 is still her
     pose as paused or loaded, and saved key frames keep their pose, so nothing saved changes.
     `tests/_desk_fidgets.gd` sets `own_axes = false` (its turns were made about her axes), so
     the desk fidgets come out the same. A scratch test: every arm and leg slider at +6 degrees
     from her clip swings the part toward its front or side or twists it in place (6.0 degrees,
     0.0 off its drawn line), and Tilt still swings sideways after Bend 30.
   - **Breasts left lifted after a fidget** (owner, 2026-12-10): her clip turns and moves neither
     breast bone nor its rib root (`CC_Base_*_Breast`, `*_RibsTwist`), so they stay as last
     set. "Play it" while paused in a pose with her breasts changed: the way back put them where
     they were when it began, so the lift stayed in her clip until Play / Pause (which puts
     every bone at rest first). Fixed by the same change as the toes above (bones her clip doesn't
     move go back to their rest). Up to 15 cm before, 0.05 cm after, by every way back (a scratch
     test compares her breasts after the modifiers with Play / Pause's at the same clip time).
   - **Her feet and calves after a fidget** (owner, 2026-12-10: misplaced and stretched): three
     causes, all fixed.
     - The mirror (`guest_anim._mirror_pose`, used by mirrored steps and Mirror pose) placed each
       bone at its twin's place reflected, but turned it by its twin's turn from rest, mirrored;
       her rig's left and right bones don't face as mirror images, so the two disagreed and the
       left side lean (its key frames mirrored) carried 85 position tracks, her left calf 13 cm
       off her thigh. Now a bone keeps its rest place, moved only as its twin is moved from its
       own (the root alone is reflected): the left lean has none again.
     - Coming back from a fidget, the bones her clip doesn't move (her toes, the toe base helper
       bones...) kept their values from when it began, so after one played while she was paused
       in a pose you were changing, they kept that pose in her clip. They go back to their rest now.
     - In her clip, a step that reached her calf under the desk's edge slid her whole body back
       (up to 3.8 cm, at once), feet and all: `SecretDesk.Shape.clear` took everything under
       the top as desk. It only counts the top and the apron now (0 cm since).
     Checked by scratch tests: every bone's offset from its parent through each fidget and 30 s
     after, the baked files' position tracks, and a bent toe left from a paused pose.
   - **Hands onto the desk, eased**: the desk contact used to flatten and lift a hand fully the
     frame it counted as touching (from the side, or under the top, it snapped up and turned up
     to 92 degrees in one frame). Each hand's and elbow's contact now has a weight eased in and
     out (`_ease`, smoothstep) over `contact_ease` (0.12 s; Tune, Guest pose: "Hands onto the
     desk, over"), scaling the turn, the fingers, the thumb and the lifts; just seen again, it's
     straight on. Measured at 90 fps: at most 13 degrees a frame.
   - **The elbows pose's fingers** are relaxed (Curl 10, Spread 6, as the hands lean's): at Curl
     30 the contact lifting each off the glass crossed them like claws. Close-ups:
     `secret_fidget_elbows_hand_l` / `_r`.
   - **Her panel** grew a few rows (to 28 a column, 1.79 m tall) when these rows came, rather
     than scroll.
   - **Breast contact rows** (Tune, Guest breasts; not part of a pose): "Size against arms and
     desk" (6 cm), "Arm thickness" (4.5 cm, the forearm 0.78 of it), "Arms push aside, most"
     (5 cm), with Gravity and Jiggle as before.
   - **When she fidgets** (`guest_anim.clip_ended`, called by secret_guest.gd where her clip
     loops): her own 22.5 s clip is what she does; a fidget only starts as it comes round to its
     end, after 1 to 2 whole plays of it (Tune, Guest fidgets: "Clip plays between, fewest" /
     "most"; this replaced the 8 to 20 s timer, which cut into her clip and had her at the desk
     about half the time), never the same fidget twice running; after it she blends back to that
     pose and her clip goes round once more before the next can start. Checked over 3 simulated
     minutes: 4 fidgets, each at the clip's end, 21 s or more of her clip before each.
   - **Her ponytail** (`secret_guest._loose_tail`): the model has it all on her head bone, so
     lifting her head as she bent forward swung its lower end into her back. As she's made,
     its weights now go over from her head to her upper chest's bone (Spine02) down the 20 cm
     under her skull (`TAIL_FADE`), so it lies down her back and moves with it. Once at
     startup, nothing per frame; her ghost has no hair, so it's left as it is.
   - `guest_anim.show_fidget(name, t)` holds a fidget at t seconds for screenshots; shots
     `secret_fidget_lean`, `_lean_side`, `_lean_deep`, `_elbows`, `_elbows_front`, `_chin`,
     `_side`, `_side_left`. Not on
     the headset yet.
57. **Three outfits and the cellar's secret bottle (2026-12-10, branch `secret-room-guest`)**: the
   owner wanted a second and third outfit for the guest, changed by spinning a secret wine bottle
   on the cellar's rack, setting the outfits up on the Tune page on the headset.
   - **Outfits** (`guest_outfit.gd`): `outfits` holds three; the first is `look` as written, the
     others `OTHER_OUTFITS`' changes on it (the owner set all three up on the headset and they were
     copied in on 2026-12-10: a green top over a dark red skirt, a red off-the-shoulder top and skirt,
     and a black net top over a sheer white skirt). `look` is the worn one's dictionary itself, so the Tune rows show
     and change that one; `wear(i)` swaps it and refits (on the worker thread, as any change).
     The Tune page's first "Guest outfit" row picks the one she wears (property `wearing`: `worn`
     is a declared var, and `set()` on a declared var never reaches `_set`), and tells everyone
     (`on_worn`, set by secret_room.gd). "Outfit back to the project's" drops the worn one's saved
     changes.
   - **Saved on the headset**: every change is saved a second after it's made to
     `user://guest_outfits.json` (on the Quest `files/guest_outfits.json`): per outfit, only the
     settings that differ from the project's, so later project changes to the rest come through.
     To make the owner's outfits everyone's: `adb exec-out run-as com.homebrew.hangoutmansion cat
     files/guest_outfits.json`, write the first's values into `look` and the others' into
     `OTHER_OUTFITS` (as changes from the new `look`), then reset them on the headset (or
     delete the file). Which outfit she wears isn't saved: she starts in the first.
   - **The secret bottle** (`secret_cellar.gd`): the wine bottle lying nearest `SECRET_NEAR` (the
     south rack, by the door, about 1.45 m up) is taken out of the merged bottle mesh
     (`Bottles.secret`; the bottles lying are now gathered first and built at `instance`, so the
     random ones round it are as they were) and built as its own mesh, "SecretBottle" (its axis
     its +y), with a crimson foil and a label only 140 degrees round it, navy with a crimson band
     (the secret book's colours), 1.2 mm off the glass, so a turn shows. The mansion keeps it
     (`secret_bottle`, the third thing `SecretCellar.build` returns, also on the Debug switch's
     list). Its label says "Chardon Marie" over "1969" in gold copperplate (`SECRET_TEXT`; Pinyon
     Script, fonts/, OFL): Godot's `TextMesh` outlines of each line (front faces only), bent round
     the bottle 0.8 mm off the label and merged into its mesh as a shiny foil part
     (`Bottles._lettering`), so no texture and no draw call of its own. The script is made bolder
     by drawing each line 7 times, nudged 0.35 mm round a ring (`SECRET_BOLD`, `BOLD_STAMPS`;
     Godot's own embolden makes the script's loops overlap and TextMesh drops those glyphs), with
     coarse curves (`curve_step` 4) to keep the count down. Lying in the rack its letters' tops
     point to the neck (out of the rack), as a real bottle's. One more draw call while the room can
     be seen, about 9,000 triangles (the lettering 8,700).
   - **Turning it** (`secret_room.gd`, `BottleGrab`, a grabbable with no mesh, so room_cull still
     sorts the bottle into the room): grabbed within 3 cm of its body or neck, it turns about its
     own axis as the hand twists (`_twist`: the glove's x axis round the bottle's axis, its z if
     the x lies along it), in place; every quarter turn from where it was taken hold of
     (`BOTTLE_CLICK`) a click (blip, a buzz) and her next outfit, or the one before turning back.
     Let go 30 cm from where it took hold. `sr_out` {o: outfit, d: +1 / -1, or 0 from the Tune
     page} tells everyone: they put it on and their bottle turns the quarter turn (unless held
     there); `sr_full` carries `o` for joiners. Its `_process` work only runs while it's held or
     still turning.
   - Tests: a scratch test (a stand-in hand and net) checks the grab, the turn in place (60
     degrees: no click yet), a click at 90 (outfit, message, buzz), two clicks back, letting go,
     a remote click turning ours, `sr_full`, the Tune row, the saving and Reset; the multiplayer
     test has two new checks (Alice twists it, Bob sees the outfit and his bottle turn; the Tune
     row back), not run yet. Shots of the bottle and the three outfits looked right.

58. **Eye contact (2026-12-10, branch `secret-room-guest`)**: the owner wanted the secret room
   guest to look at them more: now and then, even during her clip and fidgets, she meets a
   player's eyes, and the look breaks if her animation turns her head away or tips it down.
   - `guest_look.gd`, a SkeletonModifier3D on her skeleton, added after the poser's gravity so it
     turns her final pose (and, like gravity, is never in a key frame or a bake). Every `GAP`
     (0.5-1.5 s; first 2.5-7, the owner wanted her looking twice as often) it picks a player
     whose head is in the secret room (`secret_guest._people_in_room`:
     "me" and other players' avatar heads; "me" first `ME_FIRST` of the time) if her head, as
     animated, faces within `START_TURN` (55 degrees) of them and tips down less than about 20
     degrees, and holds it `HOLD` (2.5-4.5 s). Her neck turns 30% of the way (at most 0.3 rad),
     her head 80% of the rest (at most 0.6), her eyes the rest (at most 0.4 each, each eye aimed
     at the player's head on its own), the eyes fast (`EYE_RATE`) and the head after
     (`HEAD_RATE`). Past `BREAK_TURN` (75 degrees) or about 25 degrees down it lets go and waits
     for the next. Local only, like her clip: each headset picks for itself.
   - Off while she's hidden, while her clip is still for screenshots and while she's paused for
     posing (secret_guest.gd sets `active`); "Eye contact" on her panel's "Guest pose" rows turns
     it off. Cost: a few vector sums a frame while seen, 4 bones turned while she looks.
   - Test (scratch): from 1.5 m in front of her, her eyes on the camera (median 0 degrees off
     after the modifier), the switch, turning her away breaks it and starts none, the down limits,
     paused, and no one to look at from the lounge. Close-up shots with it on and off looked right.
   - The owner's reworked `desk_elbows` bake was copied in from the headset the same day, then
     their `desk_side_lean_left` and `desk_side_lean_right` (all three in `OWNERS` in
     tests/_desk_fidgets.gd, so the generator leaves them alone).

59. **The secret room's marble floor (2026-12-10)**: its wooden floor is now one continuous slab
   of white marble with gold veins, the archway's white (the owner turned down a tiled look, then
   slab seams). `Kit.tex("marble")` (`Kit._marble_make`) makes it in colour, 1024 px, seamless,
   repeating every 3.5 m (`SECRET_MARBLE`): the veins are where a warped noise crosses its
   middle (natural, branching lines; thresholding ridged noise gave blobs, and a turbulent sine
   wave a contour map), their width in pixels from the noise's slope (else they swell into blobs
   where it's flat); the main ones from a noise stretched 2:1 so they flow down the room, fading
   and swelling; finer ones wander between; soft grey clouds and halos. The noises are made at a
   quarter size and enlarged as floats (8-bit steps made the vein edges stripy). Making it takes
   about 1 s on the PC (a few on the Quest, once, at startup): it's kept in
   `user://marble_gold_v2.png` (`MARBLE_CACHE`; rename it when you change how it's made) and
   loaded after that. Its material is world triplanar (so it merges). Cost: one texture
   (about 5.6 MB with mipmaps), no draw calls. From inside with the bookshelf shut a
   strip of grass showed just inside it: the two rooms' floors meet at z -7, in the middle of the
   40 cm opening, and with the gate shut room_cull doesn't draw the lounge, so its half of the
   opening went and the ground under the house showed. Now a strip of the marble runs from this
   room's wall face (z -7.215) to the lounge's (-6.8) between the jambs, 2 mm proud (no face in
   either floor's plane; its edge reads as a threshold). Its middle is just inside the secret room,
   so `merge_static` merges it into that room's floor and room_cull culls it with the room: from
   the lounge with the bookshelf shut it isn't drawn. Checked: shots from inside (shut, culling
   on), from the lounge (shut and open), and `--zfight` (55 before and after).
60. **The hops fidget (2026-12-10)**: the owner asked for a new fidget for everyone: from
   standing, three little hops that set her body jiggling, smiling and tossing her hair.
   `stand_hops` (models/npcobserver/baked/, 5.3 s), made by tests/_desk_fidgets.gd (`_hops`;
   `--only=stand_hops` makes it alone) from 5 key frames, so "Edit it" works on it: a crouch
   (hips 9 cm down and 3 cm back, leaning 8 degrees, each foot reached back to where it stood,
   flat as it stood), three tops (toes pointed, toes and heels 5 cm off the floor, arms out and
   bouncing, laughing), the second with her head over to her right and the third tossed back
   to her left, and a last toss standing (head flicked back over to her right, chin up, a big
   smile). Blends of 0.2 s between crouch and top (eased, so she stops at the bottom and the
   top as a real hop does): about 2.5 hops a second. Her feet never go more than 1 cm under
   where they stood (bones, sampled every 0.1 s).
   - Her hair has no bones (it's fixed to her head), so the toss is her head's.
   - The jiggle is the poser's spring, not key frames. A hop's push (about 2.4 g) would lag her
     breasts 15 cm or more, and the old limit only cut off what was shown at `JIGGLE_MAX` (3
     cm), so they sat at the limit and flicked across in two frames (4 cm in one frame).
     `_spring` now stops the weight itself at the limit (its speed away from it dropped) and it
     springs back from there: the biggest jump in a frame is 1.9 cm in the hops; the desk
     fidgets barely change (they mostly stay under the limit).
   - Shot `secret_fidget_hops` (the top of the first hop).
   - The owner then reworked it on the headset (4.77 s, smaller hops); that bake was copied in
     the same day and is in `OWNERS`. Rebaked again by the owner on 2026-12-11 (1.97 s, 4 key
     frames, 7 steps) and copied in: its feet at most 4 mm under where she stood, the jiggle
     still reaching its limit.
61. **A two-hand shimmy and layered fidgets (2026-12-14, branch `guest-fidgets`)**: the owner
   found the two-hand lean's shoulder sway unnatural (her upper arms seemed to turn) and asked
   for a quick shimmy to start her breasts jiggling, plus more natural fidgets for the secret
   room guest and the hot tub guests: "lots of parts of the body moving at once", with
   overshoot and corrections, like her own clip.
   - **Shimmy** (`tests/_desk_fidgets.gd` `_shimmy_keys`, **off**: `SHIMMY_ON` is false, so the
     baked `desk_hands_lean` keeps its old sway; the owner reviewed it and wants more work on it
     before it goes in): a breath in, then
     each shoulder in turn pushed forward and down toward its hand (`SHIMMY`: the collarbone the
     most, the chest a little, hips and waist the other way, the head kept on you), three sizes
     dying away (`SHIMMY_AMP`), about 3 swings a second (near the jiggle's 2.6 Hz), smiling. With
     her arms near straight a shoulder can't go back (8 mm of slack), so only the forward one
     moves. The arms aren't solved again by Reach (that twisted the upper arms): `_keep_arms`
     keeps each arm in the plane it has in the planted pose, its elbow worked out from the
     shoulder's new place and the wrist's old one, the upper arm and forearm swung by the least
     turn, the hand as it was (wrists within 8 mm). Careful: the poser's Chest +y turn takes her
     left shoulder back, so the chest twist has to go the other way from the collarbone push.
   - **Layered fidgets** for the secret room guest (`tests/_layered_fidgets.gd`, baked into
     `models/npcobserver/baked/` like the desk ones): `stand_glance_back`, `stand_hair_tuck`,
     `stand_giggle`, `stand_hip_sway` (approved by the owner; after two reviews the giggle's raised hand
     sits lower and its wrist is straight: "L wrist" lines the hand up with its forearm after
     Reach places it, then lifts it toward the ceiling, since Reach keeps the hand's earlier turn
     and "L hand" alone barely moved it; `--wrist` prints the wrist's angles). `_neck_roll` is written but not baked: the
     owner wants more work on it first. A fidget is a list of beats (a time and
     the turns parts head for); every part follows on a spring of its own (`SPRINGS`: speed,
     damping, delay), so hips lead and chest, shoulders, arms and hands follow later and looser,
     or eyes and head lead a turn; "Body" moves her, "L/R reach" put a hand somewhere (a weight
     on a spring, an anchor bone, a place in her axes, an elbow pull), "face:<preset>" mixes
     expressions and "blink" lists blinks (her own blinks and eye contact are off while a
     fidget plays, so they're baked in). Each frame is posed with the poser's controls, kept and
     made into an Animation as `guest_anim.bake` does; its `source` for "Edit it" is a key frame
     per beat with eased steps (a simpler version, not the springs).
   - **Hot tub guests** (`hot_tub_guest.gd` `LAYERED`, `_layered(phase)`): the same idea live,
     per part an analytic spring step (`_spring_step`) on and off, plus wobbles that die away
     ("shakes"), a smile and blinks; phase "body" before arms and legs are posed (so hands stay
     on the lip or thigh), "head" after her look. New kinds: the teal guest's "laugh", the lip
     guest's "glance", the bather's "sigh" (in their fidget lists and times).
   - Reviewed with GIFs filmed on the PC (a scratch recorder: `--fixed-fps 20`, raw frames, a
     small GIF encoder in Node; the chat showed GIFs as stills, so a private claude.ai page
     played them from JPEG frame sheets); none of it tried on the headset yet.
62. **Backyard games (2026-12-14)**: the owner asked for a panel on the lawn to swap between
    games (bocce, ladder ball, beer pong from USA vs Vietnam, beer darts, disc golf), all
    really working for two players, with the score kept and shown. After watching the films the
    owner asked for bocce to be open rather than on a court, for disc flights to be physically
    accurate (curve, drift and fall away by their angle), and for the board to show each side's
    score per turn in a two-row table (no turn counter). `src/games/lawn/` (section
    5, "Backyard games"): a stand by the stepping stones with a button per game, New game,
    Return all and the game's rules, and a scoreboard beside the lane (a table of turns). Cornhole stays
    `props.gd`'s boards and bags, now scored (3 in the hole, 1 on the board, cancellation, to
    21) and put away while another game is on. Bocce is open play anywhere on the lawn; ladder ball
    a ladder at the far end and bolas that wrap round its rungs; beer pong a table with ten
    cups a side (the pong rules: balls back, bounce shots, redemption, overtime); beer darts
    two cans on posts; disc golf three par-3 holes round the lawn (the hot tub deck is out of
    bounds) and a stroke count per hole.
   - Played on the PC by a scratch script with a pretend hand; films of each game sent to the
     owner. Not yet tried on the headset: throw strength (`THROW_BOOST`), how easy the bolas
     catch, and the disc's flight need a feel test there.
   - `tests/_multi.gd` `_test_lawn`: the stand's choice reaches the other player, a cup sunk
     by one is gone for both, New game from a guest's stand racks it again.
63. **Own music for everyone, search, the queue and album art (2026-12-14)**. The owner asked
    for up to 3000 of their own MP3s, for friends to hear them too, a search by title or
    artist, a queue and album art. The library now reads subfolders and ID3 tags
    (music_library.gd); an own song is sent to the room through the relay while it plays
    (song_share.gd, binary kind 2); the queue is shared and kept by the host; the menu got a
    Songs page, opened from Music > Search songs (search with a keyboard, results with play
    / + Q, the queue); a now-playing screen hangs on the wall to the jukebox's right with the
    album art (album_art.gd: the file's cover, else iTunes Search). "My music" now shuffles. Spotify was looked at and left
    out: its audio can't be played through the app or passed to friends. The test has 14 new
    checks (tags and folder names, search, sending both ways, the full state, the queue and
    Skip, an own song ending, the Songs page, a leaver's songs leaving the queue).
    push-music.ps1 copies MP3s from a PC or NAS folder onto the Quest over adb (the headset
    didn't show up in File Explorer over USB).
    On the headset every song first said "Couldn't read": READ_MEDIA_AUDIO lets the app list
    the Music folder, but Godot opens files by path, which needs "All files access"
    (`permissions/manage_external_storage`). deploy.ps1 and push-music.ps1 grant it with
    `appops set --uid ... MANAGE_EXTERNAL_STORAGE allow`; without it, jukebox.gd's
    `_ask_all_files` asks once (Android's settings page) when a song can't be read.

64. **Speakers in step, out of the way, and in the secret room (2026-12-15)**. The owner heard
    speakers playing their song a little out of step with each other, and asked for the song
    to play once, for the yard speakers to sit on the ground out of the way, a more realistic
    speaker, and speakers in the secret room's ceiling. One player now (`_mix`, section 5);
    the stand speakers became `add_ground_speaker` (patio 2, yard 4 at the hedges); the ceiling
    speakers got a trim ring and a domed perforated grille matched to their ceiling, and the
    secret room has four (the lounge zone's, VIS_SECRET, a 9 m reach). The stands' Play / Next
    buttons went with them (the menu's Music page and the jukebox have them). New views:
    `speaker_yard`, `speaker_yard_close`, `speaker_yard_low`, `speaker_yard_far`,
    `speaker_patio`, `speakers_secret`.
    The laser also stopped vanishing on the Songs page: Button3D, Slider3D and the menu's Grip
    set their collider on entering the tree too (the hidden typing pane's keys had kept theirs
    and caught it unseen), the laser looks past hidden targets, and the menu's back
    (`PanelHit`) catches it between buttons.

65. **No hitch when the cake splats (2026-12-15)**. The owner saw a big frame drop as the cake
    splatted. `props._crumbs` made a new GPUParticles3D with a new process material and a new
    lit, alpha-scissor billboard material every time, so the Quest compiled their shaders (and
    Kit.safe_lighting's lit copy) on the spot. `_crumb_parts()` now makes them once at setup
    (the draw material unshaded), each splat's emitter shares them (`_make_crumbs`; a new node
    each time, so room_cull never sorts it into a room), and one crumb is burst at your feet
    1.5 s after the start so the shaders compile while loading. The test checks a splat's
    crumbs use the startup materials. Any new effect made mid-game should do the same: make
    its materials up front and use them once early.

66. **Stands back, real drivers, muffling and a speaker by the steps (2026-12-15)**. The owner
    wanted the patio's stand speakers back, visible woofers and tweeters instead of grilles,
    the old muffling between rooms back and stronger, the secret room on the lounge's volume
    (it already was; the test checks it), a yard speaker by the steps down from the patio, and
    Prev / Play / Next on every speaker. See section 5 (Speaker zones, Muffling). New views:
    `speaker_patio_close`, `speaker_yard_gate`.

67. **A-Z on the Songs page, a lighter muffle (2026-12-15)**. A column of # and A-Z buttons
    down the Songs page's left side, outside the panel (`menu._build_letters`): a letter jumps
    the list to the first song filed under it (`Jukebox.letter_start`; `search` now keeps the
    jukebox's own songs in the same artist, album, title order), and letters with no songs are
    dimmed. Button3D takes a text height (`text_h`) for the single letters. The menu's title
    moved right (it ran past the panel's left edge). Through walls the music is now 800 Hz and
    5 dB down (was 650 Hz, 6 dB).

68. **Diving boards on legs, a 40 ft board, springs (2026-12-15)**. The owner wanted the solid
    bases gone (legs that don't block the view), the ladders' rungs only up to the decks' lips
    (open to step forward onto them), a 40 ft board round the corner of the pool reached from
    the 20 ft one, and all three as bouncy springboards with a springy sound. See Diving tower in
    section 5. New views: `dive_east`, `dive_walk`, `dive_peak`, `dive_legs`. Then the legs
    became curved concrete pedestals, after the owner's photos of real dive towers.

---

## 7. Gotchas

- **Black squares on the Quest where a light is behind a surface**: Godot's default specular
  normalizes view + light in 16-bit and gets NaN when they cancel (history item 22). Every lit
  material is made safe as it enters the tree (`Kit.safe_lighting`); a new custom shader
  needs nothing, but don't turn `specular_mode` back on in code, and don't give a shader its
  own `light()` without guarding the normalize.
- **One-shot GPU particles**: `fire.gd`'s `_emitter` sets `preprocess` to the lifetime, which a
  one-shot must not have (the whole burst plays out before it's drawn): set it back to 0. And
  GPU particles out of view aren't simulated, so a screenshot view must start a burst after
  the camera is in place (see `fire_pit_sparks` in main.gd). Particle turbulence steers the
  velocity toward its noise, so keep its influence tiny on anything meant to fly far.
- **Quest rendering**: MSAA 2x is on (4x until history item 34) and needs foveation OFF (level 0, dynamic off); MSAA plus
  any foveation gives a grey screen. If the headset
  shows something the desktop doesn't, use `screenshot.ps1` plus the Stats log.
- **Performance**: the Quest 3 is **draw-call bound**.
  - The detail pass first brought it to 488 draw calls at 73 fps.
    `Kit.merge_static()` (called at the end of `mansion.build()` and for the props'
    fixtures) merges static meshes per material per room. That brought it to 56–124 draw calls
    at a steady 90 fps.
  - Anything built in `mansion.gd` is merged automatically unless it's under a node in the skip
    list (fires, the floats), uses a transparent or shader material, or is in a group of one.
    So things you need to move or animate after build must be skipped or live outside the
    mansion node.
  - Use MultiMesh for anything repeated, avoid shadows (all lights have them off), and keep
    transparent overdraw low.
  - Check the Stats log line after big additions (it includes how many visuals the room culling
    hides). In the headset, menu > Debug has a live monitor and switches that turn costly things
    off one at a time (history item 29).
  - **Room culling** (`room_cull.gd`, history item 7) sorts visuals into rooms once, at startup,
    by where they are then. A visual that later moves to another room must be a grabbable or be
    created after startup, or it may be hidden while in view. A visual that doesn't fit inside
    one room (within `SPILL`, 0.5 m) is never hidden (history item 17), so big meshes that
    span rooms or reach outdoors stay drawn. A new doorway between rooms, a
    window you can see through, or a room that doesn't open onto the hall breaks its
    assumptions: update the doorway list in `setup()`. Rooms also have a level (history
    item 25): ground, upper, or the tower (both); and the outdoors is a room of its own, culled
    only from upstairs. A visual's level comes from its height at startup.
  - **Screen-reading shaders** (`hint_screen_texture`) are very costly on the Quest with MSAA
    (about 20 fps). The hot tub water only uses one while your head is over its deck.
  - **Lights**: the mobile renderer lights each mesh with at most 8 omni lights, and every mesh
    pays in its fragment shader for each light whose range reaches it (on the layers in the
    light's `light_cull_mask`). `main._split_lights()` (history item 34) takes the outdoor
    layer off every light inside the house and the indoor layer off every light outside it, so
    an indoor lamp's reach doesn't light the lawn through the walls; and a lamp in one of the
    ground floor's rooms lights only that room's things (`main._room_layers`, the layers above),
    so none has more than 8 lamps in reach and the renderer drops none. A new light that needs
    to reach both sides must be made after `_split_lights` runs, or have it skipped. Matte
    materials take the lamps' light cheaply (`Kit.SAFE_LIGHT_MATTE`: diffuse and a flat sheen in
    place of the GGX highlight; the sun keeps its GGX). A light
    switched off at runtime should be hidden (`visible = false`, as the hot tub and the
    jukebox do), not left at zero energy.
  - **Per-frame scripts**: menu buttons (`Button3D`) sleep (`set_process(false)`) until a laser
    hovers or presses them. The hot tub guests' hand-on-the-lip solve is exact
    (`hot_tub_guest._on_lip`), not a search.
- **Two worlds in one tree in tests**: `tests/_multi.gd` runs two Mains with `own_world_3d`, so
  `get_tree().get_nodes_in_group(...)` returns nodes from both players. Filter with
  `main.is_ancestor_of(node)` or compare `get_world_3d()`.
- **Editing files**: PowerShell string `.Replace()` on multi-line text once corrupted tabs and
  quotes (a helper flattened arrays). Use a proper edit tool. When writing files from
  PowerShell 5.1, write UTF-8 *without* a BOM (`[IO.File]::WriteAllText(path, text, (New-Object Text.UTF8Encoding $false))`).
- **GDScript typing**: calling script methods on a variable typed as a native class (`Node`,
  `Node3D`) works dynamically. Avoid naming parameters `scale` and similar in Node3D scripts,
  because they shadow properties.
- **Labels** are unshaded and single-sided. Face them (`yaw`) toward where people stand.
- **Arcade**: each machine merges its own static meshes with `AK.merge()` and hides small
  details past 7 m (`AK.cull_small`). Nodes that move (flippers, the steering wheel, buttons
  with `press`) must be skipped. MultiMeshes are skipped by `cull_small` because their AABB is
  zero at build time. `--only=a,b` with `--shots` renders just the named shots, and each shot
  prints its draw-call count.
- **Bartender model**: the FBX import warns about missing TGA textures. That's expected:
  materials are assigned in `bartender.gd` from the 1024 px PNGs.
- **Props state**: when a prop is restored or teleported, reset transient physics state (e.g.
  `last_speed`), or a hidden cake splats again the moment it reappears.

---

## 8. Ideas and next steps (owner's wishes)

- **Skin tone setting** for the hands (the owner said "eventually we'll add settings for race,
  but just start with Caucasian"). `HandModel.set_skin()` is ready; it needs a Me-page option
  and a network field in `hello`.
- Look at other VR hangout apps (Rec Room, Horizon Worlds, Bigscreen, VRChat worlds) for more
  backyard and party activities: e.g. a TV or projector, a dance floor with lights. (Beer pong,
  beer darts and more are on the lawn now: history item 62.)
- **NPCs in the hot tub**: three guests are in: the bather on the left bench (`hot_tub_bather.gd`,
  history item 11, which replaced the code-dressed base mesh of item 8), the realistic one on
  the back-right bench (`hot_tub_guest.gd`, item 9), and one sitting on the lip
  (`hot_tub_sitter.gd`, item 10).
- Hands still pass through things. Better grab poses per object (wrap fingers around a can)
  would add realism.
- **Upstairs**: the hallway has no rooms off it yet; doors off its run south (over the lounge)
  or a room over the Grand Hall's south side would fit. A new room up there needs a culling
  room (level 1) in `room_cull.setup()` and its own lamps on VIS_UPPER.
- **Diving** (history item 32): try the hand-over-hand climb, the 6 m drop and the underwater
  view on the headset. Ideas: a bounce off the springboard, a slide, swimming strokes with the
  arms instead of the stick.
- Possibly a forearm or sleeve to the elbow, and a more human avatar body for friends (still a
  capsule and a head sphere).
- Test with two real headsets in different places (only tested in-process so far). The voice
  mic level and echo on the Quest are still unverified.
