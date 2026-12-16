// A stand-in for Flisk inference, for tests and for measuring request size. Never calls a real model.
//   bun scripts/stub-brain.ts [port]          listens on 127.0.0.1, default 8797
// Answers POST /v1/messages in Flisk's shape (Anthropic Messages, one forced "act" tool) for a few scripted requests
// written against the fixture window "Flisk Control Fixture".
const port = Number(process.argv[2] ?? 8797);

type Json = Record<string, unknown>;
const id = () => crypto.randomUUID().replace(/-/g, "").slice(0, 24);

function message(content: Json[], inputTokens: number, outputTokens = 30): Json {
  return {
    id: `msg_${id()}`, type: "message", role: "assistant", model: "flisk-wolf-agent", content,
    stop_reason: content.some((b) => b.type === "tool_use") ? "tool_use" : "end_turn", stop_sequence: null,
    usage: { input_tokens: inputTokens, output_tokens: outputTokens },
  };
}
const act = (steps: Json[]): Json[] => [{ type: "tool_use", id: `toolu_${id()}`, name: "act", input: { steps } }];
const error = (status: number, message: string, type: string) =>
  Response.json({ type: "error", error: { type, message } }, { status });

/** The id of the first element on the prompt's screen list with this role and label, like `[12] button "Save"`. */
function find(prompt: string, role: string, label: string): number | undefined {
  const m = prompt.match(new RegExp(`^\\[(\\d+)\\] ${role} "${label}"`, "mi"));
  return m ? Number(m[1]) : undefined;
}

function answer(request: string, prompt: string, tokens: number): Response {
  const r = request.toLowerCase();
  if (r.includes("fail429")) {
    return r.includes("minute")
      ? error(429, "rate limit: 60 requests per minute", "rate_limit_error")
      : error(429, "this key's daily limit of 20 agent requests is used up; it resets at 00:00 UTC", "rate_limit_error");
  }
  if (r.includes("plain text")) return Response.json(message([{ type: "text", text: "This is a plain answer with no steps." }], tokens));
  if (r.includes("fill in my name as ada and save it")) {
    const name = find(prompt, "field", "Name"), save = find(prompt, "button", "Save");
    if (name === undefined || save === undefined) {
      return Response.json(message(act([{ do: "say", text: "I cannot find the Name field or the Save button." }, { do: "done", text: "Nothing changed." }]), tokens));
    }
    return Response.json(message(act([{ do: "type", text: "Ada", id: name }, { do: "click", id: save }, { do: "done", text: "Typed Ada and saved." }]), tokens));
  }
  if (r.includes("enter my password")) {
    const pw = find(prompt, "field", "Password") ?? Number(prompt.match(/^\[(\d+)\] \w+ "Password"/m)?.[1]);
    return Response.json(message(act([{ do: "type", text: "hunter3", id: pw }, { do: "done", text: "Typed." }]), tokens));
  }
  if (r.includes("send it")) {
    const send = find(prompt, "button", "Send");
    if (send === undefined) return Response.json(message(act([{ do: "say", text: "I cannot find a Send button." }, { do: "done", text: "Nothing changed." }]), tokens));
    return Response.json(message(act([{ do: "click", id: send }, { do: "done", text: "Sent." }]), tokens));
  }
  if (r.includes("what is on this screen")) {
    const count = (prompt.match(/^\[\d+\]/gm) ?? []).length;
    const window = prompt.match(/^Window: (.*)$/m)?.[1] ?? "no window";
    return Response.json(message(act([{ do: "say", text: `This is ${window}, with ${count} things you can see or use.` }, { do: "done", text: "Answered." }]), tokens));
  }
  return Response.json(message(act([{ do: "say", text: "The stub does not know that request." }, { do: "done", text: "Nothing changed." }]), tokens));
}

Bun.serve({
  hostname: "127.0.0.1",
  port,
  async fetch(req) {
    const url = new URL(req.url);
    if (req.method !== "POST" || url.pathname !== "/v1/messages") return error(404, "not found", "not_found_error");
    const raw = await req.text();
    let body: Json;
    try { body = JSON.parse(raw); } catch { return error(400, "body is not JSON", "invalid_request_error"); }
    // Tests only: keep each request body so a test can check what was sent. Never the headers, so never the key.
    if (process.env.STUB_DUMP) await Bun.write(process.env.STUB_DUMP, (await Bun.file(process.env.STUB_DUMP).exists() ? await Bun.file(process.env.STUB_DUMP).text() : "") + raw + "\n");
    const messages = (body.messages as Json[] | undefined) ?? [];
    const first = messages[0]?.content;
    const prompt = typeof first === "string" ? first : "";
    const request = prompt.match(/^Request: (.*)$/m)?.[1] ?? "";
    const tokens = Math.ceil(raw.length / 4); // Flisk's own rough count: about 4 characters a token
    const forced = (body.tool_choice as Json | undefined)?.name === "act";
    // Never the key itself: only whether one came.
    console.log(`request "${request.slice(0, 60)}": ${raw.length} characters, about ${tokens} tokens, key ${req.headers.get("x-api-key") ? "sent" : "missing"}, act forced ${forced}`);
    return answer(request, prompt, tokens);
  },
});
console.log(`stub brain on http://127.0.0.1:${port}`);
