--[[
  Хроники Азерота — Глава 1 (Чёрные топи, карта 269).
    ch1_alliance — «Тени над топью»: разведка → оборона частокола → Гракк → отступление, Лотар.
    ch1_horde    — «Сквозь портал»: место для лагеря → волны → Делейн отступает → Оргрим.
  Сценарий и реплики: docs/scenario-act1.md. SQL: sql/world/10_chapter1.sql.

  Что расставляет GM в игре (подробно — docs/chapters.md):
    сцена ch1_alliance: якорь = где появляется группа; NPC с метками delane, scout (×4), helm;
      объекты заставы (частокол, палатки, вышка, костры), копьё у воды, тела разведчиков.
    сцена ch1_horde: якорь = у Тёмного портала; NPC с метками grosh, warrior (×4).
    сцена ch1_horde_camp: палатки, костры, знамёна — появляются, когда место для лагеря найдено.
    точки: .chapter edit ch1_alliance / ch1_horde, затем .chapter point <имя> [радиус].
]]
local Ch = Chronicles.Chapters

-- Существа (10_chapter1.sql)
local N = {
    delane = 9100200, scout = 9100201, helm = 9100202,
    orc = 9100203, warlock = 9100204, rider = 9100205, grakk = 9100206, worg = 9100207,
    lothar = 9100208, knight = 9100209,
    grosh = 9100210, warrior = 9100211, croc = 9100212, h_scout = 9100213, h_archer = 9100214,
    h_delane = 9100215, orgrim = 9100216,
    cr_spear = 9100230, cr_track = 9100231, cr_bodies = 9100232,
    cr_hill = 9100233, cr_water = 9100234, cr_ruins = 9100235,
}
-- Заклинания
local S = {
    MORTAL_STRIKE = 13737, -- «Сокрушающий удар» Гракка
    BATTLE_SHOUT  = 9128,  -- «Боевой клич»
    SHADOW_BOLT   = 686,   -- чернокнижник-послушник
    SHIELD_BASH   = 72,    -- Делейн: прерывание
    SHOOT         = 6660,  -- лучники
}
local REWARD = { level = 4, knowledge = 1.5 }
local STORMWIND, ORGRIMMAR = 11, 29

-- Отметка цели задания всем игрокам главы
local function Credit(r, entry)
    for _, p in ipairs(r:Players()) do p:KilledMonsterCredit(entry) end
end

-- Три находки в любом порядке; когда найдены все — done
local function Finds(r, list, done)
    local left = #list
    for _, f in ipairs(list) do
        r:OnArea(f.point, function(run, player)
            Credit(run, f.credit)
            if f.onFind then f.onFind(run, player) end
            left = left - 1
            if left == 0 then done(run) end
        end)
    end
end

local function Wave(r, name, spec, where, done) r:Wave(name, spec, where, done) end

------------------------------------------------------------------------
-- Альянс: «Тени над топью»
------------------------------------------------------------------------
Ch.Register{
    id = "ch1_alliance", title = "Тени над топью", team = "alliance", map = 269,
    scene = "ch1_alliance", quest = 9100120, start = "clues",
    allies = {
        delane = { faction = STORMWIND, npcflag = 2, fight = true, protect = true },
        scout  = { faction = STORMWIND, fight = true },
        helm   = { faction = STORMWIND },
    },
    tags = { "delane", "scout", "helm" },
    npcs = {
        { tag = "delane", entry = N.delane, desc = "Делейн" },
        { tag = "scout",  entry = N.scout,  desc = "Разведчик" },
        { tag = "helm",   entry = N.helm,   desc = "Хэлм (у тел)" },
    },
    pointDesc = {
        clue_spear = "след: копьё у воды", clue_track = "след: огромный след", clue_bodies = "след: тела, рядом Хэлм",
        south = "откуда идут волны и Гракк", horizon = "армия на горизонте (далеко)", delane_stand = "куда уходит Делейн",
        ambush1 = "засада 1 на пути отхода", ambush2 = "засада 2", retreat_end = "конец отхода: гибель Делейна",
        lothar = "где появляется Лотар", cp_palisade = "воскрешение: оборона", cp_retreat = "воскрешение: отход",
    },
    stageOrder = { "clues", "palisade", "boss", "retreat", "finale" },
    stagePoint = { boss = "cp_palisade", retreat = "cp_palisade", finale = "retreat_end" },
    points = { "clue_spear", "clue_track", "clue_bodies", "south", "horizon", "delane_stand",
               "ambush1", "ambush2", "retreat_end", "lothar", "cp_palisade", "cp_retreat" },
    reward = REWARD,
    onRestart = function(r) if r.horizon then r:Despawn(r.horizon); r.horizon = nil end end,
    stages = {
        clues = function(r)
            -- тела пропавшего дозора у третьего следа
            for _, c in ipairs(r:Spawn(N.scout, "clue_bodies", { count = 2, spread = 3 })) do c:Kill(c, false) end
            r:Lines({
                { "delane", "Вас прислали из столицы? Хорошо. Мне нужны глаза.", 2 },
                { "delane", "Три дня назад в этих топях пропал мой дозор. Никто не вернулся." },
                { "delane", "Обойдите заставу. Ищите следы. Любые." },
            })
            Finds(r, {
                { point = "clue_spear",  credit = N.cr_spear },
                { point = "clue_track",  credit = N.cr_track },
                { point = "clue_bodies", credit = N.cr_bodies, onFind = function(run)
                    run:Say("helm", "Они вышли из тумана… зелёные… с клыками…")
                    run:After(3, function(rr) rr:Kill("helm") end)
                end },
            }, function(run)
                run:After(3, function(rr)
                    rr:Yell("delane", "Барабаны. К частоколу, все! Живо!")
                    rr:After(10, function(r3) r3:Stage("palisade") end)
                end)
            end)
        end,

        palisade = function(r)
            r:Yell("delane", "Держать частокол! Не дайте им зайти за палатки!")
            Wave(r, "w1", { { N.orc, 4 }, march = true }, "south", function(r1)
                r1:After(20, function(r2)
                    r2:Yell("delane", "Тот, в балахоне, — колдун. Бейте его первым!")
                    Wave(r2, "w2", { { N.orc, 5 }, { N.warlock, 1, abilities = { { spell = S.SHADOW_BOLT, every = 5, first = 2 } } }, march = true }, "south", function(r3)
                        r3:After(20, function(r4)
                            Wave(r4, "w3", { { N.orc, 6 }, { N.rider, 1 }, march = true }, "south", function(r5)
                                r5:Say("delane", "Это была только разведка. Кто-то ещё идёт…")
                                r5:After(8, function(r6) r6:Stage("boss") end)
                            end)
                        end)
                    end)
                end)
            end)
        end,

        boss = function(r)
            local g = r:Wave("grakk", { { N.grakk, 1, abilities = {
                { spell = S.MORTAL_STRIKE, every = 12, first = 5 },
                { spell = S.BATTLE_SHOUT, every = 30, first = 1, target = "self" },
            } }, march = true }, "south", function(r1)
                r1:Yell("delane", "Он был из их вождей… Значит, это не набег. Это вторжение.")
                r1:After(6, function(r2) r2:Stage("retreat") end)
            end)
            local grakk = r:C(g.guids[1])
            if grakk then
                r:Yell(grakk, "Люди! Мягкие, как глина. Сломать их!")
                r:OnHealth(grakk, 50, function(r1, c)
                    r1:Yell(c, "Волки! Ко мне!")
                    r1:Wave("worgs", { { N.worg, 2 }, march = true }, { x = c:GetX(), y = c:GetY(), z = c:GetZ(), o = c:GetO() })
                end)
            end
        end,

        retreat = function(r)
            -- Армия на горизонте (декорация), Делейн остаётся
            r.horizon = r:Spawn(N.orc, "horizon", { count = 10, spread = 12, passive = true })
            r:Yell("delane", "Их сотни. Сотни!")
            r:After(4, function(r1)
                r1:Yell("delane", "Уходите к дороге. Я задержу их. Штормград должен знать!")
                local d, st = r1:Npc("delane"), r1.points.delane_stand
                if d and st then d:MoveTo(1, st.x, st.y, st.z, true) end
            end)
            r:OnArea("ambush1", function(r1)
                r1:Wave("ambush1", { { N.orc, 2 } }, "ambush1")
            end)
            r:OnArea("ambush2", function(r1)
                r1:Wave("ambush2", { { N.orc, 2 }, { N.rider, 1 } }, "ambush2")
            end)
            r:OnArea("retreat_end", function(r1)
                r1:Yell("delane", "За Штормград!")
                r1:After(2, function(r2)
                    r2:Kill("delane")
                    r2:Despawn(r2.horizon)
                    r2:Stage("finale")
                end)
            end)
        end,

        finale = function(r)
            r:Spawn(N.lothar, "lothar", { tag = "lothar" })
            r:Spawn(N.knight, "lothar", { count = 4, spread = 5, tag = "knight" })
            r:Lines({
                { "lothar", "Хватит. Те, кто видел их своими глазами, нужны мне живыми.", 2 },
                { "lothar", "Делейн знал, на что шёл. Штормград узнает, с чем мы столкнулись." },
            }, function(r1) r1:Finish() end)
        end,
    },
}

------------------------------------------------------------------------
-- Орда: «Сквозь портал»
------------------------------------------------------------------------
Ch.Register{
    id = "ch1_horde", title = "Сквозь портал", team = "horde", map = 269,
    scene = "ch1_horde", quest = 9100121, start = "camp_site",
    extraScenes = { "ch1_horde_camp" },
    allies = {
        grosh   = { faction = ORGRIMMAR, npcflag = 2, fight = true, protect = true },
        warrior = { faction = ORGRIMMAR, fight = true },
    },
    tags = { "grosh", "warrior" },
    npcs = {
        { tag = "grosh",   entry = N.grosh,   desc = "Грош" },
        { tag = "warrior", entry = N.warrior, desc = "Воин Орды" },
    },
    pointDesc = {
        site_hill = "место: сухой холм", site_water = "место: ручей", site_ruins = "место: руины",
        swamp = "откуда лезут кроколиски", north = "откуда идут люди, куда уходит Делейн",
        orgrim = "где появляется Оргрим", cp_camp = "воскрешение: лагерь",
    },
    stageOrder = { "camp_site", "camp", "boss", "finale" },
    stagePoint = { boss = "cp_camp", finale = "orgrim" },
    points = { "site_hill", "site_water", "site_ruins", "swamp", "north", "orgrim", "cp_camp" },
    reward = REWARD,
    stages = {
        camp_site = function(r)
            r:Lines({
                { "grosh", "Посмотрите на это небо. Синее. Живое.", 2 },
                { "grosh", "Дренор умирал у нас на глазах. Здесь всё растёт само." },
                { "grosh", "Найдите место для лагеря: высоту, воду и укрытие." },
            })
            Finds(r, {
                { point = "site_hill",  credit = N.cr_hill },
                { point = "site_water", credit = N.cr_water },
                { point = "site_ruins", credit = N.cr_ruins },
            }, function(run)
                run:Yell("grosh", "Холм у воды, руины за спиной. Здесь и встанем.")
                run:SpawnScene("ch1_horde_camp")
                run:After(8, function(r1) r1:Stage("camp") end)
            end)
        end,

        camp = function(r)
            r:Yell("grosh", "Даже здешние звери пробуют нас на зуб. К оружию!")
            Wave(r, "w1", { { N.croc, 3 }, march = true }, "swamp", function(r1)
                r1:After(20, function(r2)
                    Wave(r2, "w2", { { N.croc, 4 }, march = true }, "swamp", function(r3)
                        r3:Yell("grosh", "Люди. Значит, этот мир уже занят.")
                        r3:After(8, function(r4)
                            Wave(r4, "w3", { { N.h_scout, 4 },
                                { N.h_archer, 2, abilities = { { spell = S.SHOOT, every = 3, first = 1 } } }, march = true }, "north", function(r5)
                                r5:Say("grosh", "Это были дозорные. За ними придёт их вожак.")
                                r5:After(8, function(r6) r6:Stage("boss") end)
                            end)
                        end)
                    end)
                end)
            end)
        end,

        boss = function(r)
            local g = r:Wave("delane", { { N.h_delane, 1, abilities = { { spell = S.SHIELD_BASH, every = 10, first = 4 } } }, march = true }, "north")
            local d = r:C(g.guids[1])
            if not d then return end
            r.floors = r.floors or {}
            r.floors[d:GetGUIDLow()] = 25 -- не опускается ниже 25%: он не погибает, а уходит
            r:Yell(d, "Значит, Хэлм не бредил. Вы и правда пришли из тумана.")
            r:OnHealth(d, 60, function(r1, c)
                r1:Yell(c, "Лучники, ко мне!")
                r1:Wave("flare", { { N.h_archer, 2, abilities = { { spell = S.SHOOT, every = 3, first = 1 } } }, march = true }, "north")
            end)
            r:OnHealth(d, 30, function(r1, c)
                r1:Yell(c, "Отходим! Штормград должен узнать о вас!")
                r1.groups.delane = nil            -- не волна больше: бой с ним окончен
                c:SetFaction(35); c:ClearInCombat(); c:SetReactState(0)
                local n = r1.points.north
                if n then c:MoveTo(1, n.x, n.y, n.z, true) end
                r1:After(6, function(r2)
                    local cc = r2:C(c:GetGUID())
                    if cc then cc:DespawnOrUnsummon(0) end
                    r2:Stage("finale")
                end)
            end)
        end,

        finale = function(r)
            r:Spawn(N.orgrim, "orgrim", { tag = "orgrim" })
            r:Lines({
                { "orgrim", "Хорошая работа. Первая кровь этого мира пролита.", 2 },
                { "orgrim", "Чернорук будет доволен. А я пока не знаю, доволен ли я." },
            }, function(r1) r1:Finish() end)
        end,
    },
}

-- Делейн-союзник и Грош не гибнут раньше времени; Делейн-противник держится на 25%
for _, e in ipairs({ N.delane, N.grosh, N.h_delane }) do Ch.RegisterDamageGuard(e) end

------------------------------------------------------------------------
-- Награда за главу: уровень, Знание истории, портал в Шаттрат
------------------------------------------------------------------------
local CHAPTER_QUESTS = { [9100120] = true, [9100121] = true }
local BACK_PORTAL = 9100032

local function OnReward(_, player, c, quest)
    if not CHAPTER_QUESTS[quest:GetId()] then return end
    if player:GetLevel() < REWARD.level then player:SetLevel(REWARD.level) end
    CharDBExecute("INSERT INTO chronicle_character (guid, knowledge) VALUES (" .. player:GetGUIDLow() .. ", " .. REWARD.knowledge ..
        ") ON DUPLICATE KEY UPDATE knowledge = knowledge + " .. REWARD.knowledge)
    -- портал назад (один на главу)
    local run = Ch.RunOf(c)
    if run and not run.backPortal then
        run.backPortal = true
        local o = c:GetO()
        run.anchorObj:SummonGameObject(BACK_PORTAL, c:GetX() + math.cos(o) * 4, c:GetY() + math.sin(o) * 4, c:GetZ(), o + math.pi, 0)
    end
end
RegisterCreatureEvent(N.lothar, 34, OnReward)
RegisterCreatureEvent(N.orgrim, 34, OnReward)

print("[Chronicles] chapters/ch1.lua loaded")
