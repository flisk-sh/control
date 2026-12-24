# Flisk Control for Linux, with no window

The hands of an AI on a Linux computer that has no monitor: a cloud computer, a container, a server. A first working version.

It does what the Mac app does at its core: it reads what programs offer **by name** (buttons, menus, fields) and presses them. It has no voice, no panel and no AI of its own. The caller's AI decides each step and calls one command.

```sh
. scripts/linux/desk.sh                    # a screen with no monitor
flisk-control-linux open galculator        # start a program
flisk-control-linux screen                 # every named control, as JSON, each with an id
flisk-control-linux click 21               # press one
flisk-control-linux text 4                 # read a field
flisk-control-linux type "hello"           # type into the field that has the keyboard
flisk-control-linux key ctrl+s
flisk-control-linux shot /tmp/screen.png   # a picture, for what has no name
```

Every command prints one line of JSON. Exit code 0 is done, 1 failed, 3 refused.

## Try it

    scripts/linux/test.sh

It builds a small Debian computer (Docker), opens a calculator on a screen with no monitor, presses `1 8 * 8 . 4 =` by the names of the buttons, reads `151.2` back from the display and takes a picture. It needs no AI and no key.

## How it works

| Part | With |
| --- | --- |
| The screen | Xvfb, a display that exists only in memory |
| Reading by name | AT-SPI, the accessibility tree that GTK and Qt programs publish |
| Pressing and typing | the control's own action, else xdotool |
| A picture | scrot |

## What it refuses

A field for a secret is never typed into, and a button that agrees to terms or a licence is never pressed, whoever asks. Those are for the person.

## Not there yet

- **It is a script, not the Swift core.** `TalkCore` does not build on Linux today, for three small reasons: `Brain.swift` and `Hearing.swift` need `FoundationNetworking`, and `ClaudeLogin.swift` uses a constant that only macOS has. Tried with Swift 5.10 on 2026-12-24.
- **A program that draws its own window** (a CAD drawing, a game) publishes no names. For those there is only the picture, and nothing here reads a picture yet.
- **No list of allowed programs, no log, no stop key.** They are needed before an AI on a server may use this for a person.
- **A program made only for Windows or macOS does not run here.** Whether one runs through a Windows layer has to be tried for each program.
