# Detect Test: handheld objects from the Quest's cameras

A separate test APK, "Detect Test" (`com.homebrew.hangoutmansion.detecttest`). It answers two
questions before anything goes into the mansion:

1. Do the Quest 3's front cameras keep delivering frames when passthrough isn't visible (a VR app)?
2. Can an on-headset detector spot a can, phone or cup **in your hand** reliably enough to put a
   matching model in your virtual hand?

It installs next to Sam and Dean Worldwide; the mansion's preset and APK don't change.

## Build and run

```powershell
.\build_detect.ps1 -Deploy -Log     # first run downloads the model (~4 MB) and builds the plugin
.\build_detect.ps1 -SkipPlugin -Deploy -Log   # after changing only GDScript
.\build_detect.ps1 -DeployOnly -Log           # reinstall the last build
```

Needs what `build.ps1` needs, and `android\build` must exist (run `.\build.ps1` once). The script
takes the Java and Android SDK paths from Godot's editor settings. The log shows Godot's `DT:`
lines and the plugin's `CamDetect` lines.

## How it works

| Piece | Where |
|---|---|
| Android plugin: opens a passthrough camera (Camera2, `horizonos.permission.HEADSET_CAMERA`), runs MediaPipe EfficientDet-Lite0 (80 COCO classes, int8) on a background thread every 200 ms, sends boxes + a 400 px preview as Godot signals | `detect_test/android_plugin/` (Kotlin, built to `addons/cam_detect/bin/CamDetect.aar`) |
| Export plugin: adds the AAR and `com.google.mediapipe:tasks-vision` **only** to presets with the custom feature `detect_test` | `addons/cam_detect/` |
| Test scene: room, hands (the mansion's HandModel), panel, projection, attach logic | `detect_test/detect_test.gd` |
| Panel and the stand-in shapes (can 66x123 mm, phone 72x150x8 mm, party cup) | `detect_test/dt_panel.gd`, `detect_test/dt_shapes.gd` |
| Main scene override for the test build | `project.godot`: `run/main_scene.detect_test` |

Each frame, each tracked hand's palm (4.5 cm out from the palm joint, where a held thing would
be) is projected into the camera image using the camera's pose on the headset and its lens
intrinsics (both from Camera2). A detection box covering that spot, with the hand closed (grip
0.35 or more), counts as a vote. Two votes in the last five results attach the shape. It stays
attached until the hand opens (grip under 0.2) for 0.6 s, or tracking is lost for 3 s. So it
should survive the can leaving the cameras' view while you drink. COCO has no "can" class:
`bottle` maps to the can, `cup`/`wine glass` to the cup, `cell phone`/`remote` to the phone.

## The panel (touch buttons with a fingertip; keys 1-8 on the desktop)

| Button | Does |
|---|---|
| Camera: on/off | Stops/starts the camera |
| VR / Hidden / MR | VR = opaque blend (no passthrough); Hidden = passthrough on but a closed room covers it; MR = passthrough visible |
| Full frame / Hand crop | Detect on the whole frame, or on a crop around each hand (better for small things) |
| Left cam / Right cam | Which front camera |
| Pose: 0-3 | Ways to read the camera's mounting rotation, in case the hand marker doesn't line up (see below) |
| Force R | Puts a shape in your right hand without detection, to judge placement |
| Every N ms | Detection rate: 200, 100 or 333 ms |
| Recenter | Moves the panel in front of you |

The preview shows the camera image with detection boxes (green = maps to a shape, grey = other),
a yellow cross for your left hand's spot and a cyan one for the right (and the crops in crop mode).

## What to check, in order

1. **Camera fps in each view.** Note the fps in VR, Hidden and MR. If VR shows 0 fps or stalls,
   the mansion would need passthrough on behind its geometry (as in Hidden).
2. **Crosses on your hands.** Hold a hand up: the cross should sit on your palm in the preview. If
   it's way off or mirrored, press Pose until it lines up and note the number.
3. **What the model calls things.** Hold a can, then a phone, then a cup. Watch "Seen:" and the log
   (`DT: detect ...`). Try Full frame vs Hand crop.
4. **Attach and drink.** Hold the can closed-handed and wait for `HOLD can`. Lift it to your mouth
   and back: it should stay. Open your hand: it should drop.
5. **Placement.** Force R cycles the shapes in your right hand: say if they sit wrong.
6. **Cost.** Detect ms per result, and whether the headset feels smooth.

Things to send back: the fps per view, the Pose number that worked, what each object was seen as
(and scores), and the detect ms.

## Tuning (top of detect_test.gd)

`GRIP_HOLD`, `GRIP_RELEASE`, `OPEN_RELEASE_S`, `LOST_KEEP_S`, `ATTACH_VOTES`, `OBJECT_OFFSET`,
`ROI_SIZE_M`, `LABEL_SHAPE`; placement in `_held_transform()`.

## Known unknowns (untested when written)

- Whether the camera delivers frames with the blend mode opaque (question 1).
- The camera pose convention (`Pose` button exists for this).
- Accuracy on cans: COCO has no can class; a custom model is the likely next step.
- Godot 4.7's JNI handling of the plugin's signals; the plugin's Gradle build on this PC.
