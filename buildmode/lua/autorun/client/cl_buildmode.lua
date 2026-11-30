
local color_halo_white = Color(255, 255, 255, 255)
local color_semiopaque = Color(255, 255, 255, 100)

local halos = {}

local client_state = 0

-- Updates local state.
net.Receive("BM_ClientStateChanged", function()
    local state = net.ReadBit()

    client_state = state
end)

-- Updates halos table.
-- In the server lua file, SID and TID are both used. Here, only TID is used, since we don't really need SID outside of this function.
-- Converting between the two just adds unnecessary complexity.
net.Receive("BM_TempClientHalo", function()
    local SID = net.ReadString()
    local ply = net.ReadPlayer()
    local tbl = {
        plys = {ply}, -- Workaround to cause individual players to glow, since halo.Add() only accepts tables instead of single entity entries.
    }
    local TID = "bm_" .. SID

    halos[TID] = tbl

    if timer.Exists(TID) then
        timer.Start(TID)
    else
        timer.Create(TID, 2, 1, function()
            halos[TID] = nil
        end)
    end
end)

-- Colorful chat messages to be displayed whenever someone's global state changes.
net.Receive("BM_NotifyAll", function()
    local ply = net.ReadPlayer()
    local bit = net.ReadBit()

    if bit == 1 then
        chat.AddText("(Server) ", ply, color_white, " is now in Build mode.")
    else
        chat.AddText("(Server) ", ply, color_white, " is now in PvP mode.")
    end
end)

-- Loops through the halos table, and draws a halo for each individual player listed.
hook.Add("PreDrawHalos", "BM_BuilderHalos", function()
    for i, t in pairs(halos) do
        local p_color = t.plys[1]:GetPlayerColor():ToColor() -- ToColor() used since GetPlayerColor() returns a Vector, not a true Color.
        local t_mult = 255 * (timer.TimeLeft(i) * 0.5)

        halo.Add(t.plys, ColorAlpha(p_color, t_mult), 2, 2, 1, true, false)
    end
end)

-- Adds a text notice at the top of a player's screen if they're in Build mode.
hook.Add("HUDPaintBackground", "BM_BuildModeNotice", function()
    local ply = LocalPlayer()

    if client_state == 1 then
        draw.DrawText("BUILD MODE ACTIVE", "Trebuchet24", ScrW() * 0.5, 25, color_semiopaque, TEXT_ALIGN_CENTER)
    end
end)
