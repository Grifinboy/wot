# Установка на сервер

Предполагается: AzerothCore собран в `~/azerothcore`, работает mod-ale, MySQL с пользователем `acore`.

## 1. Репозиторий на сервере

```bash
cd ~ && git clone https://github.com/Grifinboy/wot.git
```
Обновлять потом: `cd ~/wot && git pull`.

## 2. SQL

```bash
cd ~/wot
sudo mysql --default-character-set=utf8mb4 acore_characters < sql/characters/00_chronicles_schema.sql
# постоянная память «живых» NPC (разговоры, места, выученные команды); можно применять повторно
sudo mysql --default-character-set=utf8mb4 acore_characters < sql/characters/01_ai_memory.sql
sudo mysql --default-character-set=utf8mb4 acore_world      < sql/world/00_chronicles_schema.sql
sudo mysql --default-character-set=utf8mb4 acore_world      < sql/world/01_start_shattrath.sql
# не обязательно: свои шаблоны NPC с русскими именами (пролог сейчас использует стандартных NPC игры)
sudo mysql --default-character-set=utf8mb4 acore_world      < sql/world/02_prologue.sql
# только если раньше применялся старый 02_prologue_forge_of_souls.sql:
sudo mysql --default-character-set=utf8mb4 acore_world      < sql/world/03_restore_forge_of_souls.sql
```

Запас шаблонов NPC для переименования в билдере:
```bash
sudo mysql --default-character-set=utf8mb4 acore_world < sql/world/04_npc_slots.sql
```

Пустой Шаттрат (убрать всех NPC и объекты города; бэкап сохраняется, вернуть — `06_restore_shattrath.sql`):
```bash
sudo mysql --default-character-set=utf8mb4 acore_world < sql/world/05_empty_shattrath.sql
```

Начало пути в Шаттрате: проводницы фракций, наару А'дал, квесты «Голос наару» и «Начало начал», порталы;
вход в Чёрные топи с 1-го уровня и пустые Чёрные топи под главу 1 (вернуть как было — `09_restore_black_morass.sql`):
```bash
sudo mysql --default-character-set=utf8mb4 acore_world < sql/world/07_shattrath_start.sql
sudo mysql --default-character-set=utf8mb4 acore_world < sql/world/08_empty_black_morass.sql
```
После перезапуска worldserver расставь NPC в Шаттрате: встань на место, повернись как нужно и введи
`.npc add 9100011` (А'дал, вокруг него появится кольцо порталов радиусом 14 м), `.npc add 9100020` (Селария, Орда),
`.npc add 9100021` (Келиара, Альянс).

Глава 1 в Чёрных топях (существа, задания «Тени над топью» и «Сквозь портал»):
```bash
sudo mysql --default-character-set=utf8mb4 acore_world < sql/world/10_chapter1.sql
```
После перезапуска worldserver главу нужно расставить в игре (сцены и точки): [docs/chapters.md](docs/chapters.md).

Метки заданий на карте Шаттрата (сдать «Голос наару» и «Начало начал» у А'дала). Применять после того, как А'дал поставлен (`.npc add 9100011`), затем перезапустить worldserver:
```bash
sudo mysql --default-character-set=utf8mb4 acore_world < sql/world/11_quest_poi.sql
```

## 3. Lua-скрипты

Папка `lua/server` подключается к серверу ссылкой, поэтому после `git pull` достаточно `reload ale`:
```bash
ln -s ~/wot/lua/server ~/azerothcore/env/dist/bin/lua_scripts/chronicles
```

## 4. Настройки worldserver.conf

```
SkipCinematics = 2
```
Отключает вступительный ролик расы: вместо него пролог, а ролик показывал бы пустое небо, потому что персонаж стартует в Шаттрате.

## 5. Перезапуск

Изменения в шаблонах существ и картах требуют перезапуска worldserver (`server shutdown 1`, затем `./worldserver`).
Для правок только в Lua хватит команды `reload ale` в консоли worldserver.

## Аддон-билдер (только для GM)

Скопировать папку `addon/ChroniclesEditor` из репозитория в папку клиента `Interface/AddOns/` (на компьютере, где запускается игра). В игре: `/builder`.

## «Живые» NPC на нейросети (по желанию)

Записать ключ на сервере в `~/wot/lua/server/ai/key.txt` (для ChatGPT):
```
provider=openai
key=sk-...
```
Затем `reload ale` и в игре `.ai status`. Claude и другие настройки: `docs/ai-npc.md`.
