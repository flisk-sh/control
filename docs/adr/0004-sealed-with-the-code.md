# 0004. The code is the key, and the relay cannot read anything

Status: accepted by the owner, 2026-12-26

## Context

The relay sees every message. TeamViewer and AnyDesk seal sessions from end to end, so that their servers cannot read them. A short code of nine digits would need a password protocol such as SRP to be safe.

## Decision

The code has 160 random bits, because it is pasted and not typed. HKDF-SHA256 makes two things from it: the room number, which the relay sees, and the AES-256-GCM key, which it never sees. Each request has a number that must be higher than the last one and within two minutes of the Mac's clock. Each answer is tied to the hash of its request. Both sides use the crypto that comes with the system (CryptoKit and Node), with no package.

## Consequences

- The relay can drop messages, but it cannot read, change, repeat or swap them.
- It can see when messages pass, how big they are, and both internet addresses.
- There is no forward secrecy: someone who recorded the traffic and later finds the code can read that one session. A chat that holds the code should be treated as private.
- The Mac refuses a cloud computer whose clock is more than two minutes off.
