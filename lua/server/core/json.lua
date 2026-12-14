--[[
  Хроники Азерота — минимальный JSON (кодирование и разбор) для запросов к API.
  Chronicles.Json.encode(value) -> строка
  Chronicles.Json.decode(строка) -> значение (или nil, ошибка)
  Строки передаются как есть в UTF-8 (кириллица не экранируется — JSON это допускает).
]]
Chronicles = Chronicles or {}
local Json = {}
Chronicles.Json = Json

local escapes = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }

local function encodeString(s)
    return '"' .. s:gsub('[%c"\\]', function(c)
        return escapes[c] or string.format("\\u%04x", c:byte())
    end) .. '"'
end

local function isArray(t)
    local n = 0
    for k in pairs(t) do
        if type(k) ~= "number" then return false end
        n = n + 1
    end
    return n == #t
end

function Json.encode(v)
    local t = type(v)
    if t == "nil" then return "null"
    elseif t == "boolean" then return v and "true" or "false"
    elseif t == "number" then
        if v == math.floor(v) then return string.format("%d", v) end
        return string.format("%.14g", v)
    elseif t == "string" then return encodeString(v)
    elseif t == "table" then
        local out = {}
        if isArray(v) then
            for i = 1, #v do out[i] = Json.encode(v[i]) end
            return "[" .. table.concat(out, ",") .. "]"
        end
        for k, val in pairs(v) do
            table.insert(out, encodeString(tostring(k)) .. ":" .. Json.encode(val))
        end
        return "{" .. table.concat(out, ",") .. "}"
    end
    error("json: нельзя закодировать " .. t)
end

-- Разбор ---------------------------------------------------------------
local function utf8char(cp)
    if cp < 0x80 then return string.char(cp)
    elseif cp < 0x800 then return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64)
    elseif cp < 0x10000 then
        return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
    end
    return string.char(0xF0 + math.floor(cp / 262144), 0x80 + math.floor(cp / 4096) % 64,
        0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
end

local decodeValue

local function skip(s, i)
    return s:find("[^ \t\r\n]", i) or (#s + 1)
end

local function decodeString(s, i)
    -- s:sub(i,i) == '"'
    local out, j = {}, i + 1
    while true do
        local c = s:sub(j, j)
        if c == "" then error("json: строка не закрыта") end
        if c == '"' then return table.concat(out), j + 1 end
        if c == "\\" then
            local e = s:sub(j + 1, j + 1)
            local map = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }
            if map[e] then
                table.insert(out, map[e]); j = j + 2
            elseif e == "u" then
                local cp = tonumber(s:sub(j + 2, j + 5), 16)
                j = j + 6
                if cp >= 0xD800 and cp <= 0xDBFF and s:sub(j, j + 1) == "\\u" then -- суррогатная пара
                    local lo = tonumber(s:sub(j + 2, j + 5), 16)
                    cp = 0x10000 + (cp - 0xD800) * 1024 + (lo - 0xDC00)
                    j = j + 6
                end
                table.insert(out, utf8char(cp))
            else
                error("json: неизвестная escape-последовательность")
            end
        else
            local k = s:find('["\\]', j) or (#s + 1)
            table.insert(out, s:sub(j, k - 1)); j = k
        end
    end
end

decodeValue = function(s, i)
    i = skip(s, i)
    local c = s:sub(i, i)
    if c == "{" then
        local obj = {}
        i = skip(s, i + 1)
        if s:sub(i, i) == "}" then return obj, i + 1 end
        while true do
            local key
            key, i = decodeString(s, skip(s, i))
            i = skip(s, i)
            if s:sub(i, i) ~= ":" then error("json: ожидалось ':'") end
            obj[key], i = decodeValue(s, i + 1)
            i = skip(s, i)
            local d = s:sub(i, i)
            if d == "}" then return obj, i + 1 end
            if d ~= "," then error("json: ожидалось ',' или '}'") end
            i = i + 1
        end
    elseif c == "[" then
        local arr = {}
        i = skip(s, i + 1)
        if s:sub(i, i) == "]" then return arr, i + 1 end
        while true do
            arr[#arr + 1], i = decodeValue(s, i)
            i = skip(s, i)
            local d = s:sub(i, i)
            if d == "]" then return arr, i + 1 end
            if d ~= "," then error("json: ожидалось ',' или ']'") end
            i = i + 1
        end
    elseif c == '"' then
        return decodeString(s, i)
    elseif s:sub(i, i + 3) == "true" then return true, i + 4
    elseif s:sub(i, i + 4) == "false" then return false, i + 5
    elseif s:sub(i, i + 3) == "null" then return nil, i + 4
    else
        local num = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", i)
        if not num or num == "" then error("json: неожиданный символ '" .. c .. "'") end
        return tonumber(num), i + #num
    end
end

function Json.decode(s)
    local ok, v = pcall(decodeValue, s, 1)
    if ok then return v end
    return nil, v
end
