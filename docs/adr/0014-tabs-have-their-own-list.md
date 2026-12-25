# 0014. Tabs have their own list, and stay on this Mac in every app

Status: proposed, 2026-12-25

## Context

One look at a window reads at most 1,500 parts and keeps 120 controls. A very long page uses all of it, so "click" and a tab's name may not find the tab. Outside browsers, for example in Finder, tab names are still sent to the AI.

## Decision

Tabs are read apart from the page, with a limit of their own, and only when the request does not match anything in the page. Their names stay on this Mac in every app, not only in browsers. Choosing a tab by name happens on the Mac, without the AI.

## Consequences

- "Click" and a tab's name works on a page of any length.
- The AI can no longer choose a tab for you: "open the tab about invoices" does not work, "click invoices" does.
- A request that names nothing in the page takes slightly longer, because it looks at the tabs too.
