# 0021. A merge that changes the app releases itself

Status: accepted by the owner, 2026-12-31. Replaces [0015](0015-one-approval-releases.md).

## Context

A release waited for an approval in GitHub, so merged features did not reach anybody until a person pressed a button. The owner asked for releases with no clicks, shared with the other Mac apps ([organisation ADR 0023](https://github.com/flisk-sh/.github/blob/main/docs/adr/0023-a-mac-app-releases-itself.md)).

```
merge to main -> plan (app changed?) -> checks green -> build -> sign, draft, publish
```

## Decision

A merge that changes the app is published by the organisation's shared workflow. `VERSION` is only a floor. No environment asks for an approval.

## Consequences

- The checks before a merge are the last ones before people get the app. A bad release is undone by the next one.
- There is no signing certificate yet (0016). When one is made, it goes in an environment limited to `main`, with no reviewer.
