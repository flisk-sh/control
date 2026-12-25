# 0016. Sign the app with our own certificate until Apple's is worth it

Status: accepted by the owner, 2026-12-25

## Context

After every update macOS asks for Accessibility again. The app has no fixed signature, so [macOS cannot tell that the new version is the same app](https://developer.apple.com/forums/thread/795739). Apple recommends its own certificate, which costs $99 a year.

## Decision

Every release is signed with one certificate that we make ourselves. It costs nothing. Another tool, skhd, [reports that permissions then survive updates](https://github.com/jackielii/skhd.zig/blob/main/docs/CODE_SIGNING.md). A test on a real Mac signs two different builds and checks that macOS knows both by the same rule, which is what the permission is tied to. That the permission itself survives is seen at the second release signed this way.

The private key is a secret of the `release` environment (0015), so it is readable only in a release that the owner approved.

The owner makes the certificate once, on their own Mac, with `scripts/signing.sh make`, and puts it in GitHub. No Claude session ever has the key. Until it is there, releases are signed as before.

## Consequences

- The person allows Accessibility once more, for the first release signed this way, and then no longer after each update.
- It does not remove the warning for an app downloaded in a browser. Only Apple's certificate does. The install line has no such warning.
- Whoever gets the key can make an app that macOS takes for ours. If it leaks, we make a new one and everyone allows Accessibility again.
- Moving to Apple's certificate later also asks once more.
