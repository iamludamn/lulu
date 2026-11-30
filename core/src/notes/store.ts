import { Type, type Static } from "typebox";
import { ARTIFACT_REF } from "../protocol/send.js";

export const NOTE_ID = /^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$/;
const id = Type.String({ pattern: NOTE_ID.source });
const text = Type.String({ maxLength: 48000 });
const block = Type.Union([
  Type.Object({ id, kind: Type.Literal("text"), text }, { additionalProperties: false }),
  Type.Object({ id, kind: Type.Literal("file"), ref: Type.String({ maxLength: 2048, pattern: ARTIFACT_REF.source }) }, { additionalProperties: false }),
]);

export const NoteContent = Type.Object({
  title: Type.String({ maxLength: 512 }),
  blocks: Type.Array(block, { maxItems: 250 }),
}, { additionalProperties: false });
export type NoteContent = Static<typeof NoteContent>;
export type NoteRevision = NoteContent & { id: string; revision: number; editedAt: number; updatedAt: number; deleted?: true };
export const NoteMutation = Type.Object({
  id, requestId: id,
  baseRevision: Type.Integer({ minimum: 0, maximum: Number.MAX_SAFE_INTEGER - 1 }),
  editedAt: Type.Integer({ minimum: 0, maximum: Number.MAX_SAFE_INTEGER }),
  content: NoteContent, deleted: Type.Optional(Type.Literal(true)),
}, { additionalProperties: false });
export type NoteMutation = Static<typeof NoteMutation>;
export type NoteCursor = { updatedAt: number; id: string };
export type NoteWriteResult =
  | { status: "ok"; revision: NoteRevision }
  | { status: "request_id_conflict" }
  | { status: "revision_conflict"; latest?: NoteRevision };

export interface NotesStore {
  list(cursor?: NoteCursor, includeDeleted?: boolean): Promise<{ notes: NoteRevision[]; pinned: string[]; next?: NoteCursor }>;
  write(mutation: NoteMutation): Promise<NoteWriteResult>;
  pin(key: string, pinned: boolean): Promise<void>;
}
