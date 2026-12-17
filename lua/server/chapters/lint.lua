--[[
  Хроники Азерота — проверка главы (lint) до того, как она «молча» встанет.

  Когда работает:
    • при каждом запуске главы (Ch.Start): итог — в консоль worldserver, GM в инстансе — строками в чат;
    • по команде .chapter check [id] — полный список (дописывается после обычной строки check).

  Что ищет (правила — docs/chapter-rules.md):
    точки   — нет точки, на которую ссылается этап; точка не объявлена в points; стоит только по координатам
              по умолчанию (не поставлена в игре); две точки в одном месте; точка далеко от начала главы;
              у этапа с волной march нет cp_<этап>;
    этапы   — нет стартового этапа; переход на несуществующий этап; этап-тупик (нет stage/finish);
              нет finish вообще; недостижимый этап; wave_cleared ждёт волну, которую этап не создаёт;
              home ждёт NPC, который не боец (не дойдёт «домой» — только таймаут); неизвестные типы;
    стороны — союзник на стороне врага, боец со стороной «дружелюбный», враги на своей стороне или «монстры»;
    сцены   — нет сцены/доп. сцены, метки союзников нет в сцене;
    база    — нет creature_template для NPC/врагов/якоря, нет задания главы.
  Ошибка (ОШИБКА) — глава почти наверняка встанет или сломается. Замечание — проверить глазами.
]]
Chronicles = Chronicles or {}
local Ch = Chronicles.Chapters
if not Ch then print("[Chronicles] lint.lua: нет движка глав (_engine.lua)") return end

local L = {
    ON_START   = true, -- проверять при запуске главы
    GM_LINES   = 12,   -- сколько строк показать GM при запуске (остальное — в консоли и в .chapter check)
    FAR        = 500,  -- точка дальше этого от начала главы (м) — подозрительно
    SAME       = 1.0,  -- две разные точки ближе этого (м) — «одна и та же»
    MIN_RADIUS = 3,    -- точка-триггер меньше этого радиуса — легко пробежать мимо
}
Ch.LINT = L

-- Стороны: шаблоны фракций, которые точно «за» Альянс / Орду (игроки, столицы).
local ALLIANCE = { [1] = true, [3] = true, [4] = true, [115] = true, [1629] = true, [11] = true, [12] = true, [84] = true }
local HORDE    = { [2] = true, [5] = true, [6] = true, [116] = true, [1610] = true, [29] = true, [83] = true, [85] = true }
local FRIENDLY = { [35] = true, [31] = true, [188] = true, [7] = true } -- не дерутся / мирные
local MONSTER  = { [14] = true, [16] = true, [17] = true, [21] = true, [22] = true } -- «монстры»: вражда с NPC городов не гарантирована

local WHEN = { start = true, area = true, home = true, wave_cleared = true, health = true, counter = true }
local DO = { say = true, wave = true, spawn = true, scene = true, credit = true, count = true, move = true,
             retreat = true, floor = true, cast = true, despawn = true, kill = true, stage = true, finish = true }

local function Side(f) return ALLIANCE[f] and "alliance" or HORDE[f] and "horde" or nil end
local function D2(a, b) local dx, dy = a.x - b.x, a.y - b.y; return math.sqrt(dx * dx + dy * dy) end

local function PlacedPoints(id)
    local chunk = loadfile(Ch.DIR .. "/" .. id .. ".points")
    if not chunk then return {} end
    local ok, t = pcall(chunk)
    return (ok and type(t) == "table") and t or {}
end

local function DbHas(sql)
    if not WorldDBQuery then return nil end -- вне сервера (мок) — не проверяем
    local ok, q = pcall(WorldDBQuery, sql)
    if not ok then return nil end
    return q ~= nil
end

-- Проверка главы. Возвращает список { lvl = "err"|"warn", text = "..." }
function Ch.Lint(def)
    local out = {}
    local function err(t) out[#out + 1] = { lvl = "err", text = t } end
    local function warn(t) out[#out + 1] = { lvl = "warn", text = t } end

    local S = Chronicles.Scenes
    local placed = PlacedPoints(def.id)
    local pts = Ch.LoadPoints(def.id)
    local declared = {}
    for _, n in ipairs(def.points or {}) do declared[n] = true end
    local data = def.story and Chronicles.Story and Chronicles.Story.Load(def.id) or nil

    ------------------------------------------------------------ сцены
    local sceneTags, entries = {}, {}
    local function scene(id, main)
        if not (S and S.Exists(id)) then
            if main then err("нет сцены " .. id .. " — союзников не будет (.scene new " .. id .. ")")
            else err("нет доп. сцены " .. id .. " (.scene new " .. id .. ")") end
            return
        end
        local sd = S.Load(id)
        for _, e in ipairs(sd and sd.npcs or {}) do
            if e.tag then sceneTags[e.tag] = true end
            if e.entry then entries[e.entry] = "NPC сцены " .. id end
        end
    end
    if def.scene then scene(def.scene, true) end
    for _, id in ipairs(def.extraScenes or {}) do scene(id, false) end

    ------------------------------------------------------------ союзники и стороны
    for tag, role in pairs(def.allies or {}) do
        if not sceneTags[tag] and S and def.scene and S.Exists(def.scene) then
            warn("союзника «" .. tag .. "» нет в сценах главы (.scene npc <entry> " .. tag .. ")")
        end
        local f = role.faction
        if f and Side(f) and Side(f) ~= def.team then
            err("союзник «" .. tag .. "»: сторона " .. f .. " — это сторона противника (" .. Side(f) .. ")")
        end
        if role.fight then
            if not f then warn("боец «" .. tag .. "» без faction — сторона из шаблона, может не драться с волнами")
            elseif FRIENDLY[f] then err("боец «" .. tag .. "»: сторона " .. f .. " мирная — с врагами драться не будет") end
        end
    end
    local function enemyFaction(f, who)
        if Side(f) == def.team then err(who .. ": сторона " .. f .. " — своя, волна не будет врагом")
        elseif MONSTER[f] then warn(who .. ": сторона " .. f .. " («монстры») — союзники-NPC могут их не атаковать; лучше столица противника") end
    end
    if def.enemyFaction then enemyFaction(def.enemyFaction, "enemyFaction главы") end

    ------------------------------------------------------------ точки (общие для Lua и .story)
    local used = {} -- [точка] = где упомянута
    for n in pairs(declared) do used[n] = used[n] or "points" end

    ------------------------------------------------------------ сценарий .story
    if def.story and not data then err("не читается файл .story главы " .. def.id) end
    if data then
        local enemies = data.enemies or {}
        for key, en in pairs(enemies) do
            if not en.entry then err("враг «" .. key .. "» без entry") else entries[en.entry] = "враг " .. key end
            if en.faction then enemyFaction(en.faction, "враг «" .. key .. "»") end
        end
        for _, n in ipairs(data.npcs or {}) do if n.entry then entries[n.entry] = "NPC " .. tostring(n.tag) end end

        local tags = {}
        for t in pairs(sceneTags) do tags[t] = true end
        for t in pairs(def.allies or {}) do tags[t] = true end
        for _, n in ipairs(data.npcs or {}) do if n.tag then tags[n.tag] = true end end
        local waves = {}
        local stages, order = {}, {}
        for _, s in ipairs(data.stages or {}) do
            if stages[s.id] then err("этап «" .. tostring(s.id) .. "» объявлен дважды") end
            stages[s.id] = s; order[#order + 1] = s.id
        end
        -- первый проход: метки spawn и имена волн (на них можно ссылаться из любого этапа)
        for _, s in ipairs(data.stages or {}) do
            for _, rule in ipairs(s.rules or {}) do
                for _, a in ipairs(rule["do"] or {}) do
                    if a.type == "spawn" and a.tag then tags[a.tag] = true end
                    if a.type == "wave" and a.name then waves[a.name] = s.id end
                end
            end
        end

        local start = def.start
        if not start or not stages[start] then err("стартовый этап «" .. tostring(start) .. "» не найден") end
        local next, hasFinish = {}, false
        for _, sid in ipairs(order) do
            local s = stages[sid]
            local here = "этап " .. sid
            local made, exits, marches = {}, false, false
            if not s.rules or #s.rules == 0 then err(here .. ": нет правил — этап ничего не делает") end
            next[sid] = {}
            for _, rule in ipairs(s.rules or {}) do
                for _, a in ipairs(rule["do"] or {}) do if a.type == "wave" and a.name then made[a.name] = true end end
            end
            for i, rule in ipairs(s.rules or {}) do
                local w = rule.when or {}
                local r = here .. ", правило " .. i
                if not WHEN[w.type] then err(r .. ": неизвестное «когда» " .. tostring(w.type)) end
                if w.type == "area" then
                    if not w.point then err(r .. ": area без point") else used[w.point] = used[w.point] or r end
                    local p = w.point and pts[w.point]
                    if p and (p.r or 6) < L.MIN_RADIUS then warn(r .. ": радиус точки " .. w.point .. " " .. (p.r or 6) .. " м — легко пройти мимо") end
                elseif w.type == "wave_cleared" then
                    if not w.wave then err(r .. ": wave_cleared без wave")
                    elseif not made[w.wave] then
                        err(r .. ": ждёт волну «" .. w.wave .. "», а этот этап её не создаёт" ..
                            (waves[w.wave] and (" (она в этапе " .. waves[w.wave] .. ")") or ""))
                    end
                elseif w.type == "home" then
                    local who = w.who or "grosh"
                    local role = (def.allies or {})[who]
                    if not role or not role.fight then
                        warn(r .. ": home ждёт «" .. who .. "», но он не боец (allies." .. who .. ".fight) — «дом» у него не считается, сработает только таймаут " .. (w.timeout or 30) .. " с")
                    end
                    if not w.timeout then warn(r .. ": home без timeout — по умолчанию 30 с; укажи явно") end
                elseif w.type == "health" then
                    if w.who and not tags[w.who] and not waves[w.who] then warn(r .. ": health ждёт «" .. w.who .. "» — нет такой метки или волны") end
                end
                if not rule["do"] or #rule["do"] == 0 then warn(r .. ": пустое «сделать»") end
                for _, a in ipairs(rule["do"] or {}) do
                    local ar = r .. ", " .. tostring(a.type)
                    if not DO[a.type] then err(r .. ": неизвестное действие " .. tostring(a.type)) end
                    if a.point then used[a.point] = used[a.point] or ar end
                    if a.from then used[a.from] = used[a.from] or ar end
                    if a.type == "stage" then
                        exits = true
                        if not stages[a.id] then err(ar .. ": нет этапа «" .. tostring(a.id) .. "»") else next[sid][#next[sid] + 1] = a.id end
                    elseif a.type == "finish" then exits, hasFinish = true, true
                    elseif a.type == "wave" then
                        if not a.name then warn(ar .. ": волна без name — на неё нельзя повесить wave_cleared") end
                        if not a.from then err(ar .. ": волна без from — неоткуда появиться") end
                        if a.march == nil or a.march == true then marches = true end
                        if not a.units or #a.units == 0 then err(ar .. ": волна без units") end
                        for _, u in ipairs(a.units or {}) do
                            if not enemies[u.enemy] and not tonumber(u.enemy) then err(ar .. ": нет врага «" .. tostring(u.enemy) .. "» в enemies") end
                        end
                    elseif a.type == "spawn" then
                        if not a.entry then err(ar .. ": spawn без entry") else entries[a.entry] = entries[a.entry] or ar end
                        if not a.point then err(ar .. ": spawn без point") end
                    elseif a.type == "scene" then
                        if not (S and S.Exists(a.id or "")) then err(ar .. ": нет сцены " .. tostring(a.id)) end
                    end
                    if a.who and a.type ~= "wave" and not tags[a.who] and not waves[a.who] then
                        warn(ar .. ": «" .. a.who .. "» — нет такой метки NPC или волны")
                    end
                end
            end
            if not exits then err(here .. ": тупик — нет перехода stage и нет finish") end
            if marches and not pts["cp_" .. sid] then
                warn(here .. ": волны с march, а точки cp_" .. sid .. " нет — волна пойдёт на ближайшего игрока, союзники не встанут на пост")
            end
        end
        if not hasFinish then err("нигде нет finish — глава не засчитается") end
        -- достижимость этапов
        if start and stages[start] then
            local seen, queue = { [start] = true }, { start }
            while #queue > 0 do
                local s = table.remove(queue, 1)
                for _, n in ipairs(next[s] or {}) do if not seen[n] then seen[n] = true; queue[#queue + 1] = n end end
            end
            for _, sid in ipairs(order) do if not seen[sid] then warn("этап " .. sid .. " недостижим от " .. start) end end
        end
        for st, pn in pairs(data.stagePoint or {}) do used[pn] = used[pn] or ("stagePoint." .. st) end
    else
        for _, n in ipairs(def.npcs or {}) do if n.entry then entries[tonumber(n.entry) or n.entry] = "NPC " .. tostring(n.tag) end end
        for _, en in ipairs(def.enemyEntries or {}) do entries[en] = "враг" end
    end

    ------------------------------------------------------------ точки: проверка
    local names = {}
    for n in pairs(used) do names[#names + 1] = n end
    table.sort(names)
    local startPos = Ch.StartPos and Ch.StartPos(def)
    for _, n in ipairs(names) do
        if not pts[n] then
            err("нет точки «" .. n .. "» (" .. used[n] .. ") — .chapter edit " .. def.id .. ", затем .chapter point " .. n)
        else
            if def.story and not declared[n] then warn("точка «" .. n .. "» не объявлена в points главы — её нет в билдере") end
            if not placed[n] then warn("точка «" .. n .. "» не поставлена в игре, стоит по координатам из файла главы — проверь .chapter goto " .. n) end
            if startPos and startPos.x and D2(pts[n], startPos) > L.FAR then
                warn(string.format("точка «%s» в %.0f м от начала главы — не ошибка ли?", n, D2(pts[n], startPos)))
            end
        end
    end
    for i = 1, #names do
        for j = i + 1, #names do
            local a, b = pts[names[i]], pts[names[j]]
            if a and b and D2(a, b) < L.SAME and math.abs((a.z or 0) - (b.z or 0)) < 2 then
                warn("точки «" .. names[i] .. "» и «" .. names[j] .. "» стоят в одном месте — одну, скорее всего, не ставили")
            end
        end
    end

    ------------------------------------------------------------ база
    local C = Ch.CFG or {}
    if C.ANCHOR then entries[C.ANCHOR] = "якорь главы" end
    local ids = {}
    for e in pairs(entries) do if tonumber(e) then ids[#ids + 1] = tonumber(e) end end
    table.sort(ids)
    for _, e in ipairs(ids) do
        if DbHas("SELECT entry FROM creature_template WHERE entry = " .. e) == false then
            err("нет существа " .. e .. " в creature_template (" .. entries[e] .. ") — примени SQL главы")
        end
    end
    if def.quest and DbHas("SELECT ID FROM quest_template WHERE ID = " .. tonumber(def.quest)) == false then
        err("нет задания " .. def.quest .. " в quest_template")
    end
    return out
end

-- Показать итог: в консоль всегда, игроку (если есть) — до limit строк
function Ch.LintReport(def, player, limit, header)
    local list = Ch.Lint(def)
    local ne, nw = 0, 0
    for _, it in ipairs(list) do if it.lvl == "err" then ne = ne + 1 else nw = nw + 1 end end
    local head = (header or "проверка") .. " " .. def.id .. ": " ..
        (ne + nw == 0 and "всё в порядке" or (ne .. " ошибок, " .. nw .. " замечаний"))
    print("[Chronicles] " .. head)
    for _, it in ipairs(list) do print("[Chronicles]   " .. (it.lvl == "err" and "ОШИБКА " or "внимание ") .. it.text) end
    if player then
        player:SendBroadcastMessage((ne > 0 and "|cffff4040" or nw > 0 and "|cffff8800" or "|cff88ff88") .. "[Глава]|r " .. head)
        local shown = 0
        table.sort(list, function(a, b) return a.lvl == "err" and b.lvl ~= "err" end)
        for _, it in ipairs(list) do
            if limit and shown >= limit then
                player:SendBroadcastMessage("  … ещё " .. (#list - shown) .. " — полностью: .chapter check")
                break
            end
            player:SendBroadcastMessage((it.lvl == "err" and "  |cffff4040ОШИБКА|r " or "  |cffff8800внимание|r ") .. it.text)
            shown = shown + 1
        end
    end
    return ne, nw, list
end

-- При запуске главы: проверить и показать GM (глава всё равно запускается)
if L.ON_START and not Ch._lintWrapped then
    Ch._lintWrapped = true
    local origStart = Ch.Start
    Ch.Start = function(player, def)
        local key = player and (player:GetMapId() .. ":" .. player:GetInstanceId())
        if def and key and not Ch.runs[key] then
            local gm = player:GetGMRank() > 0 and player or nil
            local ok, e = pcall(Ch.LintReport, def, gm, L.GM_LINES, "запуск, проверка")
            if not ok then print("[Chronicles] lint: " .. tostring(e)) end
        end
        return origStart(player, def)
    end
end

-- .chapter check [id] — после обычной строки движка дописать полный список
local function OnCommand(_, p, command)
    if not p or not command then return end
    local words = {}
    for w in command:gsub("^%s*%.?", ""):gmatch("%S+") do words[#words + 1] = w end
    if (words[1] or ""):lower() ~= "chapter" or (words[2] or ""):lower() ~= "check" then return end
    if p:GetGMRank() < 1 then return end
    local run = Ch.RunOf and Ch.RunOf(p)
    local def = Ch.defs[words[3] or ""] or (run and run.def) or Ch.DefFor(p, p:GetMapId()) or Ch.DefFor(p)
    if def then
        local ok, e = pcall(Ch.LintReport, def, p, nil, "проверка")
        if not ok then p:SendBroadcastMessage("|cffff4040[Ошибка]|r lint: " .. tostring(e)) end
    end
    return false
end
RegisterPlayerEvent(42, OnCommand)

print("[Chronicles] chapters/lint.lua loaded")
