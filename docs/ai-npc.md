# «Живые» NPC на нейросети (ChatGPT или Claude)

Игрок пишет в `/с` рядом с «живым» NPC — NPC отвечает в своей роли через ChatGPT (OpenAI API, по умолчанию) или Claude (Anthropic API).
Работает на сервере через `HttpRequest` из mod-ale: ни ботов, ни аддонов игрокам не нужно.

## Файлы
- `lua/server/ai/npc_ai.lua` — запросы к API, память разговора, речь NPC, команды `.ai`.
- `lua/server/ai/personas.lua` — роли: общие правила мира (`WORLD`) + роли NPC (`elder_horde`, `elder_alliance`, `villager`, `questgiver`).
- `lua/server/core/json.lua` — JSON для запросов.
- `lua/server/ai/key.txt` — ключ API (в `.gitignore`, в репозиторий не попадает).

## Ключ
Файл на сервере `~/wot/lua/server/ai/key.txt` (в `.gitignore`).

ChatGPT (по умолчанию). Ключ — на platform.openai.com → API keys, оплата за использование:
```
provider=openai
key=sk-...
# model=gpt-6-luna      (по умолчанию, самая экономичная; можно gpt-6.1-terra)
```

Claude. Ключ — на platform.claude.com → API Keys:
```
provider=anthropic
key=sk-ant-...
# model=claude-haiku-5-5
# workspace=wrkspc_...
# auth=bearer
```
Вместо файла можно задать переменную окружения `OPENAI_API_KEY` / `ANTHROPIC_API_KEY`.

## Команды (GM)
| Команда | Что делает |
|---|---|
| `.ai status` | ключ, модель, версия API |
| `.ai list` | роли и число «живых» NPC |
| `.ai on <роль>` / `.ai off` | сделать выделенного NPC «живым» / выключить |
| `.ai ask <текст>` | спросить выделенного «живого» NPC без `/с` |
| `.scene ai <роль\|off>` | «живой» NPC в сцене (сохраняется в файле сцены) |

В прологе наставница «живая» автоматически: с ней можно говорить в `/с`, пока идёт ритуал.

## Настройки (начало `npc_ai.lua`)
`PROVIDER` и `MODEL` (по умолчанию ChatGPT `gpt-6-luna`; для Claude — `claude-haiku-5-5`), `MAX_TOKENS`, `RANGE` (дальность, ярды), `COOLDOWN` (секунд между вопросами игрока), `HISTORY` (сколько реплик помнить), `SPEECH` (`player` — белым, `npc` — речь NPC).

## Ограничения
- mod-ale ждёт ответ API не дольше 5 секунд: поэтому быстрая модель и короткие ответы (1–2 предложения).
- Ответ длиннее строки чата режется на несколько строк.
- Память разговора — в оперативной памяти сервера, сбрасывается при `reload ale` и перезапуске.
