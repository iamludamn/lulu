import assert from "node:assert/strict";
import { test } from "node:test";
import { formatLocalTime } from "../dist/cron/schedule.js";
import { scheduleOf } from "../dist/cron/tool.js";

const now = Date.parse("2026-11-29T04:00:00Z");
const once = (args, reference = now) => scheduleOf({ action: "create", kind: "once", ...args }, reference);

test("one-time alarms use the supplied zone or explicit offset instead of the server clock", () => {
  const expected = { kind: "once", at: Date.parse("2026-11-29T10:30:00Z") };
  assert.deepEqual(once({ at: "2026-11-29T18:30", tz: "Asia/Shanghai" }), expected);
  assert.deepEqual(once({ at: "2026-11-29T18:30:00+08:00" }), expected);
  assert.deepEqual(once({ at: "2026-11-29T10:30Z", tz: "Asia/Shanghai" }), expected);
  assert.equal(formatLocalTime(expected.at, "Asia/Shanghai"), "2026-11-29 18:30 (Asia/Shanghai)");
  assert.match(once({ at: "2026-11-29T18:30" }), /explicit offset or a valid tz/);
  assert.match(once({ at: "2026-11-29T18:30", tz: "invalid" }), /valid IANA/);
  assert.match(once({ at: "2026-11-31T18:30+08:00" }), /requires at/);
});

test("local alarms honor daylight saving offsets and reject nonexistent wall times", () => {
  assert.deepEqual(once({ at: "2027-07-05T09:00", tz: "America/New_York" }), {
    kind: "once", at: Date.parse("2027-07-05T13:00:00Z"),
  });
  assert.match(once({ at: "2027-03-14T02:30", tz: "America/New_York" }), /requires at/);
});

test("relative alarms add elapsed minutes across a local daylight saving change", () => {
  const beforeChange = Date.parse("2027-03-14T06:45:00Z");
  const tz = "America/New_York";
  const result = once({ inMinutes: 30, tz }, beforeChange);
  assert.deepEqual(result, { kind: "once", at: Date.parse("2027-03-14T07:15:00Z") });
  assert.equal(formatLocalTime(result.at, tz), "2027-03-14 03:15 (America/New_York)");
  assert.match(once({ inMinutes: 0 }), /in the future/);
  assert.match(once({ inMinutes: 30, at: "2026-11-29T10:30Z" }), /either at or inMinutes/);
});
