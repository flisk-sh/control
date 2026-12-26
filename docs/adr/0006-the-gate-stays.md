# 0006. Every remote step passes the same gate

Status: accepted by the owner, 2026-12-26

## Context

Text on the screen can try to trick an AI helper. The gate already treats the model as untrusted: it asks before risky buttons and refuses password fields.

## Decision

Each step goes through `judgeRemote`, which uses the gate for voice requests. Naming a button in the list counts as asking for it, and risky names still ask. With "Do not ask me before risky steps" the questions are skipped, except in Terminal, code editors, System Settings, script apps and password apps, where clicks, typing and keys always ask. What the gate refuses, such as typing into a password field, stays refused. The helper cannot act on Flisk Control's own windows, so it cannot press Allow or Yes. Dry run also covers remote steps.

## Consequences

- With questions on, the person has to be near the Mac: no answer in 30 seconds is a no.
- With questions off, a tricked helper can send, delete or buy. The Allow window says so.
- The word list for risky buttons is not complete. That limit is the same as for voice.
