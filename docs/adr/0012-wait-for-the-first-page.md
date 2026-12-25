# 0012. Wait for the page when a browser has just started

Status: accepted by the owner, 2026-12-25

## Context

Chrome and apps built on it describe their windows only after someone asks. Flisk Control asks, then looks for up to 2.5 seconds. On a slow Mac with a freshly started Chrome that was too short: in one of three test runs the AI got a window without a page and answered as if there was nothing to do.

## Decision

In a browser built on Chromium the first look goes on until the page itself is there, for up to 8 seconds. If there is still no page, the app says that the browser has just started, and asks the AI nothing. Commands that need no AI still work. Later looks stay as fast as they are.

## Consequences

- The first request after a browser starts can take a few seconds longer. All others do not change.
- A window with no web page at all waits the full time once, and only once: the next request goes on without the page.
- The browser test stops asking several times, so it fails if this comes back.
