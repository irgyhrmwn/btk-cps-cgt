-- BTK host helper | port ke CreativeGrowtopia (CGT) V1.53 Lua API
-- Arsitektur: 1 script, 1 main loop. Hook & tombol UI cuma masukin job ke antrian (Q),
-- main loop yang ngerjain (karena Sleep/MakeRequest tidak boleh dipakai di dalam hook).

---------------------------------------------------------------- CONFIG
local CONFIG = {
    START_WEBHOOK = "https://discord.com/api/webhooks/1582152865013698621/HNQ8X3-3G7esO1l8tY5EC05hXOtLju6N5ay5vblaG84RLL-zC7cr4ShHcyE209sWirrk",     -- isi webhook Discord kamu sendiri kalau mau (kosong = off)
    ROOM_WEBHOOK  = "https://discord.com/api/webhooks/1582153301070184519/nBxh9vzKGCZoZtibkbDUt8ZEBUmHYTyX3LMD5rFG7BmmxBBiJ7b3PGPe_ppPTIhPqh1y",     -- log tiap game (kosong = off)
    USE_GHOST_FLY = false,  -- pengganti [C] Modfly (EditToggle "Ghost Fly"); default off
    SPECIAL_LOSER_USER_ID = 777,
}

local ID_BLACK, ID_BGL, ID_DL, ID_WL = 11550, 7188, 1796, 242
local ID_GEMS, ID_BET_BLOCK, ID_CHAND = 112, 1422, 5640

local roomCenters = {
    [1] = { x = 50, y = 34 }, [2] = { x = 50, y = 16 },
    [3] = { x = 36, y = 29 }, [4] = { x = 64, y = 29 },
    [5] = { x = 36, y = 23 }, [6] = { x = 64, y = 23 },
}
local shadowFarmPositions = {
    [1] = { x = 44, y = 37 }, [2] = { x = 56, y = 13 },
    [3] = { x = 33, y = 26 }, [4] = { x = 67, y = 26 },
    [5] = { x = 30, y = 20 }, [6] = { x = 70, y = 20 },
}

---------------------------------------------------------------- STATE
local scriptEnabled = false
local currentRoom = nil
local D1Pos, D2Pos, W1Pos, W2Pos, P1Pos, P2Pos, DonPos, R1Pos, R2Pos, PH
local p1BetDL, p2BetDL = 0, 0
local p1Name, p2Name = "nil", "nil"
local p1UserID, p2UserID = 0, 0
local totalPrizeDL, currentTaxDL = 0, 0
local winnerSide = nil
local p1Gems, p2Gems = 0, 0
local gameLogs = {}
local pullOn, kickOn, tpClick = false, false, false
local spamEnabled, spamRunning = false, false
local type25SpamAllowed = false
local ignoreCollectedMessages = false
local pendingInventoryChecks = {}
local bankBGLFound = nil
local startWebhookSent = false
local Q = {}  -- antrian job
local ITEMS_PER_STACK, MAX_DROPPED_STACKS = 250, 20

local function nowSec()
    local ok, t = pcall(os.time)
    return (ok and t) or 0
end
local nextSpamTime = nowSec() + 7

local function push(fn) Q[#Q + 1] = fn end

local function resetBet()
    p1BetDL, p2BetDL = 0, 0
    p1Name, p2Name = "nil", "nil"
    p1UserID, p2UserID = 0, 0
    totalPrizeDL, currentTaxDL = 0, 0
    winnerSide = nil
    p1Gems, p2Gems = 0, 0
end

---------------------------------------------------------------- UTIL
local function rect(x1, x2, y1, y2)
    local t = {}
    for y = y1, y2 do for x = x1, x2 do t[#t + 1] = { x = x, y = y } end end
    return t
end

local function positionsForRoom(n)
    local c = roomCenters[n]
    local cx, cy = c.x, c.y
    if n == 2 then
        return {
            check1 = { x = cx - 4, y = cy }, check2 = { x = cx + 4, y = cy },
            d1 = { x = cx - 3, y = cy + 1 }, d2 = { x = cx + 3, y = cy + 1 },
            w1 = { x = cx - 4, y = cy + 1 }, w2 = { x = cx + 4, y = cy + 1 },
            p1 = {{ x = cx - 5, y = cy - 1 }, { x = cx - 4, y = cy - 1 }, { x = cx - 3, y = cy - 1 }},
            p2 = {{ x = cx + 5, y = cy - 1 }, { x = cx + 4, y = cy - 1 }, { x = cx + 3, y = cy - 1 }},
            don = {{ x = cx - 2, y = cy - 3 }, { x = cx - 1, y = cy - 3 }, { x = cx, y = cy - 3 }, { x = cx + 1, y = cy - 3 }, { x = cx + 2, y = cy - 3 }},
            r1 = rect(cx - 6, cx - 3, cy - 1, cy + 1), r2 = rect(cx + 3, cx + 6, cy - 1, cy + 1),
            center = { x = cx, y = cy },
        }
    end
    if n == 1 then
        return {
            d1 = { x = cx - 3, y = cy - 1 }, d2 = { x = cx + 3, y = cy - 1 },
            w1 = { x = cx - 4, y = cy - 1 }, w2 = { x = cx + 4, y = cy - 1 },
            p1 = {{ x = cx - 5, y = cy + 1 }, { x = cx - 4, y = cy + 1 }, { x = cx - 3, y = cy + 1 }},
            p2 = {{ x = cx + 5, y = cy + 1 }, { x = cx + 4, y = cy + 1 }, { x = cx + 3, y = cy + 1 }},
            don = {{ x = cx - 2, y = cy + 3 }, { x = cx - 1, y = cy + 3 }, { x = cx, y = cy + 3 }, { x = cx + 1, y = cy + 3 }, { x = cx + 2, y = cy + 3 }},
            r1 = rect(cx - 6, cx - 3, cy - 2, cy - 1), r2 = rect(cx + 3, cx + 6, cy - 2, cy - 1),
            center = { x = cx, y = cy },
        }
    end
    return {
        d1 = { x = cx - 3, y = cy + 1 }, d2 = { x = cx + 3, y = cy + 1 },
        w1 = { x = cx - 4, y = cy + 1 }, w2 = { x = cx + 4, y = cy + 1 },
        p1 = {{ x = cx - 1, y = cy - 1 }, { x = cx - 1, y = cy }, { x = cx - 1, y = cy + 1 }},
        p2 = {{ x = cx + 1, y = cy - 1 }, { x = cx + 1, y = cy }, { x = cx + 1, y = cy + 1 }},
        don = {{ x = cx - 2, y = cy - 3 }, { x = cx - 1, y = cy - 3 }, { x = cx, y = cy - 3 }, { x = cx + 1, y = cy - 3 }, { x = cx + 2, y = cy - 3 }},
        r1 = rect(cx - 6, cx - 3, cy - 1, cy + 1), r2 = rect(cx + 3, cx + 6, cy - 1, cy + 1),
        center = { x = cx, y = cy },
    }
end

local function setRoom(n)
    local p = positionsForRoom(n)
    currentRoom = n
    D1Pos, D2Pos, W1Pos, W2Pos = p.d1, p.d2, p.w1, p.w2
    P1Pos, P2Pos, DonPos = p.p1, p.p2, p.don
    R1Pos, R2Pos, PH = p.r1, p.r2, p.center
end

local function inv(id)
    for _, item in ipairs(GetInventory() or {}) do
        if item.id == id then return item.amount or 0 end
    end
    return 0
end

local function inventoryValueDL()
    return inv(ID_BLACK) * 10000 + inv(ID_BGL) * 100 + inv(ID_DL)
end

local function cleanName(name)
    local s = tostring(name or "Unknown"):gsub("`.", ""):gsub("%s*%(%d+%)%s*$", "")
    while s:match("%s*%[[^%]]+%]%s*$") do s = s:gsub("%s*%[[^%]]+%]%s*$", "") end
    s = s:gsub("%s+[oO][fF]%s+[lL][eE][gG][eE][nN][dD]%s*$", "")
    s = s:gsub("^%s*@+%s*", "")
    return (s:gsub("^%s*(.-)%s*$", "%1"))
end

local function jsonEscape(v)
    local s = tostring(v or "")
    s = s:gsub("\\", "\\\\"):gsub("\"", "\\\""):gsub("\n", "\\n"):gsub("\r", "")
    return s
end

local function formatSmartDL(dl)
    local black = math.floor(dl / 10000)
    local bgl = math.floor((dl % 10000) / 100)
    local d = dl % 100
    local parts = {}
    if black > 0 then parts[#parts + 1] = black .. " BLACK" end
    if bgl > 0 then parts[#parts + 1] = bgl .. " BGL" end
    if d > 0 then parts[#parts + 1] = d .. " DL" end
    return #parts > 0 and table.concat(parts, " ") or "0 DL"
end

local function textoverlay(text) SendVariantList({ [0] = "OnTextOverlay", [1] = text }) end
local function cLog(str) LogToConsole("`0[ `@Osas `0] `0" .. str) end
local function ngomong(text) SendPacket(2, "action|input\n|text|`0[ `@Osas `0] " .. text) end

local function announce(msg)
    ngomong(msg); cLog(msg); textoverlay(msg)
end

local function setFly(on)
    if CONFIG.USE_GHOST_FLY then EditToggle("Ghost Fly", on) end
end

local function postWebhook(url, body)
    if not url or url == "" then return end
    MakeRequest(url, "POST", { ["Content-Type"] = "application/json" }, body)
end

local function isoNow()
    local ok, s = pcall(os.date, "!%Y-%m-%dT%H:%M:%SZ")
    return ok and s or ""
end

---------------------------------------------------------------- MOVEMENT
-- FindPath di CGT async (tidak nunggu sampai), jadi kita tunggu sendiri.
local function goTo(x, y, timeoutMs)
    timeoutMs = timeoutMs or 7000
    FindPath(x, y)
    local waited, still, lx, ly = 0, 0, nil, nil
    while waited < timeoutMs do
        Sleep(100); waited = waited + 100
        local me = GetLocal()
        if me and me.pos then
            local tx, ty = math.floor(me.pos.x / 32), math.floor(me.pos.y / 32)
            if tx == x and ty == y then return true end
            if tx == lx and ty == ly then
                still = still + 100
                if still >= 1500 then return false end
            else
                still = 0
            end
            lx, ly = tx, ty
        end
    end
    return false
end

local function returnHostPosition()
    if not PH then return end
    goTo(PH.x, PH.y)
    Sleep(300)
    SendPacketRaw(false, { type = 0, x = PH.x * 32, y = PH.y * 32, px = -1, py = -1, state = 48 })
end

local function faceLeftAt(x, y)
    Client.SetLocalState({ facesLeft = true })
    SendPacketRaw(false, { type = 0, x = x * 32, y = y * 32, px = -1, py = -1, state = 48 })
end

local function deployShadowFarm()
    local pos = shadowFarmPositions[currentRoom]
    if not pos then return false end
    goTo(pos.x, pos.y)
    Sleep(700)
    SendPacket(2, "action|dialog_return\ndialog_name|shadowfarm\nbuttonClicked|deploy")
    Sleep(700)
    returnHostPosition()
    Sleep(500)
    return true
end

---------------------------------------------------------------- ROOM DETECT
local function detectRoom()
    local world = GetWorld()
    local worldName = world and tostring(world.name or ""):upper() or ""
    if worldName ~= "BTK" and worldName ~= "WIN" then
        return false, "Script was run outside worlds BTK or WIN"
    end
    local player = GetLocal()
    if not player or not player.pos then return false, "Local player position was unavailable" end

    local px, py = math.floor(player.pos.x / 32), math.floor(player.pos.y / 32)
    local matched
    for n, c in pairs(roomCenters) do
        if px == c.x and py == c.y then matched = n break end
    end
    if not matched then
        return false, string.format("Player was at (%d, %d), not a room center", px, py)
    end

    local pos = positionsForRoom(matched)
    local c1, c2 = pos.check1 or pos.d1, pos.check2 or pos.d2
    local t1, t2 = GetTile(c1.x, c1.y), GetTile(c2.x, c2.y)
    local valid = { [ID_BET_BLOCK] = true, [4994] = true }
    if not t1 or not t2 or not valid[t1.fg] or not valid[t2.fg] then
        LogToConsole(string.format("`4[BTK DEBUG] Room %d center (%d, %d) - fg di sekitar center:", matched, px, py))
        for dy = -3, 3 do
            local row = {}
            for dx = -7, 7 do
                local t = GetTile(px + dx, py + dy)
                row[#row + 1] = tostring(t and t.fg or -1)
            end
            LogToConsole(string.format("`0dy %+d: %s", dy, table.concat(row, " ")))
        end
        return false, string.format("BTK layout invalid: bet tiles (%d,%d)/(%d,%d) hold fg %s and %s, expected %d",
            c1.x, c1.y, c2.x, c2.y, t1 and tostring(t1.fg) or "nil", t2 and tostring(t2.fg) or "nil", ID_BET_BLOCK)
    end
    setRoom(matched)
    return true
end

---------------------------------------------------------------- WORLD READERS
local function playerNameInArea(area)
    local me = GetLocal()
    local myNet = me and me.netid
    for _, p in ipairs(Client.GetPlayers() or {}) do
        if p.pos and p.netid ~= myNet then
            local x, y = math.floor(p.pos.x / 32), math.floor(p.pos.y / 32)
            for _, a in ipairs(area or {}) do
                if x == a.x and y == a.y then
                    return cleanName(p.name), tonumber(p.userid) or 0
                end
            end
        end
    end
    return "nil", 0
end

local function pickupAt(tile)
    for _, o in ipairs(Client.GetObjects() or {}) do
        if math.floor(o.pos.x / 32) == tile.x and math.floor(o.pos.y / 32) == tile.y then
            SendPacketRaw(false, { type = 11, value = o.oid, x = o.pos.x, y = o.pos.y })
        end
    end
end

local function pickupFromList(list)
    for _, pos in ipairs(list) do pickupAt(pos); Sleep(200) end
end

local function parseCollectedBet(tile)
    local total = 0
    for _, o in ipairs(Client.GetObjects() or {}) do
        if math.floor(o.pos.x / 32) == tile.x and math.floor(o.pos.y / 32) == tile.y then
            if o.id == ID_BLACK then total = total + o.amount * 10000
            elseif o.id == ID_BGL then total = total + o.amount * 100
            elseif o.id == ID_DL then total = total + o.amount end
        end
    end
    return total
end

local function getGems(list)
    local total = 0
    for _, o in ipairs(Client.GetObjects() or {}) do
        if o.id == ID_GEMS then
            local ox, oy = math.floor(o.pos.x / 32), math.floor(o.pos.y / 32)
            for _, p in ipairs(list) do
                if ox == p.x and oy == p.y then total = total + o.amount break end
            end
        end
    end
    return total
end

---------------------------------------------------------------- CHANDELIER / CONVERT
local function place(x, y)
    SendPacketRaw(false, { type = 3, value = ID_CHAND, px = x, py = y, x = x * 32, y = y * 32 })
end

local function takeChandeliers(required)
    required = math.max(1, tonumber(required) or 1)
    if inv(ID_CHAND) >= required then
        if PH then goTo(PH.x, PH.y) end
        return true
    end
    goTo(50, 24)
    Sleep(500)
    SendPacketRaw(false, { type = 3, value = 32, x = 50 * 32, y = 25 * 32, px = 50, py = 25, netid = 0, state = 0 })
    Sleep(500)
    SendPacket(2, "action|dialog_return\ndialog_name|magplant_edit\nx|50|\ny|25|\nbuttonClicked|getRemote")
    for _ = 1, 10 do
        if inv(ID_CHAND) >= required then break end
        Sleep(500)
    end
    if PH then goTo(PH.x, PH.y) end
    return inv(ID_CHAND) >= required
end

local function placeChandeliers()
    local tiles = {}
    for _, t in ipairs(P1Pos) do tiles[#tiles + 1] = t end
    for _, t in ipairs(P2Pos) do tiles[#tiles + 1] = t end
    for _, t in ipairs(tiles) do
        local wt = GetTile(t.x, t.y)
        if wt and wt.fg == 0 then
            if inv(ID_CHAND) <= 0 then return false end
            place(t.x, t.y)
            Sleep(300)
        end
    end
    return true
end

local function convertDLToBGL(delay)
    while inv(ID_DL) >= 100 do
        local before = inv(ID_DL)
        SendPacket(2, "action|dialog_return\ndialog_name|telephone\nnum|53785|\nx|" .. PH.x .. "|\ny|" .. PH.y .. "|\nbuttonClicked|bglconvert")
        Sleep(delay or 1000)
        if inv(ID_DL) >= before then break end
    end
end

local function convertBGLToBlack(delay)
    while inv(ID_BGL) >= 100 do
        local b1, b2 = inv(ID_BGL), inv(ID_BLACK)
        SendPacket(2, "action|dialog_return\ndialog_name|info_box\nbuttonClicked|make_bgl")
        Sleep(delay or 1000)
        if inv(ID_BGL) >= b1 and inv(ID_BLACK) <= b2 then break end
    end
end

local function convertWLToDL()
    while inv(ID_WL) >= 100 do
        local before = inv(ID_WL)
        SendPacketRaw(false, { type = 10, value = ID_WL })
        Sleep(600)
        if inv(ID_WL) >= before then break end
    end
end

---------------------------------------------------------------- DROP / TAX
local function dropItem(id, count)
    SendPacket(2, "action|dialog_return\ndialog_name|drop\nitem_drop|" .. id .. "|\nitem_count|" .. count)
end

local function dropMove(x, y)
    local me = GetLocal()
    local lx, ly = math.floor(me.pos.x / 32), math.floor(me.pos.y / 32)
    if math.abs(lx - x) > 8 or math.abs(ly - y) > 8 then return end
    local tile = GetTile(x, y)
    if tile.collidable then return end
    local z
    if winnerSide == "left" then z = -1
    elseif winnerSide == "right" then z = 1
    else
        if not GetTile(x + 1, y).collidable then z = 1
        elseif not GetTile(x - 1, y).collidable then z = -1
        else return end
    end
    SendPacketRaw(false, { type = 0, x = (x + z) * 32, y = y * 32, px = -1, py = -1, state = (z == 1 and 48 or 32) })
end

local function taxCurrencyAmounts(amount)
    local black = math.floor(amount / 10000)
    local rem = amount % 10000
    local bgl = math.floor(rem / 100)
    rem = rem % 100
    local dl = math.floor(rem)
    local wl = math.floor((rem - dl) * 100 + 0.5)
    return { [ID_BLACK] = black, [ID_BGL] = bgl, [ID_DL] = dl, [ID_WL] = wl }
end

local function dropTaxCurrency(amount)
    local a = taxCurrencyAmounts(amount)
    if a[ID_BLACK] > 0 and inv(ID_BLACK) >= a[ID_BLACK] then
        dropItem(ID_BLACK, a[ID_BLACK]); Sleep(600)
    end
    if a[ID_BGL] > 0 then
        if inv(ID_BGL) < a[ID_BGL] and inv(ID_BLACK) > 0 then
            SendPacket(2, "action|dialog_return\ndialog_name|info_box\nbuttonClicked|make_bluegl"); Sleep(1000)
        end
        if inv(ID_BGL) >= a[ID_BGL] then dropItem(ID_BGL, a[ID_BGL]); Sleep(600) end
    end
    if a[ID_DL] > 0 then
        if inv(ID_DL) < a[ID_DL] and inv(ID_BGL) > 0 then
            SendPacketRaw(false, { type = 10, value = ID_BGL }); Sleep(1000)
        end
        if inv(ID_DL) >= a[ID_DL] then dropItem(ID_DL, a[ID_DL]); Sleep(600) end
    end
    if a[ID_WL] > 0 then
        if inv(ID_WL) < a[ID_WL] and inv(ID_DL) > 0 then
            SendPacketRaw(false, { type = 10, value = ID_DL }); Sleep(1000)
        end
        if inv(ID_WL) >= a[ID_WL] then dropItem(ID_WL, a[ID_WL]); Sleep(600) end
    end
end

local function donationTileHasSpace(tile, amount)
    local stacks, free = 0, {}
    for _, o in ipairs(Client.GetObjects() or {}) do
        if math.floor(o.pos.x / 32) == tile.x and math.floor(o.pos.y / 32) == tile.y then
            stacks = stacks + 1
            free[o.id] = (free[o.id] or 0) + math.max(0, ITEMS_PER_STACK - (tonumber(o.amount) or 0))
        end
    end
    for id, amt in pairs(taxCurrencyAmounts(amount)) do
        if amt > 0 then
            local need = math.max(0, amt - (free[id] or 0))
            stacks = stacks + math.ceil(need / ITEMS_PER_STACK)
            if stacks > MAX_DROPPED_STACKS then return false end
        end
    end
    return stacks <= MAX_DROPPED_STACKS
end

local function donateTaxShare(tax, share)
    if not tax or tax <= 0 then return true end
    if not DonPos then return false end
    local remaining = tax * (share or 0.5)
    local eps = 0.009
    table.sort(DonPos, function(a, b) return a.x < b.x end)

    for _ = 1, 2 do -- pass kedua buat inventory delay / tile yang baru penuh
        for _, tile in ipairs(DonPos) do
            if remaining <= eps then return true end
            if donationTileHasSpace(tile, remaining) then
                goTo(tile.x + 1, tile.y)
                Sleep(300)
                local me = GetLocal()
                local mx = me and me.pos and math.floor(me.pos.x / 32) or -1
                local my = me and me.pos and math.floor(me.pos.y / 32) or -1
                if mx == tile.x + 1 and my == tile.y then
                    local before = inventoryValueDL() + inv(ID_WL) / 100
                    faceLeftAt(tile.x + 1, tile.y)
                    Sleep(700)
                    dropTaxCurrency(remaining)
                    Sleep(1200)
                    local after = inventoryValueDL() + inv(ID_WL) / 100
                    remaining = math.max(0, remaining - math.max(0, before - after))
                end
            end
        end
    end
    return remaining <= eps
end

---------------------------------------------------------------- WEBHOOKS (opsional)
local function sendStartWebhook(bankBGL)
    if startWebhookSent or not currentRoom then return end
    startWebhookSent = true
    local me = GetLocal()
    local desc = string.format(
        "**%s** (`%d`) started BTK in Room %d.\nBLACK: %d | BGL: %d | DL: %d | Bank BGL: %d",
        cleanName(me and me.name), (me and me.userid) or 0, currentRoom,
        inv(ID_BLACK), inv(ID_BGL), inv(ID_DL), bankBGL or 0)
    postWebhook(CONFIG.START_WEBHOOK, string.format(
        '{"embeds":[{"title":"Manual BTK Started","description":"%s","color":5763719,"timestamp":"%s"}]}',
        jsonEscape(desc), isoNow()))
end

local function sendRoomGameWebhook()
    local me = GetLocal()
    local winner = "Draw"
    if winnerSide == "left" then winner = "Left (P1: " .. p1Name .. ")"
    elseif winnerSide == "right" then winner = "Right (P2: " .. p2Name .. ")" end
    local desc = string.format(
        "Host: **%s** (`%d`)\nRoom: `%d`\nP1: **%s** (`%d`)\nP2: **%s** (`%d`)\nBet: `%s` vs `%s`\nGems: `%d - %d`\nWinner: **%s**",
        cleanName(me and me.name), (me and me.userid) or 0, currentRoom,
        p1Name, p1UserID, p2Name, p2UserID,
        formatSmartDL(p1BetDL), formatSmartDL(p2BetDL), p1Gems, p2Gems, winner)
    postWebhook(CONFIG.ROOM_WEBHOOK, string.format(
        '{"embeds":[{"title":"Manual BTK Game Log","description":"%s","color":3447003,"timestamp":"%s"}]}',
        jsonEscape(desc), isoNow()))
end

---------------------------------------------------------------- UI (retained UI CGT)
local function refreshLogs()
    local lines = {}
    for i = 1, math.min(#gameLogs, 8) do lines[#lines + 1] = gameLogs[i] end
    UI.Set("t_logs", { text = #lines > 0 and table.concat(lines, "\n\n") or "Belum ada game." })
end

local function logGame()
    local winner = "Draw"
    if winnerSide == "left" then winner = "Left (P1: " .. p1Name .. ")"
    elseif winnerSide == "right" then winner = "Right (P2: " .. p2Name .. ")" end
    local log = string.format(
        "== GAME %d ==\nP1: %s (%d)\nP2: %s (%d)\nBet: %s vs %s\nGems: %d - %d\nWinner: %s",
        #gameLogs + 1, p1Name, p1UserID, p2Name, p2UserID,
        formatSmartDL(p1BetDL), formatSmartDL(p2BetDL), p1Gems, p2Gems, winner)
    table.insert(gameLogs, 1, log)
    refreshLogs()
    sendRoomGameWebhook()
end

local MENU_DIALOG = [[
add_label_with_icon|big|`9Commands`0 :|left|5770|
add_smalltext|`b/wd `b- `9Drop `9WL`0|
add_smalltext|`b/dd `b- `9Drop `cDL`0|
add_smalltext|`b/bd `b- `9Drop `eBGL`0|
add_smalltext|`b/bdl `b- `9Drop `bBLACK|
end_dialog|btk_menu||Close|
]]

local UPDATE_DIALOG = [[
add_label_with_icon|big|`@Osas `eBTK Proxy|left|11550|
add_textbox|`bProxy Version `0: `2v1.0.6 (CGT port)|
add_spacer|small|
add_smalltext|`b- `9Smart Spam|
add_smalltext|`b- `9Pull Show Inventory|
add_spacer|small|
add_button|menuu|`bCommand/Menu Bar||
end_dialog|btk_update||Close|
]]

local function showDialog(text)
    push(function()
        for _ = 1, 5 do
            if Client.ShowDialog(text) then return end
            Sleep(300)
        end
    end)
end

local function buildUI()
    UI.Window("btk", { title = "OSAS BTK PROXY | Room " .. (currentRoom or "?"), width = 420, height = 460 })
    if UI.BeginTabBar("tabs", { parent = "btk" }) then
        if UI.BeginTabItem("tab_btk", { text = "BTK" }) then
            UI.Text("l1", { text = "-- Return Center --" })
            UI.Button("b_center", { text = "Return Center" })
            UI.SameLine("sl1", {})
            UI.Button("b_reset", { text = "Reset Bet" })
            UI.Separator("sep1", {})
            UI.Text("l2", { text = "-- BTK Command --" })
            UI.Button("b_take", { text = "Take" })
            UI.SameLine("sl2", {})
            UI.Button("b_gems", { text = "Gems" })
            UI.SameLine("sl3", {})
            UI.Button("b_drop", { text = "Drop" })
            UI.EndTabItem()
        end
        if UI.BeginTabItem("tab_cheats", { text = "CHEATS" }) then
            UI.Checkbox("c_pull", { text = "Fast Pull", value = false })
            UI.Checkbox("c_kick", { text = "Fast Kick", value = false })
            UI.Checkbox("c_tp", { text = "TP Click", value = false })
            UI.Checkbox("c_spam", { text = "Auto Spam", value = false })
            UI.Input("i_spam", { text = "Spam Message", value = "" })
            UI.Button("b_spam", { text = "Start Spam" })
            UI.EndTabItem()
        end
        if UI.BeginTabItem("tab_logs", { text = "LOGS" }) then
            UI.Text("l3", { text = "Game History:" })
            UI.Text("t_logs", { text = "Belum ada game." })
            UI.EndTabItem()
        end
        UI.EndTabBar()
    end
end

---------------------------------------------------------------- JOBS
local function doTake()
    if totalPrizeDL > 0 then
        ngomong("`4A bet is already saved. Press Drop to finish the game."); return
    end
    p1Name, p1UserID = playerNameInArea(R1Pos)
    p2Name, p2UserID = playerNameInArea(R2Pos)
    p1BetDL = parseCollectedBet(D1Pos) + parseCollectedBet(W1Pos)
    p2BetDL = parseCollectedBet(D2Pos) + parseCollectedBet(W2Pos)

    if p1BetDL <= 0 or p2BetDL <= 0 then
        totalPrizeDL, currentTaxDL = 0, 0
        textoverlay("`4Both players must drop a bet"); return
    end
    if p1BetDL ~= p2BetDL then
        totalPrizeDL, currentTaxDL = 0, 0
        ngomong("`4Bets must be equal: `0" .. formatSmartDL(p1BetDL) .. " `1vs `0" .. formatSmartDL(p2BetDL)); return
    end
    if not takeChandeliers(1) then
        textoverlay("`4Could not take chandeliers from Magplant"); return
    end

    local expected = p1BetDL + p2BetDL
    local before = inventoryValueDL()
    ignoreCollectedMessages = true

    local remaining = expected
    for _ = 1, 50 do
        pickupAt(D1Pos); pickupAt(W1Pos); pickupAt(D2Pos); pickupAt(W2Pos)
        Sleep(250)
        convertDLToBGL(500)
        convertBGLToBlack(500)
        remaining = parseCollectedBet(D1Pos) + parseCollectedBet(W1Pos)
            + parseCollectedBet(D2Pos) + parseCollectedBet(W2Pos)
        if remaining <= 0 then break end
    end

    Sleep(300)
    local collected = inventoryValueDL() - before
    ignoreCollectedMessages = false

    if remaining > 0 or collected ~= expected then
        totalPrizeDL, currentTaxDL = 0, 0
        textoverlay("`4Bet pickup incomplete: expected " .. expected .. " DL, received " .. collected .. " DL, remaining " .. remaining .. " DL")
        return
    end

    local tax = math.ceil(expected * 0.05)
    currentTaxDL = tax
    totalPrizeDL = expected - tax
    pickupFromList(P1Pos); pickupFromList(P2Pos)
    Sleep(300)
    local msg = string.format("`9BET: `2%s `0VS `2%s `b[TAX: `55%%`b] `b[WIN = `c%s`b]",
        formatSmartDL(p1BetDL), formatSmartDL(p2BetDL), formatSmartDL(totalPrizeDL))
    announce(msg)
    Sleep(300)
    placeChandeliers()
end

local function doGems()
    if totalPrizeDL <= 0 then ngomong("`0Game is not started."); return end
    local g1, g2 = getGems(P1Pos), getGems(P2Pos)
    if g1 > g2 then
        ngomong(string.format("`2[WIN] `0Kiri `2%d (gems)`0 - `4%d (gems)`0 Kanan `4[LOSE]", g1, g2))
    elseif g2 > g1 then
        ngomong(string.format("`4[LOSE] `0Kiri `4%d (gems)`0 - `2%d (gems)`0 Kanan `2[WIN]", g1, g2))
    else
        ngomong(string.format("`9[DRAW] `0Kiri `9%d (gems) `0- `9%d (gems) `0Kanan `9[DRAW]", g1, g2))
    end
end

local function doDropWin()
    setFly(true)
    p1Gems, p2Gems = getGems(P1Pos), getGems(P2Pos)
    pickupFromList(P1Pos); pickupFromList(P2Pos)
    Sleep(500)

    if p1Gems > p2Gems then
        winnerSide = "left"
        textoverlay("`2KIRI WIN")
        ngomong(string.format("`2[WIN] `0Kiri `2%d (gems)`0 - `4%d (gems)`0 Kanan `4[LOSE]", p1Gems, p2Gems))
    elseif p2Gems > p1Gems then
        winnerSide = "right"
        textoverlay("`2KANAN WIN")
        ngomong(string.format("`4[LOSE] `0Kiri `4%d (gems)`0 - `2%d (gems)`0 Kanan `2[WIN]", p1Gems, p2Gems))
    else
        textoverlay("`9DRAW")
        ngomong(string.format("`9[DRAW] `0Kiri `0%d (gems) `0- `9%d (gems) `0Kanan `9[DRAW]", p1Gems, p2Gems))
        Sleep(500)
        placeChandeliers()
        returnHostPosition()
        setFly(false)
        return
    end
    Sleep(800)

    local wpos = (winnerSide == "left") and W1Pos or W2Pos
    dropMove(wpos.x, wpos.y)
    Sleep(400)

    local blk = math.floor(totalPrizeDL / 10000)
    if blk > 0 then
        while inv(ID_BLACK) < blk do
            if inv(ID_BGL) < 100 and inv(ID_DL) >= 100 then
                local b = inv(ID_DL)
                SendPacket(2, "action|dialog_return\ndialog_name|telephone\nnum|53785|\nx|" .. PH.x .. "|\ny|" .. PH.y .. "|\nbuttonClicked|bglconvert")
                Sleep(600)
                if inv(ID_DL) >= b then break end
            elseif inv(ID_BGL) >= 100 then
                local b = inv(ID_BLACK)
                SendPacket(2, "action|dialog_return\ndialog_name|info_box\nbuttonClicked|make_bgl")
                Sleep(600)
                if inv(ID_BLACK) <= b then break end
            else
                break
            end
        end
        if inv(ID_BLACK) >= blk then
            dropItem(ID_BLACK, blk)
            totalPrizeDL = totalPrizeDL - blk * 10000
            Sleep(400)
        end
    end

    local bgl = math.floor(totalPrizeDL / 100)
    if bgl > 0 then
        while inv(ID_BGL) < bgl and inv(ID_BLACK) > 0 do
            local b1, b2 = inv(ID_BGL), inv(ID_BLACK)
            SendPacket(2, "action|dialog_return\ndialog_name|info_box\nbuttonClicked|make_bluegl")
            Sleep(600)
            if inv(ID_BGL) <= b1 and inv(ID_BLACK) >= b2 then break end
        end
        if inv(ID_BGL) >= bgl then
            dropItem(ID_BGL, bgl)
            totalPrizeDL = totalPrizeDL - bgl * 100
            Sleep(400)
        end
    end

    local dl = totalPrizeDL % 100
    if dl > 0 then
        while inv(ID_DL) < dl and inv(ID_BGL) > 0 do
            local b1, b2 = inv(ID_DL), inv(ID_BGL)
            SendPacketRaw(false, { type = 10, value = ID_BGL })
            Sleep(600)
            if inv(ID_DL) <= b1 and inv(ID_BGL) >= b2 then break end
        end
        if inv(ID_DL) >= dl then
            dropItem(ID_DL, dl)
            totalPrizeDL = totalPrizeDL - dl
            Sleep(400)
        end
    end

    local loserID = (winnerSide == "left") and p2UserID or p1UserID
    local share = (loserID == CONFIG.SPECIAL_LOSER_USER_ID) and 0.2 or 0.5
    if donateTaxShare(currentTaxDL, share) then
        currentTaxDL = 0
        returnHostPosition()
        Sleep(600)
    else
        textoverlay("`4Tax donation was not fully dropped - staying here")
        ngomong("`4[WARNING] Tax donation drop failed; return center cancelled.")
    end

    logGame()
    setFly(false)
end

-- /bd /wd /dd /bdl
local function cmdBD(amount)
    while inv(ID_BGL) < amount and inv(ID_BLACK) > 0 do
        local b1, b2 = inv(ID_BGL), inv(ID_BLACK)
        SendPacket(2, "action|dialog_return\ndialog_name|info_box\nbuttonClicked|make_bluegl")
        Sleep(350)
        if inv(ID_BGL) <= b1 and inv(ID_BLACK) >= b2 then break end
    end
    if inv(ID_BGL) >= amount then
        Sleep(100); dropItem(ID_BGL, amount); Sleep(200)
        announce("`0Dropped `2" .. amount .. " `eBlue Gem Lock")
    else
        ngomong("`4Not enough BGL or Black to convert.")
    end
end

local function cmdWD(amount)
    while inv(ID_WL) < amount and inv(ID_DL) > 0 do
        local before = inv(ID_WL)
        SendPacketRaw(false, { type = 10, value = ID_DL })
        Sleep(600)
        if inv(ID_WL) <= before then break end
    end
    if inv(ID_WL) >= amount then
        dropItem(ID_WL, amount)
        announce("`0Dropped `2" .. amount .. " `9World Lock")
        Sleep(300)
    else
        ngomong("`4Not enough World Locks or Diamond Locks.")
    end
end

local function cmdDD(amount)
    while inv(ID_DL) < amount and inv(ID_BGL) > 0 do
        local before = inv(ID_DL)
        SendPacketRaw(false, { type = 10, value = ID_BGL })
        Sleep(600)
        if inv(ID_DL) <= before then break end
    end
    if inv(ID_DL) >= amount then
        dropItem(ID_DL, amount)
        announce("`0Dropped `2" .. amount .. " `1Diamond Lock")
        Sleep(300)
    else
        ngomong("`4Not enough Diamond Locks or Blue Gem Locks.")
    end
end

local function cmdBDL(amount)
    dropItem(ID_BLACK, amount)
    announce("`0Dropped `2" .. amount .. " `bBlack Gem Lock")
end

-- Fast Pull / Fast Kick (target = pemain terdekat dari titik tap)
local function fastPlayerAction(wx, wy, action)
    local WRENCH_ID, MAXD, OX, OY = 32, 24, 12, 10
    local info = GetPlayerInfo()
    if not info or not info.backpack or tonumber(info.backpack.selected) ~= WRENCH_ID then
        SetItemSelected(WRENCH_ID)
    end
    local me = GetLocal()
    local myNet = me and me.netid
    local target, best = nil, MAXD * MAXD
    for _, p in ipairs(Client.GetPlayers() or {}) do
        if p.pos and p.netid and p.netid ~= myNet then
            local dx, dy = (p.pos.x + OX) - wx, (p.pos.y + OY) - wy
            local d = dx * dx + dy * dy
            if d <= best then target, best = p, d end
        end
    end
    if not target then return false end

    local netID, name = target.netid, target.name or "Unknown"
    if action == "pull" then
        local uid = tonumber(target.userid) or 0
        if uid > 0 then pendingInventoryChecks[uid] = { name = cleanName(name), requestedAt = nowSec() } end
        SendPacket(2, "action|dialog_return\ndialog_name|popup\nnetID|" .. netID .. "|\nbuttonClicked|viewinv")
        Sleep(200)
        SendPacket(2, "action|dialog_return\ndialog_name|popup\nnetID|" .. netID .. "|\nbuttonClicked|pull")
        ngomong("`9Gas? ``" .. name)
    else
        SendPacket(2, "action|dialog_return\ndialog_name|popup\nnetID|" .. netID .. "|\nbuttonClicked|kick")
        ngomong("`4Kicked ``" .. name)
        textoverlay("`4Kicked ``" .. name)
    end
    return true
end

---------------------------------------------------------------- HOOKS
-- Semua hook cuma baca state / push job. Tidak ada Sleep / MakeRequest di sini.

AddHook("OnSendPacket", "btk_cmds", function(kind, str)
    if not scriptEnabled or not str then return false end
    local cmd, amount = str:match("text|%s*/(%a+)%s*(%d*)")
    amount = tonumber(amount)

    if cmd == "bd" and amount and amount > 0 then
        push(function() cmdBD(amount) end); return true
    elseif cmd == "wd" and amount and amount > 0 then
        push(function() cmdWD(amount) end); return true
    elseif cmd == "dd" and amount and amount > 0 then
        push(function() cmdDD(amount) end); return true
    elseif cmd == "bdl" and amount and amount > 0 then
        push(function() cmdBDL(amount) end); return true
    elseif cmd == "menu" then
        showDialog(MENU_DIALOG); return true
    end
    return false
end)

AddHook("OnDialogResult", "btk_dialog", function(text)
    if text and text:find("buttonClicked|menuu", 1, true) then showDialog(MENU_DIALOG) end
end)

-- Gantinya onworldtouch: OnInput cuma mengamati (tidak bisa membatalkan tap bawaan game).
local TYPES = Input.GetTypes()
AddHook("OnInput", "btk_touch", function(kind, x, y, finger)
    if not scriptEnabled or kind ~= TYPES.PointerDown then return end
    if not (pullOn or kickOn or tpClick) then return end
    local wx, wy = Client.ScreenToWorld(x, y)
    if not wx then return end
    push(function()
        if kickOn and fastPlayerAction(wx, wy, "kick") then return end
        if pullOn and fastPlayerAction(wx, wy, "pull") then return end
        if tpClick then FindPath(math.floor(wx / 32), math.floor(wy / 32)) end
    end)
end)

AddHook("OnSendPacketRaw", "btk_spam_state", function(packet)
    if not packet then return false end
    local t = tonumber(packet.type)
    if t == 18 then type25SpamAllowed = false
    elseif t == 25 then type25SpamAllowed = true end
    return false
end)

AddHook("OnVariant", "btk_variant", function(var)
    if not scriptEnabled then return false end

    if var[0] == "OnConsoleMessage" then
        local console = tostring(var[1] or "")
        if console:find("`oCollected", 1, true) then
            if ignoreCollectedMessages then return true end
            local defs = {
                { "Black Gem Lock", "`b" }, { "Blue Gem Lock", "`e" },
                { "Diamond Lock", "`1" },  { "World Lock", "`9" },
            }
            for _, d in ipairs(defs) do
                local amount = console:match("(%d+)%s+CreativePS%s+" .. d[1])
                if amount then
                    amount = tonumber(amount) or 0
                    if amount > 0 then
                        announce("`0Collected `2" .. amount .. " " .. d[2] .. d[1])
                    end
                    return true
                end
            end
        end
    end

    if var[0] == "OnSDBroadcast" then
        cLog("`4#BLOCKED SDB")
        return true
    end

    local dialog = tostring(var[1] or "")
    if var[0] == "OnDialogRequest" then
        if dialog:find("'s Inventory", 1, true) then
            local userID = tonumber(dialog:match("embed_data|userID|(%d+)")) or 0
            local pending = pendingInventoryChecks[userID]
            if pending then
                pendingInventoryChecks[userID] = nil
                local locks = { [ID_WL] = 0, [ID_DL] = 0, [ID_BGL] = 0, [ID_BLACK] = 0 }
                for itemID, amount in dialog:gmatch("staticframe|(%d+)|([%d,]+)|") do
                    itemID = tonumber(itemID)
                    if locks[itemID] ~= nil then
                        locks[itemID] = locks[itemID] + (tonumber((amount:gsub(",", ""))) or 0)
                    end
                end
                local bankText = dialog:match("Blue Gem Locks in the Bank:%s*([^|\r\n]*)") or ""
                bankText = bankText:gsub("`.", ""):gsub(",", "")
                local bankBGL = tonumber(bankText:match("%d+")) or 0
                local totalBGL = locks[ID_BGL] + bankBGL
                local totalWL = locks[ID_BLACK] * 1000000 + totalBGL * 10000 + locks[ID_DL] * 100 + locks[ID_WL]
                local bal, den, color
                if locks[ID_BLACK] > 0 then bal, den, color = string.format("%.2f", totalWL / 1000000), "BLACK", "`b"
                elseif totalBGL > 0 then bal, den, color = string.format("%.2f", totalWL / 10000), "BGL", "`e"
                elseif locks[ID_DL] > 0 then bal, den, color = string.format("%.2f", totalWL / 100), "DL", "`1"
                else bal, den, color = tostring(totalWL), "WL", "`9" end
                local msg = string.format("`9%s's Balance: %s%s %s", pending.name, color, bal, den)
                textoverlay(msg)
                cLog(string.format("%s `0| `bBLACK: %d `0| `eBGL: %d inv + %d bank `0| `1DL: %d `0| `9WL: %d",
                    msg, locks[ID_BLACK], locks[ID_BGL], bankBGL, locks[ID_DL], locks[ID_WL]))
                return true
            end
        end

        local lower = dialog:lower()
        if lower:find("bgl bank", 1, true) then
            local found = dialog:match("You have [`%w%s%p]-`%$(%d+)``") or dialog:match("%$([%d,]+)%s*BGL")
            bankBGLFound = tonumber((tostring(found or "0"):gsub(",", ""))) or 0
            return true
        end
        if lower:find("exchange for 100 diamond lock", 1, true) then return true end
        if lower:find("get remote", 1, true) then return true end
    end
    return false
end)

AddHook("OnUI", "btk_ui", function(id, event, value)
    local on = (value == 1 or value == true)
    if event == "click" then
        if id == "b_center" then
            push(function() returnHostPosition(); textoverlay("`2Returned to Room " .. currentRoom .. " center") end)
        elseif id == "b_reset" then
            resetBet(); textoverlay("`2Bet reset")
        elseif id == "b_take" then push(doTake)
        elseif id == "b_gems" then push(doGems)
        elseif id == "b_drop" then
            if totalPrizeDL == 0 then ngomong("No bet collected.") else push(doDropWin) end
        elseif id == "b_spam" then
            local ui = UI.Get("i_spam")
            local msg = ui and tostring(ui.value or "") or ""
            if msg ~= "" then
                spamRunning = true
                type25SpamAllowed = true
                nextSpamTime = nowSec()
            end
        end
    elseif event == "change" then
        if id == "c_pull" then
            pullOn = on
            if on then kickOn = false; UI.Set("c_kick", { value = false }) end
        elseif id == "c_kick" then
            kickOn = on
            if on then pullOn = false; UI.Set("c_pull", { value = false }) end
        elseif id == "c_tp" then tpClick = on
        elseif id == "c_spam" then
            spamEnabled = on
            if not on then spamRunning = false; nextSpamTime = nowSec() + 7 end
        end
    end
end)

---------------------------------------------------------------- STARTUP
local valid, reason = detectRoom()
if not valid then
    textoverlay("`4" .. tostring(reason))
    Log(tostring(reason))
    return
end

scriptEnabled = true
buildUI()
setFly(false)
deployShadowFarm()
ngomong("`2Running `eOsas BTK Proxy")
showDialog(UPDATE_DIALOG)
takeChandeliers(1)
Sleep(1000)
SendPacket(2, "action|dialog_return\ndialog_name|popup\nbuttonClicked|bgls")
for _ = 1, 50 do
    if bankBGLFound ~= nil then break end
    Sleep(100)
end
sendStartWebhook(bankBGLFound or 0)

---------------------------------------------------------------- MAIN LOOP
while true do
    -- 1) kerjakan job dari hook / tombol
    while #Q > 0 do
        local job = table.remove(Q, 1)
        local ok, err = pcall(job)
        if not ok then
            local e = tostring(err)
            if e:find("Killed", 1, true) then error(err, 0) end
            Log("job error: " .. e)
            ignoreCollectedMessages = false
        end
    end

    -- 2) auto spam
    if spamEnabled and spamRunning and type25SpamAllowed and nowSec() >= nextSpamTime then
        local ui = UI.Get("i_spam")
        local msg = ui and tostring(ui.value or "") or ""
        if msg ~= "" then ngomong(msg) end
        nextSpamTime = nowSec() + 7
    end

    -- 3) auto convert (hanya saat antrian kosong)
    if #Q == 0 then
        if inv(ID_WL) >= 100 then convertWLToDL() end
        if inv(ID_DL) >= 100 then convertDLToBGL() end
        if inv(ID_BGL) >= 100 then convertBGLToBlack() end
    end

    Sleep(50)
end
