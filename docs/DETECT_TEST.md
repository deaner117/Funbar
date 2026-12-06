# Detect Test: handheld objects from the Quest's cameras

A separate test APK, "Detect Test" (`com.homebrew.hangoutmansion.detecttest`). It answers two
questions before anything goes into the mansion:

1. Do the Quest 3's front cameras keep delivering frames when passthrough isn't visible (a VR app)?
2. Can an on-headset detector spot a can, cup, glass or phone **in your hand** reliably enough to
   put a matching model in your virtual hand?

It installs next to Sam and Dean Worldwide; the mansion's preset and APK don't change.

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

## Teaching it your things (do this first, in the headset)

The detector can't tell your can from your cup, so you show it. What you teach is saved on the
Quest and kept across restarts and reinstalls with `-Deploy` (an uninstall deletes it).

**What gets saved:** no photos. Each snapshot becomes an "embedding": 1,024 numbers that sum up
what the crop looked like (4 KB each). They're kept in the app's private storage on the Quest,
`files/taught.bin`, up to 200 per object (about 4 MB for 5 objects); past 200 the oldest go.
Back it up to the PC, or put a backup back (the app must not be running for a restore):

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
  switch it to another shape. Open your hand for 0.6 s to drop it. Losing hand tracking for 5 s
  also drops it.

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
| Teach: can / cup / glass / empty | Teaches the thing in your **other** hand (above) |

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

## Tuning (constants at the top of detect_test.gd, then `.\build_detect.ps1 -SkipPlugin -Deploy`)

| Constant | Now | Change it when |
|---|---|---|
| `EMB_MIN` | 0.55 | The right thing shows in `like:` but too low to count: lower it. Wrong drinks get picked: raise it |
| `EMB_MARGIN` | 0.03 | It flips between two taught things: raise it (it then falls back to the box label more often) |
| `EMB_SOLO` | 0.75 | Empty hands get a can: raise it (or teach "empty" more). A held can is never picked up without a box: lower it |
| `TEACH_SAMPLES` | 40 | Snapshots per Teach press (the plugin keeps up to 200 per object: `MAX_PER_LABEL` in the .kt) |
| `GRIP_HOLD` / `GRIP_RELEASE` | 0.3 / 0.12 | Holding doesn't count as closed (watch `grip`, or the `DT: grip` log lines): lower GRIP_HOLD. It drops while you hold (DROP lines show the grip it dropped at): lower GRIP_RELEASE |
| `STRAIGHT_OPEN` / `STRAIGHT_RANGE` | 0.95 / 0.35 | Your flat hand's `str` is well under 0.95 (grip never reaches 0): lower STRAIGHT_OPEN to just under it |
| `OPEN_RELEASE_S` | 0.6 | How long the hand must be open to drop |
| `LOST_KEEP_S` | 5.0 | How long a shape stays when hand tracking is lost (it often is with the hand at your mouth) |
| `ATTACH_VOTES` / `SWITCH_VOTES` | 2 / 3 | Of the last 5 results, to attach / to switch shape |
| `ROI_SIZE_M` | 0.26 | The crop's size around the hand, in metres. Bigger takes in more of the object; smaller, less background |
| `OBJECT_OFFSET` | 0.045 | How far out from the palm joint the held thing's middle is (the cross) |
| `LABEL_GROUP` / `DRINK_FALLBACK` | | Which detector labels mean phone or drink, and the fallback shape per label |

The plugin's own settings (detector score threshold 0.3, camera 1280x960, 40 examples per
thing) are in `_start_camera()` (detect_test.gd) and `CamDetectPlugin.kt`'s companion object;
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

## How it works

| Piece | Where |
|---|---|
| Android plugin: opens a passthrough camera (Camera2, `horizonos.permission.HEADSET_CAMERA`). The camera thread copies a frame when the detection thread is free; the detection thread runs MediaPipe EfficientDet-Lite0 (80 COCO classes, int8, CPU or GPU), embeds each hand's crop with MobileNetV3-small and finds the nearest taught examples (cosine), and sends boxes, matches and a 400 px preview as Godot signals. Taught examples are saved in the app's files (`taught.bin`) | `detect_test/android_plugin/` (Kotlin, built to `addons/cam_detect/bin/CamDetect.aar`) |
| Export plugin: adds the AAR and `com.google.mediapipe:tasks-vision` **only** to presets with the custom feature `detect_test` | `addons/cam_detect/` |
| Test scene: room, hands (the mansion's HandModel), panel, projection, voting, attach logic | `detect_test/detect_test.gd` |
| Panel and the stand-in shapes (can 66x123 mm, phone 72x150x8 mm, party cup, pint glass) | `detect_test/dt_panel.gd`, `detect_test/dt_shapes.gd` |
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
  open your hand or tracking is lost for `LOST_KEEP_S`. Looking away or drinking shouldn't drop
  it.

- Teaching only knows the things you showed it (and ones that look much like them). Spotting
  any can would need a custom-trained detector (MediaPipe Model Maker on photos of cans, cups
  and glasses in hands), which means collecting a few hundred labelled photos.
- The crop includes your hand, so the comparison partly matches the hand pose: teach with the
  grip you actually use.
- The mansion integration (sharing the held thing with friends, the bartender's drinks) isn't
  started; this APK is the place to get the recognition right first.
