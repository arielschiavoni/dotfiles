// Replaces pi's footer with the same three lines, each part in its own theme
// color. The built-in footer draws everything in `dim`, a single saturated
// hue in tokyonight. Colors are theme roles, so any theme still works:
//
//   ~/repos/dotfiles (main) • session name       directory blue, rest gray
//   ↑138 ↓25k R3.6M W212k CH98.7% $1.132 (sub) 9.9%/1.0M   (anthropic) model • medium
//   🔒 pi-safe                                   statuses from ctx.ui.setStatus()
//
// Model and cost are purple, the thinking level has the input border's color
// (the theme's thinking* ramp), and the cache hit rate goes from red to green.
import type {
  CompactionEntry,
  ExtensionAPI,
  SessionEntry,
  ThemeColor,
} from "@earendil-works/pi-coding-agent";
import { truncateToWidth, visibleWidth } from "@earendil-works/pi-tui";
import { homedir } from "node:os";
import { sep } from "node:path";

type Usage = NonNullable<CompactionEntry["usage"]>;

type Totals = {
  input: number;
  output: number;
  cacheRead: number;
  cacheWrite: number;
  cost: number;
  // Share of the latest prompt read from cache, in percent.
  cacheHit?: number;
};

// 999, 1.2k, 25k, 3.6M, 12M: the built-in footer's token format.
function fmt(n: number): string {
  if (n < 1000) return `${n}`;
  if (n < 10_000) return `${(n / 1000).toFixed(1)}k`;
  if (n < 1_000_000) return `${Math.round(n / 1000)}k`;
  return `${(n / 1_000_000).toFixed(n < 10_000_000 ? 1 : 0)}M`;
}

// ~/path for directories under $HOME.
function shortCwd(cwd: string): string {
  const home = homedir();
  if (cwd === home) return "~";
  return cwd.startsWith(home + sep) ? "~" + cwd.slice(home.length) : cwd;
}

// The usage an entry adds to the session's cost: replies, tool results that
// call a model, compactions and branch summaries, and standalone usage.
function entryUsage(e: SessionEntry): Usage | undefined {
  switch (e.type) {
    case "message":
      return "usage" in e.message ? (e.message.usage as Usage) : undefined;
    case "usage":
    case "compaction":
    case "branch_summary":
      return e.usage;
    default:
      return undefined;
  }
}

// Usage over the whole session, as the built-in footer counts it.
function sumUsage(entries: SessionEntry[]): Totals {
  const t: Totals = {
    input: 0,
    output: 0,
    cacheRead: 0,
    cacheWrite: 0,
    cost: 0,
  };
  for (const e of entries) {
    const u = entryUsage(e);
    if (!u) continue;
    t.input += u.input;
    t.output += u.output;
    t.cacheRead += u.cacheRead;
    t.cacheWrite += u.cacheWrite;
    t.cost += u.cost.total;
    if (e.type === "message" && e.message.role === "assistant") {
      const prompt = u.input + u.cacheRead + u.cacheWrite;
      t.cacheHit = prompt > 0 ? (u.cacheRead / prompt) * 100 : undefined;
    }
  }
  return t;
}

// Cache hit rate: red when low, green from 90%.
function cacheColor(hit: number): ThemeColor {
  if (hit >= 90) return "syntaxString";
  if (hit >= 60) return "syntaxFunction";
  if (hit >= 30) return "syntaxNumber";
  return "error";
}

// Context window use, as the built-in footer colors it.
function contextColor(percent: number): ThemeColor {
  if (percent > 90) return "error";
  if (percent > 70) return "warning";
  return "muted";
}

export default function (pi: ExtensionAPI) {
  pi.on("session_start", async (_event, ctx) => {
    if (!ctx.hasUI) return;

    ctx.ui.setFooter((tui, theme, footerData) => {
      const c = (color: ThemeColor, text: string) => theme.fg(color, text);
      const dot = " " + c("dim", "•") + " ";

      // The footer renders on every frame. Each new entry becomes the leaf, so
      // the totals are summed again only when the leaf changes.
      let cached: { leaf: string | null; totals: Totals } | undefined;
      const totals = () => {
        const leaf = ctx.sessionManager.getLeafId();
        if (cached?.leaf !== leaf) {
          cached = { leaf, totals: sumUsage(ctx.sessionManager.getEntries()) };
        }
        return cached.totals;
      };

      // Line 1: directory, git branch, session name.
      const location = () => {
        let s = c("syntaxFunction", shortCwd(ctx.sessionManager.getCwd()));
        const branch = footerData.getGitBranch();
        if (branch) s += " " + c("syntaxComment", `(${branch})`);
        const name = ctx.sessionManager.getSessionName();
        if (name) s += dot + c("muted", name);
        return s;
      };

      // Line 2, left: tokens in and out, cache, cost, context window.
      const stats = () => {
        const t = totals();
        const parts: string[] = [];
        if (t.input) parts.push(c("muted", `↑${fmt(t.input)}`));
        if (t.output) parts.push(c("muted", `↓${fmt(t.output)}`));
        if (t.cacheRead) parts.push(c("syntaxComment", `R${fmt(t.cacheRead)}`));
        if (t.cacheWrite) {
          parts.push(c("syntaxComment", `W${fmt(t.cacheWrite)}`));
        }
        if (t.cacheHit !== undefined && (t.cacheRead || t.cacheWrite)) {
          parts.push(c(cacheColor(t.cacheHit), `CH${t.cacheHit.toFixed(1)}%`));
        }
        // OAuth logins are subscriptions: the cost is what the API would charge.
        const sub = ctx.model && ctx.modelRegistry.isUsingOAuth(ctx.model);
        if (t.cost || sub) {
          const cost = `$${t.cost.toFixed(3)}${sub ? " (sub)" : ""}`;
          parts.push(c("syntaxKeyword", cost));
        }
        const usage = ctx.getContextUsage();
        const window = usage?.contextWindow ?? ctx.model?.contextWindow ?? 0;
        const percent = usage?.percent;
        const used = percent == null ? "?" : percent.toFixed(1);
        parts.push(c(contextColor(percent ?? 0), `${used}%/${fmt(window)}`));
        return parts.join(" ");
      };

      // Line 2, right: model and thinking level, and the provider when more
      // than one is configured and the line has room for it.
      const model = (room: number) => {
        let s = c("syntaxKeyword", ctx.model?.id ?? "no-model");
        if (ctx.model?.reasoning) {
          const level = pi.getThinkingLevel();
          const label = level === "off" ? "thinking off" : level;
          s += dot + theme.getThinkingBorderColor(level)(label);
        }
        if (ctx.model && footerData.getAvailableProviderCount() > 1) {
          const full = c("syntaxComment", `(${ctx.model.provider})`) + " " + s;
          if (visibleWidth(full) <= room) s = full;
        }
        return s;
      };

      // Line 3: extension statuses, sorted by key, each on one line.
      const statuses = () =>
        [...footerData.getExtensionStatuses().entries()]
          .sort(([a], [b]) => a.localeCompare(b))
          .map(([, text]) => text.replace(/\s+/g, " ").trim())
          .join(" ");

      return {
        dispose: footerData.onBranchChange(() => tui.requestRender()),
        invalidate() {},
        render(width: number): string[] {
          const ellipsis = c("dim", "...");
          const left = stats();
          // At least two spaces between the two halves of line 2.
          const right = model(width - visibleWidth(left) - 2);
          const gap = width - visibleWidth(left) - visibleWidth(right);
          const lines = [
            truncateToWidth(location(), width, ellipsis),
            truncateToWidth(
              left + " ".repeat(Math.max(2, gap)) + right,
              width,
              "",
            ),
          ];
          const status = statuses();
          if (status) lines.push(truncateToWidth(status, width, ellipsis));
          return lines;
        },
      };
    });
  });
}
