# 0008. Text first, pictures only by choice

Status: accepted by the owner, 2026-12-26

## Context

AnyDesk sends live video. An AI helper works faster and cheaper from a list of names, and Flisk Control promises to take no pictures of the screen.

## Decision

The helper gets the same text list as the planning AI: names and values of the controls in the front window, with password fields hidden and without the names of other browser tabs and bookmarks. A picture is possible only if the person ticked it for this session, only of the front window, and never of password apps, terminals or settings. macOS asks for Screen Recording separately. Item numbers belong to one list: if the Mac has a newer one, the step is refused.

## Consequences

- Apps that hide their controls cannot be used yet. Clicking at a place in a picture is the next step and needs its own decision, because the gate cannot read a name there.
- A picture shows the whole window, so also the names of other tabs, and it can show a secret in a field that is not marked as one.
- macOS can ask for Screen Recording again after an update, because the app is not signed with an Apple developer identity.
