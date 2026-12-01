import {
  AudioLines,
  BellRing,
  BookOpen,
  CalendarDays,
  CodeXml,
  Compass,
  FileText,
  GitFork,
  MapPinned,
  MessageCircle,
  Mic,
  NotebookPen,
  Orbit,
  PanelsTopLeft,
  Plug,
  Server,
} from "lucide-react";
import { TripDemo } from "./TripDemo";
import "./landing.css";

const repository = "https://github.com/iamludamn/lulu";
const setupGuide = `${repository}/blob/main/docs/deployment.md`;

function Wordmark() {
  return (
    <a className="lulu-wordmark" href="#top" aria-label="lulu 首页">
      <img src="/icon.svg" alt="" width="36" height="36" />
      <span>lulu</span>
    </a>
  );
}

function Features() {
  return (
    <section id="features" className="landing-section feature-section" aria-labelledby="features-title">
      <div className="section-intro">
        <h2 id="features-title">路上的事，也交给 lulu。</h2>
        <p>从出发前的提醒，到下一次想去的地方。</p>
      </div>
      <div className="features-grid">
        <article className="feature-story">
          <div className="feature-illustration memory-illustration" aria-hidden="true">
            <div className="memory-paper">
              <span>
                <MapPinned />
                记忆摘录
              </span>
              <strong>喜欢有湖的路线</strong>
              <small>来自上一次徒步的对话</small>
            </div>
          </div>
          <h3>
            <Orbit />
            记得上次聊到哪儿
          </h3>
          <p>lulu 会把对话里的偏好带到下一次。再问周末去哪儿时，你可以从上次那片湖说起。</p>
        </article>
        <article className="feature-story">
          <div className="feature-illustration schedule-illustration" aria-hidden="true">
            <div className="alarm-slip">
              <span>
                <CalendarDays />
                周六早晨
              </span>
              <strong>07:30</strong>
              <small>
                <BellRing />
                出发前检查背包
              </small>
            </div>
          </div>
          <h3>
            <BellRing />
            到点就来提醒
          </h3>
          <p>约好时间，lulu 会在对话里提醒你。需要每天重复的事，也可以安排成定时任务。</p>
        </article>
        <article className="feature-story">
          <div className="feature-illustration voice-illustration" aria-hidden="true">
            <div className="voice-orb">
              <Mic />
            </div>
            <div className="voice-wave">
              {[8, 16, 10, 22, 32, 18, 26, 12, 34, 42, 25, 16, 28, 38, 22, 14, 30, 20, 12, 7].map(
                (height, index) => (
                  <i key={index} style={{ height }} />
                ),
              )}
            </div>
          </div>
          <h3>
            <AudioLines />
            边走边聊
          </h3>
          <p>直接和 lulu 语音通话，或把一句话听写成草稿。通话时，交给它的工作也能在后台继续。</p>
        </article>
      </div>
    </section>
  );
}

export function LandingPage() {
  return (
    <div className="landing" id="top">
      <a className="skip-link" href="#main">
        跳到主要内容
      </a>
      <header className="landing-nav">
        <Wordmark />
        <nav aria-label="主导航">
          <a href="#demo">互动演示</a>
          <a href="#features">产品特色</a>
          <a href="#hosting">自托管</a>
        </nav>
        <a className="source-link" href={repository}>
          <GitFork />
          GitHub
        </a>
      </header>
      <main id="main">
        <section className="landing-hero" aria-labelledby="landing-title">
          <div className="hero-inner">
            <div className="hero-copy">
              <p className="hero-kicker">
                <span />
                iOS 个人 AI 助手
              </p>
              <h1 id="landing-title">
                把对话，
                <br />
                带进生活。
              </h1>
              <p className="hero-description">
                把计划变成清单，把文件收进笔记。
                <br />
                下次打开 lulu，就从这里继续。
              </p>
              <div className="hero-actions">
                <a className="landing-btn solid-btn" href="#demo">
                  <Compass />
                  体验演示
                </a>
                <a className="landing-btn glass-btn" href="#hosting">
                  <Server />
                  自托管 lulu
                </a>
              </div>
            </div>
            <TripDemo />
          </div>
        </section>
        <Features />
        <section className="landing-section workflow-section" aria-labelledby="workflow-title">
          <div className="workflow-title">
            <h2 id="workflow-title">
              聊完之后，
              <br />
              东西都在哪儿？
            </h2>
            <p>你决定哪些结果值得留下。</p>
          </div>
          <dl className="workflow-list">
            <div>
              <dt>
                <MessageCircle />
                对话
              </dt>
              <dd>lulu 把清单、小组件和文件做成卡片，先让你预览。</dd>
            </div>
            <div>
              <dt>
                <PanelsTopLeft />
                视图
              </dt>
              <dd>把小组件加入视图，就能勾选待办、查看日程，或打开会随数据更新的交互页面。</dd>
            </div>
            <div>
              <dt>
                <NotebookPen />
                笔记
              </dt>
              <dd>把文件收藏到笔记，和自己写下的记录放在一起，以后还能回来翻看。</dd>
            </div>
          </dl>
        </section>
        <section id="hosting" className="hosting-section" aria-labelledby="hosting-title">
          <div className="hosting-inner">
            <div>
              <span className="hosting-meta">
                <CodeXml />
                MIT 开源项目
              </span>
              <h2 id="hosting-title">搭建自己的 lulu。</h2>
              <p>
                在自己的 Cloudflare 账户部署服务，用 Xcode 构建 iOS 客户端。连接自己的模型，也可以通过 MCP
                接入常用工具。
              </p>
              <div className="hosting-actions">
                <a className="landing-btn light-btn" href={setupGuide}>
                  <BookOpen />
                  阅读部署指南
                </a>
                <a href={`${repository}#start-here`} className="hosting-text-link">
                  查看构建步骤
                </a>
              </div>
            </div>
            <div className="hosting-notes">
              <div>
                <Server />
                <p>
                  <strong>为一个人运行</strong>
                  <span>为 HTTP 和 WebSocket 配置访问保护，再连接自己的设备。</span>
                </p>
              </div>
              <div>
                <Plug />
                <p>
                  <strong>按需连接服务</strong>
                  <span>模型、语音和沙箱等外部服务使用自己的凭证，费用由服务商收取。</span>
                </p>
              </div>
            </div>
          </div>
        </section>
      </main>
      <footer className="landing-footer">
        <Wordmark />
        <nav aria-label="页脚导航">
          <a href="/mcp">
            <Plug />
            管理 MCP 连接
          </a>
          <a href={`${repository}/blob/main/LICENSE`}>
            <FileText />
            MIT 许可
          </a>
        </nav>
      </footer>
    </div>
  );
}
