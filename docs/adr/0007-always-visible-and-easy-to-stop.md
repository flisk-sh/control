# 0007. A session is always visible and stops at once

Status: accepted by the owner, 2026-12-26

## Context

TeamViewer has no hidden mode. A person must always know that someone else controls the computer, and must be able to end it without searching.

## Decision

A bar with the helper's name, the minutes left and Stop stays above all windows on every desktop. It has no setting to hide it. Stop, Esc twice, Control+Option+Esc, the menu, quitting the app, locking the Mac and sleep all end the session. The limit is 30 minutes, 2 hours or 8 hours. Stop also turns an open question into No, and a step that waits for that answer is not done.

## Consequences

- A step that already started, such as a click, cannot be taken back.
- Long jobs stop when the Mac locks itself. The person can keep it awake, or start again.
