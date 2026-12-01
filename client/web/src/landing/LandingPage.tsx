import { useState } from "react";
import {
  AlarmClock,
  AudioLines,
  BookOpen,
  CheckCheck,
  CirclePlay,
  CloudSun,
  CodeXml,
  GitFork,
  Layers2,
  Plug,
  Server,
  SlidersHorizontal,
} from "lucide-react";
import { AgentDemo, type DemoMode } from "./AgentDemo";
import "./landing.css";
import "./terminal.css";

const repo = "https://github.com/iamludamn/lulu";
const deployGuide = `${repo}/blob/main/docs/deployment.md`;

const capabilities = [
  {
    icon: Layers2,
    title: "记住你的偏好",
    text: "跨对话保留你的习惯和常用格式。下次开口，lulu 可以接着上次的上下文工作。",
  },
  {
    icon: AlarmClock,
    title: "到点自己开工",
    text: "设好一次或每天重复的任务。时间一到，lulu 就在后台开始执行，也能按时在对话里提醒你。",
  },
  {
    icon: Plug,
    title: "调用你接入的工具",
    text: "通过 MCP 接入常用服务。需要运行命令、整理数据或生成文件时，lulu 可以使用独立沙箱。",
  },
  {
    icon: CheckCheck,
    title: "卡片交付，留不留你定",
    text: "在对话里预览成果，把可操作的清单和小组件加入视图，把要留下的文件收藏到笔记。",
  },
];

function Wordmark() {
  return (
    <a className="lulu-wordmark" href="#top" aria-label="lulu 首页">
      <img src="/icon.svg" alt="" width="36" height="36" />
      <span>lulu</span>
    </a>
  );
}

export function LandingPage() {
  const [mode, setMode] = useState<DemoMode>("standby");
  return (
    <div className="landing" id="top">
      <a className="skip-link" href="#main">
        跳到主要内容
      </a>
      <header className="landing-nav page-width">
        <Wordmark />
        <nav aria-label="主导航">
          <a href="#demo" onClick={() => setMode("memory")}>
            互动演示
          </a>
          <a href="#capabilities">能力</a>
          <a href="#hosting">自托管</a>
        </nav>
        <a className="repo-link" href={repo}>
          <GitFork />
          GitHub
        </a>
      </header>
      <main id="main">
        <section className="sky-hero" aria-labelledby="hero-title">
          <div className="sky-haze" aria-hidden="true" />
          <div className="hero-layout page-width">
            <div className="hero-copy">
              <p className="platform-line">
                <CloudSun />
                iOS Personal Agent
              </p>
              <h1 id="hero-title">
                <span>一方晴空</span>
                <span>把交代的事办妥</span>
              </h1>
              <p className="hero-description">
                自托管的个人 Agent，记住你的习惯，到点自动开工，调用你接入的工具，再把做好的结果交回你手里。
              </p>
              <div className="hero-actions">
                <a className="landing-btn primary-btn" href="#hosting">
                  <Server />
                  部署你的 Lulu
                </a>
                <a className="demo-link" href="#demo" onClick={() => setMode("memory")}>
                  <CirclePlay />
                  体验演示
                </a>
              </div>
            </div>
            <AgentDemo mode={mode} onMode={setMode} />
          </div>
        </section>
        <section id="capabilities" className="capability-section page-width" aria-labelledby="cap-title">
          <div className="cap-intro">
            <div>
              <p className="section-label">
                <SlidersHorizontal />
                Agent 能力
              </p>
              <h2 id="cap-title">从记在心里，到落回手里</h2>
            </div>
            <p>对话只是开头。lulu 能在后台继续推进，再把可查看、可操作的结果交给你。</p>
          </div>
          <div className="guide-fold">
            {capabilities.map(({ icon: Icon, title, text }) => (
              <article className="guide-panel" key={title}>
                <span className="guide-icon">
                  <Icon />
                </span>
                <h3>{title}</h3>
                <p>{text}</p>
              </article>
            ))}
          </div>
          <p className="voice-line">
            <AudioLines />
            你也可以直接和 lulu 语音通话，通话时交代的工作能在后台继续。
          </p>
        </section>
        <section id="hosting" className="hosting-section" aria-labelledby="host-title">
          <div className="hosting-inner page-width">
            <div>
              <p className="section-label">
                <CodeXml />
                MIT 开源项目
              </p>
              <h2 id="host-title">
                跑在你自己的云上，
                <br />
                只服务你一个人
              </h2>
            </div>
            <div className="hosting-details">
              <p>
                在自己的 Cloudflare 账户部署服务，配置模型凭证和访问保护。用 Xcode 构建 iOS 客户端，就能连上自己的
                lulu。
              </p>
              <div className="hosting-actions">
                <a className="landing-btn paper-btn" href={deployGuide}>
                  <BookOpen />
                  阅读部署指南
                </a>
                <a className="under-link" href={`${repo}#start-here`}>
                  查看构建步骤
                </a>
              </div>
            </div>
          </div>
        </section>
      </main>
      <footer className="landing-footer page-width">
        <Wordmark />
        <nav aria-label="页脚导航">
          <a href="/mcp">管理 MCP 连接</a>
          <a href={`${repo}/blob/main/LICENSE`}>MIT 许可</a>
        </nav>
      </footer>
    </div>
  );
}
