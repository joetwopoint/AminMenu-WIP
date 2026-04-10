-- TwoPoint AdminMenu - Death Manager + Realistic Stamina (standalone module)
-- This file is intentionally isolated from the main menu client so it can't break menu parsing.

local dead = false
local hospitalMenuOpen = false
local selectedHospital = nil

local function drawText2D(x, y, text, scale)
    SetTextFont(4)
    SetTextScale(scale or 0.45, scale or 0.45)
    SetTextColour(240, 240, 240, 255)
    SetTextCentre(true)
    SetTextOutline()
    BeginTextCommandDisplayText("STRING")
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(x, y)
end

local function drawDeathUI()
    -- subtle dark panel + TwoPoint-ish gold line
    DrawRect(0.5, 0.5, 0.55, 0.24, 8, 10, 14, 190)
    DrawRect(0.5, 0.39, 0.55, 0.006, 202, 162, 74, 220)
    drawText2D(0.5, 0.43, "~y~You died~s~", 0.60)
    drawText2D(0.5, 0.49, "Press ~g~E~s~ to revive here", 0.45)
    drawText2D(0.5, 0.54, "Press ~b~R~s~ to revive at a hospital", 0.45)
end

local function notify(msg)
    -- no dependency: simple feed
    BeginTextCommandThefeedPost("STRING")
    AddTextComponentSubstringPlayerName(msg)
    EndTextCommandThefeedPostTicker(false, false)
end

-- Config is provided by shared config (config/config.lua is loaded as shared_script)
local function getHospitals()
    if Config and Config.DeathManager and Config.DeathManager.Hospitals then
        return Config.DeathManager.Hospitals
    end
    return {}
end

local function reviveHere()
    local ped = PlayerPedId()
    if not IsEntityDead(ped) then return end
    local coords = GetEntityCoords(ped)
    NetworkResurrectLocalPlayer(coords.x, coords.y, coords.z, GetEntityHeading(ped), true, false)
    ClearPedTasksImmediately(ped)
    SetEntityHealth(ped, 200)
    SetPedArmour(ped, 0)
    dead = false
    notify("~y~Revived~s~.")
end

local function reviveAtHospital(idx)
    local hospitals = getHospitals()
    local h = hospitals[idx]
    if not h then return end
    local ped = PlayerPedId()
    local c = h.coords or h
    local heading = h.heading or h.h or 0.0
    NetworkResurrectLocalPlayer(c.x+0.0, c.y+0.0, c.z+0.0, heading+0.0, true, false)
    ClearPedTasksImmediately(ped)
    SetEntityCoordsNoOffset(ped, c.x+0.0, c.y+0.0, c.z+0.0, false, false, false)
    SetEntityHeading(ped, heading+0.0)
    SetEntityHealth(ped, 200)
    SetPedArmour(ped, 0)
    dead = false
    hospitalMenuOpen = false
    selectedHospital = nil
    notify("~b~Respawned~s~ at hospital.")
end

local function drawHospitalPicker()
    DrawRect(0.5, 0.55, 0.55, 0.36, 8, 10, 14, 210)
    DrawRect(0.5, 0.37, 0.55, 0.006, 202, 162, 74, 220)
    drawText2D(0.5, 0.40, "~b~Choose a hospital~s~", 0.55)

    local hospitals = getHospitals()
    local y = 0.46
    for i=1, math.min(#hospitals, 8) do
        local name = hospitals[i].name or ("Hospital "..i)
        local prefix = (selectedHospital == i) and "~y~>~s~ " or "  "
        drawText2D(0.5, y, prefix .. name .. "   (~g~Enter~s~ to confirm)", 0.42)
        y = y + 0.04
    end
    drawText2D(0.5, 0.73, "Use ~b~Arrow Up/Down~s~ to select, ~r~Backspace~s~ to go back", 0.38)
end

CreateThread(function()
    -- Default hospitals if user hasn't set them yet
    if Config then
        Config.DeathManager = Config.DeathManager or {}
        Config.DeathManager.Hospitals = Config.DeathManager.Hospitals or {
            { name = "Pillbox Hill Medical", coords = vector3(307.8, -1433.4, 29.9), heading = 140.0 },
            { name = "Sandy Shores Medical", coords = vector3(1839.6, 3672.9, 34.3), heading = 210.0 },
            { name = "Paleto Medical", coords = vector3(-247.9, 6331.2, 32.4), heading = 225.0 },
        }
    end

    while true do
        Wait(0)
        local ped = PlayerPedId()
        local isDead = IsEntityDead(ped)

        if isDead and not dead then
            dead = true
            hospitalMenuOpen = false
            selectedHospital = 1
        elseif not isDead and dead then
            dead = false
            hospitalMenuOpen = false
        end

        if dead then
            DisableControlAction(0, 24, true) -- attack
            DisableControlAction(0, 25, true) -- aim
            DisableControlAction(0, 22, true) -- jump
            DisableControlAction(0, 37, true) -- weapon wheel
            DisableControlAction(0, 44, true) -- cover

            if hospitalMenuOpen then
                drawHospitalPicker()

                if IsControlJustPressed(0, 172) then -- up
                    selectedHospital = math.max(1, (selectedHospital or 1) - 1)
                elseif IsControlJustPressed(0, 173) then -- down
                    selectedHospital = math.min(#getHospitals(), (selectedHospital or 1) + 1)
                elseif IsControlJustPressed(0, 191) then -- enter
                    reviveAtHospital(selectedHospital or 1)
                elseif IsControlJustPressed(0, 177) then -- backspace
                    hospitalMenuOpen = false
                end
            else
                drawDeathUI()
                if IsControlJustPressed(0, 38) then -- E
                    reviveHere()
                elseif IsControlJustPressed(0, 45) then -- R
                    hospitalMenuOpen = true
                    selectedHospital = 1
                end
            end
        end
    end
end)

-- /heal command (self)
RegisterCommand("heal", function()
    local ped = PlayerPedId()
    SetEntityHealth(ped, 200)
    ClearPedBloodDamage(ped)
    ResetPedVisibleDamage(ped)
    ResetPedMovementClipset(ped, 0.0)
    notify("~g~Healed~s~.")
end, false)

-- Realistic stamina: configurable and dependency-free
CreateThread(function()
    local stamina = 1.0
    local lastMove = GetGameTimer()

    while true do
        Wait(200)

        local pid = PlayerId()
        local ped = PlayerPedId()

        if not DoesEntityExist(ped) then goto cont end

        -- Config knobs
        local cfg = (Config and Config.Stamina) or {}
        local drainSprint = cfg.DrainSprint or 0.040   -- per second while sprinting
        local drainRun    = cfg.DrainRun or 0.015      -- per second while running
        local regenWalk   = cfg.RegenWalk or 0.025     -- per second while walking/idle
        local regenRest   = cfg.RegenRest or 0.055     -- per second while standing still
        local minSprint   = cfg.MinSprintToEnable or 0.18
        local exhaustedSlow = cfg.ExhaustedSlowMultiplier or 0.92

        local dt = 0.2 -- 200ms
        local speed = GetEntitySpeed(ped)
        local sprinting = IsPedSprinting(ped)
        local running = IsPedRunning(ped)
        local inVehicle = IsPedInAnyVehicle(ped, false)

        if inVehicle or dead or IsEntityDead(ped) then
            -- reset while dead/in car
            stamina = math.min(1.0, stamina + regenRest*dt)
            RestorePlayerStamina(pid, 1.0)
            goto cont
        end

        -- Movement heuristic: consider "resting" if nearly not moving
        local resting = speed < 0.15

        if sprinting then
            stamina = stamina - drainSprint*dt
        elseif running then
            stamina = stamina - drainRun*dt
        else
            stamina = stamina + (resting and regenRest or regenWalk)*dt
        end

        if stamina < 0.0 then stamina = 0.0 end
        if stamina > 1.0 then stamina = 1.0 end

        -- Apply to GTA stamina meter: we can't set exact value, but we can prevent sprint and slow a bit when exhausted.
        if stamina < minSprint then
            DisableControlAction(0, 21, true) -- disable sprint
            SetRunSprintMultiplierForPlayer(pid, exhaustedSlow)
        else
            SetRunSprintMultiplierForPlayer(pid, 1.0)
        end

        -- Keep GTA stamina from instantly refilling/emptying by nudging
        if stamina > 0.90 then
            RestorePlayerStamina(pid, 1.0)
        end

        ::cont::
    end
end)
