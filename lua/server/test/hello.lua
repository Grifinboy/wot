-- Тест: проверка, что mod-ale загружает скрипты и видит события игрока.
local PLAYER_EVENT_ON_LOGIN = 3

local function OnLogin(event, player)
    player:SendBroadcastMessage("|cff33ccff[Система]|r Душа принята. Добро пожаловать, " .. player:GetName() .. ".")
end

RegisterPlayerEvent(PLAYER_EVENT_ON_LOGIN, OnLogin)
print("[Chronicles] hello.lua loaded")
