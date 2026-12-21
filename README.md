# claude-orq

Painel de terminal para todas as sessões do Claude Code abertas no Mac, com o workspace do cmux de cada uma.

Mostra, por sessão: status (trabalhando, aguardando você, ociosa), há quanto tempo está nesse status,
tamanho do contexto (tokens e %), modelo, ferramenta em execução, último pedido e workspace/aba do cmux.

## Uso

```sh
claude-orq            # painel interativo
claude-orq --once     # tabela única
claude-orq --json     # JSON, para scripts
claude-orq --help
```

Teclas: ↑↓/jk navegar · Enter ir ao workspace · m mandar mensagem à sessão · r ver a tela · a só ativas · q sair.

Para deixar sempre visível no cmux: abra num split ou no dock (`cmux new-split down --command claude-orq`).

## Build

```sh
bun install
bun run build         # gera dist/claude-orq (binário único, já com o runtime do Bun)
bun run install-bin   # copia para ~/.local/bin
```

## De onde vêm os dados

| Dado | Fonte |
|---|---|
| sessões abertas, status, desde quando, nome, cwd | `~/.claude/sessions/<pid>.json` (processo vivo checado) |
| workspace e aba do cmux, "aguardando você" | `cmux sessions --agent claude --json` + `cmux tree --id-format both` |
| contexto, modelo | último `usage` de assistant do thread principal no transcript `.jsonl` (input + cache_read + cache_creation) |
| último pedido | entrada `last-prompt` do transcript |
| ferramenta em execução | última `call-started` sem `tool_result` |
| janela de contexto | `--ctx-max`, ou `modelSettings[modelo].autoCompactWindow` do `settings.json`, ou sufixo `[1m]`, ou 200k |

Ações usam o cmux: `select-workspace`/`focus-panel` (Enter), `agent message` (m), `read-screen` (r).

Referências consultadas (não copiadas): claudectl (MIT), ccmon (MIT), disler/claude-code-hooks-multi-agent-observability.
