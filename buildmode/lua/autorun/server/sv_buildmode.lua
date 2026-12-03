
AddCSLuaFile("autorun/client/cl_buildmode.lua")

-- Cache tables.
-- Faster than doing something like player.GetAll() and also allows us to append our own data.
local BM_CACHED_PLAYERS = {}
local BM_CACHED_ENTS = {}

-- Player state options as a table.
-- Not necessary to put these into a table, just felt like doing it this way.
local BM_PLAYER_STATES = {
    [0] = "pvp",
    [1] = "build",
}

-- ConVar params as a table.
-- Not necessary to put these into a table, just felt like doing it this way.
-- Makes code a bit neater.
local BM_CVARS = {
    {
        name = "bm_sv_timeout",
        def = 1,
        flags = {FCVAR_ARCHIVE, FCVAR_NOTIFY, FCVAR_REPLICATED},
        desc = "The max amount of time (in seconds) before a player is allowed to change modes again.",
        min = 1,
        max = nil,
    },
    {
        name = "bm_sv_admin_bypass",
        def = 0,
        flags = {FCVAR_ARCHIVE, FCVAR_NOTIFY, FCVAR_REPLICATED},
        desc = "Whether or not admins can bypass timers and noclip restrictions.",
        min = 0,
        max = 1,
    },
    {
        name = "bm_sv_timeout_frags",
        def = 60,
        flags = {FCVAR_ARCHIVE, FCVAR_NOTIFY, FCVAR_REPLICATED},
        desc = "The max amount of time (in seconds) before a player is allowed to change modes again. Triggered by fragging other players.",
        min = 1,
        max = nil,
    },
}

CreateConVar(BM_CVARS[1].name, BM_CVARS[1].def, BM_CVARS[1].flags, BM_CVARS[1].desc, BM_CVARS[1].min, BM_CVARS[1].max)
CreateConVar(BM_CVARS[2].name, BM_CVARS[2].def, BM_CVARS[2].flags, BM_CVARS[2].desc, BM_CVARS[2].min, BM_CVARS[2].max)
CreateConVar(BM_CVARS[3].name, BM_CVARS[3].def, BM_CVARS[3].flags, BM_CVARS[3].desc, BM_CVARS[3].min, BM_CVARS[3].max)

gameevent.Listen("player_activate")
gameevent.Listen("entity_killed")

util.AddNetworkString("BM_ClientStateChanged")
util.AddNetworkString("BM_TempClientHalo")
util.AddNetworkString("BM_NotifyAll")

-- Inserts our own player data table into the cache when a player connects to the server.
hook.Add("player_activate", "BM_SetupPlayerData", function(data)
    local SID = Player(data.userid):SteamID()
    local plytbl = {
        State = BM_PLAYER_STATES[0],
        CanChangeState = true,
    }

    BM_CACHED_PLAYERS[SID] = plytbl
end)

-- Removes a player's cache entry when they disconnect.
hook.Add("PlayerDisconnected", "BM_RemovePlayerData", function(ply)
    local SID = ply:SteamID()

    BM_CACHED_PLAYERS[SID] = nil
end)

-- Changes player state when a player says !build or !pvp, if the player isn't in timeout.
hook.Add("PlayerSay", "BM_ChangePlayerState", function(ply, text)
    local MSG = string.lower(text)
    local SID = ply:SteamID()
    local TID = "bm_" .. SID

    if BM_CACHED_PLAYERS[SID].CanChangeState == true then
        if MSG == "!build" then
            if BM_CACHED_PLAYERS[SID].State == BM_PLAYER_STATES[0] then
                BM_CACHED_PLAYERS[SID].State = BM_PLAYER_STATES[1]

                net.Start("BM_NotifyAll")
                net.WritePlayer(ply)
                net.WriteBit(true)
                net.Broadcast()

                net.Start("BM_ClientStateChanged")
                net.WriteBit(true)
                net.Send(ply)

                if ply:IsAdmin() && GetConVarNumber("bm_sv_admin_bypass") == 1 then
                    return ""
                else
                    BM_CACHED_PLAYERS[SID].CanChangeState = false

                    timer.Create(TID, GetConVarNumber("bm_sv_timeout"), 1, function()
                        BM_CACHED_PLAYERS[SID].CanChangeState = true
                    end)

                    return ""
                end
            else
                ply:ChatPrint("You are already in Build mode.")

                return ""
            end
        elseif MSG == "!pvp" then
            if BM_CACHED_PLAYERS[SID].State == BM_PLAYER_STATES[1] then
                BM_CACHED_PLAYERS[SID].State = BM_PLAYER_STATES[0]

                net.Start("BM_NotifyAll")
                net.WritePlayer(ply)
                net.WriteBit(false)
                net.Broadcast()

                net.Start("BM_ClientStateChanged")
                net.WriteBit(false)
                net.Send(ply)

                ply:SetMoveType(MOVETYPE_WALK) -- Basically forces player out of noclip.

                if ply:IsAdmin() && GetConVarNumber("bm_sv_admin_bypass") == 1 then
                    return ""
                else
                    BM_CACHED_PLAYERS[SID].CanChangeState = false

                    timer.Create(TID, GetConVarNumber("bm_sv_timeout"), 1, function()
                        BM_CACHED_PLAYERS[SID].CanChangeState = true
                    end)

                    return ""
                end
            else
                ply:ChatPrint("You are already in PvP mode.")

                return ""
            end
        end
    else
        if MSG == "!build" || MSG == "!pvp" then
            ply:ChatPrint("You must wait " .. string.NiceTime(timer.TimeLeft(TID)) .. " before changing modes.")

            return ""
        end
    end
end)

-- Checks if a player can toggle noclip.
hook.Add("PlayerNoClip", "BM_NoClip", function(ply, noclip)
    if BM_CACHED_PLAYERS[ply:SteamID()].State == BM_PLAYER_STATES[1] then
        return true
    else
        if ply:IsAdmin() && GetConVarNumber("bm_sv_admin_bypass") == 1 then
            return true
        else
            ply:ChatPrint("You can't noclip while in PvP mode. Type !build in chat to switch modes.")
            return false
        end
    end
end)

-- Checks if a player should take damage from a given attacker.
-- If the attacker is in build mode, or is an entity owned by a player who is in Build mode, this blocks the damage.
-- Also grants universal damage immunity to players in Build mode.
hook.Add("PlayerShouldTakeDamage", "BM_DamageFilter", function(victim, attacker)
    if BM_CACHED_PLAYERS[victim:SteamID()].State == BM_PLAYER_STATES[1] then
        if attacker:IsPlayer() && attacker != victim then
            net.Start("BM_TempClientHalo")
            net.WriteString(victim:SteamID())
            net.WritePlayer(victim)
            net.Send(attacker)
            --net.Broadcast() -- For testing purposes.
        end

        return false
    end
    if attacker:IsPlayer() then
        if BM_CACHED_PLAYERS[attacker:SteamID()].State == BM_PLAYER_STATES[1] then
            return false
        end
    elseif BM_CACHED_ENTS[attacker:EntIndex()] != nil then
        if BM_CACHED_ENTS[attacker:EntIndex()].Owner:SteamID() != nil then
            if BM_CACHED_PLAYERS[BM_CACHED_ENTS[attacker:EntIndex()].Owner:SteamID()].State == BM_PLAYER_STATES[1] then
                return false
            end
        end
    end
end)

-- Restarts a player's timer when they kill another player.
-- Anti-trolling measure so that players can't just kill someone and then immediately enter Build mode as a cheat.
hook.Add("entity_killed", "BM_RestartBlockerTimer", function(data)
    if data.entindex_attacker != nil then
        local attacker = Entity(data.entindex_attacker)
        local vicitm = Entity(data.entindex_killed)

        if attacker:IsPlayer() && vicitm:IsPlayer() then
            if attacker != vicitm then
                if ply:IsAdmin() && GetConVarNumber("bm_sv_admin_bypass") == 1 then
                    return
                else
                    local SID = attacker:SteamID()
                    local TID = "bm_" .. SID

                    BM_CACHED_PLAYERS[SID].CanChangeState = false

                    timer.Create(TID, GetConVarNumber("bm_sv_timeout_frags"), 1, function()
                        BM_CACHED_PLAYERS[SID].CanChangeState = true
                    end)
                end
            end
        end
    end
end)

-- PlayerSpawnedSomething hooks add an entity entry to the cache.
-- Each data table only contains the index and owner of the entity.

hook.Add("PlayerSpawnedNPC", "BM_SetupNPCData", function(ply, ent)
    local enttbl = {Owner = ply}

    BM_CACHED_ENTS[ent:EntIndex()] = enttbl
end)

hook.Add("PlayerSpawnedProp", "BM_SetupPropData", function(ply, _, ent)
    local enttbl = {Owner = ply}

    BM_CACHED_ENTS[ent:EntIndex()] = enttbl
end)

hook.Add("PlayerSpawnedRagdoll", "BM_SetupRagdollData", function(ply, _, ent)
    local enttbl = {Owner = ply}

    BM_CACHED_ENTS[ent:EntIndex()] = enttbl
end)

hook.Add("PlayerSpawnedSENT", "BM_SetupEntityData", function(ply, ent)
    local enttbl = {Owner = ply}

    BM_CACHED_ENTS[ent:EntIndex()] = enttbl
end)

hook.Add("PlayerSpawnedVehicle", "BM_SetupVehicleData", function(ply, ent)
    local enttbl = {Owner = ply}

    BM_CACHED_ENTS[ent:EntIndex()] = enttbl
end)

-- Making sure that the entity cache table doesn't fill with dead entries.
hook.Add("EntityRemoved", "BM_CollectEntityGarbage", function(ent)
    BM_CACHED_ENTS[ent:EntIndex()] = nil
end)
