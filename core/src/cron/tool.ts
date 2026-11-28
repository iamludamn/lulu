import type { Context } from "@earendil-works/chord/context";
import { defineExtension, defineTool, section, type ToolExecutionApi, type ToolExecutionResult, type ToolRegistration } from "@earendil-works/pi-durable";
import { Type, type Static } from "typebox";
import { runIdOf, shortId } from "../delegate/runs.js";
import { STORED_EXTENSION_NAMES } from "../durable-names.js";
import { scheduleOfferRevision } from "../panel.js";
import { SCHEDULE_WIDGET_ID } from "../protocol/panel.js";
import { defineSendCard, type CardContribution } from "../send/tool.js";
import type { Schedule } from "../protocol/contract.js";
import { CronJobsDoc, formatLocalTime, nextRunAfter, parseOnceTime, scheduleRow, validTime, validTimeZone, type ScheduledJob } from "./schedule.js";

const ScheduleParams = Type.Object({
  action: Type.Union([Type.Literal("create"), Type.Literal("list"), Type.Literal("pause"), Type.Literal("resume"), Type.Literal("delete")], {
    description: "create | list | pause | resume | delete",
  }),
  name: Type.Optional(Type.String({ description: "Short label for create" })),
  mode: Type.Optional(Type.Union([Type.Literal("task"), Type.Literal("reminder")], {
    description: "For create: reminder for an Alarm that sends a Chat reminder; task (default) for work to execute later",
  })),
  prompt: Type.Optional(Type.String({ description: "For create: what to remind the user about, or the self-contained task to execute" })),
  kind: Type.Optional(Type.Union([Type.Literal("once"), Type.Literal("daily")], { description: "once (one occurrence) or daily (time of day)" })),
  at: Type.Optional(Type.String({ description: "For once: ISO 8601 date and time with explicit offset, or local YYYY-MM-DDTHH:MM with tz. Use inMinutes instead for durations." })),
  inMinutes: Type.Optional(Type.Number({ exclusiveMinimum: 0, description: "For once: elapsed minutes from now, e.g. 30 for in half an hour. Omit at." })),
  time: Type.Optional(Type.String({ description: "HH:MM in 24h, for kind=daily" })),
  tz: Type.Optional(Type.String({ description: "IANA time zone, e.g. Asia/Shanghai. Required for daily and local at. Include when known for local confirmation of any once job." })),
  id: Type.Optional(Type.String({ description: "Job id or unique prefix for pause, resume, delete" })),
});

type ScheduleArgs = Static<typeof ScheduleParams>;

type ScheduleDetails = {
  action: string;
  id: string | null;
};

function ok(text: string, action: string, id: string | null): ToolExecutionResult<ScheduleDetails> {
  return { output: [{ type: "text", text }], details: { action, id } };
}

function fail(text: string): ToolExecutionResult<ScheduleDetails> {
  return { output: [{ type: "text", text }], details: { action: "error", id: null }, isError: true };
}

export function scheduleOf(args: ScheduleArgs, now: number): Schedule | string {
  if (args.tz !== undefined && !validTimeZone(args.tz)) return "tz must be a valid IANA time zone";
  if (args.kind === "once") {
    if (args.at !== undefined && args.inMinutes !== undefined) return "provide either at or inMinutes";
    const at = args.inMinutes === undefined
      ? parseOnceTime(args.at ?? "", args.tz)
      : now + Math.round(args.inMinutes * 60_000);
    if (at === undefined || !Number.isFinite(new Date(at).getTime())) {
      return "kind=once requires at with an explicit offset or a valid tz, or a valid inMinutes duration";
    }
    if (at <= now) return "the schedule time must be in the future";
    return { kind: "once", at };
  }
  if (!args.time || !validTime(args.time)) return "kind=daily requires time as HH:MM";
  if (!args.tz) return "kind=daily requires a valid IANA tz";
  return { kind: "daily", time: args.time, tz: args.tz };
}

function describe(job: ScheduledJob, tz?: string): string {
  const when = job.schedule.kind === "daily" ? job.schedule.time + " " + job.schedule.tz
    : tz && validTimeZone(tz) ? formatLocalTime(job.schedule.at, tz) : new Date(job.schedule.at).toISOString();
  const next = job.nextRunAt === null ? "none" : new Date(job.nextRunAt).toISOString();
  return ["id=" + shortId(job.id), "name=" + job.name, "mode=" + (job.mode ?? "task"), "kind=" + job.schedule.kind, "when=" + when, "state=" + job.state, "next=" + next].join("  ");
}

function resolve(jobs: readonly ScheduledJob[], input: string): ScheduledJob | string {
  const matches = jobs.filter((job) => job.id.startsWith(input));
  if (matches.length === 0) return "unknown id: " + input;
  if (matches.length > 1) return "ambiguous id: " + input;
  return matches[0];
}

async function create(api: ToolExecutionApi<ScheduleDetails>, args: ScheduleArgs, context: Context): Promise<ToolExecutionResult<ScheduleDetails>> {
  const name = args.name?.trim();
  const prompt = args.prompt?.trim();
  if (!name) return fail("create requires name");
  if (!prompt) return fail("create requires prompt");
  const id = await runIdOf("cron:create:" + String(api.taskId));
  return api.commit(async (tx) => {
    const draft = await tx.doc(CronJobsDoc);
    const existing = draft.jobs.find((job) => job.id === id);
    if (existing !== undefined) return ok("scheduled " + describe(existing, args.tz), "create", id);
    if (draft.deleted?.some((row) => row.id === id)) return ok("scheduled " + shortId(id) + " (since deleted)", "create", id);
    const now = Date.now();
    const schedule = scheduleOf(args, now);
    if (typeof schedule === "string") return fail(schedule);
    const job: ScheduledJob = { id, name, mode: args.mode ?? "task", prompt, schedule, state: "active", nextRunAt: nextRunAfter(schedule, now), lastRun: null };
    draft.jobs.push(job);
    return ok("scheduled " + describe(job, args.tz), "create", id);
  }, context);
}

async function list(api: ToolExecutionApi<ScheduleDetails>, context: Context): Promise<ToolExecutionResult<ScheduleDetails>> {
  const jobs = (await api.snapshot(CronJobsDoc, context))?.jobs ?? [];
  return ok(jobs.length === 0 ? "No scheduled jobs." : jobs.map((job) => describe(job)).join("\n"), "list", null);
}

async function update(api: ToolExecutionApi<ScheduleDetails>, args: ScheduleArgs, context: Context): Promise<ToolExecutionResult<ScheduleDetails>> {
  const input = args.id?.trim();
  if (!input) return fail(args.action + " requires id");
  const jobs = (await api.snapshot(CronJobsDoc, context))?.jobs ?? [];
  const target = resolve(jobs, input);
  if (typeof target === "string") return fail(target);
  const now = Date.now();
  if (args.action === "resume" && target.schedule.kind === "once" && target.schedule.at <= now) return fail("the once time has passed; create a new job");
  await api.commit(async (tx) => {
    const draft = await tx.doc(CronJobsDoc);
    const job = draft.jobs.find((entry) => entry.id === target.id);
    if (!job) return;
    if (args.action === "delete") {
      draft.deleted = [...(draft.deleted ?? []), scheduleRow(job, "deleted")];
      draft.jobs.splice(draft.jobs.indexOf(job), 1);
      return;
    }
    job.state = args.action === "pause" ? "paused" : "active";
    if (args.action === "resume") job.nextRunAt = nextRunAfter(job.schedule, now);
  }, context);
  const updated = args.action === "delete" ? "deleted " + shortId(target.id) : describe({ ...target, state: args.action === "pause" ? "paused" : "active" });
  return ok(updated, args.action, target.id);
}

export const ScheduleTool: ToolRegistration = defineTool({
  name: "schedule",
  description: [
    "Manage Alarms and scheduled tasks. For a user reminder (including a timer), create a Schedule with mode=reminder and put what the user wants to be reminded about in prompt. When due, the main Lulu sends the reminder in Chat. Use mode=task when the user wants work performed at that time.",
    "Actions: create (name, mode, prompt, kind=once with at or inMinutes, or kind=daily with time and tz), list, pause, resume, delete (id or unique id prefix).",
    "For today, tomorrow, or another local date and time, use local at with tz from the user or device clock. Do not append Z to a local time. For elapsed time such as in 30 minutes use inMinutes. If a local time zone is unknown, ask the user instead of guessing UTC or inferring from language.",
    "After creation succeeds, confirm the actual scheduled date and time in the user's local zone with send_to_user. If the user has not kept the Schedule Overview on Panel, also send a card with type widget and widget { kind: panel, panel: { body: { kind: schedules } } }. A kept overview updates automatically.",
    "Keep this machinery private: never mention job ids or internal state to the user unless they ask.",
  ].join(" "),
  parameters: ScheduleParams,
  replay: "safe",
  executionMode: "parallel",
  execute: async (args, api, context) => {
    switch ((args as ScheduleArgs).action) {
      case "create":
        return create(api, args as ScheduleArgs, context);
      case "list":
        return list(api, context);
      case "pause":
      case "resume":
      case "delete":
        return update(api, args as ScheduleArgs, context);
      default:
        return fail("unknown action: " + String((args as ScheduleArgs).action));
    }
  },
});

const ScheduledJobsSection = section("scheduled_jobs", async (input, context) => {
  const jobs = (await input.read.snapshot(CronJobsDoc, context))?.jobs ?? [];
  const rows = jobs.filter((job) => job.state === "active" || job.state === "paused").map((job) => "- " + job.name + " (" + job.schedule.kind + ", " + job.state + ")");
  return rows.length === 0 ? undefined : rows.join("\n");
});

export const CronExtension = defineExtension({
  name: STORED_EXTENSION_NAMES.cron,
  tools: [ScheduleTool],
  sections: [ScheduledJobsSection],
});

export const scheduleSend: CardContribution = defineSendCard({
  schema: Type.Object({
    kind: Type.Literal("panel"),
    panel: Type.Object({
      body: Type.Object({ kind: Type.Literal("schedules") }, { additionalProperties: false }),
    }, { additionalProperties: false, description: "A Schedule Overview filled from the saved jobs by the server" }),
  }),
  preamble: ["For reminders, set an Alarm with schedule mode=reminder."],
  instructions: [
    "Use schedule with mode=reminder to set an Alarm. Confirm the actual local date and time from the schedule result or convert it to the user's zone. Use the Schedule Overview card for verification when available.",
    "Use widget { kind: panel, panel: { body: { kind: schedules } } } to offer the Schedule Overview. The server supplies the job rows. A Schedule Overview already kept on Panel updates from the saved jobs.",
  ],
  async prepare(_input, read, context) {
    const revision = await scheduleOfferRevision(read, context);
    if (revision === undefined) {
      return { error: "The Schedule Overview is already on Panel. Send a text confirmation about the schedule." };
    }
    const cron = await read.snapshot(CronJobsDoc, context);
    const rows = [...(cron?.deleted ?? []), ...(cron?.jobs ?? []).map((job) => scheduleRow(job))].reverse();
    return {
      card: {
        kind: "panel",
        panel: {
          id: SCHEDULE_WIDGET_ID,
          size: "m",
          title: "定时任务",
          icon: "clock",
          body: { kind: "schedules", revision, rows },
        },
      },
    };
  },
});
