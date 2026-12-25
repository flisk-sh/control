# 0013. The person can see exactly what the AI gets

Status: accepted by the owner, 2026-12-25

## Context

Names of other tabs stay on the Mac. A test proves it for Chrome and Safari. Nothing proves it for Dia, where it went wrong before. We have not found a way to test Dia on GitHub's Macs: we expect it to ask for an account, which we have not checked. "Trust us" is a weak answer for any browser we did not test.

## Decision

The menu gets "Show what the AI gets". It lists, for the window in front, the exact text a request would send, in a window on this Mac. Nothing is sent to show it. It uses the same function that builds the request, so the two cannot differ.

A browser we have not tested is read more strictly: only the page, never the buttons and fields around it. Chrome and Safari are tested. Dia joins them when its list has been looked at once.

## Consequences

- Anyone can check any browser in ten seconds, without knowing how the app works.
- In Dia and other untested browsers the AI cannot press Back or fill the address field. The commands that need no AI, such as "go back", still work.
- If a browser draws its own side panel as a web page with a normal web address, that panel can still be taken for the page. The list shows it.
