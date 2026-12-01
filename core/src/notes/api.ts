import { Value } from "typebox/value";
import { NOTE_ID, NoteMutation, type NotesStore } from "./store.js";

const MAX_BODY_BYTES = 128000;
const MAX_CONTENT_CHARS = 120000;

async function readBody(request: Request): Promise<string | undefined> {
  if (!request.body) return "";
  const reader = request.body.getReader();
  const decoder = new TextDecoder();
  let length = 0;
  let raw = "";
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) return raw + decoder.decode();
      length += value.byteLength;
      if (length > MAX_BODY_BYTES) {
        await reader.cancel();
        return;
      }
      raw += decoder.decode(value, { stream: true });
    }
  } finally {
    reader.releaseLock();
  }
}

export async function noteApi(request: Request, path: "/notes" | "/notes/pin", store: NotesStore | undefined): Promise<Response> {
  const json = (body: unknown, status = 200, headers?: Record<string, string>) =>
    Response.json(body, { status, headers: { "Cache-Control": "private, no-store", ...headers } });
  const list = path === "/notes" && request.method === "GET";
  if (!list && request.method !== "PUT") {
    return json({ error: "Method not allowed" }, 405, { Allow: path === "/notes" ? "GET, PUT" : "PUT" });
  }
  if (!store) return json({ error: "Notes unavailable" }, 503);
  try {
    if (list) {
      const params = new URL(request.url).searchParams;
      const id = params.get("id");
      const time = params.get("updatedAt");
      const includeDeleted = params.get("includeDeleted") === "1";
      if (id === null && time === null) return json(await store.list(undefined, includeDeleted));
      const updatedAt = Number(time);
      if (!id || !NOTE_ID.test(id) || time === null || !/^\d+$/.test(time) || !Number.isSafeInteger(updatedAt))
        return json({ error: "Invalid notes cursor" }, 400);
      return json(await store.list({ id: id.toLowerCase(), updatedAt }, includeDeleted));
    }
    const raw = await readBody(request);
    if (raw === undefined) return json({ error: "Note too large" }, 413);
    let input: unknown;
    try {
      input = JSON.parse(raw);
    } catch {
      return json({ error: "Invalid JSON" }, 400);
    }
    if (path === "/notes/pin") {
      if (!input || typeof input !== "object" || !("key" in input) || !("pinned" in input) ||
          typeof input.key !== "string" || input.key.length > 2048 ||
          (!NOTE_ID.test(input.key) && !(input.key.startsWith("asset:") && input.key.length > 6)) || typeof input.pinned !== "boolean")
        return json({ error: "Invalid pin" }, 400);
      await store.pin(NOTE_ID.test(input.key) ? input.key.toLowerCase() : input.key, input.pinned);
      return json({ ok: true });
    }
    if (!Value.Check(NoteMutation, input) || new Set(input.content.blocks.map(({ id }) => id.toLowerCase())).size !== input.content.blocks.length)
      return json({ error: "Invalid note" }, 400);
    if (input.deleted && (input.content.title !== "" || input.content.blocks.length !== 0))
      return json({ error: "Invalid deleted note" }, 400);
    if (JSON.stringify(input.content).length > MAX_CONTENT_CHARS) return json({ error: "Note too large" }, 413);
    const result = await store.write(input);
    switch (result.status) {
      case "ok": return json(result.revision);
      case "request_id_conflict": return json({ error: result.status }, 400);
      case "revision_conflict": return json({ error: result.status, latest: result.latest }, 409);
    }
  } catch {
    console.error("Notes request failed");
    return json({ error: "Notes unavailable" }, 503);
  }
}
