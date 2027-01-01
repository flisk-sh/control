# Flisk Control

[![Mac](https://img.shields.io/badge/Mac-Download-555555?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/flisk-sh/control/releases/latest/download/Flisk-Control-macOS.dmg)

**[⬇ Get the app](#get-the-app)**

Press the keys once and say what you want. Flisk Control clicks and types for you in the front app.

Use it two ways, or both. This repository is the Mac app, for all your apps. For websites, the same thing is built into [Flisk Browser](https://github.com/flisk-sh/browser): no second app, no extension and no Accessibility permission.

It is a small menu-bar app for macOS 14 or newer. Reading the screen, speaking and acting happen on this Mac, and simple commands such as "open Notes" need no AI. A small speech model on this Mac turns your voice into text, and Flisk does it for other languages (see "What leaves this Mac"). The AI only gets a short text list of the controls in the front window (names and text, never a picture and never audio), and a task needs one to three calls.

## Get the app

| Platform | Download | Notes |
|---|---|---|
| macOS | [.dmg](https://github.com/flisk-sh/control/releases/latest/download/Flisk-Control-macOS.dmg) | Drag Flisk Control into Applications, then follow First run on a Mac below. Or, with no warning: `brew tap flisk-sh/control https://github.com/flisk-sh/control && brew trust flisk-sh/control && brew install --cask flisk-control` or `curl -fsSL https://control.flisk.si/install.sh \| sh` |

**First run on a Mac.** The app is not signed by Apple, because we pay no fee, so the Mac stops it the first time. You do this once:

1. Open the `.dmg` and drag **Flisk Control** into **Applications**.
2. Open Flisk Control from Applications. The Mac says it could not verify the app. Press **Done**, not Move to Bin.
3. Open the Apple menu, **System Settings**, **Privacy & Security**, and scroll down. Press **Open Anyway** next to Flisk Control.
4. When the warning comes back, press **Open Anyway** again, and use your password or Touch ID if asked. It then lives in the menu bar at the top of the screen.

No **Open Anyway** button? Open the app once more, then look again. Or skip all of this with one line in Terminal after step 1:

```sh
xattr -dr com.apple.quarantine "/Applications/Flisk Control.app" && open "/Applications/Flisk Control.app"
```

The Homebrew command in the table shows no warning at all.

Only download Flisk Control from this page or GitHub Releases.

## Install

    curl -fsSL https://control.flisk.si/install.sh | sh

Or [download the app](https://control.flisk.si/download/mac) and follow First run on a Mac above.

## Build it

You need the Command Line Tools, and [Rust](https://rustup.rs) for the speech model (without it the app hears through Flisk). SwiftPM is not used.

    scripts/bundle.sh             # build/Flisk Control.app for this Mac
    scripts/bundle.sh --release   # Apple Silicon and Intel in one app, zipped to build/Flisk-Control-macOS.zip
    scripts/check.sh              # the core tests (swiftc; test.sh needs SwiftPM and runs only one test)

Try it without the menu-bar app:

    scripts/compile.sh
    build/bin/FliskControl --say "open Notes" --dry-run

The app that `bundle.sh` builds does not take these flags. `--site dash.cloudflare.com` makes it act only while that site is in front, and send no other page to the AI. Other flags: `--target-pid N`, `--dry-run`, `--base-url URL`, `--model M`, `--key-file PATH`. It prints one line per step and asks y/n on stdin before anything risky. Exit code 0 means finished, 1 failed, 2 stopped or declined.

## First run

1. Open the app. A window asks for Accessibility and Microphone. Each tick turns on by itself.
2. The free Flisk AI is on, with no key. Change it here if you like: the Claude you are already signed in to on this Mac (no key), Claude with an API key, OpenAI, OpenRouter, OpenCode Zen, OpenCode Go, Nexus (Fireworks), Amazon Bedrock or MartLLM with your own key, or Ollama on this Mac. Each has a model box: type a name or choose from the list the service gives.
3. Try it. Press Control+Option+Space once (add Command if your Mac switches keyboard language with those keys) and say something. It starts when you pause. It really happens, and risky steps ask first. Turn on dry run if you only want to see what it would do.

Press the same keys again before you say anything to type instead. "Type a request..." in the menu does the same.

While it works, the Flisk bolt flies to the control it is about to use. Its ring is green while it listens, blue while the AI plans, white while it acts and amber while it waits for your answer. The panel at the bottom lists each step.

It asks before risky actions, and before pressing any button you did not name and it does not know to be harmless. No answer means no.

You can answer its questions with the buttons or by voice ("yes", "no"). Saying something else drops the question and starts that instead. It remembers the last few requests, so "and add a stop in Lyon" works.

Press Esc twice, or Control+Option+Esc, or choose Stop in the menu, to stop everything, including the voice. Esc twice does not work while a password field has the keyboard; the other two do.

## Let someone control this Mac

For a helper far away, such as your own Claude in a cloud session. Early: not yet used on many Macs.

1. Choose "Let someone control this Mac..." in the menu and give the code to your helper. It works once, for 10 minutes.
2. The helper runs `curl -fsSLO https://control.flisk.si/remote.mjs` and `node remote.mjs connect CODE`. `node remote.mjs help` lists the rest.
3. Press Allow. You choose how long (30 minutes, 2 hours or 8 hours), whether risky steps ask you, and whether they may take pictures of the front window.

A bar shows who controls the Mac until it ends. Stop, Esc twice, locking the Mac or sleep end it at once. What was done is listed in `~/.flisk-control/remote.log`.
Messages are sealed with the code, so the relay on control.flisk.si cannot read them. There is no way in without you: [docs/adr](docs/adr/README.md) explains each choice.

## What leaves this Mac

When you talk, a speech model on this Mac ([tinyasr](https://github.com/dkaraush/tinyasr), [ADR 0020](docs/adr/0020-this-mac-hears-first.md)) turns it into text, and the sound stays here. While the model is still downloading, and for languages it does not have, the sound of your words goes to Flisk instead. Flisk does not keep the sound. Silence is not sent, and typing sends no sound. No picture of your screen is taken, unless you allow pictures in a remote session. When a request needs the AI, Flisk Control sends your words and the names and text of the controls in the front window to the AI in use: Flisk's free AI, unless you pick another. The free Flisk AI can include outside free model providers, so do not use it with private windows open. In a browser that means the page in front. The names of your other tabs, bookmarks and history stay on this Mac; you can still say "click" and a tab's name. Fields that macOS marks as password fields are never read. Fields named like a password, code or card are hidden too, and terminals, settings and password managers are read by control names only.

Keys are saved in `~/.flisk-control/key` (Flisk) and `~/.flisk-control/claude-key` (Claude), and `~/.flisk-control/<service>-key` for the others. The folder is 0700 and the files are 0600. With a Flisk key, a key of another service moves to Flisk, which keeps it encrypted, and the file here is emptied; your requests to that service then pass through Flisk ([ADR 0019](docs/adr/0019-ai-accounts-through-flisk-inference.md)). With a Flisk key, OpenRouter, OpenCode Go and MartLLM also connect with one press. MartLLM calls are paid from your MartLLM balance. Independent sellers serve MartLLM and may read what you send it. Without a Flisk key, a key is only sent to the provider it belongs to. Ollama needs no key. "Claude, signed in on this Mac" runs your own Claude Code with no tools and none of your settings, only to plan the steps. It never reads your sign-in, and requests count towards your plan.

## Limits

| What | Limit |
| --- | --- |
| Flisk free AI | 40 requests a day for each person with no key, and 400 a day for everybody. With a free key, 2,000 a day per key. All Flisk products share one daily free allowance, so it can run out sooner. |
| Hearing through Flisk | 40 minutes of sound a day for each person, and 60 minutes a day for everybody, with no key. Longer sentences are sent more than once while you talk, so count on about half. Typing has no such limit. |
| Simple commands | Never use the AI that plans. Spoken ones still need hearing. |
| Pictures | Never taken or sent, unless you tick them for a remote session. |

## Not there yet

- It works from names, not screenshots, so it cannot use pictures, or apps that hide their controls from Accessibility.
- The app is for macOS only. For a Linux computer with no monitor there is an early command-line version: [scripts/linux](scripts/linux/README.md).
- Not signed by Apple. The first open needs the steps under First run on a Mac.
- Hearing needs the internet. Words take about one to three seconds after you stop talking, sometimes more.
- It does not ask before following a link or switching a tab or checkbox, unless the name sounds risky or is not the name you said.
- "I see no change on the screen" can also follow a click that worked but shows nothing, such as Copy.
- Early: the panel, its questions, typing and clicking are tested against a small test window. Real voice and real AI models still need testing by people.
