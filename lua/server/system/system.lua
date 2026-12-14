--[[
  Хроники Азерота — серверное API «Системы».
  Игрокам аддоны не нужны: всё показывается средствами сервера.

  Chronicles.System(player, text, style)   строка Системы в чате
      style: "normal" | "glitch" | "reward"
  Chronicles.Screen(player, text)          крупный текст по центру экрана
]]
Chronicles = Chronicles or {}

local CHAT = {
    normal = "|cff33ccff[Система]|r ",
    glitch = "|cffbf4dff[Сист?ма]|r |cffbf4dff",
    reward = "|cffffd133[Система]|r |cffffd133",
}

function Chronicles.System(player, text, style)
    local prefix = CHAT[style or "normal"] or CHAT.normal
    player:SendBroadcastMessage(prefix .. text .. "|r")
    if style == "reward" or style == "glitch" then
        player:SendAreaTriggerMessage(text) -- важные сообщения дублируются по центру экрана
    end
end

function Chronicles.Screen(player, text)
    player:SendAreaTriggerMessage(text)
end

print("[Chronicles] system.lua loaded")
