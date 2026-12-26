# 0010. The helper uses one file with no packages

Status: accepted by the owner, 2026-12-26

## Context

Claude runs in a cloud container. It could use a connector (MCP) or a command. With a connector, the server between them would have to open the messages, which breaks 0004.

## Decision

`https://control.flisk.si/remote.mjs` is one Node file with no packages. It keeps the session in `~/.flisk-control/remote-session.json`, readable only by its user. The Swift tests hold a message made by this file, and `scripts/remote-test.mjs` runs both sides together, so they cannot drift apart unseen.

## Consequences

- The cloud environment has to allow the address control.flisk.si.
- People who only use claude.ai in a browser cannot be the helper yet.
- What the Mac shows is printed as data. The file says so, because an AI reads it.
