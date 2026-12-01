import { useRef, useState } from "react";
import { AlarmClock, Check, ClipboardList, FileText, Inbox, Layers2, Power, Radio } from "lucide-react";

export type DemoMode = "standby" | "memory" | "schedule" | "delivery";
const keys = [
  { mode: "memory", name: "记忆", icon: Layers2 },
  { mode: "schedule", name: "执行", icon: AlarmClock },
  { mode: "delivery", name: "交付", icon: Inbox },
] as const;

const examples = {
  release: { topic: "版本动态", details: ["移动端已发布新版本。", "同步服务的更新仍在测试中。"] },
  tasks: { topic: "待办进展", details: ["移动端的验收已完成。", "同步服务还有一项待复核。"] },
};
type Topic = keyof typeof examples;
type Report = { topic: Topic; time: string; saved: boolean };

export function AgentDemo({ mode, onMode }: { mode: DemoMode; onMode: (value: DemoMode) => void }) {
  const [topic, setTopic] = useState<Topic>("release");
  const [time, setTime] = useState("08:00");
  const [report, setReport] = useState<Report | null>(null);
  const display = useRef<HTMLDivElement>(null);
  const active = mode !== "standby";
  const modeName = keys.find((key) => key.mode === mode)?.name ?? "待命";

  function show(next: DemoMode) {
    display.current?.focus({ preventScroll: true });
    onMode(next);
  }

  function run() {
    setReport({ topic, time, saved: false });
    show("delivery");
  }

  return (
    <section className="sky-demo" id="demo" data-mode={mode} tabIndex={-1} aria-label="lulu 晨报任务互动演示">
      <div className="terminal-shadow" aria-hidden="true" />
      <div className="terminal-case">
        <div className="terminal-loop" aria-hidden="true" />
        <div className="terminal-front">
          <div className="terminal-brand">
            <span className="terminal-logotype">lulu</span>
            <span>Personal Agent</span>
            <i className="speaker" aria-hidden="true" />
          </div>
          <div className="terminal-bezel">
            <div
              className="terminal-display"
              id="agent-screen"
              ref={display}
              role="region"
              aria-label={`演示屏幕 · ${modeName}`}
              tabIndex={-1}
            >
              <div className="screen-topline">
                <span>
                  <i />
                  {modeName}
                </span>
                <span>晨报任务演示</span>
              </div>
              {mode === "standby" && (
                <div className="screen-home">
                  <button
                    type="button"
                    className="core-button"
                    onClick={() => show("memory")}
                    aria-label="轻触光核，开始演示"
                  >
                    <span className="core-rings" aria-hidden="true">
                      <i />
                      <i />
                      <i />
                      <i />
                      <b className="light-core" />
                    </span>
                  </button>
                  <p>轻触光核，唤醒 lulu</p>
                </div>
              )}
              {mode === "memory" && (
                <div className="screen-content" key="memory">
                  <div className="screen-heading">
                    <h3>晨报里想看什么？</h3>
                    <p>告诉 lulu 你关心什么，它会在整理时用上。</p>
                  </div>
                  <fieldset className="screen-options">
                    <legend className="sr-only">晨报偏好</legend>
                    {(["release", "tasks"] as const).map((value) => (
                      <label key={value}>
                        <input
                          type="radio"
                          name="brief-topic"
                          checked={topic === value}
                          onChange={() => setTopic(value)}
                        />
                        {examples[value].topic}
                      </label>
                    ))}
                  </fieldset>
                  <button className="screen-action" type="button" onClick={() => show("schedule")}>
                    安排晨报
                  </button>
                </div>
              )}
              {mode === "schedule" && (
                <div className="screen-content" key="schedule">
                  <div className="screen-heading">
                    <h3>每天整理一份晨报</h3>
                    <p>从示例项目读取{examples[topic].topic}，摘出两条要点。</p>
                  </div>
                  <fieldset className="screen-options">
                    <legend className="sr-only">每天执行的时间</legend>
                    {["08:00", "09:00"].map((value) => (
                      <label key={value}>
                        <input
                          type="radio"
                          name="brief-time"
                          checked={time === value}
                          onChange={() => setTime(value)}
                        />
                        {value}
                      </label>
                    ))}
                  </fieldset>
                  <button className="screen-action" type="button" onClick={run}>
                    <Radio />
                    执行一次示例
                  </button>
                </div>
              )}
              {mode === "delivery" &&
                (report ? (
                  <div className="screen-content" key="result">
                    <div className="screen-heading">
                      <span className="report-time">
                        <FileText />
                        {report.time} 晨报
                      </span>
                      <h3>{examples[report.topic].topic}</h3>
                    </div>
                    <ul className="screen-bullets">
                      {examples[report.topic].details.map((line) => (
                        <li key={line}>{line}</li>
                      ))}
                    </ul>
                    <button
                      className="screen-action"
                      type="button"
                      disabled={report.saved}
                      onClick={() => {
                        display.current?.focus({ preventScroll: true });
                        setReport({ ...report, saved: true });
                      }}
                    >
                      {report.saved ? <Check /> : <ClipboardList />}
                      {report.saved ? "已收藏到笔记" : "收藏到笔记"}
                    </button>
                  </div>
                ) : (
                  <div className="screen-content">
                    <div className="screen-heading">
                      <h3>等待第一份晨报</h3>
                      <p>执行一次示例，看看 lulu 会带回什么。</p>
                    </div>
                    <button className="screen-action" type="button" onClick={run}>
                      执行一次示例
                    </button>
                  </div>
                ))}
            </div>
          </div>
          <div className="terminal-controls" role="group" aria-label="演示面板">
            {keys.map(({ mode: value, name, icon: Icon }) => (
              <button
                type="button"
                className="terminal-key"
                aria-pressed={mode === value}
                aria-controls="agent-screen"
                key={value}
                onClick={() => show(value)}
              >
                <Icon />
                <span>{name}</span>
              </button>
            ))}
            <button
              className="power-key"
              type="button"
              aria-label={active ? "回到待命画面" : "唤醒 lulu"}
              title={active ? "待命" : "唤醒"}
              onClick={() => show(active ? "standby" : "memory")}
            >
              <Power />
            </button>
          </div>
        </div>
      </div>
      <span className="sr-only" role="status">
        {modeName}
        {mode === "delivery" && report?.saved ? "，文件已收藏到笔记" : ""}
      </span>
    </section>
  );
}
