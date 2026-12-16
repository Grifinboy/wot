--[[
  Хроники Азерота — «Путь»: все места проекта по порядку сюжета, для проверки GM.
    Пролог (круг Орды, круг Альянса) → Шаттрат (точка прибытия, А'дал, проводницы) →
    главы по порядку: начало главы, затем все её точки в порядке этапов, доп. сцены.
  .route            список строками [SCN]rt~… (для вкладки «Путь» билдера) и коротко в чат
  .route go <N>     перенестись к месту N
]]
Chronicles = Chronicles or {}

local PROLOGUE_PLACE = { map = 1, x = 7841.73, y = -2209.34, z = 471.118, o = 5.23693 } -- святилище Ремула
local HUB_NPCS = {
    { entry = 9100011, title = "А'дал и кольцо порталов" },
    { entry = 9100020, title = "Селария (проводница Орды)" },
    { entry = 9100021, title = "Келиара (проводница Альянса)" },
}
local MAP_NAMES = { [0] = "Восточные королевства", [1] = "Калимдор", [530] = "Запределье", [571] = "Нордскол", [269] = "Чёрные топи" }

local function SceneAnchor(id, map)
    local S = Chronicles.Scenes
    if not (S and S.Exists(id)) then return nil end
    local d = S.Load(id)
    if d and d.anchor then
        return { map = d.map or map, x = d.anchor.x, y = d.anchor.y, z = d.anchor.z, o = d.anchor.o or 0 }
    end
end

-- Собрать маршрут
local function Build()
    local items = {}
    local function add(section, title, pos, ok, note)
        items[#items + 1] = { section = section, title = title, pos = pos, ok = ok, note = note or "" }
    end

    -- Пролог
    for _, f in ipairs({ { "prologue_horde", "Круг Орды (Лунная поляна)" }, { "prologue_alliance", "Круг Альянса (Лунная поляна)" } }) do
        local a = SceneAnchor(f[1], 1)
        add("Пролог", f[2], a or PROLOGUE_PLACE, a ~= nil, a and ("сцена " .. f[1]) or "сцены нет — встанет круг по умолчанию")
    end

    -- Шаттрат
    local hub = Chronicles.HubPoint and Chronicles.HubPoint() or { map = 530, x = -1863.216, y = 5428.882, z = -9.705, o = 2.125 }
    add("Шаттрат", "Точка прибытия после пролога", hub, true)
    for _, n in ipairs(HUB_NPCS) do
        local q = WorldDBQuery("SELECT map, position_x, position_y, position_z, orientation FROM creature WHERE id = " .. n.entry .. " LIMIT 1")
        if q then
            add("Шаттрат", n.title, { map = q:GetUInt32(0), x = q:GetFloat(1), y = q:GetFloat(2), z = q:GetFloat(3), o = q:GetFloat(4) }, true)
        else
            add("Шаттрат", n.title, nil, false, "не поставлен: .npc add " .. n.entry)
        end
    end

    -- Главы
    local Ch = Chronicles.Chapters
    if Ch then
        local ids = {}
        for id in pairs(Ch.defs) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local d = Ch.defs[id]
            local section = (d.title or id) .. (d.team == "horde" and " (Орда)" or " (Альянс)")
            local a = SceneAnchor(d.scene, d.map)
            add(section, "Начало главы, сцена " .. d.scene, a, a ~= nil, a and "" or "сцены нет")
            local pts = Ch.LoadPoints(id)
            for _, n in ipairs(d.points or {}) do
                local p = pts[n]
                add(section, n .. " — " .. ((d.pointDesc or {})[n] or ""),
                    p and { map = d.map, x = p.x, y = p.y, z = p.z, o = p.o or 0 } or nil, p ~= nil, p and "" or "точка не поставлена")
            end
            for _, sid in ipairs(d.extraScenes or {}) do
                local sa = SceneAnchor(sid, d.map)
                add(section, "Доп. сцена " .. sid, sa, sa ~= nil, sa and "" or "сцены нет")
            end
        end
    end
    return items
end

local function Msg(p, t) p:SendBroadcastMessage("|cff88ff88[Путь]|r " .. t) end

local function OnCommand(_, p, command)
    local words = {}
    for w in command:gsub("^%s*%.?", ""):gmatch("%S+") do words[#words + 1] = w end
    if not words[1] or words[1]:lower() ~= "route" then return end
    if p:GetGMRank() < 1 then return end
    local items = Build()
    if (words[2] or ""):lower() == "go" then
        local i = tonumber(words[3] or "")
        local it = i and items[i]
        if not it then Msg(p, "Нет места " .. tostring(words[3])) return false end
        if not it.pos then Msg(p, it.title .. ": " .. it.note) return false end
        p:Teleport(it.pos.map, it.pos.x, it.pos.y, it.pos.z, it.pos.o or 0)
        Msg(p, i .. ". " .. it.section .. " · " .. it.title)
        p:SendBroadcastMessage("[SCN]rtcur~" .. i)
        return false
    end
    for i, it in ipairs(items) do
        p:SendBroadcastMessage("[SCN]" .. table.concat({ "rt", i, it.section, it.title, it.pos and (MAP_NAMES[it.pos.map] or ("карта " .. it.pos.map)) or "",
            it.ok and 1 or 0, it.pos and 1 or 0, it.note }, "~"))
    end
    p:SendBroadcastMessage("[SCN]rtend~" .. #items)
    if words[2] == "chat" then
        for i, it in ipairs(items) do Msg(p, i .. ". " .. it.section .. " · " .. it.title .. (it.ok and "" or (" — " .. it.note))) end
    end
    return false
end
-- Ошибка в команде не должна превращаться в «команда не существует» от ядра: показать её GM
RegisterPlayerEvent(42, function(e, player, command, ...)
    local ok, res = pcall(OnCommand, e, player, command, ...)
    if ok then return res end
    print("[Chronicles] ошибка команды «" .. tostring(command) .. "»: " .. tostring(res))
    if player then player:SendBroadcastMessage("|cffff4040[Ошибка]|r ." .. tostring(command) .. ": " .. tostring(res)) end
    return false
end)

print("[Chronicles] editor/route.lua loaded")
