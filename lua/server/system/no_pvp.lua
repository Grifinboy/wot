--[[
  Хроники Азерота — мир между фракциями.
  В подземельях (главах) и в Шаттрате Альянс и Орда не могут атаковать друг друга:
  у игроков там снят флаг PvP (и FFA), а без него игрока другой фракции не задеть.
  Вне подземелий и города всё как обычно: можно сражаться с другой фракцией.

  Флаг может появиться от команды /pvp или атаки на чужого игрока снаружи, поэтому в мирных местах
  он снимается при входе, при смене зоны и каждые CHECK_MS миллисекунд.
]]
local CHECK_MS = 2000
local PEACE_ZONES = { [3703] = true } -- Шаттрат (сам город — святилище; здесь ещё и снимается флаг)

local PLAYER_FLAGS_IN_PVP    = 0x00000200 -- игрок включил PvP сам (/pvp)
local PLAYER_FLAGS_PVP_TIMER = 0x00040000 -- таймер выключения PvP

local EV_LOGIN, EV_UPDATE_ZONE, EV_MAP_CHANGE = 3, 27, 28

local function Peaceful(p)
    local map = p:GetMap()
    if map and (map:IsDungeon() or map:IsRaid()) then return true end -- подземелья = главы
    return PEACE_ZONES[p:GetZoneId()] == true
end

local function Clear(p)
    if not p or not p:IsInWorld() or not Peaceful(p) then return end
    if p:IsPvPFlagged() or p:IsFFAPvP() then
        p:RemovePlayerFlag(PLAYER_FLAGS_IN_PVP)
        p:RemovePlayerFlag(PLAYER_FLAGS_PVP_TIMER)
        p:SetPvP(false)
        p:SetFFA(false)
    end
end

local function OnLogin(_, player)
    Clear(player)
    player:RegisterEvent(function(_, _, _, p) Clear(p) end, CHECK_MS, 0) -- 0 = повторять, пока игрок в игре
end

local function OnZone(_, player) Clear(player) end

RegisterPlayerEvent(EV_LOGIN, OnLogin)
RegisterPlayerEvent(EV_UPDATE_ZONE, OnZone)
RegisterPlayerEvent(EV_MAP_CHANGE, OnZone)

-- После reload ale таймеры игроков, которые уже в игре, пропадают — запустить заново
for _, p in ipairs(GetPlayersInWorld() or {}) do OnLogin(nil, p) end

print("[Chronicles] no_pvp.lua loaded")
