# 0005. One code lets in one helper

Status: accepted by the owner, 2026-12-26

## Context

A code can leak: it is pasted in a chat, and chats are shared. The name a helper gives is only what it says about itself.

## Decision

The Allow window shows the name, what the helper will be able to do, for how long, and two choices that are off by default: no questions, and pictures. The first helper that is allowed is tied to the session by a random number inside the sealed messages. Anyone else with the same code is refused, and no second window appears.

## Consequences

- A leaked code cannot take over a running session or nag the person with windows.
- If a thief uses the code first, the person sees an Allow window they did not expect, or their own helper is refused. They should press No, or Stop.
- The Allow window cannot check the name. The person knows whom they gave the code to.
