import { readdirSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { readCmux, type CmuxState } from "./cmux";
import { readTranscript } from "./transcript";
import type { Session, Status } from "./types";

const CLAUDE_DIR = process.env.CLAUDE_CONFIG_DIR ?? join(homedir(), ".claude");
const SESSIONS_DIR = join(CLAUDE_DIR, "sessions");

/** A tool call with no result for this long while busy = probably a permission prompt. */
const PENDING_TOOL_WAIT_MS = 8_000;

export interface Options {
  /** override every model's context window */
  ctxMax?: number;
  includeDead?: boolean;
}

function pidAlive(pid: number): boolean {
  try {
    process.kill(pid, 0);
    return true;
  } catch (e: any) {
    return e?.code === "EPERM";
  }
}

let settingsCache: { at: number; data: any } | undefined;
function settings(): any {
  if (settingsCache && Date.now() - settingsCache.at < 30_000) return settingsCache.data;
  let data = {};
  try {
    data = JSON.parse(readFileSync(join(CLAUDE_DIR, "settings.json"), "utf8"));
  } catch {}
  settingsCache = { at: Date.now(), data };
  return data;
}

/**
 * Context window used for the % bar. Order:
 *  1. --ctx-max flag
 *  2. settings.json modelSettings[<model>].autoCompactWindow (when auto-compact fires)
 *  3. a "[1m]" suffix on the model id
 *  4. 200k
 */
export function contextMax(model: string | undefined, opts: Options): number {
  if (opts.ctxMax) return opts.ctxMax;
  const ms = settings().modelSettings ?? {};
  if (model) {
    const base = model.replace(/\[.*\]$/, "");
    const w = ms[model]?.autoCompactWindow ?? ms[base]?.autoCompactWindow;
    if (typeof w === "number" && w > 0) return w;
    if (/\[1m\]/i.test(model)) return 1_000_000;
  }
  return 200_000;
}

/** Tab titles that say nothing about the session: fall back to Claude's name. */
function meaningfulTab(tab: string | undefined, cwd: string): string | undefined {
  const t = tab?.trim();
  if (!t) return undefined;
  if (/^(claude( code)?|zsh|bash|fish|sh|terminal)$/i.test(t)) return undefined;
  if (t.startsWith("/") || t.startsWith("~") || t === cwd) return undefined;
  return t;
}

let cmuxCache: { at: number; state: CmuxState } | undefined;
function cmuxState(): CmuxState {
  if (cmuxCache && Date.now() - cmuxCache.at < 3_000) return cmuxCache.state;
  cmuxCache = { at: Date.now(), state: readCmux() };
  return cmuxCache.state;
}

export function collect(opts: Options = {}): Session[] {
  let files: string[] = [];
  try {
    files = readdirSync(SESSIONS_DIR).filter((f) => f.endsWith(".json"));
  } catch {
    return [];
  }
  const cmux = cmuxState();
  const out: Session[] = [];
  const now = Date.now();

  for (const f of files) {
    let raw: any;
    try {
      raw = JSON.parse(readFileSync(join(SESSIONS_DIR, f), "utf8"));
    } catch {
      continue;
    }
    if (!raw?.pid || !raw?.sessionId) continue;
    const alive = pidAlive(raw.pid);
    if (!alive && !opts.includeDead) continue;

    let status: Status = alive ? ((["busy", "idle", "shell"].includes(raw.status) ? raw.status : "unknown") as Status) : "dead";
    const ref = cmux.bySession.get(raw.sessionId);
    const transcriptPath =
      ref?.transcriptPath ?? join(CLAUDE_DIR, "projects", String(raw.cwd ?? "").replace(/[^A-Za-z0-9]/g, "-"), `${raw.sessionId}.jsonl`);
    const t = readTranscript(transcriptPath);

    // cmux marks a session needsInput when Claude Code fires its Notification hook
    // (permission prompt, question); later hooks (PreToolUse, Stop) clear it.
    if (alive && status !== "shell" && /needs_?input/i.test(ref?.lifecycle ?? "")) {
      status = "waiting";
    } else if (
      status === "busy" &&
      t?.pendingTool &&
      t.currentToolSince &&
      now - t.currentToolSince > PENDING_TOOL_WAIT_MS &&
      ["AskUserQuestion", "ExitPlanMode"].includes(t.currentTool ?? "")
    ) {
      status = "waiting";
    }

    out.push({
      pid: raw.pid,
      sessionId: raw.sessionId,
      title: meaningfulTab(ref?.surfaceId ? cmux.surfaceNames.get(ref.surfaceId) : undefined, raw.cwd ?? "") ?? raw.name ?? "(sem nome)",
      name: raw.name ?? "(sem nome)",
      cwd: raw.cwd ?? "",
      status,
      statusSince: raw.statusUpdatedAt ?? raw.updatedAt ?? raw.startedAt ?? now,
      startedAt: raw.startedAt ?? now,
      workspaceId: ref?.workspaceId,
      workspaceName: ref ? cmux.workspaceNames.get(ref.workspaceId) : undefined,
      surfaceId: ref?.surfaceId,
      surfaceName: ref?.surfaceId ? cmux.surfaceNames.get(ref.surfaceId) : undefined,
      transcriptPath,
      model: t?.model,
      contextTokens: t?.contextTokens,
      contextMax: contextMax(t?.model, opts),
      lastPrompt: t?.lastPrompt,
      currentTool: t?.currentTool,
      currentToolDetail: t?.currentToolDetail,
      currentToolSince: t?.currentToolSince,
      pendingTool: t?.pendingTool ?? false,
    });
  }

  const rank: Record<Status, number> = { waiting: 0, busy: 1, idle: 2, shell: 3, unknown: 4, dead: 5 };
  out.sort((a, b) => rank[a.status] - rank[b.status] || (a.workspaceName ?? "~").localeCompare(b.workspaceName ?? "~") || b.statusSince - a.statusSince);
  return out;
}
