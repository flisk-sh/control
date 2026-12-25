# 0014. Tabs have their own list, and stay on this Mac in every app

Status: accepted by the owner, 2026-12-25

## Context

One look at a window reads at most 1,500 parts and keeps 120 controls. A very long page uses all of it, so "click" and a tab's name may not find the tab. Outside browsers, for example in Finder, tab names are still sent to the AI.

## Decision

When a look at a window hits its limit, the tabs get a look of their own that never goes into the page. Names of tabs that are really windows joined together, as in Finder, stay on this Mac in every app. We know them by the tab in front: it has the window's name. Tabs that are parts of one window, such as "General" in settings, are still told, because the AI needs them. Choosing another tab by name happens on the Mac, without the AI.

## Consequences

- "Click" and a tab's name works on a page of any length.
- The AI can no longer choose a tab for you: "open the tab about invoices" does not work, "click invoices" does.
- A look at a very long page takes up to 0.6 seconds longer. Other looks do not change.
- An app whose joined tabs do not carry the window's name is not recognized. "Show what the AI gets" (0013) shows it.
