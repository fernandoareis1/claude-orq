# claude-orq

Painel de terminal para todas as sessões do Claude Code abertas no Mac, com o workspace do cmux de cada uma.

Mostra, por sessão: status (trabalhando, aguardando você, ociosa), há quanto tempo está nesse status,
tamanho do contexto (tokens e %), modelo, ferramenta em execução, último pedido e workspace/aba do cmux.

## Requisitos

- macOS 14 ou mais novo
- [Claude Code](https://claude.com/claude-code) e [cmux](https://github.com/manaflow-ai/cmux)
- [Bun](https://bun.sh) para compilar o painel de terminal
- Swift 5.9+ (Xcode ou Command Line Tools) para o app da barra de menus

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

## App da barra de menus (macOS)

App nativo em SwiftUI em `menubar/`. Mostra ⚡ com o número de sessões trabalhando, ou ✋ quando alguma espera você.
Ao clicar: cards por sessão (status pulsando, cronômetro, anel de contexto), filtros, busca e, no card aberto,
"Ir para o workspace", "Mensagem" e "Ver tela". Notifica quando uma sessão termina ou pede permissão. A aba "Encerradas" guarda o histórico (em `~/Library/Application Support/ClaudeOrq/history.json`, até 200) com "Retomar", que abre `claude --resume` num workspace novo.

```sh
./menubar/build-app.sh     # compila e instala em ~/Applications/Claude Orq.app
open ~/Applications/Claude\ Orq.app
```

Usa o `claude-orq --json` (precisa estar em `~/.local/bin`) para os dados e o `cmux` para as ações.
`ClaudeOrqBar --snapshot out.png` gera um print da janela com os dados atuais.

O app é assinado ad-hoc (sem conta de desenvolvedor). Por isso o macOS pode pedir para liberar as notificações à mão em Ajustes do Sistema → Notificações → Claude Orq.

## Licença

MIT. Veja [LICENSE](LICENSE).
