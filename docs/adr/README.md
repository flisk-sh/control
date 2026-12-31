# Decisions

Why remote sessions work the way they do. Facts about TeamViewer come from its [security statement](https://www.teamviewer.com/en/global/support/knowledge-base/teamviewer-remote/security/security-statement/); the free limits from [Cloudflare's price page](https://developers.cloudflare.com/durable-objects/platform/pricing/).

- [0001](0001-remote-sessions.md) Remote sessions are part of Flisk Control
- [0002](0002-only-the-person-starts-it.md) Only the person at the Mac starts a session
- [0003](0003-relay-on-cloudflare.md) The two sides meet at a relay on control.flisk.si
- [0004](0004-sealed-with-the-code.md) The code is the key, and the relay cannot read anything
- [0005](0005-allow-window-and-one-helper.md) One code lets in one helper
- [0006](0006-the-gate-stays.md) Every remote step passes the same gate
- [0007](0007-always-visible-and-easy-to-stop.md) A session is always visible and stops at once
- [0008](0008-text-first-pictures-by-choice.md) Text first, pictures only by choice
- [0009](0009-files-go-to-downloads.md) Files go only to Downloads
- [0010](0010-one-file-for-the-helper.md) The helper uses one file with no packages
- [0011](0011-what-is-kept.md) What is kept, and where

For the version after 0.2.0:

- [0012](0012-wait-for-the-first-page.md) Wait for the page when a browser has just started
- [0013](0013-show-what-the-ai-gets.md) The person can see exactly what the AI gets
- [0014](0014-tabs-have-their-own-list.md) Tabs have their own list, and stay on this Mac in every app
- [0015](0015-one-approval-releases.md) A release is one approval by the owner
- [0016](0016-our-own-certificate.md) Sign the app with our own certificate until Apple's is worth it
- [0017](0017-remote-steps-are-tested-on-a-mac.md) Every remote step is tested on a real Mac
- [0018](0018-clear-the-old-permission.md) Updates clear the old Accessibility permission
- [0019](0019-ai-accounts-through-flisk-inference.md) AI accounts are kept by Flisk Inference
- [0020](0020-this-mac-hears-first.md) This Mac hears first
- [0021](0021-a-merge-releases-itself.md) A merge that changes the app releases itself
