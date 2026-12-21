// Everything we learn from the cmux CLI. All calls are best-effort: if cmux is
// not running or not installed, the dashboard still works without workspace info.

export interface CmuxSessionRef {
  workspaceId: string;
  surfaceId: string;
  transcriptPath?: string;
  lifecycle?: string;
}

export interface CmuxState {
  bySession: Map<string, CmuxSessionRef>;
  workspaceNames: Map<string, string>;
  surfaceNames: Map<string, string>;
  available: boolean;
}

const CMUX_FALLBACK = "/Applications/cmux.app/Contents/Resources/bin/cmux";
let cmuxBin: string | null | undefined;

function bin(): string | null {
  if (cmuxBin !== undefined) return cmuxBin;
  cmuxBin = Bun.which("cmux") ?? (Bun.file(CMUX_FALLBACK).size > 0 ? CMUX_FALLBACK : null);
  return cmuxBin;
}

export function run(args: string[], timeoutMs = 4000): { ok: boolean; out: string } {
  const b = bin();
  if (!b) return { ok: false, out: "" };
  try {
    const p = Bun.spawnSync([b, ...args], {
      stdout: "pipe",
      stderr: "pipe",
      timeout: timeoutMs,
      env: { ...process.env, CMUX_QUIET: "1" },
    });
    return { ok: p.exitCode === 0, out: p.stdout.toString() };
  } catch {
    return { ok: false, out: "" };
  }
}

export function readCmux(): CmuxState {
  const state: CmuxState = {
    bySession: new Map(),
    workspaceNames: new Map(),
    surfaceNames: new Map(),
    available: false,
  };

  const s = run(["sessions", "--agent", "claude", "--json", "--all"]);
  if (s.ok) {
    try {
      const data = JSON.parse(s.out);
      for (const r of data.sessions ?? []) {
        if (!r.session_id || !r.workspace_id) continue;
        const prev = state.bySession.get(r.session_id);
        // keep the most recently updated record per session
        if (prev && (prev as any)._u >= (r.updated_at_unix ?? 0)) continue;
        state.bySession.set(r.session_id, {
          workspaceId: r.workspace_id,
          surfaceId: r.surface_id,
          transcriptPath: r.transcript_path ?? undefined,
          lifecycle: r.agent_lifecycle ?? undefined,
          _u: r.updated_at_unix ?? 0,
        } as CmuxSessionRef);
      }
      state.available = true;
    } catch {}
  }

  // `cmux tree` lines look like:
  //   ├── workspace workspace:1000010013 025BF477-... "Name" [selected]
  //   │   └── surface surface:1000010038 B78810FC-... [terminal] "Title" ...
  const t = run(["tree", "--all", "--id-format", "both"]);
  if (t.ok) {
    state.available = true;
    const re = /\b(workspace|surface) \S+ ([0-9A-F-]{36})(?: \[[^\]]*\])* "([^"]*)"/;
    for (const line of t.out.split("\n")) {
      const m = line.match(re);
      if (!m) continue;
      const [, kind, id, name] = m;
      (kind === "workspace" ? state.workspaceNames : state.surfaceNames).set(id, name);
    }
  }
  return state;
}

export function focusSession(workspaceId: string, surfaceId?: string): boolean {
  const ok = run(["select-workspace", "--workspace", workspaceId]).ok;
  if (surfaceId) run(["focus-panel", "--panel", surfaceId, "--workspace", workspaceId]);
  return ok;
}

export function sendMessage(target: string, text: string): { ok: boolean; out: string } {
  return run(["agent", "message", target, "--from", "claude-orq", "--", text], 8000);
}

export function readScreen(surfaceId: string, lines = 30): string {
  const r = run(["read-screen", "--surface", surfaceId, "--lines", String(lines)]);
  return r.ok ? r.out : "";
}
