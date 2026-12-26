# 0011. What is kept, and where

Status: accepted by the owner, 2026-12-26

## Context

The owner must be able to see afterwards what was done. The relay should have nothing worth stealing.

## Decision

The Mac writes one line for each step to `~/.flisk-control/remote.log`: the time and the step. Typed text is counted, not written. The relay stores only the time at which a room closes, and logs no message. The code is kept in memory on the Mac and never written to disk there.

## Consequences

- Names of buttons and hosts are in the log, so the file is readable only by its user.
- Someone who controls the Mac can change the log. It is a memory aid, not proof.
