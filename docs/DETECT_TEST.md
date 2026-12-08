# Detect Test: handheld objects from the Quest's cameras

A separate test APK, "Detect Test" (`com.homebrew.hangoutmansion.detecttest`). It answers two
questions before anything goes into the mansion:

1. Do the Quest 3's front cameras keep delivering frames when passthrough isn't visible (a VR app)?
2. Can an on-headset detector spot a can, cup, glass or phone **in your hand** reliably enough to
   put a matching model in your virtual hand?

It installs next to Sam and Dean Worldwide. What works here also runs in the mansion, as **real
drinks** (see "Real drinks in the mansion" below): both use the same detection code
(`drink_tracker.gd`), so tuning it here tunes the mansion too.

## Results so far (first headset run, 2026-12-05)

- **The camera runs in plain VR.** Camera fps was the same in VR (opaque), Hidden and MR, so
  the mansion needs no passthrough tricks to use it.
- **Camera fps fell as detection got more frequent** (about 30 fps at 100 ms, 45 at 200 ms,
  50 at 333 ms). Detection ran on the thread that receives frames. It now has its own thread,
  so the camera should hold its full rate at any setting.
- **Pose 2 ("lens inverse") lines the crosses up with your hands.** It's now the default.
  Camera2's `LENS_POSE_ROTATION` on the Quest is the inverse of the camera-to-head rotation.
- **Detector time: about 56 ms per frame on the CPU** (90% of frames under 63 ms), the same
  in crop mode.
- **Phones are recognised well** ("cell phone"). **Cans, cups and glasses are not told apart**:
  a can is mostly "bottle", an opaque cup "bottle" or "cup", a clear glass anything from "cup"
  to "potted plant". So the detector now only says "a drink is in your hand", and **which**
  drink comes from what you teach it (below).
- Recenter and neighbouring buttons fired by accident. A button now only presses when your
  fingertip comes at it from the front.

**Second run (teaching, 2026-12-05):**

- Teaching worked: after teaching, a held can matched at 0.77-0.92 and a glass at 0.67-0.70.
- Most failures were **holds dropping after 1-3 s with "hand opened"** while still holding.
  Grip was measured as fingertip-to-palm distance, and fingers wrapped round a 66 mm can sit
  about as far from the palm as a half-open hand's. Grip now comes from how straight the fingers
  are (see "Grip" below), and is shown and logged for tuning.
- **GPU mode failed on every frame** ("ToTensorConverter: input data size does not match
  expected size"): the GPU can't run the int8 model. It now uses the float16 model
  (`efficientdet_lite0_f16.tflite`), and switches back to the CPU by itself if that fails too.
- 12 snapshots per Teach press, kept up to 40 per object, was too little: the can reached 40
  and old snapshots were being replaced. Now 40 per press, up to 200 per object.

## Build and run

```powershell
.\build_detect.ps1 -Deploy -Log               # first run downloads the models (~15 MB) and builds the plugin
.\build_detect.ps1 -SkipPlugin -Deploy -Log   # after changing only GDScript
.\build_detect.ps1 -DeployOnly -Log           # reinstall the last build
```

Needs what `build.ps1` needs, and `android\build` must exist (run `.\build.ps1` once). The script
takes the Java and Android SDK paths from Godot's editor settings. `-Log` streams Godot's `DT:`
lines and the plugin's `CamDetect` lines (Ctrl+C stops it; the app keeps running).

## Real drinks in the mansion

The mansion's own build (`.\build.ps1`, or `.\deploy.ps1 -Build`) includes the camera plugin
(`build.ps1` builds it with `build_detect.ps1 -PluginOnly` when its sources have changed).

- **Turn it on:** menu > Settings > Real drinks > On. The first time, allow the camera. It stays
  on across restarts (Off turns the camera off and empties your hands).
- **Hold a can, cup or glass in a bare hand**, in front of you, for a moment: it appears in your
  virtual hand, and friends see it in your avatar's hand (they need the new build too). The rules
  are the Detect Test's (below): open the hand for 0.6 s to put it down; hand tracking lost (at
  your mouth, below the cameras) keeps it held, hidden after a second; picking up a controller
  with that hand puts it down.
- **A controller in the other hand works**: turning real drinks on also turns on Meta's "hands
  and controllers together". The log says `RD: hands+controllers: on`.
- **What it knows:** a model you trained on the laptop is built into both apps. Things you taught
  with the Detect Test's Teach buttons are saved in the Detect Test only: copy them over with
  `.\copy_taught.ps1` (headset connected), then restart the mansion. Without either, it falls back
  to the detector's labels (bottle = can, cup = cup, wine glass = glass), which is poor for cans.
- **Log:** `adb logcat -s godot` shows `RD:` lines: the camera starting, `HOLD` and `DROP` with
  why, and once a second `RD: perf` (app fps, camera fps, detect and match ms) and each hand's
  grip. The mansion's own `Stats:` line every 2 s has the frame rate too: compare it with real
  drinks on and off, in a busy room.
- **Network:** only what each hand holds and where it sits in the hand (`rd_hold`); camera
  images never leave the headset.

## Teaching it your things (do this first, in the headset)

The detector can't tell your can from your cup, so you show it. What you teach is saved on the
Quest and kept across restarts and reinstalls with `-Deploy` (an uninstall deletes it).

**What gets saved:** two things per snapshot.
- An "embedding": 1,024 numbers that sum up what the crop looked like (4 KB each), used right
  away to recognise things. Kept in the app's private storage on the Quest, `files/taught.bin`,
  up to 200 per object (about 4 MB for 5 objects); past 200 the oldest go.
- A photo of the crop (224x224 JPG, about 12 KB), for training a model on the laptop (next
  section). They wait on the headset, in the app's own folder, until `.\pull_detect_images.ps1`
  moves them to the PC; the readout's `Photos to pull` counts them. They aren't limited to 200.

Back up the embeddings to the PC, or put a backup back (the app must not be running for a restore):

```powershell
cmd /c "adb exec-out run-as com.homebrew.hangoutmansion.detecttest cat files/taught.bin > taught.bin"
cmd /c "adb push taught.bin /data/local/tmp/taught.bin"; adb shell run-as com.homebrew.hangoutmansion.detecttest cp /data/local/tmp/taught.bin files/taught.bin
```

1. Start the app, put the headset on, and check your hands have crosses on them in the preview
   (top left of the panel): yellow for the left hand, cyan for the right, each with a box
   around it. That box is the "crop" that gets compared with what you taught.
2. Hold the **can** in one hand, closed around it, at a natural drinking-hold distance, inside
   the camera's view (the cross and box on it).
3. With the **other** hand's fingertip, press **Teach: can**. It saves 40 snapshots of the crop
   around the holding hand, one per result: about 4 s at "Every 100 ms", 8 s at 200 ms. While
   it does, turn the can all the way round, tilt it, move it nearer and further, and change your
   grip a little. The status line at the bottom of the readout counts them, then says
   `taught can: {...}`. If the hand leaves the camera's view it pauses, and gives up after 20 s.
4. Do the same with the cup (**Teach: cup**) and the glass (**Teach: glass**).
5. **Teach: empty**: make a loose fist with nothing in it and press it. This teaches "empty
   hand", so a bare fist isn't mistaken for a can. Do this one too.
6. Teach each thing several times (up to 5 presses = 200 snapshots): each hand, in different
   light, held higher and lower, against different backgrounds (turn around), the way you
   actually hold it to drink. Variety matters more than count. Teach "empty" just as much:
   a loose fist, a pointing hand, a hand resting on a table.
7. Check, then add more where it's weak: if a can shows `like: cup ...`, teach the can again in
   that position.

**Readout line `Taught:`** shows how many examples of each thing it has.
**Forget taught** wipes them all (to start again, or after a bad teach, such as the hand
being out of view).

Then test: pick up each thing and watch the hand's `like:` line in the readout. It shows the
nearest taught thing and its similarity, then the runner-up, e.g. `like: can 0.82 / cup 0.71`.
A good teach gives the right thing first with a clear gap (0.05 or more) to the second.

## Training a model on the laptop (better recognition, no photos on the headset)

Matching against saved snapshots only knows what you showed it. A model trained on many photos
learns what a can looks like in general, so it copes much better with new angles, light and
backgrounds. The photos live on the laptop; the headset only gets the finished model (about
1-2 MB). Nothing to install: training runs in Google Colab, in the browser (a Google account is
all it needs).

1. **Collect photos in the headset.** Teach as above. Every Teach press saves 40 photos. Aim for
   **at least 100 per thing (3 presses), 200-300 is better**, and the same for **empty**. Vary
   everything: both hands, near and far, high and low, turned round, different rooms and light,
   your normal drinking grip. Variety beats count. Watch `Photos to pull` grow.
2. **Pull them to the PC** (headset connected, app may be running):
   ```powershell
   .\pull_detect_images.ps1
   ```
   It copies them into `detect_test\training\images\<label>\`, deletes them from the headset
   once all have arrived, prints how many you have of each, and makes
   `detect_test\training\images.zip`. Run it whenever you like: each pull adds to the photos
   already on the PC. The photos are ordinary JPGs: open the folders, delete any bad ones
   (hand out of frame, the wrong thing), then `.\pull_detect_images.ps1 -ZipOnly` to zip again.
3. **Train.** Go to https://colab.research.google.com, **File > Upload notebook**, pick
   `detect_test\training\train_hand_classifier.ipynb`, then **Runtime > Run all**. When the first
   cell asks, choose `images.zip`. It trains for a few minutes and prints how well it does on
   photos it didn't train on (per thing, and a table of what it confuses), then your browser
   downloads `hand_classifier.tflite` and `hand_classifier_labels.txt`.
4. **Deploy.** Move both downloaded files into `detect_test\training\`, then:
   ```powershell
   .\build_detect.ps1 -Deploy
   ```
   The build puts the model in the app (and says "Trained hand classifier: updated in the app").
   In the headset the readout says `Matching: trained model (can, cup, glass, none)` and each
   hand's `like:` line ends in `(model)`. Its numbers are probabilities (0-1). The **Match**
   button switches between the trained model and the saved snapshots, to compare them.
5. **Improve.** Where it's wrong, take more photos of that situation, pull, train again, deploy.
   To go back to the snapshots only, delete the two files from `detect_test\training\` and
   build again.

The labels are the photo folders' names, which are the Teach buttons' (`can`, `cup`, `glass`,
`none`). The game only puts can, cup and glass in your hand; `none` (empty hand) is there so a
bare fist isn't called a can. Photos, the zip and the model are ignored by git (`.gitignore`).

## How a shape gets into your hand

**Grip:** how straight your middle, ring and little fingers are: each finger's knuckle-to-tip
distance over its length, averaged (`str` in the readout, about 1.0 flat, about 0.75 wrapped
round a can, 0.3-0.5 in a fist). Grip = (0.95 - str) / 0.35, so a flat hand is 0, a can about
0.6, a fist 1. Holding needs grip 0.3 or more; dropping needs under 0.12 for 0.6 s. The log has
a `DT: grip L 0.62 (straight 0.74)` line per hand each second, and DROP lines give both numbers,
so you can see where your own grip on each thing sits and tune it.

Every result (each "Every N ms"), for each tracked, closed hand (grip 0.3 or more):

- A **phone** box over your hand (cell phone, remote) votes **phone**.
- A **drink** box over your hand (bottle, cup, wine glass, vase) votes for the taught thing the
  crop is most like, if that's a can, cup or glass with similarity `EMB_MIN` (0.55) or more,
  beating the runner-up by `EMB_MARGIN` (0.03). Otherwise it votes by the box's label: bottle
  for a can, cup for a cup, wine glass or vase for a glass.
- **No box**, but the crop is very like a taught thing (`EMB_SOLO`, 0.75): votes for it
  anyway. This covers a can your hand hides from the detector.
- 2 matching votes in the last 5 results attach the shape (`HOLD` in the readout and log), 3
  switch it to another shape. Open your hand for 0.6 s to drop it. Losing hand tracking never drops it
  (it's hidden after 1 s and back when the hand is); picking up a controller with that hand does.

The log line for a hold says why, so you can see which part worked:
`DT: HOLD L hand -> can (box "bottle", box bottle + taught can, taught nearest can 0.81 / cup 0.70)`.

## The panel (touch with a fingertip; keys 1-9 and 0 on the desktop)

| Button | Does |
|---|---|
| Camera: on/off | Stops/starts the camera |
| VR / Hidden / MR | VR = opaque (no passthrough); Hidden = passthrough on behind a closed room; MR = passthrough visible |
| Full frame / Hand crop | Detector on the whole frame, or on a crop around each hand (better for small things) |
| Left cam / Right cam | Which front camera |
| Pose: 0-3 | How to read the camera's mounting rotation (2 is right on the Quest 3) |
| Force R | Puts a shape in your right hand without detection, to judge placement |
| Every N ms | Detection rate: 200, 100 or 333 ms |
| Detect: CPU/GPU | Runs the detector on the GPU instead (see below) |
| Recenter | Moves the panel in front of you |
| Forget taught | Deletes everything taught |
| Teach: can / cup / glass / empty | Teaches the thing in your **other** hand (above), and saves its photos for training |
| Match: model / taught | Recognise with the laptop-trained model, or the saved snapshots (only "taught" until a model is built in) |

The readout: camera fps; detector ms, + image conversion ms, + taught-comparison ms; which
processor the detector is on; how much is taught; per hand: grip, the best box over it, `HOLD`
and the `like:` line; everything seen this frame; the latest status or error.

The preview: green boxes = phone or drink labels, grey = other things; each hand's cross and
crop box.

## Things to try next (no code needed)

1. **Camera fps now**: with detection on its own thread, fps should stay about the same at 100,
   200 and 333 ms. Note it.
2. **GPU**: press Detect: CPU to switch to GPU. Check the `Model:` line says `on gpu` (if the GPU
   couldn't start it says `cpu (gpu failed)` and the status line says why). Compare the `Detect:`
   ms. If the GPU is clearly faster, use it; the 100 ms rate may then be comfortable.
3. **Teach and test** each object as above. Try the hand crop mode too.
4. **Hold and drink**: hold the can until `HOLD can`, lift it to your mouth and back. It should
   stay. Open your hand: it should drop.
5. **Placement**: Force R cycles the shapes in your right hand.
6. **Controller in one hand, drink in the other**: pick up one controller, keep the other hand
   bare. The log should say `DT: hands+controllers: on` at startup; the readout shows the
   controller hand as `controller` and the bare hand with its grip. Hold a can in the bare hand,
   press panel buttons with the controller's tip. Picking up the second controller with the
   drinking hand lets go of the drink after a second.
7. **Lost tracking**: hold the can, then hide the hand (behind your back, or at your mouth). The
   shape disappears after a second but stays held: bring the hand back closed and it reappears
   without detection. Open it in view: it drops.
8. **Cost**: the readout's first line has the app's fps and script time; the log has a
   `DT: perf` line a second (app fps, camera fps, detect and match ms). The headset runs at 90
   fps; note how far it drops with the camera on and off (Camera button), on the CPU and GPU.

## Reading the log on the PC

`.\build_detect.ps1 -DeployOnly -Log` restarts the app and streams it. Useful filters (with the
headset connected and the app running), in another PowerShell window:

```powershell
adb logcat -s godot:I | Select-String "HOLD|DROP"          # every attach and drop, with why
adb logcat -s godot:I CamDetect:I | Select-String "teach|taught|error"   # teaching progress, errors
adb logcat -d -s godot:I > detect_log.txt                  # save what's in the log buffer now
```

The `DT: detect #n (56 ms): bottle 0.62, person 0.88` lines list every detection; they're
frequent, so save to a file and search it rather than watch it scroll.

## Tuning (constants at the top of drink_tracker.gd, then `.\build_detect.ps1 -SkipPlugin -Deploy`)

These apply to the mansion's real drinks too (rebuild it with `.\deploy.ps1 -Build`).

| Constant | Now | Change it when |
|---|---|---|
| `EMB_MIN` | 0.55 | The right thing shows in `like:` but too low to count: lower it. Wrong drinks get picked: raise it |
| `EMB_MARGIN` | 0.03 | It flips between two taught things: raise it (it then falls back to the box label more often) |
| `EMB_SOLO` | 0.75 | Empty hands get a can: raise it (or teach "empty" more). A held can is never picked up without a box: lower it |
| `TEACH_SAMPLES` | 40 | Snapshots per Teach press (the plugin keeps up to 200 per object: `MAX_PER_LABEL` in the .kt) |
| `GRIP_HOLD` / `GRIP_RELEASE` | 0.3 / 0.12 | Holding doesn't count as closed (watch `grip`, or the `DT: grip` log lines): lower GRIP_HOLD. It drops while you hold (DROP lines show the grip it dropped at): lower GRIP_RELEASE |
| `STRAIGHT_OPEN` / `STRAIGHT_RANGE` | 0.95 / 0.35 | Your flat hand's `str` is well under 0.95 (grip never reaches 0): lower STRAIGHT_OPEN to just under it |
| `OPEN_RELEASE_S` | 0.6 | How long the hand must be open to drop |
| `LOST_SHOW_S` | 1.0 | How long the shape is still drawn where a lost hand was last seen. Losing tracking never lets go: the drink stays held until the tracked hand is seen open |
| `CONTROLLER_RELEASE_S` | 1.0 | Picking up a controller with the drinking hand lets go of the drink after this long |
| `ATTACH_VOTES` / `SWITCH_VOTES` | 2 / 3 | Of the last 5 results, to attach / to switch shape |
| `ROI_SIZE_M` | 0.26 | The crop's size around the hand, in metres. Bigger takes in more of the object; smaller, less background |
| `OBJECT_OFFSET` | 0.045 | How far out from the palm joint the held thing's middle is (the cross) |
| `LABEL_GROUP` / `DRINK_FALLBACK` | | Which detector labels mean phone or drink, and the fallback shape per label |

The plugin's own settings (detector score threshold 0.3, camera 1280x960, 40 examples per
thing) are in `_start_camera()` (drink_tracker.gd) and `CamDetectPlugin.kt`'s companion object;
changing the .kt needs a full `.\build_detect.ps1 -Deploy` (no `-SkipPlugin`).

## Troubleshooting

| You see | Means / do |
|---|---|
| `Camera: off` and a status about permission | Allow the camera when asked. Or in Quest settings: Apps > Detect Test > Permissions |
| `like:` line never shows | Nothing taught yet, or the hand is out of the camera's view (no cross) |
| `teach can: stopped with 0` | The holding hand wasn't in view. Hold it in front of you, see its cross, try again |
| `Model: - on -` | The detector didn't load. The status line or the log (`CamDetect` lines) says why |
| `error: embedder: ...` | The embedder model is missing from the APK: delete `detect_test\android_plugin\src\main\assets\mobilenet_v3_small.tflite` and run a full build |
| Crosses off your hands | Press Pose until they line up (2 should be right) |
| `error: trained model: ...` | The model and labels file don't match (retrain, and copy both files from the same run), or the model's input isn't 224x224. The app carries on with the snapshots |
| `Didn't find op for builtin opcode` in the log | Colab's TensorFlow is newer than the headset's LiteRT (1.4.2): raise the LiteRT version in `detect_test\android_plugin\build.gradle` and `addons\cam_detect\cam_detect_plugin.gd` (keep both the same) and do a full build |
| `pull_detect_images.ps1` finds no photos | Teach first (each Teach press saves photos), with the headset awake and connected |

## How it works

| Piece | Where |
|---|---|
| Android plugin: opens a passthrough camera (Camera2, `horizonos.permission.HEADSET_CAMERA`). The camera thread copies a frame when the detection thread is free; the detection thread runs MediaPipe EfficientDet-Lite0 (80 COCO classes, int8, CPU or GPU), embeds each hand's crop with MobileNetV3-small and finds the nearest taught examples (cosine), and sends boxes, matches and a 400 px preview as Godot signals. Taught examples are saved in the app's files (`taught.bin`) | `detect_test/android_plugin/` (Kotlin, built to `addons/cam_detect/bin/CamDetect.aar`) |
| Export plugin: adds the AAR, MediaPipe and LiteRT **only** to presets with the custom feature `detect_test` (Detect Test) or `real_drinks` (the mansion's "Quest 3") | `addons/cam_detect/` |
| Detection core, shared: camera start, projection, crops, voting, grip, sticky holds, where a shape sits in the hand | `src/drinks/drink_tracker.gd` |
| Test scene: room, hands (the mansion's HandModel), panel, preview, readout, Teach buttons | `detect_test/detect_test.gd` |
| Mansion: Settings toggle, shapes in your hands and friends' avatars' hands, `rd_hold` messages | `src/drinks/real_drinks.gd`, `src/ui/menu.gd` |
| Panel and the stand-in shapes (can 66x123 mm, phone 72x150x8 mm, party cup, pint glass) | `detect_test/dt_panel.gd`, `src/drinks/drink_shapes.gd` |
| Main scene override for the test build | `project.godot`: `run/main_scene.detect_test` |

Each frame, each tracked hand's palm (4.5 cm out from the palm joint, where a held thing would
be) is projected into the camera image using the camera's pose on the headset and its lens
intrinsics (both from Camera2). The crop around it (`ROI_SIZE_M` across at the hand's distance)
goes to the plugin ten times a second.

## Known limits and next steps

- **The RGB cameras look ahead, not down.** Apps can only get Meta's two front colour cameras.
  Hand tracking uses the headset's separate infrared tracking cameras, which see wider and
  lower, but Horizon OS doesn't give apps their images. So an object is only recognised while
  it's in front of you. After that it stays in your hand from hand tracking alone, until you
  open your hand where it can be seen. Losing tracking never drops it. Looking away or drinking shouldn't drop
  it.

- Snapshot matching only knows the things you showed it (and ones that look much like them).
  The laptop-trained model generalises better, but only to the kinds of things in its photos:
  for other cans, cups or glasses, add photos of them.
- The crop includes your hand, so both ways partly learn the hand pose: teach with the grip you
  actually use.
- The trained model labels the crop around your hand; it doesn't find things elsewhere in the
  picture. The detector still has to see a drink near the hand (or the match must be very sure,
  `EMB_SOLO`) before anything goes in your hand.
- The notebook was written without being run here (no Python on this PC). If a cell fails in
  Colab, its error usually says which package or call; most likely is a newer TensorFlow
  renaming something.
- In the mansion (real drinks), not yet measured on the headset: the frame-rate cost in a busy
  room, and the hands-and-controllers mode with the mansion's own controls. The bartender's
  drinks and real ones don't know about each other yet.
- **Hands and controllers together** uses Meta's `XR_META_simultaneous_hands_and_controllers`
  (vendors plugin 5.1.0), on in the Detect Test, and in the mansion while real drinks are on
  (`openxr/extensions/meta/simultaneous_hands_and_controllers.detect_test` and `.real_drinks` in
  project.godot; real_drinks.gd resumes and pauses it).
  Meta says it doesn't work with Wide Motion Mode (hand position estimated from the body when
  the cameras lose it), which this doesn't use.
- **Later: picking a can up off the table in full VR** (2026-12-07 plan,
  `funbar-drink-tracking-handoff.md`): find the can with the detector plus the Depth API, show a
  digital can there, and as your hand nears it, fade in a **faint** passthrough window around the
  real can (partly see-through, so a game stays visible), rather than a fully open one. The owner
  prefers the faint window; the plan's "Gate 0" (does the camera work in full VR) is already
  answered above.

## Where it stands (2026-12-07) and what's next

Done:
- The Detect Test proved the camera works in full VR, teaching works (can 0.77-0.92), grip from
  finger straightness, holds that survive lost tracking, GPU detection with a CPU fallback.
- The laptop training pipeline (`pull_detect_images.ps1`, the Colab notebook, the model built
  into both apps).
- Real drinks in the mansion (`real_drinks.gd`, Settings > Real drinks), shared with friends,
  with a controller allowed in the other hand. Both APKs built and installed; the Detect Test's
  taught examples copied into the mansion (`copy_taught.ps1`, worked on the headset).

Not yet tried on the headset:
- Real drinks in the mansion at all: turning it on, the camera permission, holds, friends seeing
  them, `RD: hands+controllers: on`, and the frame-rate cost in a busy room (`Stats:` with it
  on and off).
- The Detect Test since detection moved into `drink_tracker.gd` (it should behave as before).
- Hands and controllers together, in either app.
- The Colab notebook, and pulling photos with `pull_detect_images.ps1`.

Next, in order:
1. Try real drinks in the mansion and measure the cost; tune in the Detect Test if holds are
   flaky.
2. Train a model on the laptop from more photos (cans of different brands, dim light).
3. Make real drinks and the bartender's drinks aware of each other.
4. Later: picking a drink up off a table in full VR (the plan's Gates 1 and 2: the Depth API to
   place a digital can where the real one stands, and a **faint**, partly see-through
   passthrough window around it as your hand nears it).
