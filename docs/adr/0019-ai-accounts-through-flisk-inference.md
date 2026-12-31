# 0019. AI accounts are kept by Flisk Inference

Status: accepted by the owner, 2026-12-31

## Context

The owner's rule is that everything that is AI goes through Flisk Inference. Control sent each person's own key straight to the service, and had no sign-in for OpenRouter or OpenCode.

```
Settings > Connect  ->  inference.flisk.si/connect/<service>   sign in, Flisk keeps it
pasted or saved key ->  PUT /v1/ai-accounts/<service>          Flisk keeps it, file emptied
a request           ->  /providers/<service>/v1, Flisk key     Flisk passes it on
```

## Decision

1. With a Flisk key, the keyed services are reached through Flisk Inference. A saved key moves there by itself, which the owner chose.
2. OpenRouter and OpenCode Go connect with a sign-in. So does MartLLM, added on 2026-12-31.
3. Without a Flisk key nothing changes. Ollama and the Claude signed in on this Mac stay on this Mac.

## Consequences

- Flisk sees the words and the window text of those requests as they pass. It does not keep them.
- When Flisk Inference is down, these services do not answer. The local ones still do.
