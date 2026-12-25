# 0017. Every remote step is tested on a real Mac

Status: accepted by the owner, 2026-12-25

## Context

A test on GitHub's Mac opens a real session, presses Allow, types into TextEdit and presses Stop. Clicking in a web page, opening an address, sending a file and pictures have only been tested against a stand-in for the Mac. The first real use needs several of them.

## Decision

The same test also clicks a button in a web page, opens an address, puts a file in Downloads, scrolls, presses a key, and asks for a picture with and without permission. It also checks that a file is saved only after the person says yes. It runs on every change to the Mac app, on GitHub's Intel Macs.

## Consequences

- A change that breaks a remote step is seen before it is merged.
- The test takes about two minutes longer.
- Those Macs are Intel. Apple silicon is covered by the build, not by this test.
