import type { Session, Status } from "./types";

export const C = {
  reset: "\x1b[0m",
  bold: "\x1b[1m",
  dim: "\x1b[2m",
  inv: "\x1b[7m",
  red: "\x1b[31m",
  green: "\x1b[32m",
  yellow: "\x1b[33m",
  blue: "\x1b[34m",
  magenta: "\x1b[35m",
  cyan: "\x1b[36m",
  gray: "\x1b[90m",
};

const ANSI_RE = /\x1b\[[0-9;?]*[A-Za-z]/g;
const WIDE_RE = /[\u1100-\u115F\u2E80-\uA4CF\uAC00-\uD7A3\uF900-\uFAFF\uFE30-\uFE4F\uFF00-\uFF60\uFFE0-\uFFE6]|\p{Extended_Pictographic}/u;
const ZERO_RE = /\p{Mn}|\uFE0F|\u200D/u;

function charWidth(ch: string): number {
  if (ZERO_RE.test(ch)) return 0;
  return WIDE_RE.test(ch) ? 2 : 1;
}

export function width(s: string): number {
  let w = 0;
  for (const ch of s.replace(ANSI_RE, "")) w += charWidth(ch);
  return w;
}

/** Truncate (with …) or pad a plain string to exactly `w` columns. */
export function fit(s: string, w: number, align: "left" | "right" = "left"): string {
  if (w <= 0) return "";
  s = s.normalize("NFC").replace(/[\r\n\t]+/g, " ");
  let out = "";
  let cur = 0;
  const total = width(s);
  if (total > w) {
    for (const ch of s) {
      const cw = charWidth(ch);
      if (cur + cw > w - 1) break;
      out += ch;
      cur += cw;
    }
    return out + "…" + " ".repeat(Math.max(0, w - cur - 1));
  }
  const pad = " ".repeat(w - total);
  return align === "left" ? s + pad : pad + s;
}

/** Pad/truncate a string that may contain ANSI codes, by visible width. */
export function fitAnsi(s: string, w: number): string {
  const vis = width(s);
  if (vis <= w) return s + " ".repeat(w - vis);
  // slow path: walk tokens
  let out = "";
  let cur = 0;
  const parts = s.split(/(\x1b\[[0-9;?]*[A-Za-z])/);
  for (const p of parts) {
    if (p.startsWith("\x1b[")) {
      out += p;
      continue;
    }
    for (const ch of p) {
      const cw = charWidth(ch);
      if (cur + cw > w - 1) return out + "…" + C.reset + " ".repeat(Math.max(0, w - cur - 1));
      out += ch;
      cur += cw;
    }
  }
  return out;
}

export function dur(ms: number): string {
  if (ms < 0) ms = 0;
  const s = Math.floor(ms / 1000);
  if (s < 60) return `${s}s`;
  const m = Math.floor(s / 60);
  if (m < 60) return `${m}m${String(s % 60).padStart(2, "0")}s`;
  const h = Math.floor(m / 60);
  if (h < 24) return `${h}h${String(m % 60).padStart(2, "0")}m`;
  return `${Math.floor(h / 24)}d${h % 24}h`;
}

export function tok(n: number | undefined): string {
  if (n === undefined) return "—";
  if (n >= 1_000_000) return `${(n / 1_000_000).toFixed(n % 1_000_000 === 0 ? 0 : 1)}M`;
  if (n >= 1000) return `${Math.round(n / 1000)}k`;
  return String(n);
}

export const STATUS_LABEL: Record<Status, string> = {
  busy: "trabalhando",
  waiting: "aguardando você",
  idle: "ociosa",
  shell: "shell",
  dead: "encerrada",
  unknown: "?",
};

export function statusIcon(s: Status, color = true): string {
  const map: Record<Status, [string, string]> = {
    busy: ["●", C.green],
    waiting: ["◆", C.yellow],
    idle: ["○", C.gray],
    shell: ["$", C.blue],
    dead: ["×", C.red],
    unknown: ["?", C.gray],
  };
  const [ch, col] = map[s];
  return color ? `${col}${ch}${C.reset}` : ch;
}

export function pct(s: Session): number | undefined {
  if (!s.contextTokens || !s.contextMax) return undefined;
  return (s.contextTokens / s.contextMax) * 100;
}

export function pctColor(p: number): string {
  return p >= 80 ? C.red : p >= 50 ? C.yellow : C.green;
}

export function bar(p: number, w: number, color = true): string {
  const filled = Math.max(0, Math.min(w, Math.round((p / 100) * w)));
  const b = "█".repeat(filled) + "░".repeat(w - filled);
  return color ? `${pctColor(p)}${b}${C.reset}` : b;
}

export function shortModel(m?: string): string {
  if (!m) return "—";
  return m.replace(/^claude-/, "").replace(/-\d{8}$/, "");
}

export function timeText(s: Session, now: number): string {
  const d = dur(now - s.statusSince);
  if (s.status === "busy" || s.status === "waiting") return d;
  return `há ${d}`;
}

export function activityText(s: Session): string {
  if ((s.status === "busy" || s.status === "waiting") && s.currentTool && s.pendingTool) {
    return `${s.currentTool}${s.currentToolDetail ? ": " + s.currentToolDetail : ""}`;
  }
  return s.lastPrompt ? `“${s.lastPrompt}”` : "";
}
