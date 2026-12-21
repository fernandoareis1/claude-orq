import { collect, type Options } from "./collect";
import { focusSession, readScreen, sendMessage } from "./cmux";
import {
  C,
  STATUS_LABEL,
  activityText,
  bar,
  fit,
  fitAnsi,
  pct,
  pctColor,
  shortModel,
  statusIcon,
  timeText,
  tok,
} from "./format";
import type { Session } from "./types";

type Mode = "list" | "message";

interface State {
  sessions: Session[];
  sel: number;
  selId?: string;
  scroll: number;
  mode: Mode;
  input: string;
  onlyActive: boolean;
  showScreen: boolean;
  screen: string;
  screenAt: number;
  flash?: { text: string; at: number; ok: boolean };
}

const out = process.stdout;

// Ask the tty for its size on every frame: the cached columns/rows can be stale
// right after cmux creates or resizes a split.
function size(): [number, number] {
  try {
    const [c, r] = (out as any).getWindowSize();
    if (c > 0 && r > 0) return [c, r];
  } catch {}
  return [out.columns || 120, out.rows || 40];
}
let lastSize = "";
function cols() {
  return size()[0] - 1;
}
function rows() {
  return size()[1];
}

function visible(st: State): Session[] {
  return st.onlyActive ? st.sessions.filter((s) => s.status === "busy" || s.status === "waiting") : st.sessions;
}

function header(st: State, now: number): string {
  const all = st.sessions;
  const n = (k: string) => all.filter((s) => s.status === k).length;
  const clock = new Date(now).toLocaleTimeString("pt-BR");
  const left =
    `${C.bold}claude-orq${C.reset}  ` +
    `${statusIcon("busy")} ${n("busy")} trabalhando   ` +
    `${statusIcon("waiting")} ${n("waiting")} aguardando   ` +
    `${statusIcon("idle")} ${n("idle")} ociosas   ` +
    `${C.gray}${all.length} sessões${st.onlyActive ? " · filtro: só ativas" : ""}${C.reset}`;
  const w = cols();
  return fitAnsi(left, w - clock.length - 1) + " " + C.gray + clock + C.reset;
}

interface Col {
  title: string;
  w: number;
  render: (s: Session, now: number) => string; // may contain ANSI, must be width w
}

function columns(total: number): Col[] {
  const ctxW = 22;
  const timeW = 9;
  const stW = 2;
  const fixed = stW + timeW + ctxW + 5; // separators
  const flex = Math.max(30, total - fixed);
  const nameW = Math.max(14, Math.floor(flex * 0.28));
  const wsW = Math.max(12, Math.floor(flex * 0.2));
  const actW = Math.max(10, flex - nameW - wsW);
  return [
    { title: "", w: stW, render: (s) => statusIcon(s.status) + " " },
    { title: "SESSÃO", w: nameW, render: (s) => fit(s.title, nameW) },
    {
      title: "WORKSPACE (cmux)",
      w: wsW,
      render: (s) => (s.workspaceName ? fit(s.workspaceName, wsW) : C.gray + fit("—", wsW) + C.reset),
    },
    {
      title: "TEMPO",
      w: timeW,
      render: (s, now) => {
        const t = fit(timeText(s, now), timeW, "right");
        return s.status === "busy" ? C.green + t + C.reset : s.status === "waiting" ? C.yellow + t + C.reset : C.gray + t + C.reset;
      },
    },
    {
      title: "CONTEXTO",
      w: ctxW,
      render: (s) => {
        const p = pct(s);
        if (p === undefined) return C.gray + fit("—", ctxW) + C.reset;
        const label = fit(`${tok(s.contextTokens)}/${tok(s.contextMax)}`, 10, "right");
        return `${label} ${bar(p, 6)} ${pctColor(p)}${fit(Math.round(p) + "%", 4, "right")}${C.reset}`;
      },
    },
    {
      title: "ATIVIDADE / ÚLTIMO PEDIDO",
      w: actW,
      render: (s) => {
        const t = fit(activityText(s), actW);
        return s.status === "busy" || s.status === "waiting" ? t : C.gray + t + C.reset;
      },
    },
  ];
}

function wrap(text: string, w: number, maxLines: number): string[] {
  const words = text.split(/\s+/);
  const lines: string[] = [];
  let cur = "";
  for (const word of words) {
    if ((cur + " " + word).trim().length > w) {
      lines.push(cur);
      cur = word;
      if (lines.length >= maxLines) break;
    } else cur = (cur + " " + word).trim();
  }
  if (lines.length < maxLines && cur) lines.push(cur);
  return lines.map((l) => fit(l, w));
}

function details(s: Session | undefined, st: State, now: number, w: number): string[] {
  if (!s) return [];
  const g = (k: string) => `${C.gray}${k}${C.reset}`;
  const lines: string[] = [];
  const ws = s.workspaceName ? `${s.workspaceName}${s.surfaceName ? " › " + s.surfaceName : ""}` : "não vinculada ao cmux";
  lines.push(`${C.bold}${s.title}${C.reset}${s.title !== s.name ? C.gray + " (" + s.name + ")" + C.reset : ""}  ${statusIcon(s.status)} ${STATUS_LABEL[s.status]} ${C.gray}(${timeText(s, now)})${C.reset}`);
  lines.push(`${g("workspace")} ${ws}   ${g("pid")} ${s.pid}   ${g("modelo")} ${shortModel(s.model)}   ${g("cwd")} ${s.cwd}`);
  const p = pct(s);
  lines.push(
    `${g("contexto")} ${p === undefined ? "—" : `${tok(s.contextTokens)} de ${tok(s.contextMax)} (${p.toFixed(1)}%) ${bar(p, 30)}`}   ${g("sessão")} ${s.sessionId}`,
  );
  if (s.currentTool) {
    const state = s.pendingTool ? `${C.green}rodando${C.reset}` : `${C.gray}última${C.reset}`;
    lines.push(`${g("ferramenta")} ${state} ${s.currentTool}${s.currentToolDetail ? ": " + s.currentToolDetail : ""}`);
  }
  if (s.lastPrompt) {
    const pl = wrap(s.lastPrompt, w - 9, 2);
    pl.forEach((l, i) => lines.push(`${i === 0 ? g("pedido") + "  " : "        "}${l}`));
  }
  if (st.showScreen) {
    lines.push(`${C.gray}── tela (r para fechar) ${"─".repeat(Math.max(0, w - 24))}${C.reset}`);
    const scr = (st.screen || "(sem conteúdo — sessão fora do cmux?)").replace(/\s+$/, "").split("\n");
    for (const l of scr.slice(-12)) lines.push(fit(l, w));
  }
  return lines.map((l) => fitAnsi(l, w));
}

function footer(st: State, w: number): string {
  if (st.mode === "message") {
    return fitAnsi(`${C.inv} mensagem ${C.reset} ${st.input}${C.inv} ${C.reset}  ${C.gray}Enter envia · Esc cancela${C.reset}`, w);
  }
  if (st.flash && Date.now() - st.flash.at < 4000) {
    return fitAnsi(`${st.flash.ok ? C.green : C.red}${st.flash.text}${C.reset}`, w);
  }
  return fitAnsi(
    `${C.gray}↑↓/jk navegar · Enter ir ao workspace · m mandar mensagem · r ver tela · a só ativas · q sair${C.reset}`,
    w,
  );
}

function render(st: State) {
  const now = Date.now();
  const w = cols();
  const h = rows();
  const list = visible(st);
  if (st.selId) {
    const i = list.findIndex((s) => s.sessionId === st.selId);
    if (i >= 0) st.sel = i;
  }
  st.sel = Math.max(0, Math.min(st.sel, list.length - 1));
  st.selId = list[st.sel]?.sessionId;

  const cs = columns(w);
  const detail = details(list[st.sel], st, now, w);
  const tableH = Math.max(3, h - 4 - detail.length - 1);
  if (st.sel < st.scroll) st.scroll = st.sel;
  if (st.sel >= st.scroll + tableH) st.scroll = st.sel - tableH + 1;

  const lines: string[] = [];
  lines.push(header(st, now));
  lines.push(C.bold + cs.map((c) => fit(c.title, c.w)).join(" ") + C.reset);
  for (let i = 0; i < tableH; i++) {
    const s = list[st.scroll + i];
    if (!s) {
      lines.push(i === 0 && list.length === 0 ? C.gray + "  nenhuma sessão" + C.reset : "");
      continue;
    }
    const row = cs.map((c) => c.render(s, now)).join(" ");
    lines.push(st.scroll + i === st.sel ? `${C.inv}${row.replaceAll(C.reset, C.reset + C.inv)}${C.reset}` : row);
  }
  lines.push(C.gray + "─".repeat(w) + C.reset);
  lines.push(...detail);
  while (lines.length < h - 1) lines.push("");
  lines.length = h - 1;
  lines.push(footer(st, w));

  const sz = `${w}x${h}`;
  const clear = sz !== lastSize ? "\x1b[2J" : "";
  lastSize = sz;
  out.write(clear + "\x1b[H" + lines.map((l) => fitAnsi(l, w) + "\x1b[K").join("\n"));
}

export function runTui(opts: Options & { intervalMs: number }) {
  const st: State = {
    sessions: [],
    sel: 0,
    scroll: 0,
    mode: "list",
    input: "",
    onlyActive: false,
    showScreen: false,
    screen: "",
    screenAt: 0,
  };

  const refresh = () => {
    st.sessions = collect(opts);
    const cur = visible(st)[st.sel];
    if (st.showScreen && cur?.surfaceId && Date.now() - st.screenAt > 2000) {
      st.screen = readScreen(cur.surfaceId, 40);
      st.screenAt = Date.now();
    }
    render(st);
  };

  const cleanup = () => {
    out.write("\x1b[?25h\x1b[?1049l");
    if (process.stdin.isTTY) process.stdin.setRawMode(false);
  };
  process.on("exit", cleanup);
  process.on("SIGINT", () => process.exit(0));
  process.on("SIGTERM", () => process.exit(0));
  out.on("resize", () => render(st));
  process.on("SIGWINCH", () => render(st));

  out.write("\x1b[?1049h\x1b[?25l\x1b[2J");
  if (process.stdin.isTTY) process.stdin.setRawMode(true);
  process.stdin.setEncoding("utf8");
  process.stdin.resume();

  const flash = (text: string, ok = true) => (st.flash = { text, at: Date.now(), ok });
  const current = () => visible(st)[st.sel];
  const move = (d: number) => {
    const list = visible(st);
    st.sel = Math.max(0, Math.min(list.length - 1, st.sel + d));
    st.selId = list[st.sel]?.sessionId;
    st.screenAt = 0;
    st.screen = "";
  };

  process.stdin.on("data", (key: string) => {
    if (st.mode === "message") {
      if (key === "\x1b") {
        st.mode = "list";
        st.input = "";
      } else if (key === "\r" || key === "\n") {
        const s = current();
        const text = st.input.trim();
        st.mode = "list";
        st.input = "";
        if (s && text) {
          const target = s.surfaceId ?? s.workspaceId;
          if (!target) flash("Sessão sem workspace no cmux: não dá para mandar mensagem", false);
          else {
            const r = sendMessage(target, text);
            flash(r.ok ? `Mensagem enviada para “${s.title}”` : `Falha ao enviar: ${r.out.trim() || "cmux recusou"}`, r.ok);
          }
        }
      } else if (key === "\x7f" || key === "\b") {
        st.input = [...st.input].slice(0, -1).join("");
      } else if (key === "\x03") {
        process.exit(0);
      } else if (!key.startsWith("\x1b")) {
        st.input += key.replace(/[\x00-\x1f]/g, " ");
      }
      render(st);
      return;
    }

    switch (key) {
      case "q":
      case "\x03":
        process.exit(0);
      case "\x1b[A":
      case "k":
        move(-1);
        break;
      case "\x1b[B":
      case "j":
        move(1);
        break;
      case "\x1b[5~":
        move(-10);
        break;
      case "\x1b[6~":
        move(10);
        break;
      case "g":
        move(-1e6);
        break;
      case "G":
        move(1e6);
        break;
      case "a":
        st.onlyActive = !st.onlyActive;
        st.sel = 0;
        break;
      case "r":
        st.showScreen = !st.showScreen;
        st.screenAt = 0;
        break;
      case "m": {
        const s = current();
        if (s) st.mode = "message";
        break;
      }
      case "\r": {
        const s = current();
        if (!s?.workspaceId) flash("Sessão sem workspace no cmux", false);
        else flash(focusSession(s.workspaceId, s.surfaceId) ? `Indo para “${s.workspaceName}”` : "cmux recusou a troca", true);
        break;
      }
    }
    refresh();
  });

  refresh();
  setInterval(refresh, opts.intervalMs);
}
