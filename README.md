<p align="center">
  <img src="Resources/icon-256.png" width="128" alt="Smart Prompter icon">
</p>

<h1 align="center">Smart Prompter</h1>

<p align="center">
  A voice-following teleprompter for macOS. Read naturally, and your script keeps up.
</p>

<p align="center">
  <a href="../../releases/latest"><b>Download for macOS</b></a>
</p>

---

Smart Prompter listens as you read and scrolls your script to match your voice. Skip a paragraph and it finds you. Go off on a tangent and it waits, then picks up again when you return to the script. Speech recognition runs on your Mac, so your audio never leaves it.

## Features

- **Follows your voice.** Apple's on-device speech recognition works out where you are in the script, word by word.
- **Keeps your pace.** Measures your words per minute and scrolls smoothly at that speed.
- **Handles skips and jumps.** Jump ahead, go back or re-read a line, and it finds your place again.
- **Waits through tangents.** Scrolling stops when what you say isn't in the script, and starts again when you come back to it.
- **Sized by the window.** Make the window bigger to see more of the script, or smaller to see less.
- **Clear reading cues.** Words you've read fade out, and the next word to say is highlighted.
- **Presenter cues.** Wrap notes like `$[Slide 3 - Results]` in `$[ ]`. They show as amber labels in the prompter and never confuse the voice tracking.
- **Timer and pace.** Set a target time and the corner shows how much time is left, plus whether you'll finish early or late at your current pace.
- **Script library.** Keep as many scripts as you like. Each autosaves and remembers its own target time.
- **Opens your files.** `.txt`, `.md`, `.docx`, `.doc`, `.rtf`, `.odt`, `.html` and `.pdf`.
- **Liquid Glass design.** Frosted glass window and controls that follow macOS's own look.
- **One-click updates.** Checks for new versions and installs them from inside the app.
- **Stays out of the way.** Floats above other windows and follows you across Spaces and full-screen apps.
- **Hidden from screen sharing.** The prompter stays out of screen recordings and screen shares, including full-display capture in OBS (see the note below). Toggle it with the eye button.

## Usage

1. Paste your script, or choose **Import File…** (⌘O) to load one.
2. Press **Start** (⌘↩) and allow microphone and speech recognition access.
3. Start reading. Click any word to jump to it.

### Scripts

Click the script name at the top left to switch scripts, or to create, import, duplicate, rename or delete one. Edits save automatically. Scripts are plain text files in `~/Library/Application Support/Smart Prompter/Scripts`, and deleted ones go to the Trash.

### Timer

Click **Time** to set how long the script should take, or pick **Use estimate**. While you read, the top-right corner shows two numbers:

- **Time left.** It turns red and counts up once you're over.
- **Pace.** "on pace", or how far ahead (green, **−0:20**) or behind (orange, **+0:35**) you'll finish at your current words per minute. Hover over it to see the wpm you need to finish on time.

Without a target, the corner shows the time you've been reading and an estimate of the time left. The timer runs only while you're reading. **⌘R** resets it, and so does right-clicking the timer.

### Cues

Anything inside `$[ ]` is a cue: a note for you, not something to read aloud. Use cues for slide changes, demo steps or reminders:

```
$[Slide 4 - Results]
Here's the main result. Blue is 2023 models, red is 2026 models.
$[Click to the chart]
```

Cues are highlighted in the editor. In the prompter they appear as smaller amber labels, and tracking skips them. Select text and press **⌘K** (or click **Cue**) to turn it into a cue.

| Shortcut | Action |
|---|---|
| Space | Start or stop listening |
| Esc | Back to the editor |
| ↑ / ↓ | Move back or ahead |
| ⌘R | Go back to the start and reset the timer |
| ⌘= / ⌘− | Larger or smaller text |
| ⌘N | New script |
| ⌘O | Import a file |
| ⌘K | Make the selection a cue (in the editor) |

### A note on screen sharing

Smart Prompter marks its window as excluded from screen capture. Tools built on Apple's ScreenCaptureKit (OBS's **macOS Screen Capture** source, QuickTime, and modern meeting apps) leave it out, even when capturing the whole display.

**OBS:** use the **macOS Screen Capture** source with Method set to **Display Capture**. Don't use the older source called just **Display Capture**: it's deprecated, reads the screen directly, and *will* show the prompter. If your scene already has that source, replace it.

Support for this setting has varied between macOS releases, so give your setup a quick test before recording. Turn hiding off with the eye button in the control bar when you want the prompter to show up in a capture.

## Updates

Smart Prompter checks for new versions when it launches. When one is out, an **Update** button appears in the editor. You can also choose **Smart Prompter › Check for Updates…**. Updates download from this repository's Releases. They install only if they're signed by the Smart Prompter developer and notarized by Apple, then the app restarts.

## Requirements

macOS 26 (Tahoe) or later, on Apple silicon or Intel.

## Building from source

Requires Xcode 26 or later.

```bash
./build.sh                                   # development build → build/Smart Prompter.app
NOTARY_PROFILE=<profile> ./release.sh        # signed and notarized DMG
```

## How it works

- `SpeechListener` streams microphone audio into `SFSpeechRecognizer` (on-device) and reports the most recent words heard.
- `Aligner` finds those words in the script. It allows for misheard words, searches near your current position first and, given strong evidence, the whole script.
- `PrompterController` measures your pace, notices tangents and pauses, and works out a smoothly moving reading position.
- `PrompterTextView` uses TextKit to turn that position into a scroll offset and moves there with a damped spring.

## License

[MIT](LICENSE)
