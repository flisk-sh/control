# 0018. Clear the old Accessibility permission

Date: 2026-12-27. Status: proposed.

## Problem

Without our own certificate every build has a new signature. macOS then keeps the old entry in Accessibility: it looks switched on, the new app is still refused, and only a Terminal command or removing the entry by hand helps. People will not do that.

## Decision

- The installer removes the app's own Accessibility entry when the new copy is signed differently from the one it replaces.
- Settings has a "Fix it" button that does the same.

Both only take a permission away, and only this app's. The person still turns it on. With our own certificate (0016) the signature stays the same and the installer leaves the entry alone.
