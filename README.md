# Sam and Dean Worldwide

A VR mansion for Meta Quest 3 where friends in different places hang out together. Everyone who
enters the same room code shares the mansion. You see each other (head, body, realistic hands
that follow your fingers, name tag), talk with voice chat, and play and mess around together.

(The project folder, scripts and Android package still use the original working name,
`hangout-mansion`.)

| Area | What's there |
|---|---|
| Grand Hall | Sofas, chandelier, welcome board with the controls, a cake you can throw (it splats) |
| Game Room | Air hockey (2 players), Connect Four, arcade cabinets, bar |
| Gym | Basketball hoop, ball rack, scoreboard of baskets per player |
| Lounge | Stone fireplace with a real-looking fire, sofas, bookshelves, jukebox (shared songs, plus everyone's own MP3s, a queue and a now-playing screen with album art) |
| Patio | Outdoors at sunset: sunken pool, fire pit (roast marshmallows, throw logs on), gas BBQ (meat really cooks), drinks cooler, string lights on wires, outdoor speakers, a glass railing with a wide opening down to the lawn |
| Lawn | Cornhole, and a cosy rounded cedar hot tub sunk into a deck, with curved benches so everyone faces the middle: step up over the edge and walk down the steps into it, holding the curved handrails. The clear water comes to your chest if you sit on a real chair (waist-high standing); the jets and coloured lights are shared, the solid lip holds a drink, and a swim-up bar at the far end has its own bartender |

## Controls

- **Moving:** left stick walks; right stick turns (snap or smooth). You can also walk around physically, and walls stop you.
- **Grip (grab):** works on mallets, balls, cake, drinks, meat, logs, marshmallow sticks and bean bags. Let go mid-swing to throw.
- **Trigger:** points a laser at buttons and presses them. Your fingers curl with grip and trigger.
- **Bare hands** (put the controllers down): your real fingers show, for you and your friends.
  Pinch is the trigger, close your hand to grab and throw, and pinch at nothing and drag to
  move (left hand walks, right hand turns). Turn your left palm to your face and pinch for
  the menu.
- **Menu (Y or the menu button):**
  - Room code
  - Quick travel and "go to my friend"
  - Your name and colour
  - Music: the jukebox's songs and every speaker zone's volume
  - Songs: search your own music and the jukebox's by title, artist or album, play a song now
    or add it to the shared queue
  - Settings: turning, speed, voice mute, eye height, and "My room" passthrough mode

## Your own music

Copy MP3s into the Quest's `Music` folder, in folders if you like (`Artist/Album/01 - Song.mp3`).
The easy way is over Wi-Fi from this PC or the NAS (no cable; run it again after adding songs,
it skips the ones already there), then restart the app:

```powershell
.\push-music.ps1 "\\NAS\Music\Favourites"
```

Or over USB: put the headset on, allow file access, then Quest 3 > Internal shared storage > Music.

The app lists up to 3000 of them at start (it asks once for permission to read music) and names them from their tags. Playing one
sends it to your friends through the relay as it plays, so everyone in the room hears it
(songs over 40 MB play only for you); it stays only in their headset's memory. Album art comes
from the song's file, or else is looked up by artist and title on Apple's iTunes Search API.

## Build and install

```powershell
.\build.ps1            # build\HangoutMansion.apk
.\deploy.ps1           # install + launch on the Quest (USB, or Wi-Fi via quest-ip.txt)
.\deploy.ps1 -Build    # both
.\deploy.ps1 -Wifi     # one-time Wi-Fi adb setup (headset on USB)
```

To play with a friend, they need the same APK installed (sideload it). Machine setup is in
[docs/HANDOFF.md](docs/HANDOFF.md#3-setting-up-a-machine): Godot 4.7.2 in `tools/`, export
templates, Android SDK and JDK 17.

## Relay server (needed for playing together)

`server/` is a Cloudflare Worker (free plan). Each room code is one Durable Object, with up to 4
players. Messages are relayed verbatim. All game logic runs in the headsets.

```powershell
cd server
npx wrangler login     # once
npm run deploy
```

The app connects to `DEFAULT_SERVER` in `main.gd`.

## Testing on the laptop

```powershell
# Two players in one process against a local relay (start `npx wrangler dev --port 8787` in server/ first):
tools\Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path . -s tests/_multi.gd
# Screenshots of every area (desktop mode):
tools\Godot_v4.7.2-stable_win64_console.exe --xr-mode off --path . --resolution 1280x720 -- --solo --shots=<abs dir>
# Desktop mode to walk around: WASD + mouse (click to capture), Q/E turn, M menu.
tools\Godot_v4.7.2-stable_win64.exe --xr-mode off --path . -- --solo
```

## Documentation

- [docs/HANDOFF.md](docs/HANDOFF.md): architecture, every system, networking protocol, history, gotchas, next steps
- [CLAUDE.md](CLAUDE.md): short orientation for AI coding agents
