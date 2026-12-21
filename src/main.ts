#!/usr/bin/env bun
import { collect, type Options } from "./collect";
import { STATUS_LABEL, activityText, fit, pct, shortModel, statusIcon, timeText, tok } from "./format";
import { runTui } from "./tui";

const VERSION = "0.1.0";

const HELP = `claude-orq ${VERSION} — painel das sessões do Claude Code no cmux

Uso:
  claude-orq              painel interativo (atualiza a cada segundo)
  claude-orq --once       imprime a tabela uma vez e sai
  claude-orq --json       imprime as sessões em JSON e sai

Opções:
  --interval <ms>   intervalo de atualização do painel (padrão 1000)
  --ctx-max <n>     janela de contexto para o cálculo da % (ex.: 200000, 1m)
  --all             inclui sessões cujo processo já encerrou
  -h, --help        esta ajuda
  -v, --version     versão

Teclas no painel:
  ↑↓ / j k   navegar          Enter  ir ao workspace da sessão no cmux
  m          mandar mensagem  r      ver a tela da sessão
  a          só ativas        q      sair
`;

function parseNum(v: string | undefined): number | undefined {
  if (!v) return undefined;
  const m = v.toLowerCase().match(/^(\d+(?:\.\d+)?)([km]?)$/);
  if (!m) return undefined;
  return Math.round(parseFloat(m[1]) * (m[2] === "m" ? 1e6 : m[2] === "k" ? 1e3 : 1));
}

const args = process.argv.slice(2);
const has = (...f: string[]) => f.some((x) => args.includes(x));
const val = (f: string) => {
  const i = args.indexOf(f);
  return i >= 0 ? args[i + 1] : undefined;
};

if (has("-h", "--help")) {
  console.log(HELP);
  process.exit(0);
}
if (has("-v", "--version")) {
  console.log(VERSION);
  process.exit(0);
}

const opts: Options = { ctxMax: parseNum(val("--ctx-max")), includeDead: has("--all") };

if (has("--json")) {
  console.log(JSON.stringify(collect(opts), null, 2));
} else if (has("--once") || !process.stdout.isTTY) {
  const color = !!process.stdout.isTTY;
  const now = Date.now();
  const rows = collect(opts).map((s) => {
    const p = pct(s);
    return [
      statusIcon(s.status, color),
      fit(s.title, 34),
      fit(s.workspaceName ?? "—", 26),
      fit(STATUS_LABEL[s.status], 15),
      fit(timeText(s, now), 9, "right"),
      fit(p === undefined ? "—" : `${tok(s.contextTokens)}/${tok(s.contextMax)} ${Math.round(p)}%`, 15, "right"),
      fit(shortModel(s.model), 12),
      activityText(s).slice(0, 80),
    ].join("  ");
  });
  console.log(rows.join("\n"));
} else {
  runTui({ ...opts, intervalMs: parseNum(val("--interval")) ?? 1000 });
}
