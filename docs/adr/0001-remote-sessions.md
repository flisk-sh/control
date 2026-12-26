# 0001. Remote sessions are part of Flisk Control

Status: accepted by the owner, 2026-12-26

## Context

The owner wants their Claude to do things on their Mac from a cloud session, the way AnyDesk or TeamViewer let a helper do it. Flisk Control already reads the front window, clicks and types, and has a safety gate. It could only be used by someone sitting at the Mac.

## Decision

Add remote sessions to this app instead of writing a second one. Someone else takes the place of the voice and the planning AI: they get the list of controls and send one step at a time. The reader, the runner and the gate are the same code.

## Consequences

- One app, one Accessibility permission, one place for the safety rules.
- It is made for a program or an AI as the helper. There is no live video of the screen, so a person would find AnyDesk more comfortable.
- Remote control is off until the owner starts it, each time.
