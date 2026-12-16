# Главы без кода: файлы `.story`

Глава описывается данными в `lua/server/stories/<id>.story` (JSON). Движок глав (`chapters/_engine.lua`)
исполняет её через `chapters/story.lua`. Собирать главу удобно схемой в веб-панели (вкладка «Сюжет»),
файл можно править и вручную. После правки: `reload ale` (или `.story reload` в игре).

Первая глава в этом формате — `ch1_horde.story` («Сквозь портал»). Альянс пока в коде (`chapters/ch1.lua`).

## Верх файла
| Поле | Что это |
|---|---|
| `id`, `title`, `team` (`horde`/`alliance`), `map` | глава, название, фракция, карта |
| `scene`, `extraScenes` | сцена главы (якорь = где появляется группа) и доп. сцены (лагерь) |
| `quest`, `reward` | задание главы и награда `{level, knowledge}` |
| `start` | первый этап (по умолчанию — первый в списке) |
| `allies` | роли NPC сцены по меткам: `faction`, `npcflag`, `fight` (дерётся с волнами), `protect` (не гибнет) |
| `npcs` | кнопки NPC в билдере: `{tag, entry, desc}` |
| `guard` | entry, которые не гибнут раньше времени (`protect`, `floor`) |
| `points` | точки главы `{name, desc}`; ставятся в игре (`.chapter point`) |
| `stagePoint` | где стоять GM при тесте этапа |
| `enemies` | враги: `{entry, name, abilities: [{spell, every, first, target}]}` |
| `stages` | этапы `{id, title, rules: [...]}` |

## Правило: когда → сделать
`{"when": {...}, "do": [ ... ]}`. Каждое правило срабатывает один раз за этап (после гибели группы этап начинается заново).

**Когда (`when.type`)**
- `start` — этап начался
- `area` `{point}` — живой игрок вошёл в точку
- `wave_cleared` `{wave}` — волна перебита
- `health` `{who, pct}` — у NPC (метка или имя волны) здоровье ≤ pct
- `counter` `{counter, n}` — счётчик дошёл до n (счётчики обнуляются в начале этапа)

**Сделать (`do[].type`)**, у любого действия `delay` — пауза в секундах от срабатывания:
- `say` `{who, text, yell}` — облачко (yell — слышат все в инстансе)
- `wave` `{name, units: [{enemy, count}], from, march}` — волна из точки from; march — идёт к контрольной точке этапа
- `spawn` `{entry, point, tag}` — существо у точки (с меткой — может говорить)
- `scene` `{id}` — показать доп. сцену
- `credit` `{entry}` — засчитать цель задания всем
- `count` `{counter}` — +1 к счётчику
- `move` `{who, point}`, `cast` `{who, spell}`, `despawn` `{who}`, `kill` `{who}`
- `floor` `{who, pct}` — NPC не опускается ниже pct% здоровья
- `retreat` `{who, point, after}` — выходит из боя, уходит к точке, исчезает через after с
- `stage` `{id}` — следующий этап; `finish` — конец главы (задание выполнено)

`who` — метка NPC сцены или `spawn`, либо имя волны (первый живой из неё).
