import { LandingPage } from "./landing/LandingPage";
import { McpPage } from "./mcp/McpPage";

export function App() {
  if (location.pathname === "/mcp" || location.pathname === "/mcp/") return <McpPage />;
  if (location.pathname === "/") return <LandingPage />;
  return <main>lulu</main>;
}
