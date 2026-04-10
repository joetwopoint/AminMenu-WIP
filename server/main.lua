
-- ==========================================================
-- Storage helpers (server-side, JSON in resource)
-- ==========================================================
local function readJsonFile(path, fallback)
    local raw = LoadResourceFile(GetCurrentResourceName(), path)
    if not raw or raw == "" then return fallback end
    local ok, decoded = pcall(json.decode, raw)
    if ok and decoded ~= nil then return decoded end
    return fallback
end

local function writeJsonFile(path, data)
    SaveResourceFile(GetCurrentResourceName(), path, json.encode(data, { indent = true }), -1)
end

local Saved = {
  vehicles = {},
  loadouts = {},
  locations = {},
  outfits = {},
  peds = {},
}

local function getSaved(_src)
  -- Saved presets are global (server-wide). This mirrors vMenu-style shared presets.
  -- If you ever want per-player presets later, this is the only function you need to change.
  return Saved or { vehicles = {}, loadouts = {}, locations = {}, outfits = {}, peds = {} }
end

-- Ensure global access (some builds referenced getSaved as a global)
_G.getSaved = _G.getSaved or function(_src)
  return Saved or { vehicles = {}, loadouts = {}, locations = {}, outfits = {}, peds = {} }
end


local function loadSaved()
    if not (Config.Storage and Config.Storage.Enabled) then return end
    Saved.vehicles  = readJsonFile(Config.Storage.Vehicles, {})
    Saved.loadouts  = readJsonFile(Config.Storage.Loadouts, {})
    Saved.locations = readJsonFile(Config.Storage.Locations, {})
    Saved.outfits   = readJsonFile(Config.Storage.Outfits or 'data/saved_outfits.json', {})
    Saved.peds      = readJsonFile(Config.Storage.Peds or 'data/saved_peds.json', {})
end

local function persistSaved()
    if not (Config.Storage and Config.Storage.Enabled) then return end
    writeJsonFile(Config.Storage.Vehicles, Saved.vehicles)
    writeJsonFile(Config.Storage.Loadouts, Saved.loadouts)
    writeJsonFile(Config.Storage.Locations, Saved.locations)
    writeJsonFile(Config.Storage.Outfits or 'data/saved_outfits.json', Saved.outfits)
    writeJsonFile(Config.Storage.Peds or 'data/saved_peds.json', Saved.peds)
end

CreateThread(function()
    Wait(250)
    loadSaved()
end)

-- ==========================================================
-- Optional vMenu list import (reads JSON files from the vMenu resource)
-- ==========================================================
local Lists = { vehicles = {}, weapons = {}, peds = {}, teleports = {} }
local ListsNorm = { vehicles = {flat={}}, weapons = {flat={}}, peds = {flat={}}, teleports = {flat={}} }

local function readOtherResourceJson(res, file, fallback)
    local raw = LoadResourceFile(res, file)
    if not raw or raw == "" then return fallback end
    local ok, decoded = pcall(json.decode, raw)
    if ok and decoded ~= nil then return decoded end
    return fallback
end

local function _relaxJson(raw)
    if type(raw) ~= "string" then return raw end
    -- strip // comments (single-line)
    raw = raw:gsub("//[^\n\r]*", "")
    -- strip /* */ comments
    raw = raw:gsub("/%*.-%*/", "")
    -- remove trailing commas before ] or }
    raw = raw:gsub(",%s*([%]}])", "%1")
    return raw
end

local function readThisResourceJson(file, fallback)
    local raw = LoadResourceFile(GetCurrentResourceName(), file)
    if not raw or raw == "" then return fallback end
    raw = _relaxJson(raw)
    local ok, decoded = pcall(json.decode, raw)
    if ok and decoded ~= nil then return decoded end
    return fallback
end



-- ==========================================================
-- Built-in fallback lists (used if addons.json doesn't include these)
-- ==========================================================
local BuiltInPeds = {
    "mp_m_freemode_01",
    "mp_f_freemode_01",
    "s_m_y_cop_01",
    "s_f_y_cop_01",
    "s_m_y_sheriff_01",
    "s_f_y_sheriff_01",
    "s_m_m_paramedic_01",
    "s_f_y_ranger_01",
    "a_m_y_business_01",
    "a_f_y_business_01",
}

local BuiltInWeapons = {
    "WEAPON_UNARMED",
    "WEAPON_KNIFE",
    "WEAPON_NIGHTSTICK",
    "WEAPON_FLASHLIGHT",
    "WEAPON_PISTOL",
    "WEAPON_COMBATPISTOL",
    "WEAPON_APPISTOL",
    "WEAPON_STUNGUN",
    "WEAPON_PUMPSHOTGUN",
    "WEAPON_CARBINERIFLE",
    "WEAPON_SPECIALCARBINE",
    "WEAPON_SMG",
    "WEAPON_ASSAULTRIFLE",
    "WEAPON_SNIPERRIFLE",
    "WEAPON_FIREEXTINGUISHER",
}

-- ==========================================================
-- Auto-scan addon vehicle spawn names from resources
-- ==========================================================
local function scanVehicleModelsFromResources()
    local cfg = Config.AutoScanVehicles or {}
    if not cfg.Enabled then return {} end

    local paths = cfg.Paths or {}
    local maxTotal = tonumber(cfg.MaxTotal or 8000) or 8000
    local includeStartedOnly = cfg.IncludeStartedOnly == true

    local seen = {}
    local out = {}

    local function addModel(name)
        name = tostring(name or ""):lower():gsub("%s+", "")
        if name == "" then return end
        if seen[name] then return end
        seen[name] = true
        out[#out+1] = name
    end

    local function scanText(raw)
        if type(raw) ~= "string" then return end
        for model in raw:gmatch("<modelName>%s*([^<%s]+)%s*</modelName>") do
            addModel(model)
            if #out >= maxTotal then return true end
        end
        return false
    end

    local n = GetNumResources()
    for i = 0, n - 1 do
        local res = GetResourceByFindIndex(i)
        if res and res ~= GetCurrentResourceName() then
            if (not includeStartedOnly) or GetResourceState(res) == "started" then
                for _, path in ipairs(paths) do
                    local raw = LoadResourceFile(res, path)
                    if raw and raw ~= "" then
                        if scanText(raw) then return out end
                    end
                end
            end
        end
    end

    return out
end

local function mergeVehicleLists(base, scanList)
    -- base can be: flat array of strings, array of category tables, or array of vehicle tables
    local merged = {}
    local set = {}

    local function addSpawn(spawn)
        spawn = tostring(spawn or "")
        if spawn == "" then return end
        local key = spawn:lower()
        if set[key] then return end
        set[key] = true
        merged[#merged+1] = spawn
    end

    if type(base) == "table" then
        -- flat strings
        if base[1] and type(base[1]) == "string" then
            for _, s in ipairs(base) do addSpawn(s) end
        else
            -- category-style or objects with model/spawn
            for _, it in ipairs(base) do
                if type(it) == "table" then
                    -- vMenu category style
                    if it.vehicles or it.Vehicles then
                        for _, v in ipairs(it.vehicles or it.Vehicles) do
                            if type(v) == "table" then
                                addSpawn(v.model or v.Model or v.spawn or v.Spawn or v.spawnname or v.SpawnName or v.code or v.Code or v.name or v.Name)
                            else
                                addSpawn(v)
                            end
                        end
                    else
                        addSpawn(it.model or it.Model or it.spawn or it.Spawn or it.spawnname or it.SpawnName or it.code or it.Code or it.name or it.Name)
                    end
                else
                    addSpawn(it)
                end
            end
        end
    end

    if type(scanList) == "table" then
        for _, s in ipairs(scanList) do addSpawn(s) end
    end

    return merged
end

local normalizeVehicles, normalizeWeapons, normalizePeds, normalizeTeleports

local function loadLists()
    Lists = { vehicles = {}, weapons = {}, peds = {}, teleports = {} }

    -- 1) Internal lists (preferred) - stored inside this resource
    if Config.InternalLists and Config.InternalLists.Enabled then
        local addons = readThisResourceJson(Config.InternalLists.AddonsFile or "config/addons.json", {})
        if type(addons) == "table" then
            -- vMenu-style addons.json: { vehicles:[], peds:[], weapons:[], weapon_components:[] }
            Lists.vehicles = addons.vehicles or addons.Vehicles or {}
            Lists.peds     = addons.peds or addons.Peds or {}
            Lists.weapons  = addons.weapons or addons.Weapons or {}

-- Fallbacks if lists are missing
if type(Lists.peds) ~= "table" then Lists.peds = {} end
if #Lists.peds == 0 then
    for _,m in ipairs(BuiltInPeds) do Lists.peds[#Lists.peds+1] = m end
end
if type(Lists.weapons) ~= "table" then Lists.weapons = {} end
if #Lists.weapons == 0 then
    for _,w in ipairs(BuiltInWeapons) do Lists.weapons[#Lists.weapons+1] = w end
end

        end

        local locs = readThisResourceJson(Config.InternalLists.LocationsFile or "config/locations.json", {})
        if type(locs) == "table" then
            -- vMenu-style locations.json: { teleports:[], blips:[] }
            Lists.teleports = locs.teleports or locs.Teleports or locs or {}
        end

        -- normalized for UI
        
        -- Auto-scan vehicles from resources (addon cars) and merge into list
        if Config.AutoScanVehicles and Config.AutoScanVehicles.Enabled then
            local scanned = scanVehicleModelsFromResources()
            Lists.vehicles = mergeVehicleLists(Lists.vehicles, scanned)

            -- if list is empty and we scanned nothing, keep as-is
        end


        
        -- Auto-scan vehicles from resources (addon cars) and merge into list
        if Config.AutoScanVehicles and Config.AutoScanVehicles.Enabled then
            local scanned = scanVehicleModelsFromResources()
            Lists.vehicles = mergeVehicleLists(Lists.vehicles, scanned)

            -- if list is empty and we scanned nothing, keep as-is
        end




        ListsNorm.vehicles  = normalizeVehicles(Lists.vehicles)
        ListsNorm.weapons   = normalizeWeapons(Lists.weapons)
        ListsNorm.peds      = normalizePeds(Lists.peds)
        ListsNorm.teleports = normalizeTeleports(Lists.teleports)
        return
    end


    if Config.Compat and Config.Compat.ImportFromVMenu then
        local r = Config.Compat.VMenuResource or "vMenu"
        Lists.vehicles  = readOtherResourceJson(r, Config.Compat.VehiclesFile or "config/vehicles.json", {})
        Lists.weapons   = readOtherResourceJson(r, Config.Compat.WeaponsFile  or "config/weapons.json", {})
        Lists.peds      = readOtherResourceJson(r, Config.Compat.PedsFile     or "config/peds.json", {})
        Lists.teleports = readOtherResourceJson(r, Config.Compat.TeleportsFile or "config/teleportlocations.json", {})

        -- normalized for UI
        ListsNorm.vehicles  = normalizeVehicles(Lists.vehicles)
        ListsNorm.weapons   = normalizeWeapons(Lists.weapons)
        ListsNorm.peds      = normalizePeds(Lists.peds)
        ListsNorm.teleports = normalizeTeleports(Lists.teleports)

    end
end


-- ==========================================================
-- vMenu list normalization (for clean NUI dropdowns)
-- ==========================================================
local function _asArray(x)
    if type(x) ~= "table" then return {} end
    return x
end

normalizeVehicles = function(raw)
    local flat = {}

    local function addItem(model, name, category)
        if not model then return end
        local m = tostring(model)
        local n = tostring(name or model)
        local c = tostring(category or "Vehicles")
        flat[#flat+1] = { name = n, model = m, category = c }
    end

    -- support flat arrays of spawn names (e.g. addons.json vehicles)
    if type(raw) == "table" and raw[1] and type(raw[1]) == "string" then
        for _,spawn in ipairs(raw) do
            addItem(spawn, spawn, "Addon")
        end
    elseif type(raw) == "table" and raw[1] then
        for _,cat in ipairs(raw) do
            if type(cat) == "table" and (cat.vehicles or cat.Vehicles) then
                local cname = cat.category or cat.Category or cat.name or cat.Name or "Vehicles"
                for _,v in ipairs(_asArray(cat.vehicles or cat.Vehicles)) do
                    if type(v) == "string" then
                        addItem(v, v, cname)
                    elseif type(v) == "table" then
                        local model = v.model or v.Model or v.spawn or v.Spawn or v.spawnname or v.SpawnName or v.code or v.Code or v.name or v.Name
                        local name = v.name or v.Name or v.label or v.Label or model
                        addItem(model, name, cname)
                    end
                end
            elseif type(cat) == "table" then
                local model = cat.model or cat.Model or cat.spawn or cat.Spawn or cat.spawnname or cat.SpawnName or cat.code or cat.Code
                local name = cat.name or cat.Name or cat.label or cat.Label or model
                addItem(model, name, cat.category or cat.Category or "Vehicles")
            elseif type(cat) == "string" then
                addItem(cat, cat, "Vehicles")
            end
        end
    end

    -- build categories from flat
    local map = {}
    for _,it in ipairs(flat) do
        local c = it.category or "Vehicles"
        if not map[c] then map[c] = {} end
        map[c][#map[c]+1] = it
    end

    local names = {}
    for k,_ in pairs(map) do names[#names+1] = k end
    table.sort(names, function(a,b) return tostring(a) < tostring(b) end)

    local categories = {}
    for _,k in ipairs(names) do
        categories[#categories+1] = { name = k, items = map[k] }
    end

    return { flat = flat, categories = categories }
end
normalizeWeapons = function(raw)
    local flat = {}

    -- TP_PATCH_FLAT_WEAPONS: support flat arrays of weapon names (e.g. addons.json weapons)
    if type(raw) == "table" and raw[1] and type(raw[1]) == "string" then
        for _,w in ipairs(raw) do
            flat[#flat+1] = { category = "Addon", name = tostring(w), label = tostring(w) }
        end
        return { flat = flat, categories = { { name = "Addon", items = flat } } }
    end

    if type(raw) == "table" and raw[1] then
        for _,cat in ipairs(raw) do
            if type(cat) == "table" and (cat.weapons or cat.Weapons) then
                for _,w in ipairs(_asArray(cat.weapons or cat.Weapons)) do
                    local name = w.name or w.Name or w.label or w.Label or w.weapon or w.Weapon
                    local weapon = w.spawnname or w.SpawnName or w.weapon or w.Weapon or w.code or w.Code or w.name or w.Name
                    if weapon then flat[#flat+1] = { name = tostring(name or weapon), weapon = tostring(weapon) } end
                end
            else
                local weapon = cat.spawnname or cat.SpawnName or cat.weapon or cat.Weapon or cat.code or cat.Code or cat.name or cat.Name
                local name = cat.name or cat.Name or weapon
                if weapon then flat[#flat+1] = { name = tostring(name or weapon), weapon = tostring(weapon) } end
            end
        end
    end
    return { flat = flat }
end

normalizePeds = function(raw)
    local flat = {}

    local function addItem(model, name, category)
        if not model then return end
        local m = tostring(model)
        local n = tostring(name or model)
        local c = tostring(category or "Peds")
        flat[#flat+1] = { name = n, model = m, category = c }
    end

    -- support flat arrays of ped model names
    if type(raw) == "table" and raw[1] and type(raw[1]) == "string" then
        for _,p in ipairs(raw) do
            addItem(p, p, "Addon")
        end
    elseif type(raw) == "table" and raw[1] then
        for _,cat in ipairs(raw) do
            if type(cat) == "table" and (cat.peds or cat.Peds) then
                local cname = cat.category or cat.Category or cat.name or cat.Name or "Peds"
                for _,p in ipairs(_asArray(cat.peds or cat.Peds)) do
                    if type(p) == "string" then
                        addItem(p, p, cname)
                    elseif type(p) == "table" then
                        local model = p.model or p.Model or p.code or p.Code or p.name or p.Name
                        local name = p.name or p.Name or p.label or p.Label or model
                        addItem(model, name, cname)
                    end
                end
            elseif type(cat) == "table" then
                local model = cat.model or cat.Model or cat.code or cat.Code or cat.name or cat.Name
                local name = cat.name or cat.Name or cat.label or cat.Label or model
                addItem(model, name, cat.category or cat.Category or "Peds")
            elseif type(cat) == "string" then
                addItem(cat, cat, "Peds")
            end
        end
    end

    local map = {}
    for _,it in ipairs(flat) do
        local c = it.category or "Peds"
        if not map[c] then map[c] = {} end
        map[c][#map[c]+1] = it
    end

    local names = {}
    for k,_ in pairs(map) do names[#names+1] = k end
    table.sort(names, function(a,b) return tostring(a) < tostring(b) end)

    local categories = {}
    for _,k in ipairs(names) do
        categories[#categories+1] = { name = k, items = map[k] }
    end

    return { flat = flat, categories = categories }
end
normalizeTeleports = function(raw)
    local flat = {}

    -- TP_PATCH_VMENU_LOCATIONS: support vMenu locations.json objects: {name, coordinates:{x,y,z}, heading}
    if type(raw) == "table" and raw[1] and type(raw[1]) == "table" and raw[1].coordinates then
        for _,t in ipairs(raw) do
            local c = t.coordinates or {}
            flat[#flat+1] = {
                category = "Locations",
                name = tostring(t.name or "Location"),
                label = tostring(t.name or "Location"),
                x = tonumber(c.x) or 0.0,
                y = tonumber(c.y) or 0.0,
                z = tonumber(c.z) or 0.0,
                h = tonumber(t.heading or t.h or 0.0) or 0.0
            }
        end
        return { flat = flat, categories = { { name = "Locations", items = flat } } }
    end

    if type(raw) == "table" and raw[1] then
        for _,t in ipairs(raw) do
            if type(t) == "table" then
                local name = t.name or t.Name or t.label or t.Label
                local x = t.x or (t.coords and t.coords.x)
                local y = t.y or (t.coords and t.coords.y)
                local z = t.z or (t.coords and t.coords.z)
                local h = t.h or t.heading or t.w or (t.coords and (t.coords.w or t.coords.h))
                if x and y and z then
                    flat[#flat+1] = { name = tostring(name or "Location"), value = tostring(name or "Location"), loc = { x = tonumber(x), y = tonumber(y), z = tonumber(z), h = tonumber(h) } }
                end
            end
        end
    end
    return { flat = flat }
end

CreateThread(function()
    Wait(500)
    loadLists()
end)

local RESOURCE = GetCurrentResourceName()

-- =========================
-- Ban storage (optional)
-- =========================
local bans = {}

local function loadBans()
    if not (Config.Moderation and Config.Moderation.EnableBans) then return end
    local file = Config.Moderation.BanStorageFile or "bans.json"
    local raw = LoadResourceFile(RESOURCE, file)
    if raw and raw ~= "" then
        local ok, data = pcall(json.decode, raw)
        if ok and type(data) == "table" then
            bans = data
        end
    end
end

local function saveBans()
    if not (Config.Moderation and Config.Moderation.EnableBans) then return end
    local file = Config.Moderation.BanStorageFile or "bans.json"
    SaveResourceFile(RESOURCE, file, json.encode(bans, { indent = true }), -1)
end

local function getLicense(src)
    for _, id in ipairs(GetPlayerIdentifiers(src)) do
        if id:find("license:") == 1 then return id end
    end
    return nil
end

local function isBanned(license)
    if not license then return false end
    local b = bans[license]
    if not b then return false end
    if b.expires and os.time() > b.expires then
        bans[license] = nil
        saveBans()
        return false
    end
    return true, b
end

AddEventHandler("playerConnecting", function(name, setKickReason, deferrals)
    if not (Config.Moderation and Config.Moderation.EnableBans) then return end

    local ok = pcall(function()
        deferrals.defer()
        Wait(0)

        local src = source
        local lic = nil

        -- identifiers may not be immediately available; try briefly but never hang the join
        for _=1, 30 do
            lic = getLicense(src)
            if lic then break end
            Wait(50)
        end

        local banned, info = isBanned(lic)
        if banned then
            local msg = ("You are banned.\nReason: %s"):format(info.reason or "No reason provided")
            if info.expires then
                msg = msg .. ("\nExpires: %s"):format(os.date("%c", info.expires))
            else
                msg = msg .. "\nExpires: Never"
            end
            deferrals.done(msg)
            CancelEvent()
            return
        end

        deferrals.done()
    end)

    -- if anything errors during checks, allow the player in (never hard-stuck on "Deferring connection")
    if not ok then
        pcall(function() deferrals.done() end)
    end
end)

-- =========================
-- vMenu ACE helpers
-- =========================
local function hasAnyAce(src, list)
    if not list or type(list) ~= 'table' then return false end
    for _, ace in ipairs(list) do
        if IsPlayerAceAllowed(src, ace) then return true end
    end
    return false
end

local function hasAce(src, ace)
    return ace and IsPlayerAceAllowed(src, ace) or false
end

local function ace(src, node)
    return node and IsPlayerAceAllowed(src, node) or false
end

local function tpNode(suffix)
    local prefix = (Config.Permissions and Config.Permissions.Prefix) or "twopoint.adminmenu"
    return ("%s.%s"):format(prefix, suffix)
end

local function buildPerms(src)
    local p = {}
    local mode = (Config.Permissions and Config.Permissions.Mode) or "twopoint"
    mode = tostring(mode):lower()

    if mode == "vmenu" then
        -- =========================
        -- Legacy vMenu ACE mapping
        -- =========================
        p.openMenu = ace(src, "vMenu.MiscSettings.Menu") or ace(src, "vMenu.Everything")

        p.heal = ace(src, "vMenu.PlayerOptions.MaxHealth") or ace(src, "vMenu.PlayerOptions.All") or ace(src, "vMenu.Everything")
        p.armor = ace(src, "vMenu.PlayerOptions.MaxArmor") or ace(src, "vMenu.PlayerOptions.All") or ace(src, "vMenu.Everything")
        p.reviveSelf = p.heal
        p.god = ace(src, "vMenu.PlayerOptions.God") or ace(src, "vMenu.PlayerOptions.All") or ace(src, "vMenu.Everything")
        p.invisible = ace(src, "vMenu.PlayerOptions.Invisible") or ace(src, "vMenu.PlayerOptions.All") or ace(src, "vMenu.Everything")
        p.noragdoll = ace(src, "vMenu.PlayerOptions.NoRagdoll") or ace(src, "vMenu.PlayerOptions.All") or ace(src, "vMenu.Everything")
        p.superjump = ace(src, "vMenu.PlayerOptions.Superjump") or ace(src, "vMenu.PlayerOptions.All") or ace(src, "vMenu.Everything")

        p.noclip = ace(src, "vMenu.NoClip") or ace(src, "vMenu.MiscSettings.NoClip") or ace(src, "vMenu.Everything")

        p.tpToWp = ace(src, "vMenu.MiscSettings.TeleportToWp") or ace(src, "vMenu.MiscSettings.All") or ace(src, "vMenu.Everything")
        p.saveLoc = ace(src, "vMenu.MiscSettings.TeleportLocations") or ace(src, "vMenu.MiscSettings.All") or ace(src, "vMenu.Everything")
        p.goLoc = p.saveLoc
        p.clearArea = ace(src, "vMenu.MiscSettings.ClearArea") or ace(src, "vMenu.MiscSettings.All") or ace(src, "vMenu.Everything")

        p.spawnVehicle = ace(src, "vMenu.VehicleSpawner.SpawnByName") or ace(src, "vMenu.VehicleSpawner.All") or ace(src, "vMenu.Everything")
        p.repairVehicle = ace(src, "vMenu.VehicleOptions.Repair") or ace(src, "vMenu.VehicleOptions.All") or ace(src, "vMenu.Everything")
        p.flipVehicle = ace(src, "vMenu.VehicleOptions.Flip") or ace(src, "vMenu.VehicleOptions.All") or ace(src, "vMenu.Everything")
        p.deleteVehicle = ace(src, "vMenu.VehicleOptions.Delete") or ace(src, "vMenu.VehicleOptions.All") or ace(src, "vMenu.Everything")
        p.setPlate = ace(src, "vMenu.VehicleOptions.Mod") or ace(src, "vMenu.VehicleOptions.All") or ace(src, "vMenu.Everything")

        local weaponAll = Config.Menu.Weapons and Config.Menu.Weapons.WeaponAllAce or "vMenu.WeaponOptions.All"
        p.giveWeapon = ace(src, weaponAll) or ace(src, "vMenu.Everything")
        p.refillAmmo = p.giveWeapon
        p.removeWeapons = p.giveWeapon

        p.spawnEntity = ace(src, "vMenu.MiscSettings.EntitySpawner") or ace(src, "vMenu.MiscSettings.All") or ace(src, "vMenu.Everything")
        p.deleteEntity = p.spawnEntity

        p.onlineMenu = ace(src, "vMenu.OnlinePlayers.Menu") or ace(src, "vMenu.OnlinePlayers.All") or ace(src, "vMenu.Everything")
        p.tpToPlayer = ace(src, "vMenu.OnlinePlayers.Teleport") or ace(src, "vMenu.OnlinePlayers.All") or ace(src, "vMenu.Everything")
        p.bringPlayer = ace(src, "vMenu.OnlinePlayers.Summon") or ace(src, "vMenu.OnlinePlayers.All") or ace(src, "vMenu.Everything")
        p.spectate = ace(src, "vMenu.OnlinePlayers.Spectate") or ace(src, "vMenu.OnlinePlayers.All") or ace(src, "vMenu.Everything")
        p.healPlayer = ace(src, "vMenu.OnlinePlayers.Heal") or ace(src, "vMenu.OnlinePlayers.All") or ace(src, "vMenu.Everything")
        p.revivePlayer = ace(src, "vMenu.OnlinePlayers.Revive") or ace(src, "vMenu.OnlinePlayers.All") or ace(src, "vMenu.Everything")
        p.kick = ace(src, "vMenu.OnlinePlayers.Kick") or ace(src, "vMenu.OnlinePlayers.All") or ace(src, "vMenu.Everything")
        p.ban = ace(src, "vMenu.OnlinePlayers.PermBan") or ace(src, "vMenu.OnlinePlayers.TempBan") or ace(src, "vMenu.OnlinePlayers.All") or ace(src, "vMenu.Everything")

        p.nightvision = ace(src, "vMenu.MiscSettings.NightVision") or ace(src, "vMenu.MiscSettings.All") or ace(src, "vMenu.Everything")
        p.thermal = ace(src, "vMenu.MiscSettings.ThermalVision") or ace(src, "vMenu.MiscSettings.All") or ace(src, "vMenu.Everything")
        p.overhead = ace(src, "vMenu.MiscSettings.OverheadNames") or ace(src, "vMenu.MiscSettings.All") or ace(src, "vMenu.Everything")
        p.playerblips = ace(src, "vMenu.MiscSettings.PlayerBlips") or ace(src, "vMenu.MiscSettings.All") or ace(src, "vMenu.Everything")

        return p
    end

    -- =========================
    -- TwoPoint ACE mapping
    -- =========================
-- =========================
    -- TwoPoint permissions.cfg mapping
    -- (vMenu-style nodes, but TwoPoint prefix)
    -- =========================
    local function anyTrue(...)
        for _,v in ipairs({...}) do
            if v then return true end
        end
        return false
    end

    -- Open
    local isAll = ace(src, tpNode("all"))
    p.openMenu = ace(src, tpNode("open")) or isAll
    -- Tabs (Menu visibility)
    local playerMenu     = isAll or anyTrue(ace(src, tpNode("PlayerOptions.Menu")), ace(src, tpNode("PlayerOptions.All")))
    local appearanceMenu = isAll or anyTrue(ace(src, tpNode("PlayerAppearance.Menu")), ace(src, tpNode("PlayerAppearance.All")))
    local weaponsMenu    = isAll or anyTrue(ace(src, tpNode("WeaponOptions.Menu")), ace(src, tpNode("WeaponLoadouts.Menu")), ace(src, tpNode("WeaponLoadouts.All")))
    local vehiclesMenu   = isAll or anyTrue(ace(src, tpNode("VehicleOptions.Menu")), ace(src, tpNode("PersonalVehicle.Menu")), ace(src, tpNode("VehicleSpawner.Menu")))


-- Vehicle categories (vMenu-style classes) driven by permissions.cfg
p.vehicleCats = {
    Compacts      = isAll or ace(src, tpNode("VehicleSpawner.Compacts"))      or ace(src, tpNode("VehicleSpawner.All")),
    Sedans        = isAll or ace(src, tpNode("VehicleSpawner.Sedans"))        or ace(src, tpNode("VehicleSpawner.All")),
    SUVs          = isAll or ace(src, tpNode("VehicleSpawner.SUVs"))          or ace(src, tpNode("VehicleSpawner.All")),
    Coupes        = isAll or ace(src, tpNode("VehicleSpawner.Coupes"))        or ace(src, tpNode("VehicleSpawner.All")),
    Muscle        = isAll or ace(src, tpNode("VehicleSpawner.Muscle"))        or ace(src, tpNode("VehicleSpawner.All")),
    SportsClassic = isAll or ace(src, tpNode("VehicleSpawner.SportsClassic")) or ace(src, tpNode("VehicleSpawner.All")),
    Sports        = isAll or ace(src, tpNode("VehicleSpawner.Sports"))        or ace(src, tpNode("VehicleSpawner.All")),
    Super         = isAll or ace(src, tpNode("VehicleSpawner.Super"))         or ace(src, tpNode("VehicleSpawner.All")),
    Motorcycles   = isAll or ace(src, tpNode("VehicleSpawner.Motorcycles"))   or ace(src, tpNode("VehicleSpawner.All")),
    OffRoad       = isAll or ace(src, tpNode("VehicleSpawner.OffRoad"))       or ace(src, tpNode("VehicleSpawner.All")),
    Industrial    = isAll or ace(src, tpNode("VehicleSpawner.Industrial"))    or ace(src, tpNode("VehicleSpawner.All")),
    Utility       = isAll or ace(src, tpNode("VehicleSpawner.Utility"))       or ace(src, tpNode("VehicleSpawner.All")),
    Vans          = isAll or ace(src, tpNode("VehicleSpawner.Vans"))          or ace(src, tpNode("VehicleSpawner.All")),
    Cycles        = isAll or ace(src, tpNode("VehicleSpawner.Cycles"))        or ace(src, tpNode("VehicleSpawner.All")),
    Boats         = isAll or ace(src, tpNode("VehicleSpawner.Boats"))         or ace(src, tpNode("VehicleSpawner.All")),
    Helicopters   = isAll or ace(src, tpNode("VehicleSpawner.Helicopters"))   or ace(src, tpNode("VehicleSpawner.All")),
    Planes        = isAll or ace(src, tpNode("VehicleSpawner.Planes"))        or ace(src, tpNode("VehicleSpawner.All")),
    Service       = isAll or ace(src, tpNode("VehicleSpawner.Service"))       or ace(src, tpNode("VehicleSpawner.All")),
    Emergency     = isAll or ace(src, tpNode("VehicleSpawner.Emergency"))     or ace(src, tpNode("VehicleSpawner.All")),
    Commercial    = isAll or ace(src, tpNode("VehicleSpawner.Commercial"))    or ace(src, tpNode("VehicleSpawner.All")),
    Trains        = isAll or ace(src, tpNode("VehicleSpawner.Trains"))        or ace(src, tpNode("VehicleSpawner.All")),
    OpenWheel     = isAll or ace(src, tpNode("VehicleSpawner.OpenWheel"))     or ace(src, tpNode("VehicleSpawner.All")),
}
    local teleportMenu   = isAll or anyTrue(ace(src, tpNode("MiscSettings.TeleportToWp")), ace(src, tpNode("MiscSettings.TeleportToCoord")))
    local onlineMenu     = isAll or anyTrue(ace(src, tpNode("OnlinePlayers.Menu")), ace(src, tpNode("OnlinePlayers.All")))
    local savedMenu      = isAll or anyTrue(ace(src, tpNode("SavedVehicles.Menu")), ace(src, tpNode("SavedVehicles.All")), ace(src, tpNode("WeaponLoadouts.Menu")))
    local miscMenu       = isAll or anyTrue(
        ace(src, tpNode("MiscSettings.ClearArea")),
        ace(src, tpNode("MiscSettings.EntitySpawner")),
        ace(src, tpNode("MiscSettings.DevTools")),
        ace(src, tpNode("MiscSettings.ShowCoordinates")),
        ace(src, tpNode("MiscSettings.ShowLocation")),
        ace(src, tpNode("MiscSettings.NightVision")),
        ace(src, tpNode("MiscSettings.ThermalVision")),
        ace(src, tpNode("MiscSettings.RestoreAppearance")),
        ace(src, tpNode("MiscSettings.RestoreWeapons"))
    )

    p.tab_player     = playerMenu
    p.tab_appearance = appearanceMenu
    p.tab_weapons    = weaponsMenu
    p.tab_vehicles   = vehiclesMenu
    p.tab_teleport   = teleportMenu
    p.tab_online     = onlineMenu
    p.tab_saved      = savedMenu
    p.tab_misc       = miscMenu

    -- Player actions (self)
    p.heal       = ace(src, tpNode("PlayerOptions.MaxHealth")) or ace(src, tpNode("PlayerOptions.All")) or isAll
    p.armor      = ace(src, tpNode("PlayerOptions.MaxArmor")) or ace(src, tpNode("PlayerOptions.All")) or isAll
    p.reviveSelf = p.heal
    p.god        = ace(src, tpNode("PlayerOptions.God")) or ace(src, tpNode("PlayerOptions.All")) or isAll
    p.invisible  = ace(src, tpNode("PlayerOptions.Invisible")) or ace(src, tpNode("PlayerOptions.All")) or isAll
    p.noragdoll  = ace(src, tpNode("PlayerOptions.NoRagdoll")) or ace(src, tpNode("PlayerOptions.All")) or isAll
    p.superjump  = ace(src, tpNode("PlayerOptions.Superjump")) or ace(src, tpNode("PlayerOptions.All")) or isAll

    -- NoClip
    p.noclip = ace(src, tpNode("NoClip")) or isAll

    -- Teleport
    p.tpToWp = ace(src, tpNode("MiscSettings.TeleportToWp")) or isAll
    p.saveLoc = ace(src, tpNode("MiscSettings.TeleportToCoord")) or ace(src, tpNode("MiscSettings.TeleportToWp")) or isAll
    p.goLoc   = p.saveLoc
    p.teleportList = teleportMenu

    -- Vehicle
    p.spawnVehicle = ace(src, tpNode("VehicleSpawner.Menu")) or ace(src, tpNode("VehicleSpawner.SpawnByName")) or isAll
    p.deleteVehicle = ace(src, tpNode("VehicleOptions.Delete")) or isAll
    p.setPlate = ace(src, tpNode("VehicleOptions.ChangePlate")) or isAll
    p.vehicleMods = ace(src, tpNode("VehicleOptions.Mod")) or ace(src, tpNode("VehicleOptions.Menu")) or isAll
    p.flipVehicle = ace(src, tpNode("VehicleOptions.Menu")) or isAll

    -- Weapons / Loadouts
    p.giveWeapon = ace(src, tpNode("WeaponOptions.Menu")) or ace(src, tpNode("WeaponLoadouts.Menu")) or ace(src, tpNode("WeaponLoadouts.All")) or isAll
    p.deleteGun  = ace(src, tpNode("MiscSettings.RestoreWeapons")) or ace(src, tpNode("WeaponOptions.Menu")) or isAll

    -- Appearance
    p.appearance = appearanceMenu

    -- Entities / misc
    p.spawnEntity  = ace(src, tpNode("MiscSettings.EntitySpawner")) or isAll
    p.deleteEntity = p.spawnEntity
    p.clearArea    = ace(src, tpNode("MiscSettings.ClearArea")) or isAll
    p.coords       = ace(src, tpNode("MiscSettings.ShowCoordinates")) or ace(src, tpNode("MiscSettings.ShowLocation")) or isAll
    p.nightvision  = ace(src, tpNode("MiscSettings.NightVision")) or isAll
    p.thermal      = ace(src, tpNode("MiscSettings.ThermalVision")) or isAll

    -- Online players
    p.onlineMenu = onlineMenu
    p.tpToPlayer = ace(src, tpNode("OnlinePlayers.Teleport")) or ace(src, tpNode("OnlinePlayers.All")) or isAll
    p.bringPlayer= ace(src, tpNode("OnlinePlayers.Summon")) or ace(src, tpNode("OnlinePlayers.All")) or isAll
    p.spectate   = ace(src, tpNode("OnlinePlayers.Spectate")) or ace(src, tpNode("OnlinePlayers.All")) or isAll
    p.kick       = ace(src, tpNode("OnlinePlayers.Kick")) or ace(src, tpNode("OnlinePlayers.All")) or isAll
    p.ban        = ace(src, tpNode("OnlinePlayers.PermBan")) or ace(src, tpNode("OnlinePlayers.TempBan")) or ace(src, tpNode("OnlinePlayers.All")) or isAll
    p.healPlayer = ace(src, tpNode("OnlinePlayers.All")) or isAll
    p.revivePlayer = ace(src, tpNode("OnlinePlayers.All")) or isAll

    -- Saved presets tab
    p.saved = savedMenu

    return p
end

local function getPlayersForMenu()
    local arr = {}
    for _, src in ipairs(GetPlayers()) do
        local id = tonumber(src)
        arr[#arr+1] = { id = id, name = GetPlayerName(src) or ("Player %s"):format(src) }
    end
    table.sort(arr, function(a,b) return a.id < b.id end)
    return arr
end



local function buildStatePayload(src)
    local L = ListsNorm or { vehicles={flat={}}, weapons={flat={}}, peds={flat={}}, teleports={flat={}} }
    local Saved = (getSaved or _G.getSaved)(src)
    local perms = buildPerms(src)
    return {
        perms = perms,
        saved = {
            vehicles = Saved.vehicles,
            loadouts = Saved.loadouts,
            locations = Saved.locations,
            outfits = Saved.outfits,
            peds = Saved.peds,
        },
        lists = {
            vehicles = L.vehicles,
            weapons = L.weapons,
            peds = L.peds,
            teleports = L.teleports,
        }
    }
end

-- ==========================================================
-- Client state (lists + saved)
-- ==========================================================
RegisterNetEvent('tpam:server:getState', function()
    local src = source
    local payload = buildStatePayload(src)
    TriggerClientEvent('tpam:client:state', src, payload)
end)

RegisterNetEvent('tpam:server:requestMenu', function()
    local src = source
    local perms = buildPerms(src)
    if not perms.openMenu then
        TriggerClientEvent('tpam:client:toast', src, "No permission.")
        return
    end
    local payload = { perms = perms, players = getPlayersForMenu() }
    TriggerClientEvent('tpam:client:openMenu', src, payload)
end)

-- Quick commands
RegisterCommand("heal", function(src)
    if src == 0 then return end
    local perms = buildPerms(src)
    if not perms.heal then
        TriggerClientEvent('tpam:client:toast', src, "No permission.")
        return
    end
    TriggerClientEvent('tpam:client:doAction', src, 'heal', { armor = perms.armor })
end, false)

RegisterCommand("revive", function(src)
    if src == 0 then return end
    local perms = buildPerms(src)
    if not perms.reviveSelf then
        TriggerClientEvent('tpam:client:toast', src, "No permission.")
        return
    end
    TriggerClientEvent('tpam:client:doRevive', src, 'ground', 0)
end, false)

-- =========================
-- Menu actions
-- =========================
RegisterNetEvent('tpam:server:action', function(data)
    local src = source
    local perms = buildPerms(src)
    if not perms.openMenu then return end
    if type(data) ~= 'table' then return end

    local action = tostring(data.action or '')

    if action == 'importVMenu' or action == 'reloadLists' then
        -- Reload internal lists from disk (addons/locations/extras) and rescan if enabled.
        -- Restricted to DevTools (or Admin all) to prevent spam.
        local canAll = ace(src, tpNode("all"))
        local canDev = ace(src, tpNode("MiscSettings.DevTools"))
        if not (canAll or canDev) then
            TriggerClientEvent('tpam:client:toast', src, "No permission.")
            return
        end
        loadLists()
        local payload = buildStatePayload(src)
        TriggerClientEvent('tpam:client:state', src, payload)
        TriggerClientEvent('tpam:client:toast', src, "Lists reloaded.")
        return
    end


    -- local (self)
    local function doSelf(act, payload)
        TriggerClientEvent('tpam:client:doAction', src, act, payload or {})
    end

    if action == 'refreshPlayers' then
        if not perms.onlineMenu then return end
        TriggerClientEvent('tpam:client:updatePlayers', src, getPlayersForMenu())
        return
    end

    if action == 'heal' then if perms.heal then doSelf('heal', { armor = perms.armor }) end return end
    if action == 'armor' then if perms.armor then doSelf('armor', {}) end return end
    if action == 'reviveSelf' then if perms.reviveSelf then doSelf('reviveSelf', {}) end return end
    if action == 'god' then if perms.god then doSelf('god', {}) end return end
    if action == 'invisible' then if perms.invisible then doSelf('invisible', {}) end return end
    if action == 'noragdoll' then if perms.noragdoll then doSelf('noragdoll', {}) end return end
    if action == 'superjump' then if perms.superjump then doSelf('superjump', {}) end return end

    if action == 'noclip' then if perms.noclip then doSelf('noclip', {}) end return end

    if action == 'tpToWp' then if perms.tpToWp then doSelf('tpToWp', {}) end return end
    if action == 'saveLoc' then if perms.saveLoc then doSelf('saveLoc', { name = tostring(data.name or '') }) end return end
    if action == 'goLoc' then if perms.goLoc then doSelf('goLoc', { name = tostring(data.name or '') }) end return end
    if action == 'clearArea' then if perms.clearArea then doSelf('clearArea', { radius = Config.Menu.ClearAreaRadius }) end return end

    if action == 'spawnVehicle' then if perms.spawnVehicle then doSelf('spawnVehicle', { model = tostring(data.model or '') }) end return end
    if action == 'repairVehicle' then if perms.repairVehicle then doSelf('repairVehicle', {}) end return end
    if action == 'flipVehicle' then if perms.flipVehicle then doSelf('flipVehicle', {}) end return end
    if action == 'deleteVehicle' then if perms.deleteVehicle then doSelf('deleteVehicle', {}) end return end
    if action == 'setPlate' then if perms.setPlate then doSelf('setPlate', { plate = tostring(data.plate or '') }) end return end

    if action == 'giveWeapon' then if perms.giveWeapon then doSelf('giveWeapon', { weapon = tostring(data.weapon or '') }) end return end
    if action == 'refillAmmo' then if perms.refillAmmo then doSelf('refillAmmo', {}) end return end
    if action == 'removeWeapons' then if perms.removeWeapons then doSelf('removeWeapons', {}) end return end

    if action == 'spawnObject' then if perms.spawnEntity then doSelf('spawnObject', { model = tostring(data.model or '') }) end return end
    if action == 'deleteAimed' then if perms.deleteEntity then doSelf('deleteAimed', {}) end return end

    if action == 'nightvision' then if perms.nightvision then doSelf('nightvision', {}) end return end
    if action == 'thermal' then if perms.thermal then doSelf('thermal', {}) end return end
    if action == 'overhead' then if perms.overhead then doSelf('overhead', {}) end return end
    if action == 'playerblips' then if perms.playerblips then doSelf('playerblips', {}) end return end

    -- online players actions (targeted)
    local target = tonumber(data.target or 0) or 0
    local function validTarget(id)
        return id > 0 and GetPlayerName(tostring(id)) ~= nil
    end

    if action == 'tpToPlayer' then
        if not perms.tpToPlayer then return end
        if not validTarget(target) then return end
        -- tell src client to teleport to target (client will resolve)
        TriggerClientEvent('tpam:client:doAction', src, 'tpToPlayer', { target = target })
        return
    end

    if action == 'bringPlayer' then
        if not perms.bringPlayer then return end
        if not validTarget(target) then return end
        local coords = GetEntityCoords(GetPlayerPed(src))
        TriggerClientEvent('tpam:client:doAction', target, 'bringMe', { x = coords.x, y = coords.y, z = coords.z })
        return
    end

    if action == 'spectate' then
        if not perms.spectate then return end
        if not validTarget(target) then return end
        TriggerClientEvent('tpam:client:doAction', src, 'spectate', { target = target })
        return
    end

    if action == 'healPlayer' then
        if not perms.healPlayer then return end
        if not validTarget(target) then return end
        TriggerClientEvent('tpam:client:doAction', target, 'heal', { armor = true })
        return
    end

    if action == 'revivePlayer' then
        if not perms.revivePlayer then return end
        if not validTarget(target) then return end
        TriggerClientEvent('tpam:client:doRevive', target, 'ground', 0)
        return
    end

    if action == 'kick' then
        if not perms.kick then return end
        if not validTarget(target) then return end
        local reason = tostring(data.reason or "Kicked by staff")
        DropPlayer(tostring(target), reason)
        return
    end

    if action == 'tempban' or action == 'permban' then
        if not (Config.Moderation and Config.Moderation.EnableBans) then return end
        if not perms.ban then return end
        if not validTarget(target) then return end

        local lic = getLicense(target)
        if not lic then
            DropPlayer(tostring(target), "Banned by staff")
            return
        end

        local reason = tostring(data.reason or "Banned by staff")
        local expires = nil
        if action == 'tempban' then
            local mins = tonumber(data.minutes or 0) or 0
            if mins <= 0 then mins = tonumber(Config.Moderation.DefaultTempBanMinutes or 60) or 60 end
            expires = os.time() + (mins * 60)
        end

        bans[lic] = {
            reason = reason,
            by = GetPlayerName(src) or ("staff:%s"):format(src),
            created = os.time(),
            expires = expires
        }
        saveBans()
        DropPlayer(tostring(target), reason)
        return
    end
end)

-- =========================
-- Death manager (revive cooldown)
-- =========================
local cooldown = {}
local function now() return os.time() end
local function canRevive(src)
    local t = cooldown[src] or 0
    return now() >= t
end
local function setCooldown(src)
    cooldown[src] = now() + (Config.Death.ReviveCooldownSeconds or 0)
end

RegisterNetEvent('tpam:server:revive', function(mode, hospitalIndex)
    local src = source
    if not canRevive(src) then return end
    setCooldown(src)

    if mode ~= 'ground' and mode ~= 'hospital' then mode = 'ground' end

    if mode == 'hospital' then
        hospitalIndex = tonumber(hospitalIndex or 0) or 0
        if hospitalIndex < 1 or hospitalIndex > #Config.Death.Hospitals then
            hospitalIndex = 1
        end
    end

    TriggerClientEvent('tpam:client:doRevive', src, mode, hospitalIndex)
end)

AddEventHandler('playerDropped', function()
    cooldown[source] = nil
end)

CreateThread(function()
    loadBans()
end)


-- ==========================================================
-- Saved items management (server validates perms, client gathers props)
-- ==========================================================
RegisterNetEvent('tpam:server:saved:vehicle', function(action, data)
    local src = source
    local perms = buildPerms(src)
    if not (perms.spawnVehicle or perms.deleteVehicle or perms.repairVehicle) then
        TriggerClientEvent('tpam:client:toast', src, "No permission.")
        return
    end
    data = data or {}

    -- Extra vMenu-parity actions
    if action == 'setPed' then if perms.setPed then doSelf('setPed', { model = data.model }) end return end
    if action == 'setComponent' then if perms.appearance then doSelf('setComponent', { cid = data.cid, drawable = data.drawable, tex = data.tex }) end return end
    if action == 'setProp' then if perms.appearance then doSelf('setProp', { pid = data.pid, drawable = data.drawable, tex = data.tex }) end return end

    if action == 'maxUpgrades' then if perms.vehicleMods then doSelf('maxUpgrades', {}) end return end
    if action == 'setColors' then if perms.vehicleMods then doSelf('setColors', { p = data.p, s = data.s }) end return end
    if action == 'setLivery' then if perms.vehicleMods then doSelf('setLivery', { livery = data.livery }) end return end
    if action == 'toggleExtra' then if perms.vehicleMods then doSelf('toggleExtra', { extra = data.extra }) end return end

    if action == 'toggleEngine' then if perms.personalVehicle then doSelf('toggleEngine', {}) end return end
    if action == 'toggleDoors' then if perms.personalVehicle then doSelf('toggleDoors', {}) end return end
    if action == 'toggleHood' then if perms.personalVehicle then doSelf('toggleHood', {}) end return end
    if action == 'toggleTrunk' then if perms.personalVehicle then doSelf('toggleTrunk', {}) end return end
    if action == 'toggleWindows' then if perms.personalVehicle then doSelf('toggleWindows', {}) end return end

    if action == 'teleportTo' then
        if not perms.teleportList then return end
        local loc = resolveTeleport(data.name)
        if not loc then TriggerClientEvent('tpam:client:toast', src, "Location not found.") return end
        doSelf('teleportTo', { loc = loc })
        return
    end

    if action == 'copyCoords' then if perms.coords then doSelf('copyCoords', {}) end return end
    if action == 'toggleDeleteGun' then if perms.deleteGun then doSelf('toggleDeleteGun', {}) end return end
    if action == 'refreshState' then
        TriggerClientEvent('tpam:client:state', src, {
            perms = perms,
            saved = { vehicles = Saved.vehicles, loadouts = Saved.loadouts, locations = Saved.locations, outfits = Saved.outfits, peds = Saved.peds },
            lists = { vehicles = ListsNorm.vehicles, weapons = ListsNorm.weapons, peds = ListsNorm.peds, teleports = ListsNorm.teleports }
        })
        return
    end

    if action == "save" then
        if not data.name or data.name == "" or not data.props then
            TriggerClientEvent('tpam:client:toast', src, "Missing name/vehicle.")
            return
        end
        -- upsert by name
        local name = tostring(data.name)
        local found = false
        for i,v in ipairs(Saved.vehicles) do
            if v.name == name then
                Saved.vehicles[i] = { name = name, props = data.props, updated = os.time() }
                found = true
                break
            end
        end
        if not found then
            table.insert(Saved.vehicles, { name = name, props = data.props, created = os.time() })
        end
        persistSaved()
        TriggerClientEvent('tpam:client:toast', src, ("Saved vehicle: %s"):format(name))
        TriggerClientEvent('tpam:client:state', src, { saved = { vehicles = Saved.vehicles } })
    elseif action == "delete" then
        local name = tostring(data.name or "")
        for i=#Saved.vehicles,1,-1 do
            if Saved.vehicles[i].name == name then
                table.remove(Saved.vehicles, i)
            end
        end
        persistSaved()
        TriggerClientEvent('tpam:client:toast', src, ("Deleted vehicle: %s"):format(name))
        TriggerClientEvent('tpam:client:state', src, { saved = { vehicles = Saved.vehicles } })
    elseif action == "list" then
        TriggerClientEvent('tpam:client:state', src, { saved = { vehicles = Saved.vehicles } })
    end
end)

RegisterNetEvent('tpam:server:saved:loadout', function(action, data)
    local src = source
    local perms = buildPerms(src)
    if not perms.giveWeapon then
        TriggerClientEvent('tpam:client:toast', src, "No permission.")
        return
    end
    data = data or {}
    if action == "save" then
        if not data.name or data.name == "" or not data.weapons then
            TriggerClientEvent('tpam:client:toast', src, "Missing name/loadout.")
            return
        end
        local name = tostring(data.name)
        local found = false
        for i,v in ipairs(Saved.loadouts) do
            if v.name == name then
                Saved.loadouts[i] = { name = name, weapons = data.weapons, updated = os.time() }
                found = true
                break
            end
        end
        if not found then
            table.insert(Saved.loadouts, { name = name, weapons = data.weapons, created = os.time() })
        end
        persistSaved()
        TriggerClientEvent('tpam:client:toast', src, ("Saved loadout: %s"):format(name))
        TriggerClientEvent('tpam:client:state', src, { saved = { loadouts = Saved.loadouts } })
    elseif action == "delete" then
        local name = tostring(data.name or "")
        for i=#Saved.loadouts,1,-1 do
            if Saved.loadouts[i].name == name then
                table.remove(Saved.loadouts, i)
            end
        end
        persistSaved()
        TriggerClientEvent('tpam:client:toast', src, ("Deleted loadout: %s"):format(name))
        TriggerClientEvent('tpam:client:state', src, { saved = { loadouts = Saved.loadouts } })
    elseif action == "list" then
        TriggerClientEvent('tpam:client:state', src, { saved = { loadouts = Saved.loadouts } })
    end
end)

RegisterNetEvent('tpam:server:saved:location', function(action, data)
    local src = source
    local perms = buildPerms(src)
    if not (perms.saveLoc or perms.tpToWp) then
        TriggerClientEvent('tpam:client:toast', src, "No permission.")
        return
    end
    data = data or {}
    if action == "save" then
        if not data.name or data.name == "" or not data.loc then
            TriggerClientEvent('tpam:client:toast', src, "Missing name/location.")
            return
        end
        local name = tostring(data.name)
        local found = false
        for i,v in ipairs(Saved.locations) do
            if v.name == name then
                Saved.locations[i] = { name = name, loc = data.loc, updated = os.time() }
                found = true
                break
            end
        end
        if not found then
            table.insert(Saved.locations, { name = name, loc = data.loc, created = os.time() })
        end
        persistSaved()
        TriggerClientEvent('tpam:client:toast', src, ("Saved location: %s"):format(name))
        TriggerClientEvent('tpam:client:state', src, { saved = { locations = Saved.locations } })
    elseif action == "delete" then
        local name = tostring(data.name or "")
        for i=#Saved.locations,1,-1 do
            if Saved.locations[i].name == name then
                table.remove(Saved.locations, i)
            end
        end
        persistSaved()
        TriggerClientEvent('tpam:client:toast', src, ("Deleted location: %s"):format(name))
        TriggerClientEvent('tpam:client:state', src, { saved = { locations = Saved.locations } })
    elseif action == "list" then
        TriggerClientEvent('tpam:client:state', src, { saved = { locations = Saved.locations } })
    end
end)



RegisterNetEvent('tpam:server:saved:outfit', function(action, data)
    local src = source
    local perms = buildPerms(src)
    if not perms.openMenu then return end
    if not (perms.outfits or perms.saved) then
        TriggerClientEvent('tpam:client:toast', src, "No permission.")
        return
    end
    data = data or {}
    action = tostring(action or "")
    if action == "save" then
        local name = tostring(data.name or "")
        if name == "" or type(data.outfit) ~= "table" then
            TriggerClientEvent('tpam:client:toast', src, "Missing name/outfit.")
            return
        end
        local found = false
        for i,v in ipairs(Saved.outfits) do
            if v.name == name then
                Saved.outfits[i] = { name = name, outfit = data.outfit, updated = os.time() }
                found = true
                break
            end
        end
        if not found then
            table.insert(Saved.outfits, { name = name, outfit = data.outfit, created = os.time() })
        end
        persistSaved()
        TriggerClientEvent('tpam:client:toast', src, ("Saved outfit: %s"):format(name))
        TriggerClientEvent('tpam:client:state', src, { saved = { outfits = Saved.outfits } })
        return
    end
    if action == "delete" then
        local name = tostring(data.name or "")
        for i=#Saved.outfits,1,-1 do
            if Saved.outfits[i].name == name then
                table.remove(Saved.outfits, i)
            end
        end
        persistSaved()
        TriggerClientEvent('tpam:client:toast', src, ("Deleted outfit: %s"):format(name))
        TriggerClientEvent('tpam:client:state', src, { saved = { outfits = Saved.outfits } })
        return
    end
end)


local function resolveTeleport(name)
    name = tostring(name or "")
    for _,t in ipairs(ListsNorm.teleports.flat or {}) do
        if t.value == name or t.name == name then
            return t.loc
        end
    end
    for _,t in ipairs(Lists.teleports or {}) do
        if t.name == name and t.x and t.y and t.z then
            return { x = t.x, y = t.y, z = t.z, h = t.h or t.heading }
        end
    end
    return nil
end
