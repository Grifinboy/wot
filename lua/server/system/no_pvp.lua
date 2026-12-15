--[[
  Хроники Азерота — мир без войны фракций.
  Альянс и Орда не могут атаковать друг друга: у игроков всегда снят флаг PvP (и FFA).
  Без флага игрок другой фракции не атакуется ни заклинаниями, ни оружием.
  Дуэли (по согласию) остаются; поле боя и арены на сервере не используются.

  Флаг может появиться от команды /pvp, во вражеской столице или в зоне свободного PvP,
  поэтому он снимается при входе, при смене зоны и каждые CHECK_MS миллисекунд.
]]
local CHECK_MS = 2000

local PLAYER_FLAGS_IN_PVP   = 0x00000200 -- игрок включил PvP сам (/pvp)
local PLAYER_FLAGS_PVP_TIMER = 0x00040000 -- таймер выключения PvP

local EV_LOGIN, EV_UPDATE_ZONE, EV_MAP_CHANGE = 3, 27, 28

local function Clear(p)
    if not p or not p:IsInWorld() then return end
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
