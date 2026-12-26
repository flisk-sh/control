# 0009. Files go only to Downloads

Status: accepted by the owner, 2026-12-26

## Context

The first real use is uploading a plugin file on a web page, so the file has to get to the Mac. AnyDesk has a file manager that reaches the whole disk.

## Decision

The helper can save a file of up to 4 MB in Downloads. The name loses folders, a leading dot and invisible characters. Nothing is ever replaced: a second file gets a number. The file gets the same mark as a browser download, so macOS checks it before it can run. It asks first, unless the person turned questions off. The helper cannot list, read or delete files through this command.

## Consequences

- Bigger files need another way.
- The helper can still see file names in a Finder window or an open dialog, as any app window.
