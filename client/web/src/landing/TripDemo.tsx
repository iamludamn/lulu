import { useRef, useState, type PointerEvent } from "react";
import { Tabs } from "radix-ui";
import {
  Backpack,
  Check,
  Circle,
  CircleCheck,
  FileText,
  FolderDown,
  Grid2X2,
  ListChecks,
  NotebookPen,
  Plus,
  RotateCcw,
} from "lucide-react";

const items = ["装满水壶", "收好防风外套", "下载离线地图"];
const tabs = [
  { value: "panel", label: "视图" },
  { value: "chat", label: "对话" },
  { value: "notes", label: "笔记" },
];

export function TripDemo() {
  const [page, setPage] = useState("chat");
  const [kept, setKept] = useState(false);
  const [saved, setSaved] = useState(false);
  const [remaining, setRemaining] = useState(items);
  const checks = useRef(new Map<string, HTMLButtonElement>());
  const tabButtons = useRef(new Map<string, HTMLButtonElement>());
  const resetButton = useRef<HTMLButtonElement>(null);
  const drag = useRef<{ x: number; y: number; id: number; destination: string } | null>(null);
  const dragged = useRef(false);

  function openPage(value: string) {
    setPage(value);
    tabButtons.current.get(value)?.focus({ preventScroll: true });
  }

  function keepOffer(destination: string) {
    if (destination === "panel") setKept(true);
    else setSaved(true);
    openPage(destination);
  }

  function startDrag(event: PointerEvent) {
    dragged.current = false;
    if (!event.isPrimary || event.button !== 0 || !(event.target instanceof Element)) return;
    const destination = event.target.closest<HTMLElement>("[data-destination]")?.dataset.destination;
    if (!destination) return;
    drag.current = { x: event.clientX, y: event.clientY, id: event.pointerId, destination };
    event.target.setPointerCapture(event.pointerId);
  }

  function finishDrag(event: PointerEvent) {
    const start = drag.current;
    if (!start || event.pointerId !== start.id) return;
    drag.current = null;
    const dx = event.clientX - start.x;
    const dy = event.clientY - start.y;
    if (Math.abs(dx) < 40 || Math.abs(dx) < Math.abs(dy) * 1.5) return;
    dragged.current = true;
    if ((start.destination === "panel" && dx < 0) || (start.destination === "notes" && dx > 0))
      keepOffer(start.destination);
  }

  function check(item: string) {
    const next = remaining.filter((value) => value !== item);
    setRemaining(next);
    requestAnimationFrame(() =>
      (checks.current.get(next[0]) ?? resetButton.current)?.focus({ preventScroll: true }),
    );
  }

  function replay() {
    setRemaining(items);
    setKept(false);
    setSaved(false);
    openPage("chat");
  }

  const checklist = (interactive: boolean) => (
    <div className="trip-checklist" data-destination={interactive ? undefined : "panel"}>
      <div className="list-heading">
        <span className="pack-icon">
          <Backpack />
        </span>
        <div>
          <span className="list-kind">出发清单</span>
          <h3>周末徒步</h3>
        </div>
      </div>
      <ul className="pack-items">
        {(interactive ? remaining : items).map((item) => (
          <li key={item}>
            {interactive ? (
              <button
                ref={(node) => {
                  if (node) checks.current.set(item, node);
                  else checks.current.delete(item);
                }}
                type="button"
                onClick={() => check(item)}
                aria-label={`完成：${item}`}
              >
                <Circle />
                {item}
              </button>
            ) : (
              <span>
                <Circle />
                {item}
              </span>
            )}
          </li>
        ))}
      </ul>
      {interactive ? (
        <p className="check-hint">
          <ListChecks />
          点选已备好的物品
        </p>
      ) : (
        <button className="keep-button" type="button" onClick={() => keepOffer("panel")}>
          {kept ? <Check /> : <Plus />}
          {kept ? "已加入，查看清单" : "加入视图"}
        </button>
      )}
    </div>
  );

  return (
    <section className="trip-demo" id="demo" aria-label="周末徒步互动演示" tabIndex={-1}>
      <div className="demo-bar">
        <span className="demo-brand">
          <img src="/icon.svg" alt="" width="28" height="28" />
          lulu
        </span>
        <span className="demo-caption">互动演示</span>
      </div>
      <Tabs.Root value={page} onValueChange={setPage} className="demo-tabs">
        <Tabs.List aria-label="体验 lulu" className="demo-switch">
          {tabs.map(({ value, label }) => (
            <Tabs.Trigger
              key={value}
              value={value}
              ref={(node) => {
                if (node) tabButtons.current.set(value, node);
                else tabButtons.current.delete(value);
              }}
            >
              {label}
            </Tabs.Trigger>
          ))}
        </Tabs.List>
        <Tabs.Content
          value="chat"
          className="demo-stage"
          onPointerDown={startDrag}
          onPointerUp={finishDrag}
          onPointerCancel={() => {
            drag.current = null;
          }}
          onClickCapture={(event) => {
            if (dragged.current && event.detail > 0) event.stopPropagation();
          }}
        >
          <p className="demo-question">周末去徒步，帮我准备清单和路线。</p>
          {checklist(false)}
          <button
            type="button"
            className="demo-file"
            data-destination="notes"
            onClick={() => keepOffer("notes")}
          >
            <FileText />
            <span>湖畔路线.md</span>
            <small>{saved ? "查看笔记" : "收藏到笔记"}</small>
          </button>
        </Tabs.Content>
        <Tabs.Content value="panel" className="demo-stage">
          <div className="demo-panel-head">
            <span>
              <Grid2X2 />
              关注事项
            </span>
            <h2>四时风物</h2>
          </div>
          {kept ? (
            remaining.length ? (
              checklist(true)
            ) : (
              <div className="demo-empty">
                <CircleCheck />
                <h3>可以出发了！</h3>
                <p>清单已完成，视图又空出了一格。</p>
              </div>
            )
          ) : (
            <div className="demo-empty">
              <Backpack />
              <h3>还没有小组件</h3>
              <p>去对话，把出发清单加入视图。</p>
              <button type="button" onClick={() => openPage("chat")}>
                返回对话
              </button>
            </div>
          )}
        </Tabs.Content>
        <Tabs.Content value="notes" className="demo-stage">
          <div className="demo-panel-head">
            <span>
              <NotebookPen />
              我的收藏
            </span>
            <h2>片刻思绪</h2>
          </div>
          {saved ? (
            <div className="route-note">
              <span>
                <FileText />
                湖畔路线.md
              </span>
              <h3>沿湖走半日</h3>
              <ol>
                <li>从湖口的木栈道出发。</li>
                <li>沿东岸走到松林，在湖边野餐。</li>
                <li>午后原路返回，留时间看山景。</li>
              </ol>
            </div>
          ) : (
            <div className="demo-empty">
              <FolderDown />
              <h3>还没有收藏文件</h3>
              <p>去对话，把湖畔路线收藏到笔记。</p>
              <button type="button" onClick={() => openPage("chat")}>
                返回对话
              </button>
            </div>
          )}
        </Tabs.Content>
      </Tabs.Root>
      <div className="demo-foot">
        <span role="status">
          {page === "panel" && kept
            ? `已完成 ${items.length - remaining.length} / ${items.length} 项`
            : page === "notes" && saved
              ? "已收藏 1 份文件"
              : page === "chat"
                ? "清单可左滑，文件可右滑"
                : "周末徒步示例"}
        </span>
        {(kept || saved) && (
          <button type="button" ref={resetButton} onClick={replay}>
            <RotateCcw />
            重玩
          </button>
        )}
      </div>
    </section>
  );
}
