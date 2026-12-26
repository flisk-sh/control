# 0002. Only the person at the Mac starts a session

Status: accepted by the owner, 2026-12-26

## Context

AnyDesk and TeamViewer both have two ways in: someone at the computer accepts each session, or an unattended password lets the helper in at any time. Unattended access is what thieves use after they talk someone into it.

## Decision

No unattended access. The person chooses "Let someone control this Mac..." in the menu, gives the code to the helper, and presses Allow when the helper connects. The code lives 10 minutes until it is used. No answer for 60 seconds is not a yes, and pressing No ends the code.

## Consequences

- A helper cannot get in while nobody is there. For longer work the person can allow 8 hours.
- After a restart, a lock or a sleep, the person has to start again.
- Trusted helpers without a code would need a new decision here.
