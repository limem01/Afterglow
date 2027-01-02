<img src="docs/icon.png" width="112" alt="">

# Afterglow

Your Mac's screen follows the music. The album cover floats in the middle, its colours bloom behind it on every beat, light runs around the edges of the screen, and the lyrics flow underneath. It also works on the lock screen.

**[⬇️ Download for Mac](https://github.com/limem01/Afterglow/releases/latest/download/Afterglow.dmg)** · [Step-by-step instructions](#how-to-install-it)

![Afterglow](docs/lock-screen.png)

| Aurora | Liquid |
|---|---|
| ![Aurora](docs/aurora.png) | ![Liquid](docs/liquid.png) |

## How to install it

It takes about 3 minutes. You don't need to know anything about computers.

**Before you start:** you need a Mac (not a Windows PC, phone or iPad) and the **Spotify** app or Apple's **Music** app. Spotify in a web browser won't work. To check your Mac, click the **Apple logo** in the top left corner of the screen, then **About This Mac**. The number next to macOS must be **15 or higher**.

### Step 1: Download it

### [⬇️ Click here to download Afterglow](https://github.com/limem01/Afterglow/releases/latest/download/Afterglow.dmg)

If your browser asks whether to allow the download, click **Allow**.

### Step 2: Put it in your Applications

1. Open your **Downloads** folder and double-click **Afterglow.dmg**. A small window opens with two pictures: Afterglow and a folder called Applications.
2. Hold the mouse button down on the **Afterglow** picture, **drag it onto the Applications folder**, and let go.

### Step 3: Open it the first time

Your Mac will block Afterglow the first time. This is normal: it does this with apps whose maker has not paid to register with Apple. You only do this step once for each version.

1. Open your **Applications** folder and double-click **Afterglow**.
2. A message says Afterglow was not opened. Click **Done**. ⚠️ Don't click *Move to Trash*, because that deletes it.
3. Click the **Apple logo** in the top left corner, then **System Settings**.
4. In the list on the left, click **Privacy & Security**.
5. On the right, **scroll down** until you see a line about Afterglow being blocked. Click **Open Anyway** next to it.
6. If your Mac asks again, click **Open Anyway**, then type the password you use to unlock your Mac, or use your fingerprint.

### Step 4: Start the music

1. In the Afterglow welcome window, choose what you want and click **Start**.
2. Open Spotify or Music and **play a song**.
3. Your Mac asks two questions. Click **Allow** both times:
   - to **control Spotify or Music**, so Afterglow knows which song is playing
   - to **record system audio**, so the lights can follow the beat. Nothing is saved or sent.

### Step 5: Enjoy it

- **On the lock screen:** while a song plays, press **Control + Command + Q** together. Take your hands off the Mac and wait about 5 seconds. To get back, move the mouse and unlock as usual.
- **On the full screen:** in Afterglow, press **Control + Command + F** together. Press the same keys to leave.

Keep Afterglow open so it can start on the lock screen. You can close its window with the red button, but don't quit it.

### Something not working?

| Problem | What to do |
|---|---|
| I can't find **Open Anyway** | Double-click Afterglow again, click **Done**, then go straight back to Privacy & Security and scroll down. The button disappears about an hour after you try to open the app. |
| It doesn't show my song | Use the Spotify or Music app, not a website. Then open System Settings > Privacy & Security > **Automation** and turn on the switch under Afterglow. |
| The lights don't follow the beat | Open System Settings > Privacy & Security > **Screen & System Audio Recording** and turn on Afterglow. Then quit Afterglow and open it again. |
| There are no lyrics | Some songs don't have any. Try a well-known song. |
| Nothing on the lock screen | Check that a song is playing and Afterglow is open, then don't touch anything for 5 seconds. |
| I want to remove it | Quit Afterglow, then drag it from Applications to the Trash. |

## Use

- **Full screen:** Control-Command-F. The buttons and the thin song line appear when you move the mouse.
- **Lock screen:** play music and lock your Mac (Control-Command-Q). The show starts after a few seconds. The play, next, previous and volume keys work without leaving the show. Touch the trackpad or press any other key and it steps aside so you can unlock. The mouse pointer and the keyboard light go off too, and return when you touch the trackpad.
- **After you unlock**, everything stops and your Mac is as usual. To see the effects while you work, turn on *Show the effects over my desktop too* in Settings > General.
- **Settings:** Command-comma, or the icon in the menu bar. Pick a ready-made look (Afterglow, Calm, Party, Aurora, Cinema, Night) or change the background, movement, colours, edge light, cover and lyrics yourself.

![Settings](docs/settings.png)

## iPad

There is an iPad version in the `iPad` folder: the same show in full screen. It can follow Apple Music on the iPad, listen to the room, or show what your Mac is playing (on the Mac, switch on *Settings > General > Show it on my iPad too*; both need the same Wi-Fi).

It is not in the App Store, so there is no simple download yet. To put it on your own iPad you need a Mac with Xcode: run `brew install xcodegen`, then `cd iPad && xcodegen`, open `AfterglowPad.xcodeproj`, choose your Apple account under *Signing & Capabilities*, connect the iPad and press Run. With a free Apple account it stops opening after 7 days, until you press Run again. Recognising songs by listening also needs ShazamKit switched on for your app in Apple's developer site. iPads do not let apps draw on the lock screen.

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
