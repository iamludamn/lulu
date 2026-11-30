import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { test } from "node:test";
import { ArtifactService } from "../dist/artifact/service.js";
import { parseFrame } from "../dist/conversation/frame.js";
import { handleApi } from "../dist/server/api.js";
import { D1ArtifactMetadata } from "../../apps/cf/src/artifact-metadata.ts";
import { D1Notes } from "../../apps/cf/src/notes.ts";
import { d1Database } from "./fixtures/d1.mjs";

const endpoint = "https://private.example.com/api/bots/main";
const telemetry = { startSpan: (_options, run) => run({ setAttributes() {}, setStatus() {} }) };
const env = {
  LULU_CHAT_TOKEN: "fixture",
  LULU_SPACE_PRIVATE_ORIGIN: "https://private.example.com",
  LULU_SPACE_WEBHOOK_ORIGIN: "https://hooks.example.com",
};
const never = { getByName() { assert.fail("unexpected Durable Object call"); } };

function request(host, path, { method, body, token = "fixture", url = endpoint } = {}) {
  return handleApi(new Request(url + path, {
    method, body, headers: token ? { Authorization: `Bearer ${token}` } : {},
  }), host);
}

async function json(response, status) {
  assert.equal(response.status, status);
  assert.equal(response.headers.get("Cache-Control"), "private, no-store");
  return response.json();
}

const notesHost = (t) => ({
  env, telemetry, objects: { BOTS: never, ARTIFACTS: never },
  notes: new D1Notes(d1Database(t, "0003_notes.sql"), "main"),
});
const mutation = (fields = {}) => ({
  id: randomUUID(), requestId: randomUUID(), baseRevision: 0, editedAt: 1234,
  content: { title: "Trip", blocks: [] }, ...fields,
});
const put = (host, change) => request(host, "/notes", { method: "PUT", body: JSON.stringify(change) });

test("Chat keeps ordinary prompts and rejects retired Note commands", async () => {
  const prompt = { type: "prompt.submit", requestId: "req", content: "summarize", whenBusy: "followUp" };
  assert.deepEqual(parseFrame(JSON.stringify(prompt)), prompt);
  for (const type of ["note.generate", "note.accept"]) {
    assert.throws(() => parseFrame(JSON.stringify({ type, requestId: "req", origin: "card" })), /Unknown command/);
  }
  const host = { env, telemetry, objects: { BOTS: never } };
  assert.equal((await request(host, "/notes/ask", { method: "POST" })).status, 404);
});

test("Notes routes require a configured bearer token and private ingress", async (t) => {
  const host = notesHost(t);
  for (const [path, method] of [["/notes", "GET"], ["/notes", "PUT"], ["/notes/pin", "PUT"], ["/notes/attachment", "PUT"]]) {
    assert.equal((await request(host, path, { method, token: "" })).status, 401);
    assert.equal((await request(host, path, { method, token: "wrong" })).status, 401);
    assert.equal((await request({ ...host, env: {} }, path, { method })).status, 401);
    assert.equal((await request(host, path, { method, url: endpoint.replace("private.", "hooks.") })).status, 404);
  }
  assert.equal((await request(host, "/notes", { method: "POST" })).headers.get("Allow"), "GET, PUT");
  assert.equal((await request(host, "/notes/pin")).headers.get("Allow"), "PUT");
  assert.equal((await request(host, "/notes/attachment")).status, 405);
});

test("PUT /notes creates and updates, normalizes exact replays, and distinguishes conflicts", async (t) => {
  const host = notesHost(t);
  let now = 1000000;
  t.mock.method(Date, "now", () => now);
  const id = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee";
  const block = { id: "aaaaaaaa-bbbb-cccc-dddd-ffffffffffff", kind: "text", text: "- [ ] Pack" };
  const file = { id: randomUUID(), kind: "file", ref: "artifact://map.pdf@2" };
  const original = mutation({ id, content: { title: "Trip", blocks: [block, file] } });
  const first = await json(await put(host, original), 200);
  assert.deepEqual(first, { id, revision: 1, editedAt: original.editedAt, updatedAt: now, ...original.content });

  now += 1000;
  const update = mutation({ id, baseRevision: 1, editedAt: Number.MAX_SAFE_INTEGER, content: { title: "Revised trip", blocks: [] } });
  const concurrent = mutation({ id, baseRevision: 1 });
  const responses = await Promise.all([put(host, update), put(host, concurrent)]);
  const committed = responses[0].status === 200 ? update : concurrent;
  const second = await json(responses.find((response) => response.status === 200), 200);
  assert.deepEqual(second, {
    id, revision: 2, editedAt: Math.min(committed.editedAt, now + 300000), updatedAt: now, ...committed.content,
  });
  assert.deepEqual(await json(responses.find((response) => response.status === 409), 409), {
    error: "revision_conflict", latest: second,
  });
  const future = mutation({ id, baseRevision: 2, editedAt: Number.MAX_SAFE_INTEGER });
  const third = await json(await put(host, future), 200);
  assert.equal(third.editedAt, now + 300000);
  now += 400000;
  assert.deepEqual(await json(await put(host, future), 200), third);
  const replay = {
    ...original, id: id.toUpperCase(), requestId: original.requestId.toUpperCase(),
    content: { blocks: [{ text: block.text, kind: block.kind, id: block.id.toUpperCase() }, file], title: "Trip" },
  };
  assert.deepEqual(await json(await put(host, replay), 200), first);
  for (const change of [
    { ...original, content: { ...original.content, title: "Different" } },
    { ...original, id: randomUUID() },
    { ...original, baseRevision: 1 },
  ]) {
    assert.deepEqual(await json(await put(host, change), 400), { error: "request_id_conflict" });
  }
  assert.deepEqual(await json(await put(host, mutation({ baseRevision: 1 })), 409), { error: "revision_conflict" });
  assert.deepEqual(await json(await request(host, "/notes"), 200), { notes: [third], pinned: [] });
});

test("deletes sync as terminal revisions, disappear from older galleries, and release pins", async (t) => {
  const host = notesHost(t);
  const original = mutation();
  const { id } = original;
  const pin = () => request(host, "/notes/pin", { method: "PUT", body: JSON.stringify({ key: id, pinned: true }) });
  await json(await put(host, original), 200);
  await json(await pin(), 200);
  const remove = mutation({ id, baseRevision: 1, deleted: true, content: { title: "", blocks: [] } });
  await json(await put(host, { ...remove, content: original.content }), 400);
  await json(await put(host, { ...remove, requestId: original.requestId }), 400);
  await json(await put(host, { ...remove, baseRevision: 0 }), 409);
  assert.deepEqual((await json(await request(host, "/notes"), 200)).pinned, [id]);
  const tombstone = await json(await put(host, remove), 200);
  assert.deepEqual(tombstone, {
    id, revision: 2, editedAt: remove.editedAt, updatedAt: tombstone.updatedAt, title: "", blocks: [], deleted: true,
  });
  assert.deepEqual(await json(await put(host, remove), 200), tombstone);
  await json(await pin(), 200);
  assert.deepEqual(await json(await request(host, "/notes"), 200), { notes: [], pinned: [] });
  assert.deepEqual(await json(await request(host, "/notes?includeDeleted=1"), 200), { notes: [tombstone], pinned: [] });
  for (const baseRevision of [1, 2]) {
    const conflict = await json(await put(host, mutation({ id, baseRevision })), 409);
    assert.deepEqual(conflict.latest, tombstone);
  }
  const offline = mutation({ deleted: true, content: remove.content });
  assert.equal((await json(await put(host, offline), 200)).revision, 1);
  assert.equal((await json(await put(host, mutation({ id: offline.id })), 409)).latest.deleted, true);
});

test("GET /notes pages latest revisions by server time and UUID with shared, idempotent pins", async (t) => {
  const host = notesHost(t);
  let now = 1000000;
  t.mock.method(Date, "now", () => now);
  const edits = Array.from({ length: 52 }, (_, index) => mutation({ editedAt: now - index }));
  for (const edit of edits) assert.equal((await put(host, edit)).status, 200);
  now++;
  const changed = edits[0];
  const updated = await json(await put(host, mutation({ id: changed.id, baseRevision: 1, editedAt: 0 })), 200);
  assert.equal(updated.editedAt, 0);

  const pins = [edits[2].id, "asset:Maps/map.pdf"];
  const pin = (key, pinned) => request(host, "/notes/pin", { method: "PUT", body: JSON.stringify({ key, pinned }) });
  for (const key of [pins[0].toUpperCase(), pins[1]]) {
    for (let attempt = 0; attempt < 2; attempt++) assert.deepEqual(await json(await pin(key, true), 200), { ok: true });
  }
  const page = await json(await request(host, "/notes"), 200);
  const expected = [changed.id, ...edits.slice(1).map(({ id }) => id).sort()];
  assert.deepEqual(page.notes.map(({ id }) => id), expected.slice(0, 50));
  assert.deepEqual(page.notes[0], updated);
  assert.deepEqual(page.next, { id: expected[49], updatedAt: now - 1 });
  assert.deepEqual(page.pinned.sort(), [...pins].sort());

  const next = await json(await request(host, "/notes?" + new URLSearchParams(page.next)), 200);
  assert.deepEqual(next.notes.map(({ id }) => id), expected.slice(50));
  assert.deepEqual(next.pinned.sort(), [...pins].sort());
  assert.equal(next.next, undefined);
  for (const path of ["/notes?updatedAt=0", `/notes?id=${changed.id}`, `/notes?id=${changed.id}&updatedAt=`]) {
    assert.equal((await request(host, path)).status, 400);
  }
  for (const key of pins) {
    for (let attempt = 0; attempt < 2; attempt++) assert.equal((await pin(key, false)).status, 200);
  }
  assert.deepEqual((await json(await request(host, "/notes"), 200)).pinned, []);
  assert.equal((await pin("asset:", true)).status, 400);
  assert.equal((await pin("asset:" + "x".repeat(2043), true)).status, 400);
});

test("PUT /notes validates schema and enforces separate content and raw UTF-8 limits", async (t) => {
  const host = notesHost(t);
  const block = { id: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee", kind: "text", text: "text" };
  const change = (blocks, fields) => mutation({ content: { title: "Trip", blocks, ...fields } });
  const file = { id: block.id, kind: "file", ref: "artifact://map.pdf@1" };
  for (const invalid of [
    mutation({ editedAt: undefined }), mutation({ editedAt: -1 }), mutation({ editedAt: 1.1 }),
    mutation({ editedAt: Number.MAX_SAFE_INTEGER + 1 }),
    change([{ ...block, kind: "check", done: false }]),
    change([block, { ...block, id: block.id.toUpperCase() }]),
    change([{ ...block, text: "x".repeat(48001) }]),
    change([block], { title: "x".repeat(513) }),
    change([block], { source: "chat" }),
    change([{ ...file, ref: "https://example.com/map.pdf" }]),
    change([{ ...file, ref: "artifact://" + "x".repeat(2048) + "@1" }]),
    change(Array.from({ length: 251 }, () => ({ ...block, id: randomUUID() }))),
  ]) {
    assert.deepEqual(await json(await put(host, invalid), 400), { error: "Invalid note" });
  }
  const sized = change([48000, 48000, 0].map((length) => ({ ...block, id: randomUUID(), text: "x".repeat(length) })));
  const tail = sized.content.blocks[2];
  tail.text = "x".repeat(120000 - JSON.stringify(sized.content).length);
  assert.equal((await put(host, sized)).status, 200);
  tail.text += "x";
  assert.equal((await put(host, sized)).status, 413);
  const small = JSON.stringify(mutation());
  const putRaw = (body) => request(host, "/notes", { method: "PUT", body });
  const atLimit = small + " ".repeat(128000 - small.length);
  assert.equal((await putRaw(atLimit)).status, 200);
  assert.equal((await putRaw(atLimit + " ")).status, 413);
  assert.equal((await put(host, change([{ ...block, text: "字".repeat(43000) }]))).status, 413);
  assert.deepEqual(await json(await putRaw("{"), 400), { error: "Invalid JSON" });
  assert.equal((await json(await request(host, "/notes"), 200)).notes.length, 2);
});

test("Note attachments replay through Artifact metadata, enforce 10 MiB, and reject deletion", async (t) => {
  const id = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee";
  const filename = "散步.png";
  const name = `notes/${id}/${filename}`;
  const db = d1Database(t, "0001_artifact_metadata.sql");
  const metadata = new D1ArtifactMetadata(db, "main", async () => ({}));
  const objects = new Map();
  let writes = 0;
  const service = new ArtifactService(telemetry, {
    async writeOnce(key, bytes) { writes++; objects.set(key, bytes); },
    async size(key) { return objects.get(key)?.byteLength; },
    async remove(keys) { for (const key of keys) objects.delete(key); },
  }, metadata);
  const host = { env, telemetry, objects: {
    BOTS: never,
    ARTIFACTS: { getByName: () => ({ fetch: (url, init) => service.fetch(new Request(url, { ...init, duplex: "half" })) }) },
  } };
  const attachment = (body, uploadId = id, file = filename) => {
    const query = new URLSearchParams({ id: uploadId, name: file });
    return request(host, "/notes/attachment?" + query, { method: "PUT", body });
  };
  const contents = new Uint8Array([137, 80, 78, 71, 0, 255]);
  assert.equal((await attachment(contents, id, "../map.png")).status, 400);
  assert.equal((await attachment(new Uint8Array(10 * 1024 * 1024 + 1))).status, 413);
  assert.equal(writes, 0);
  const result = await attachment(contents, id.toUpperCase());
  assert.equal(result.status, 200);
  const saved = await result.json();
  assert.equal(saved.ref, `artifact://${name}@1`);
  const replay = await attachment(contents);
  assert.equal(replay.status, 200);
  assert.deepEqual(await replay.json(), saved);
  assert.equal(writes, 1);
  const upload = await metadata.request("note-attachment:" + id);
  assert.deepEqual(objects.get(upload.key), contents);
  await assert.rejects(service.delete(name), /Note attachments cannot be deleted/);
  assert.deepEqual((await service.stat(name)).versions, [1]);
  assert.deepEqual(objects.get(upload.key), contents);
  const limit = await attachment(new Uint8Array(10 * 1024 * 1024), randomUUID());
  assert.equal(limit.status, 200);
  assert.equal((await limit.json()).size, 10 * 1024 * 1024);
  assert.equal(writes, 2);
});
