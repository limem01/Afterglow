<img src="docs/icon.png" width="112" alt="">

# Afterglow

Your Mac's screen follows the music. The album cover floats in the middle, its colours bloom behind it on every beat, light runs around the edges of the screen, and the lyrics flow underneath. It also works on the lock screen.

![Afterglow](docs/lock-screen.png)

| Aurora | Liquid |
|---|---|
| ![Aurora](docs/aurora.png) | ![Liquid](docs/liquid.png) |

## Install

Needs macOS 15 or newer, and Spotify or Apple Music. Works on Apple silicon and Intel.

1. Download **Afterglow.dmg** from [Releases](../../releases/latest), open it, and drag Afterglow to Applications.
2. Open Afterglow. macOS will say it cannot check the app, because it is not registered with Apple. Click **Done**.
3. Go to **System Settings > Privacy & Security**, scroll down, and click **Open Anyway** next to Afterglow. You only do this once per version.
4. Play a song and allow the two permissions: control of your music app (to know the song) and system audio recording (to follow the beat).

If you would rather not trust a download, build it yourself (below).

## Use

- **Full screen:** Control-Command-F. The buttons and the thin song line appear when you move the mouse.
- **Lock screen:** play music and lock your Mac (Control-Command-Q). The show starts after a few seconds. Move the mouse or press a key and it steps aside so you can unlock.
- **After you unlock**, everything stops and your Mac is as usual. To see the effects while you work, turn on *Show the effects over my desktop too* in Settings > General.
- **Settings:** Command-comma, or the icon in the menu bar. Pick a ready-made look (Afterglow, Calm, Party, Aurora, Cinema, Night) or change the background, movement, colours, edge light, cover and lyrics yourself.

![Settings](docs/settings.png)

## Privacy

- The sound is analysed on your Mac to find the beat. It is never recorded or sent.
- The title and artist of the song are sent to [lrclib.net](https://lrclib.net) to find lyrics. Spotify covers are loaded from Spotify.
- There are no accounts, ads or tracking.

## Good to know

- The lock screen uses private parts of macOS, so an update from Apple could break it. Everything else would keep working.
- Not every song has synced lyrics. If words come early or late, adjust the timing under Settings > Lyrics.
- Lock screen not working? `~/Library/Logs/Afterglow.log` shows what happened (it contains no song names).

## Build it yourself

You need Apple's command line tools (`xcode-select --install`).

```
./build.sh --install   # build and copy to ~/Applications
./test.sh              # lyrics, beat tracking and movement tests
./release.sh           # make build/Afterglow.dmg
```

`Sources/Beat.swift` finds the tempo and keeps one clock that everything follows. `Director.swift` turns beats into movement, `Shaders.swift` draws it. `./try.sh <folder>` plays Spotify quietly, records the full screen and checks that the motion is smooth (needs ffmpeg).
