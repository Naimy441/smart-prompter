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
- **Opens your files.** `.txt`, `.md`, `.docx`, `.doc`, `.rtf`, `.odt`, `.html` and `.pdf`.
- **Liquid Glass design.** Frosted glass window and controls that follow macOS's own look.
- **Stays out of the way.** Floats above other windows and follows you across Spaces and full-screen apps.
- **Hidden from screen sharing.** Hides the window from screen captures where macOS allows it (see the note below).

## Usage

1. Paste your script, or click **Open** (⌘O) to load a file.
2. Press **Start** (⌘↩) and allow microphone and speech recognition access.
3. Start reading. Click any word to jump to it.

| Shortcut | Action |
|---|---|
| Space | Start or stop listening |
| Esc | Back to the editor |
| ↑ / ↓ | Move back or ahead |
| ⌘R | Go back to the start |
| ⌘= / ⌘− | Larger or smaller text |
| ⌘O | Open a file |

### A note on screen sharing

Smart Prompter uses macOS's standard setting for keeping a window out of screen recordings. Some capture tools respect it. Since macOS 15, though, apps built on Apple's ScreenCaptureKit (including OBS **Display Capture** and full-screen sharing in many meeting apps) capture every window regardless. To keep the prompter out of your video, do one of these:

- Share or capture a single window or app instead of the whole display.
- Put the prompter on a screen you aren't capturing.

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
