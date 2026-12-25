# 0016. Sign the app with our own certificate until Apple's is worth it

Status: proposed, 2026-12-25

## Context

After every update macOS asks for Accessibility again. The app has no fixed signature, so [macOS cannot tell that the new version is the same app](https://developer.apple.com/forums/thread/795739). Apple recommends its own certificate, which costs $99 a year.

## Decision

Every release is signed with one certificate that we make ourselves. It costs nothing. Another tool, skhd, [reports that permissions then survive updates](https://github.com/jackielii/skhd.zig/blob/main/docs/CODE_SIGNING.md). We try it first with two test builds on a real Mac, and drop this decision if the permission does not survive.

The private key is a secret of the `release` environment (0015), so it is readable only in a release that the owner approved.

## Consequences

- The person allows Accessibility once more, for the first release signed this way, and then no longer after each update.
- It does not remove the warning for an app downloaded in a browser. Only Apple's certificate does. The install line has no such warning.
- Whoever gets the key can make an app that macOS takes for ours. If it leaks, we make a new one and everyone allows Accessibility again.
- Moving to Apple's certificate later also asks once more.
