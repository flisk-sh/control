# Flisk Control

Hold a key, say what you want, and let go. Flisk Control clicks and types for you in the front app.

Use it two ways, or both. This repository is the Mac app, for all your apps. For websites, the same thing is built into [Flisk Browser](https://github.com/flisk-sh/browser): no second app, no extension and no Accessibility permission.

It is a small menu-bar app for macOS 14 or newer. Hearing, reading the screen, speaking and simple commands such as "open Notes" all run on this Mac. The AI only gets a short text list of the controls in the front window (names and text, never a picture and never audio), and a task needs one to three calls.

## Build it

You need the Command Line Tools and `rsvg-convert` (`brew install librsvg`). SwiftPM is not used.

    scripts/bundle.sh             # build/Flisk Control.app for this Mac
    scripts/bundle.sh --release   # Apple Silicon and Intel in one app, zipped to build/Flisk-Control-macOS.zip
    scripts/check.sh              # the core tests (swiftc; test.sh needs SwiftPM and runs only one test)

Try it without the menu-bar app:

    build/bundle-arm64/FliskControl --say "open Notes" --dry-run

Flags: `--target-pid N`, `--dry-run`, `--base-url URL`, `--model M`, `--key-file PATH`. It prints one line per step and asks y/n on stdin before anything risky. Exit code 0 means finished, 1 failed, 2 stopped or declined.

## First run

1. Open the app. A window asks for Accessibility, Microphone and Speech Recognition. Each tick turns on by itself.
2. Pick the AI: the free Flisk AI, Claude with your own key, or Ollama on this Mac.
3. Try it. Hold Control+Option+Space, say something, let go. Dry run is on at first: it shows what would be clicked and does nothing. Turn it off in the last step when you are ready.

A short tap of the same keys opens a box for typing instead. "Type a request..." in the menu does the same.

While it works, the Flisk bolt flies to the control it is about to use. Its ring is green while it listens, blue while the AI plans, white while it acts and amber while it waits for your answer. The panel at the bottom lists each step.

It asks before risky actions, and before pressing any button you did not name and it does not know to be harmless. No answer means no.

Press Esc twice, or Control+Option+Esc, or choose Stop in the menu, to stop everything, including the voice. Esc twice does not work while a password field has the keyboard; the other two do.

## What leaves this Mac

Your voice and your screen picture never leave this Mac. When a request needs the AI, Flisk Control sends your words and the names and text of the controls in the front window to the AI you picked. With the free Flisk AI that can include outside free model providers, so do not use it with private windows open. Fields that macOS marks as password fields are never read. Fields named like a password, code or card are hidden too, and terminals, settings and password managers are read by control names only.

Keys are saved in `~/.flisk-control/key` (Flisk) and `~/.flisk-control/claude-key` (Claude). The folder is 0700 and the files are 0600. A key is only sent to the provider it belongs to. Ollama needs no key.

## Limits

| What | Limit |
| --- | --- |
| Flisk free AI | 2,000 planned requests a day per key. All Flisk products share one daily free allowance, so it can run out sooner. |
| Simple commands | Never use the AI, so never use the allowance. |
| Cloud hearing and images | Not used. That is why hearing and screen reading run on this Mac. |

## Not there yet

- No screenshots, so it cannot see pictures, or apps that hide their controls from Accessibility.
- macOS only.
- Not signed by Apple. The first open needs a step: open the app, then System Settings, Privacy and Security, Open Anyway.
- Listening works only in languages downloaded for Dictation (System Settings, Keyboard, Dictation).
- It does not ask before following a link or switching a tab or checkbox, unless the name sounds risky.
- Early: the panel, its questions, typing and clicking are tested against a small test window. Real voice and real AI models still need testing by people.

## Thanks

Thanks to Freefall, which inspired this. See NOTICE.md.
