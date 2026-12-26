# 0003. The two sides meet at a relay on control.flisk.si

Status: accepted by the owner, 2026-12-26

## Context

A Mac at home cannot be reached from outside, and a cloud session cannot be reached either. TeamViewer connects about 70% of its sessions directly and sends the rest through its own routers. No new paid service is approved.

## Decision

The website's Worker also serves `/remote/v1/<room>/host` (the Mac's WebSocket) and `/remote/v1/<room>/ask` (one HTTPS POST for each step). One Durable Object for each code connects them. The Mac only connects outwards, so no port is opened. We do not try a direct connection: the steps are small, and a cloud session often allows only HTTPS.

## Consequences

- It fits the free plan: 100,000 Durable Object requests a day for the whole Cloudflare account, and a waiting connection hibernates. When that is used up, remote sessions stop until midnight UTC.
- A request limit for each address and a size limit of 6 MB slow down misuse.
- The relay goes live and is rolled back together with the website.
- The room closes itself after 9 hours.
