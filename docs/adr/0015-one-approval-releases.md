# 0015. A release is one approval by the owner

Status: replaced by [0021](0021-a-merge-releases-itself.md). Was accepted by the owner, 2026-12-25

## Context

A release starts with a version tag. Claude's cloud sessions may not push tags or create releases, so the owner has to open a filled-in page and press Publish. From that moment until the build is ready, about ten minutes, the install line fails, because the newest release has no app in it yet.

## Decision

The version is written in one file, `VERSION`. When a change to it reaches main, the release workflow waits in a GitHub environment named `release`, where only the owner can approve. After the approval it builds the app, attaches it to a draft release, and only then makes the release public. The notes come from `docs/releases/<version>.md`.

The workflow stops if the environment has no required reviewer. GitHub creates a missing environment without any protection, and then a merge alone would publish.

## Consequences

- The owner still says yes to every release, with one button in GitHub.
- The install line always works, also during a build.
- The owner sets the environment up once. [Required reviewers are free for public repositories](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments).
- Before we switch, we check that a Claude session cannot give this approval itself.
