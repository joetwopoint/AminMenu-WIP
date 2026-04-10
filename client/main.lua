-- ============================================================
-- TwoPoint AdminMenu - Clean Client Core (no vMenu dependency)
-- Menu UI (NUI) + action executor
-- ============================================================

local RESOURCE = GetCurrentResourceName()

local State = {
  saved = { vehicles = {}, loadouts = {}, locations = {}, outfits = {} },
  open = false,
  perms = {},
  players = {},
  config = {},
  blipsEnabled = false,
  deleteGunEnabled = false,
  god = false,
  invisible = false,
  noragdoll = false,
  superjump = false,
  overhead = false,
  nightvision = false,
  thermal = false,
  spectating = false,
  spectateTarget = nil,
}

-- ----------------------------
-- helpers
-- ----------------------------
local function nui(msg)
  SendNUIMessage(msg)
end

local function toast(msg)
  nui({ action = "toast", text = tostring(msg or "OK") })
end

local function setMenuOpen(open)
  State.open = open and true or false
  SetNuiFocus(State.open, State.open)
  SetNuiFocusKeepInput(false)

  if State.open then
    nui({ action = "openMenu", perms = State.perms or {}, players = State.players or {}, config = State.config or {}, header = { server = GetConvar("sv_hostname", "FiveM Server"), player = GetPlayerName(PlayerId()) } })
  else
    nui({ action = "closeMenu" })
  end
end



-- ============================================================
-- Vehicle list builder (default GTA + addons), merged into vMenu-style categories
-- ============================================================
local VEH_CLASS_NAMES = {
  [0]="Compacts",[1]="Sedans",[2]="SUVs",[3]="Coupes",[4]="Muscle",[5]="SportsClassic",[6]="Sports",[7]="Super",
  [8]="Motorcycles",[9]="OffRoad",[10]="Industrial",[11]="Utility",[12]="Vans",[13]="Cycles",[14]="Boats",
  [15]="Helicopters",[16]="Planes",[17]="Service",[18]="Emergency",[19]="Commercial",[20]="Trains",[21]="OpenWheel",
}

local function _normModelName(s)
  if not s then return nil end
  s = tostring(s)
  s = s:gsub("^%s+",""):gsub("%s+$","")
  if s == "" then return nil end
  return s:lower()
end

local function buildVehicleListsMerged()
  local seen = {}
  local flat = {}
  local cats = {}

  local function canVehicleCat(cat)
    local vc = State.perms and State.perms.vehicleCats
    if not vc then return true end
    if vc[cat] == nil then return true end
    return vc[cat] == true
  end

  local function push(model, cat)
    model = _normModelName(model)
    if not model or seen[model] then return end
    seen[model] = true
    if not cat or cat == "" then cat = "Other" end
    if not canVehicleCat(cat) then return end
    flat[#flat+1] = { name = model, model = model, category = cat }
  end

  -- 1) From native enumeration (default + addons)
  local ok, models = pcall(function()
    if type(GetAllVehicleModels) == "function" then
      return GetAllVehicleModels()
    end
    return nil
  end)

  if ok and type(models) == "table" then
    for _,m in ipairs(models) do
      local name = _normModelName(m)
      if name then
        local hash = joaat(name)
        local class = GetVehicleClassFromName(hash)
        local cat = VEH_CLASS_NAMES[class] or "Other"
        push(name, cat)
      end
    end
  end

  -- 2) Merge anything from server list (internal/addons.json/scan)
  if State.lists and State.lists.vehicles and State.lists.vehicles.flat then
    for _,it in ipairs(State.lists.vehicles.flat) do
      local name = _normModelName(it.model or it.name or it)
      if name then
        local hash = joaat(name)
        local class = GetVehicleClassFromName(hash)
        local cat = VEH_CLASS_NAMES[class] or (it.category or "Other")
        push(name, cat)
      end
    end
  end

  -- build categories array
  local by = {}
  for _,it in ipairs(flat) do
    by[it.category] = by[it.category] or {}
    by[it.category][#by[it.category]+1] = it
  end
  local order = { "Compacts","Sedans","SUVs","Coupes","Muscle","SportsClassic","Sports","Super","Motorcycles","OffRoad","Industrial","Utility","Vans","Cycles","Boats","Helicopters","Planes","Service","Emergency","Commercial","Trains","OpenWheel","Other" }
  for _,cat in ipairs(order) do
    if by[cat] and #by[cat] > 0 then
      table.sort(by[cat], function(a,b) return a.name < b.name end)
      cats[#cats+1] = { name = cat, key = cat, items = by[cat] }
    end
  end
  table.sort(flat, function(a,b) return a.name < b.name end)
  return { flat = flat, categories = cats }
end

local function pushVehicleListsToNui()
  -- Keep other lists from server, but override vehicles with merged full list
  local mergedVehicles = buildVehicleListsMerged()
  nui({ action = "state", state = { lists = { vehicles = mergedVehicles } } })
end
local function ensureModel(model)
  if type(model) == "string" then model = joaat(model) end
  if not IsModelInCdimage(model) then return false end
  RequestModel(model)
  local timeout = GetGameTimer() + 5000
  while not HasModelLoaded(model) and GetGameTimer() < timeout do Wait(0) end
  return HasModelLoaded(model)
end

local function getCamRaycast(dist)
  local camPos = GetGameplayCamCoord()
  local rot = GetGameplayCamRot(2)
  local radZ = math.rad(rot.z)
  local radX = math.rad(rot.x)
  local dir = vector3(-math.sin(radZ) * math.cos(radX), math.cos(radZ) * math.cos(radX), math.sin(radX))
  local dest = camPos + (dir * (dist or 8.0))
  local ray = StartShapeTestRay(camPos.x, camPos.y, camPos.z, dest.x, dest.y, dest.z, -1, PlayerPedId(), 0)
  local _, hit, endCoords, _, entityHit = GetShapeTestResult(ray)
  return hit == 1, endCoords, entityHit
end

local function getNearbyPlayerFromServerId(serverId)
  local pid = GetPlayerFromServerId(serverId)
  if pid == -1 then return nil end
  return pid
end

local function setEntityAlphaLocal(entity, alpha)
  SetEntityAlpha(entity, alpha, false)
  SetEntityVisible(entity, alpha >= 200, false)
end

-- ----------------------------
-- vehicle props (minimal but useful)
-- ----------------------------
local function getVehicleProps(vehicle)
  if not DoesEntityExist(vehicle) then return nil end
  local props = {}

  props.model = GetEntityModel(vehicle)
  props.plate = GetVehicleNumberPlateText(vehicle)
  props.plateIndex = GetVehicleNumberPlateTextIndex(vehicle)

  local c1, c2 = GetVehicleColours(vehicle)
  local p1, p2 = GetVehicleExtraColours(vehicle)
  props.color1, props.color2 = c1, c2
  props.pearlescentColor, props.wheelColor = p1, p2

  props.wheels = GetVehicleWheelType(vehicle)
  props.windowTint = GetVehicleWindowTint(vehicle)
  props.livery = GetVehicleLivery(vehicle)

  props.mods = {}
  SetVehicleModKit(vehicle, 0)
  for i = 0, 49 do
    props.mods[i] = GetVehicleMod(vehicle, i)
  end
  props.turbo = IsToggleModOn(vehicle, 18)
  props.xenon = IsToggleModOn(vehicle, 22)

  props.extras = {}
  for i = 0, 20 do
    if DoesExtraExist(vehicle, i) then
      props.extras[tostring(i)] = IsVehicleExtraTurnedOn(vehicle, i)
    end
  end

  return props
end

local function applyVehicleProps(vehicle, props)
  if not DoesEntityExist(vehicle) or type(props) ~= "table" then return end
  SetVehicleModKit(vehicle, 0)

  if props.plate then SetVehicleNumberPlateText(vehicle, props.plate) end
  if props.plateIndex then SetVehicleNumberPlateTextIndex(vehicle, props.plateIndex) end

  if props.color1 and props.color2 then SetVehicleColours(vehicle, props.color1, props.color2) end
  if props.pearlescentColor and props.wheelColor then SetVehicleExtraColours(vehicle, props.pearlescentColor, props.wheelColor) end
  if props.wheels then SetVehicleWheelType(vehicle, props.wheels) end
  if props.windowTint then SetVehicleWindowTint(vehicle, props.windowTint) end
  if props.livery then SetVehicleLivery(vehicle, props.livery) end

  if type(props.mods) == "table" then
    for i, mod in pairs(props.mods) do
      local idx = tonumber(i)
      if idx then
        SetVehicleMod(vehicle, idx, tonumber(mod) or -1, false)
      end
    end
  end
  if props.turbo ~= nil then ToggleVehicleMod(vehicle, 18, props.turbo and true or false) end
  if props.xenon ~= nil then ToggleVehicleMod(vehicle, 22, props.xenon and true or false) end

  if type(props.extras) == "table" then
    for k, v in pairs(props.extras) do
      local extra = tonumber(k)
      if extra and DoesExtraExist(vehicle, extra) then
        SetVehicleExtra(vehicle, extra, (v and 0 or 1))
      end
    end
  end
end

-- ----------------------------
-- toggles applied each tick
-- ----------------------------
CreateThread(function()
  while true do
    Wait(0)
    local ped = PlayerPedId()

    if State.god then
      SetEntityInvincible(ped, true)
      SetPlayerInvincible(PlayerId(), true)
      SetPedCanRagdoll(ped, false)
    else
      SetEntityInvincible(ped, false)
      SetPlayerInvincible(PlayerId(), false)
    end

    if State.invisible then
      setEntityAlphaLocal(ped, 0)
    else
      ResetEntityAlpha(ped)
      SetEntityVisible(ped, true, false)
    end

    if State.noragdoll then
      SetPedCanRagdoll(ped, false)
    else
      SetPedCanRagdoll(ped, true)
    end

    if State.superjump then
      SetSuperJumpThisFrame(PlayerId())
    end

    if State.overhead then
      -- light overhead marker
      local coords = GetEntityCoords(ped)
      DrawMarker(2, coords.x, coords.y, coords.z + 1.15, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.25, 0.25, 0.25, 202, 162, 74, 200, false, false, 2, false, nil, nil, false)
    end

    if State.nightvision then
      SetNightvision(true)
    else
      SetNightvision(false)
    end

    if State.thermal then
      SetSeethrough(true)
    else
      SetSeethrough(false)
    end

    if State.deleteGunEnabled then
      -- mouse left to delete aimed entity
      if IsControlJustPressed(0, 24) then
        local hit, _, ent = getCamRaycast(30.0)
        if hit and ent and ent ~= 0 and DoesEntityExist(ent) then
          if IsEntityAPed(ent) and IsPedAPlayer(ent) then
            toast("Can't delete players.")
          else
            NetworkRequestControlOfEntity(ent)
            local t = GetGameTimer() + 1000
            while not NetworkHasControlOfEntity(ent) and GetGameTimer() < t do Wait(0) end
            SetEntityAsMissionEntity(ent, true, true)
            DeleteEntity(ent)
            toast("Deleted.")
          end
        end
      end
    end
  end
end)

-- ----------------------------
-- menu open/close + keybinds
-- ----------------------------
local function requestMenu()
  TriggerServerEvent("tpam:server:requestMenu")
end

RegisterCommand("tpam", function()
  if State.open then
    setMenuOpen(false)
  else
    requestMenu()
  end
end, false)

RegisterCommand("tpam_noclip", function()
  TriggerServerEvent("tpam:server:action", { action = "noclip" })
end, false)

RegisterKeyMapping("tpam", "TwoPoint Admin Menu", "keyboard", "F1")
RegisterKeyMapping("tpam_noclip", "TwoPoint NoClip", "keyboard", "F2")

-- ----------------------------
-- NUI callbacks
-- ----------------------------
RegisterNUICallback("tpam_closeMenu", function(_, cb)
  setMenuOpen(false)
  cb({ ok = true })
end)

RegisterNUICallback("tpam_action", function(data, cb)
  data = data or {}
  local action = tostring(data.action or "")

  -- client-side-only actions
  if action == "toggleBlips" then
    State.blipsEnabled = not State.blipsEnabled
    toast(State.blipsEnabled and "Blips: ON" or "Blips: OFF")
    cb({ ok = true })
    return
  end



-- ============================================================
-- Character creator (client-side, freemode)
-- ============================================================
if action == "creator_applyParents" then
  if not (State.perms and State.perms.appearance) then cb({ ok=false, err="no_permission" }); return end

  local gender = tostring(data.gender or "male"):lower()
  local model = (gender == "female") and "mp_f_freemode_01" or "mp_m_freemode_01"
  ensureModel(model)

  local ped = PlayerPedId()
  local mother = tonumber(data.mother or 0) or 0
  local father = tonumber(data.father or 0) or 0
  local shape = tonumber(data.shape or 0.5) or 0.5
  local skin  = tonumber(data.skin  or 0.5) or 0.5

  SetPedHeadBlendData(ped, mother, father, 0, mother, father, 0, shape, skin, 0.0, false)
  toast("Creator: genetics applied.")
  cb({ ok=true })
  return
end

if action == "creator_setFeature" then
  if not (State.perms and State.perms.appearance) then cb({ ok=false, err="no_permission" }); return end
  local ped = PlayerPedId()
  local id = tonumber(data.id or -1) or -1
  local v  = tonumber(data.value or 0.0) or 0.0
  if id >= 0 and id <= 19 then
    SetPedFaceFeature(ped, id, v)
    cb({ ok=true })
  else
    cb({ ok=false, err="bad_feature" })
  end
  return
end

if action == "creator_setHair" then
  if not (State.perms and State.perms.appearance) then cb({ ok=false, err="no_permission" }); return end
  local ped = PlayerPedId()
  local style = tonumber(data.style or 0) or 0
  local col = tonumber(data.col or 0) or 0
  local hi  = tonumber(data.hi  or 0) or 0
  SetPedComponentVariation(ped, 2, style, 0, 0)
  SetPedHairColor(ped, col, hi)
  toast("Creator: hair applied.")
  cb({ ok=true })
  return
end

if action == "creator_setEyes" then
  if not (State.perms and State.perms.appearance) then cb({ ok=false, err="no_permission" }); return end
  local ped = PlayerPedId()
  local eye = tonumber(data.eye or 0) or 0
  SetPedEyeColor(ped, eye)
  toast("Creator: eyes applied.")
  cb({ ok=true })
  return
end

  -- UI -> server action mapping (vMenu style)
  local map = {
    toggleGod = "god",
    toggleInvisible = "invisible",
    toggleNoRagdoll = "noragdoll",
    toggleSuperJump = "superjump",
    toggleOverhead = "overhead",
    toggleNightVision = "nightvision",
    toggleThermal = "thermal",
    ban = "ban", -- will be expanded below
  }

  local sendAction = map[action] or action

  -- Expand ban into tempban/permban based on minutes
  if action == "ban" then
    local mins = tonumber(data.minutes or "") or 0
    if mins and mins > 0 then
      sendAction = "tempban"
    else
      sendAction = "permban"
    end
  end

  data.action = sendAction
  TriggerServerEvent("tpam:server:action", data)
  cb({ ok = true })
end)

RegisterNUICallback("tpam_selectHospital", function(data, cb)
  local idx = tonumber((data or {}).index or 0) or 0
  TriggerServerEvent("tpam:server:revive", "hospital", idx + 1) -- NUI uses 0-based
  cb({ ok = true })
end)

RegisterNUICallback("tpam_closeHospitals", function(_, cb)
  -- no-op for now; death UI handled client-side module
  cb({ ok = true })
end)

-- Saved preset callbacks (client assembles payload, server persists)
RegisterNUICallback("tpam_saved_vehicle", function(data, cb)
  data = data or {}
  local action = tostring(data.action or "")
  if action == "save" then
    local ped = PlayerPedId()
    local veh = GetVehiclePedIsIn(ped, false)
    if veh == 0 then toast("Get in a vehicle first.") cb({ ok=false }) return end
    local props = getVehicleProps(veh)
    TriggerServerEvent("tpam:server:saved:vehicle", "save", { name = tostring(data.name or ""), props = props })
  elseif action == "delete" then
    TriggerServerEvent("tpam:server:saved:vehicle", "delete", { name = tostring(data.name or "") })
  end
  cb({ ok=true })
end)

RegisterNUICallback("tpam_saved_apply_vehicle", function(data, cb)
  data = data or {}
  local name = tostring(data.name or "")
  for _, v in ipairs(State.saved.vehicles or {}) do
    if v.name == name and type(v.props) == "table" then
      -- spawn by model + apply props
      TriggerEvent("tpam:client:doAction", "spawnVehicle", { model = v.props.model or v.props.modelHash or v.props.model, props = v.props })
      cb({ ok=true })
      return
    end
  end
  toast("Saved vehicle not found.")
  cb({ ok=false })
end)


RegisterNUICallback("tpam_saved_loadout", function(data, cb)
  data = data or {}
  local action = tostring(data.action or "")
  if action == "save" then
    local ped = PlayerPedId()
    local weapons = {}
    for _, w in ipairs((Config and Config.Weapons and Config.Weapons.All) or {}) do
      local hash = joaat(w)
      if HasPedGotWeapon(ped, hash, false) then
        weapons[#weapons+1] = { name = w, ammo = GetAmmoInPedWeapon(ped, hash) }
      end
    end
    TriggerServerEvent("tpam:server:saved:loadout", "save", { name = tostring(data.name or ""), weapons = weapons })
  elseif action == "delete" then
    TriggerServerEvent("tpam:server:saved:loadout", "delete", { name = tostring(data.name or "") })
  end
  cb({ ok=true })
end)

RegisterNUICallback("tpam_saved_apply_loadout", function(data, cb)
  data = data or {}
  local name = tostring(data.name or "")
  for _, l in ipairs(State.saved.loadouts or {}) do
    if l.name == name and type(l.weapons) == "table" then
      for _, w in ipairs(l.weapons) do
        if w and w.name then
          local hash = joaat(w.name)
          GiveWeaponToPed(PlayerPedId(), hash, tonumber(w.ammo or 250) or 250, false, true)
        end
      end
      toast("Loadout applied.")
      cb({ ok=true })
      return
    end
  end
  toast("Saved loadout not found.")
  cb({ ok=false })
end)


RegisterNUICallback("tpam_saved_location", function(data, cb)
  data = data or {}
  local action = tostring(data.action or "")
  if action == "save" then
    local ped = PlayerPedId()
    local c = GetEntityCoords(ped)
    TriggerServerEvent("tpam:server:saved:location", "save", { name = tostring(data.name or ""), coords = { x=c.x, y=c.y, z=c.z }, heading = GetEntityHeading(ped) })
  elseif action == "delete" then
    TriggerServerEvent("tpam:server:saved:location", "delete", { name = tostring(data.name or "") })
  end
  cb({ ok=true })
end)

RegisterNUICallback("tpam_saved_tp_location", function(data, cb)
  data = data or {}
  local name = tostring(data.name or "")
  local ped = PlayerPedId()
  for _, l in ipairs(State.saved.locations or {}) do
    if l.name == name and l.coords then
      local c = l.coords
      SetPedCoordsKeepVehicle(ped, c.x, c.y, c.z)
      if l.heading then SetEntityHeading(ped, tonumber(l.heading) or 0.0) end
      toast("Teleported.")
      cb({ ok=true })
      return
    end
  end
  -- fallback
  TriggerServerEvent("tpam:server:action", { action = "goLoc", name = name })
  cb({ ok=true })
end)


RegisterNUICallback("tpam_saved_outfit", function(data, cb)
  data = data or {}
  local action = tostring(data.action or "")
  if action == "save" then
    -- Minimal outfit: components + props
    local ped = PlayerPedId()
    local outfit = { components = {}, props = {} }
    for i=0, 11 do
      outfit.components[tostring(i)] = { d = GetPedDrawableVariation(ped, i), t = GetPedTextureVariation(ped, i), p = GetPedPaletteVariation(ped, i) }
    end
    for i=0, 7 do
      outfit.props[tostring(i)] = { d = GetPedPropIndex(ped, i), t = GetPedPropTextureIndex(ped, i) }
    end
    TriggerServerEvent("tpam:server:saved:outfit", "save", { name = tostring(data.name or ""), outfit = outfit })
  elseif action == "delete" then
    TriggerServerEvent("tpam:server:saved:outfit", "delete", { name = tostring(data.name or "") })
  end
  cb({ ok=true })
end)

RegisterNUICallback("tpam_saved_apply_outfit", function(data, cb)
  data = data or {}
  local name = tostring(data.name or "")
  local ped = PlayerPedId()
  for _, o in ipairs(State.saved.outfits or {}) do
    if o.name == name and type(o.outfit) == "table" then
      local outfit = o.outfit
      if type(outfit.components) == "table" then
        for k,v in pairs(outfit.components) do
          local cid = tonumber(k)
          if cid and type(v)=="table" then
            SetPedComponentVariation(ped, cid, tonumber(v.d or 0) or 0, tonumber(v.t or 0) or 0, tonumber(v.p or 0) or 0)
          end
        end
      end
      if type(outfit.props) == "table" then
        for k,v in pairs(outfit.props) do
          local pid = tonumber(k)
          if pid and type(v)=="table" then
            local d = tonumber(v.d or -1) or -1
            if d < 0 then
              ClearPedProp(ped, pid)
            else
              SetPedPropIndex(ped, pid, d, tonumber(v.t or 0) or 0, true)
            end
          end
        end
      end
      toast("Outfit applied.")
      cb({ ok=true })
      return
    end
  end
  toast("Saved outfit not found.")
  cb({ ok=false })
end)


-- ----------------------------
-- server -> client events
-- ----------------------------
RegisterNetEvent("tpam:client:toast", function(msg)
  toast(msg)
end)

RegisterNetEvent("tpam:client:openMenu", function(payload)
  payload = payload or {}
  State.perms = payload.perms or {}
  State.players = payload.players or {}
  State.config = Config or {}
  setMenuOpen(true)
  TriggerServerEvent("tpam:server:getState")
end)

RegisterNetEvent("tpam:client:updatePlayers", function(players)
  State.players = players or {}
  nui({ action = "updatePlayers", players = State.players })
end)

RegisterNetEvent("tpam:client:state", function(payload)
  payload = payload or {}
  if payload.perms then State.perms = payload.perms end
  if payload.lists then State.lists = payload.lists end
  if payload.saved then
    if payload.saved.vehicles then State.saved.vehicles = payload.saved.vehicles end
    if payload.saved.loadouts then State.saved.loadouts = payload.saved.loadouts end
    if payload.saved.locations then State.saved.locations = payload.saved.locations end
    if payload.saved.outfits then State.saved.outfits = payload.saved.outfits end
  end
  nui({ action = "state", state = payload })
  -- rebuild/merge vehicle lists client-side (default + addons)
  pushVehicleListsToNui()
end)


-- ============================================================
-- NoClip (vMenu-style feel, TwoPoint implementation)
-- ============================================================
local Noclip = {
  enabled = false,
  entity = 0,
  speed = (Config and Config.Noclip and Config.Noclip.DefaultSpeed) or 2.0,
  minSpeed = (Config and Config.Noclip and Config.Noclip.MinSpeed) or 0.4,
  maxSpeed = (Config and Config.Noclip and Config.Noclip.MaxSpeed) or 25.0,
  step = (Config and Config.Noclip and Config.Noclip.SpeedStep) or 0.5,
  fastMult = (Config and Config.Noclip and Config.Noclip.FastMult) or 3.5,
  slowMult = (Config and Config.Noclip and Config.Noclip.SlowMult) or 0.35,
  restore = {}
}

local function rotToDir(rot)
  local z = math.rad(rot.z)
  local x = math.rad(rot.x)
  local num = math.abs(math.cos(x))
  return vector3(-math.sin(z) * num, math.cos(z) * num, math.sin(x))
end

local function getNoclipEntity()
  local ped = PlayerPedId()
  if IsPedInAnyVehicle(ped, false) then
    local veh = GetVehiclePedIsIn(ped, false)
    if veh and veh ~= 0 then return veh end
  end
  return ped
end

local function setNoclipEnabled(enable)
  enable = enable and true or false
  if enable == Noclip.enabled then return end

  local ped = PlayerPedId()
  local entity = getNoclipEntity()

  if enable then
    Noclip.enabled = true
    Noclip.entity = entity

    Noclip.restore = {
      entity = entity,
      wasVisible = IsEntityVisible(entity),
      wasInvincible = GetEntityInvincible(entity),
      alpha = GetEntityAlpha(entity),
      pedRagdoll = (entity == ped) and CanPedRagdoll(ped) or true,
    }

    FreezeEntityPosition(entity, true)
    SetEntityCollision(entity, false, false)
    SetEntityInvincible(entity, true)
    SetEntityAlpha(entity, 0, false)
    SetEntityVisible(entity, false, false)

    -- Best-effort hide from network + disable damage
    pcall(function() NetworkSetEntityInvisibleToNetwork(entity, true) end)
    pcall(function() SetEntityCanBeDamaged(entity, false) end)
    if entity == ped then
      SetPedCanRagdoll(ped, false)
    end
  else
    local e = Noclip.restore.entity or entity

    FreezeEntityPosition(e, false)
    SetEntityCollision(e, true, true)

    -- Restore visibility/alpha
    ResetEntityAlpha(e)
    SetEntityVisible(e, true, false)
    pcall(function() NetworkSetEntityInvisibleToNetwork(e, false) end)

    -- Restore damage/invincible
    pcall(function() SetEntityCanBeDamaged(e, true) end)
    SetEntityInvincible(e, Noclip.restore.wasInvincible or false)

    if e == ped then
      SetPedCanRagdoll(ped, true)
    end

    Noclip.enabled = false
    Noclip.entity = 0
    Noclip.restore = {}
  end

  State.noclipEnabled = Noclip.enabled
end

-- Execute actions (server-authorized)
RegisterNetEvent("tpam:client:doAction", function(action, data)
  action = tostring(action or "")
  data = data or {}

  local ped = PlayerPedId()

  if action == "heal" then
    SetEntityHealth(ped, 200)
    ClearPedBloodDamage(ped)
    ResetPedVisibleDamage(ped)
    toast("Healed.")
    return
  end

  if action == "armor" then
    SetPedArmour(ped, 100)
    toast("Armor applied.")
    return
  end

  if action == "reviveSelf" then
    if IsEntityDead(ped) then
      local c = GetEntityCoords(ped)
      NetworkResurrectLocalPlayer(c.x, c.y, c.z, GetEntityHeading(ped), true, false)
      ClearPedTasksImmediately(ped)
    end
    SetEntityHealth(ped, 200)
    toast("Revived.")
    return
  end

  if action == "god" then
    State.god = not State.god
    toast(State.god and "Godmode: ON" or "Godmode: OFF")
    return
  end

  if action == "invisible" then
    State.invisible = not State.invisible
    toast(State.invisible and "Invisible: ON" or "Invisible: OFF")
    return
  end

  if action == "noragdoll" then
    State.noragdoll = not State.noragdoll
    toast(State.noragdoll and "NoRagdoll: ON" or "NoRagdoll: OFF")
    return
  end

  if action == "superjump" then
    State.superjump = not State.superjump
    toast(State.superjump and "SuperJump: ON" or "SuperJump: OFF")
    return
  end

  if action == "overhead" then
    State.overhead = not State.overhead
    toast(State.overhead and "Overhead marker: ON" or "Overhead marker: OFF")
    return
  end

  if action == "nightvision" then
    State.nightvision = not State.nightvision
    toast(State.nightvision and "Night Vision: ON" or "Night Vision: OFF")
    return
  end

  if action == "thermal" then
    State.thermal = not State.thermal
    toast(State.thermal and "Thermal: ON" or "Thermal: OFF")
    return
  end

  if action == "toggleDeleteGun" then
    State.deleteGunEnabled = not State.deleteGunEnabled
    toast(State.deleteGunEnabled and "Delete Gun: ON" or "Delete Gun: OFF")
    return
  end

  if action == "copyCoords" then
    local c = GetEntityCoords(ped)
    local h = GetEntityHeading(ped)
    local txt = ("vector4(%.2f, %.2f, %.2f, %.2f)"):format(c.x, c.y, c.z, h)
    nui({ action = "clipboard", text = txt })
    toast("Copied coords.")
    return
  end

  if action == "tpToWp" then
    local blip = GetFirstBlipInfoId(8)
    if DoesBlipExist(blip) then
      local c = GetBlipInfoIdCoord(blip)
      SetPedCoordsKeepVehicle(ped, c.x, c.y, c.z + 1.0)
      toast("Teleported to waypoint.")
    else
      toast("No waypoint set.")
    end
    return
  end

  if action == "teleportTo" then
    local x,y,z = tonumber(data.x), tonumber(data.y), tonumber(data.z)
    if x and y and z then
      SetPedCoordsKeepVehicle(ped, x, y, z)
      toast("Teleported.")
    end
    return
  end

  if action == "bringMe" then
    local x,y,z = tonumber(data.x), tonumber(data.y), tonumber(data.z)
    if x and y and z then
      SetPedCoordsKeepVehicle(ped, x, y, z)
      toast("Brought.")
    end
    return
  end

  if action == "tpToPlayer" then
    local targetSid = tonumber(data.target or 0) or 0
    local pid = getNearbyPlayerFromServerId(targetSid)
    if not pid then toast("Target not found.") return end
    local tp = GetPlayerPed(pid)
    local c = GetEntityCoords(tp)
    SetPedCoordsKeepVehicle(ped, c.x, c.y, c.z + 0.5)
    toast("Teleported.")
    return
  end

  if action == "spectate" then
    local targetSid = tonumber(data.target or 0) or 0
    local pid = getNearbyPlayerFromServerId(targetSid)
    if not pid then toast("Target not found.") return end

    if State.spectating then
      NetworkSetInSpectatorMode(false, ped)
      State.spectating = false
      State.spectateTarget = nil
      toast("Spectate: OFF")
    else
      NetworkSetInSpectatorMode(true, GetPlayerPed(pid))
      State.spectating = true
      State.spectateTarget = pid
      toast("Spectate: ON")
    end
    return
  end

  if action == "noclip" then
    setNoclipEnabled(not Noclip.enabled)
    toast(Noclip.enabled and ("NoClip: ON (Speed %.1f)"):format(Noclip.speed) or "NoClip: OFF")
    return
  end

  if action == "deleteAimed" then
    local hit, _, ent = getCamRaycast(30.0)
    if hit and ent and ent ~= 0 and DoesEntityExist(ent) then
      if IsEntityAPed(ent) and IsPedAPlayer(ent) then toast("Can't delete players.") return end
      NetworkRequestControlOfEntity(ent)
      local t = GetGameTimer() + 1000
      while not NetworkHasControlOfEntity(ent) and GetGameTimer() < t do Wait(0) end
      SetEntityAsMissionEntity(ent, true, true)
      DeleteEntity(ent)
      toast("Deleted.")
    end
    return
  end

  if action == "spawnVehicle" then
    local model = data.model or data.hash or data.vehicle
    if not model or model == "" then toast("Missing vehicle model.") return end
    if not ensureModel(model) then toast("Invalid model.") return end

    local coords = GetEntityCoords(ped)
    local heading = GetEntityHeading(ped)
    local veh = CreateVehicle(type(model)=="string" and joaat(model) or model, coords.x, coords.y, coords.z, heading, true, false)
    SetVehicleOnGroundProperly(veh)
    SetPedIntoVehicle(ped, veh, -1)
    SetModelAsNoLongerNeeded(type(model)=="string" and joaat(model) or model)

    if type(data.props) == "table" then
      applyVehicleProps(veh, data.props)
    end
    toast("Vehicle spawned.")
    return
  end

  if action == "repairVehicle" then
    local veh = GetVehiclePedIsIn(ped, false)
    if veh ~= 0 then
      SetVehicleFixed(veh)
      SetVehicleDirtLevel(veh, 0.0)
      toast("Vehicle repaired.")
    end
    return
  end

  if action == "flipVehicle" then
    local veh = GetVehiclePedIsIn(ped, false)
    if veh ~= 0 then
      local c = GetEntityCoords(veh)
      SetEntityCoordsNoOffset(veh, c.x, c.y, c.z + 0.5, false, false, false)
      SetEntityRotation(veh, 0.0, 0.0, GetEntityHeading(veh), 2, true)
      toast("Vehicle flipped.")
    end
    return
  end

  if action == "deleteVehicle" then
    local veh = GetVehiclePedIsIn(ped, false)
    if veh ~= 0 then
      NetworkRequestControlOfEntity(veh)
      local t = GetGameTimer() + 1000
      while not NetworkHasControlOfEntity(veh) and GetGameTimer() < t do Wait(0) end
      SetEntityAsMissionEntity(veh, true, true)
      DeleteVehicle(veh)
      toast("Vehicle deleted.")
    end
    return
  end

  if action == "giveWeapon" then
    local w = tostring(data.weapon or data.model or "")
    if w == "" then return end
    local hash = joaat(w)
    GiveWeaponToPed(ped, hash, tonumber(data.ammo or 250) or 250, false, true)
    toast("Weapon granted.")
    return
  end

  if action == "removeWeapons" then
    RemoveAllPedWeapons(ped, true)
    toast("Weapons removed.")
    return
  end

  if action == "refillAmmo" then
    for _, w in ipairs((Config and Config.Weapons and Config.Weapons.All) or {}) do
      local hash = joaat(w)
      if HasPedGotWeapon(ped, hash, false) then
        AddAmmoToPed(ped, hash, 999)
      end
    end
    toast("Ammo refilled.")
    return
  end

  if action == "setPed" then
    local model = tostring(data.model or "")
    if model == "" then return end
    if not ensureModel(model) then toast("Invalid ped model.") return end
    SetPlayerModel(PlayerId(), joaat(model))
    SetModelAsNoLongerNeeded(joaat(model))
    toast("Ped applied.")
    return
  end

  if action == "setComponent" then
    local cid = tonumber(data.cid or data.componentId or 0) or 0
    SetPedComponentVariation(ped, cid, tonumber(data.drawable or 0) or 0, tonumber(data.tex or 0) or 0, 0)
    return
  end

  if action == "setProp" then
    local pid = tonumber(data.pid or data.propId or 0) or 0
    local drawable = tonumber(data.drawable or -1) or -1
    if drawable < 0 then
      ClearPedProp(ped, pid)
    else
      SetPedPropIndex(ped, pid, drawable, tonumber(data.tex or 0) or 0, true)
    end
    return
  end

  if action == "setPlate" then
    local veh = GetVehiclePedIsIn(ped, false)
    if veh ~= 0 then
      local plate = tostring(data.plate or "")
      if plate ~= "" then SetVehicleNumberPlateText(veh, plate) end
      toast("Plate set.")
    end
    return
  end

  if action == "maxUpgrades" then
    local veh = GetVehiclePedIsIn(ped, false)
    if veh ~= 0 then
      SetVehicleModKit(veh, 0)
      for i=0, 49 do
        local mods = GetNumVehicleMods(veh, i)
        if mods and mods > 0 then
          SetVehicleMod(veh, i, mods-1, false)
        end
      end
      ToggleVehicleMod(veh, 18, true)
      ToggleVehicleMod(veh, 22, true)
      toast("Max upgrades applied.")
    end
    return
  end

  if action == "setColors" then
    local veh = GetVehiclePedIsIn(ped, false)
    if veh ~= 0 then
      SetVehicleColours(veh, tonumber(data.p or 0) or 0, tonumber(data.s or 0) or 0)
      toast("Colors set.")
    end
    return
  end

  if action == "setLivery" then
    local veh = GetVehiclePedIsIn(ped, false)
    if veh ~= 0 then
      SetVehicleLivery(veh, tonumber(data.livery or 0) or 0)
      toast("Livery set.")
    end
    return
  end

  if action == "toggleExtra" then
    local veh = GetVehiclePedIsIn(ped, false)
    if veh ~= 0 then
      local extra = tonumber(data.extra or 0) or 0
      if extra > 0 and DoesExtraExist(veh, extra) then
        local on = IsVehicleExtraTurnedOn(veh, extra)
        SetVehicleExtra(veh, extra, on and 1 or 0)
      end
    end
    return
  end

  if action == "toggleEngine" or action == "toggleDoors" or action == "toggleHood" or action == "toggleTrunk" or action == "toggleWindows" then
    local veh = GetVehiclePedIsIn(ped, false)
    if veh == 0 then return end

    if action == "toggleEngine" then
      SetVehicleEngineOn(veh, not GetIsVehicleEngineRunning(veh), true, true)
      return
    end

    if action == "toggleDoors" then
      for i=0,5 do
        if GetVehicleDoorAngleRatio(veh, i) > 0.1 then
          SetVehicleDoorShut(veh, i, false)
        else
          SetVehicleDoorOpen(veh, i, false, false)
        end
      end
      return
    end

    if action == "toggleHood" then
      if GetVehicleDoorAngleRatio(veh, 4) > 0.1 then SetVehicleDoorShut(veh, 4, false) else SetVehicleDoorOpen(veh, 4, false, false) end
      return
    end

    if action == "toggleTrunk" then
      if GetVehicleDoorAngleRatio(veh, 5) > 0.1 then SetVehicleDoorShut(veh, 5, false) else SetVehicleDoorOpen(veh, 5, false, false) end
      return
    end

    if action == "toggleWindows" then
      for i=0,3 do
        if IsVehicleWindowIntact(veh, i) then RollDownWindow(veh, i) else RollUpWindow(veh, i) end
      end
      return
    end
  end

  if action == "clearArea" then
    local radius = tonumber(data.radius or 50.0) or 50.0
    local c = GetEntityCoords(ped)
    ClearAreaOfVehicles(c.x, c.y, c.z, radius, false, false, false, false, false)
    ClearAreaOfPeds(c.x, c.y, c.z, radius, 1)
    ClearAreaOfObjects(c.x, c.y, c.z, radius, 0)
    toast("Area cleared.")
    return
  end

  if action == "spawnObject" then
    local model = tostring(data.model or "")
    if model == "" then return end
    if not ensureModel(model) then toast("Invalid object model.") return end
    local c = GetEntityCoords(ped)
    local obj = CreateObject(joaat(model), c.x, c.y, c.z, true, true, false)
    PlaceObjectOnGroundProperly(obj)
    SetModelAsNoLongerNeeded(joaat(model))
    toast("Object spawned.")
    return
  end


  if action == "goLoc" then
    local name = tostring(data.name or "")
    for _, l in ipairs(State.saved.locations or {}) do
      if l.name == name and l.coords then
        local c = l.coords
        SetPedCoordsKeepVehicle(ped, c.x, c.y, c.z)
        if l.heading then SetEntityHeading(ped, tonumber(l.heading) or 0.0) end
        toast("Teleported.")
        return
      end
    end
    toast("Location not found.")
    return
  end

  if action == "saveLoc" then
    local name = tostring(data.name or "")
    if name == "" then toast("Missing name.") return end
    local c = GetEntityCoords(ped)
    TriggerServerEvent("tpam:server:saved:location", "save", { name = name, coords = { x=c.x, y=c.y, z=c.z }, heading = GetEntityHeading(ped) })
    toast("Location saved.")
    return
  end

  toast(("Unhandled action: %s"):format(action))
end)

-- Death revive executor (server controlled)
RegisterNetEvent("tpam:client:doRevive", function(mode, hospitalIndex)
  local ped = PlayerPedId()
  mode = tostring(mode or "ground")

  if mode == "hospital" then
    local i = tonumber(hospitalIndex or 1) or 1
    local h = (Config and Config.Death and Config.Death.Hospitals and Config.Death.Hospitals[i]) or nil
    if h and h.coords then
      local c = h.coords
      local heading = h.heading or 0.0
      NetworkResurrectLocalPlayer(c.x, c.y, c.z, heading, true, false)
      ClearPedTasksImmediately(ped)
      SetEntityCoordsNoOffset(ped, c.x, c.y, c.z, false, false, false)
      SetEntityHeading(ped, heading)
      SetEntityHealth(ped, 200)
      toast("Respawned at hospital.")
      return
    end
  end

  -- default: ground revive
  local c = GetEntityCoords(ped)
  NetworkResurrectLocalPlayer(c.x, c.y, c.z, GetEntityHeading(ped), true, false)
  ClearPedTasksImmediately(ped)
  SetEntityHealth(ped, 200)
  toast("Revived.")
end)

-- NoClip movement loop
CreateThread(function()
  while true do
    if not Noclip.enabled then
      Wait(250)
    else
      Wait(0)

      local ped = PlayerPedId()
      local entity = Noclip.entity
      if entity == 0 or not DoesEntityExist(entity) then
        entity = getNoclipEntity()
        Noclip.entity = entity
      end

      -- Keep our entity frozen/no-collision while enabled (in case something else toggles it)
      FreezeEntityPosition(entity, true)
      SetEntityCollision(entity, false, false)

      -- Speed controls: scroll wheel adjusts base speed, SHIFT/CTRL modify
      if IsControlJustPressed(0, 241) then -- scroll up
        Noclip.speed = math.min(Noclip.speed + Noclip.step, Noclip.maxSpeed)
        toast(("NoClip Speed: %.1f"):format(Noclip.speed))
      elseif IsControlJustPressed(0, 242) then -- scroll down
        Noclip.speed = math.max(Noclip.speed - Noclip.step, Noclip.minSpeed)
        toast(("NoClip Speed: %.1f"):format(Noclip.speed))
      end

      local speed = Noclip.speed
      if IsControlPressed(0, 21) then speed = speed * Noclip.fastMult end -- SHIFT
      if IsControlPressed(0, 36) then speed = speed * Noclip.slowMult end -- CTRL (duck)

      local camRot = GetGameplayCamRot(2)
      local forward = rotToDir(camRot)
      local right = rotToDir(vector3(camRot.x, camRot.y, camRot.z + 90.0))
      local up = vector3(0.0, 0.0, 1.0)

      local pos = GetEntityCoords(entity)

      if IsControlPressed(0, 32) then pos = pos + forward * speed end -- W
      if IsControlPressed(0, 33) then pos = pos - forward * speed end -- S
      if IsControlPressed(0, 34) then pos = pos - right * speed end   -- A
      if IsControlPressed(0, 35) then pos = pos + right * speed end   -- D
      if IsControlPressed(0, 44) then pos = pos + up * speed end      -- Q (up)
      if IsControlPressed(0, 38) then pos = pos - up * speed end      -- E (down)

      SetEntityCoordsNoOffset(entity, pos.x, pos.y, pos.z, true, true, true)
      SetEntityHeading(entity, camRot.z + 0.0)

      -- Close noclip with ESC/Backspace
      if IsControlJustPressed(0, 202) then
        setNoclipEnabled(false)
        toast("NoClip: OFF")
      end
    end
  end
end)



-- tpam:disableControls - block gameplay controls while menu is open (prevents walking/opening map/etc while typing)
CreateThread(function()
  while true do
    if State and State.open then
      DisableAllControlActions(0)
      -- allow push-to-talk
      EnableControlAction(0, 249, true)
      -- allow mouse click for NUI
      EnableControlAction(0, 24, true)
      EnableControlAction(0, 25, true)
      EnableControlAction(0, 1, true)
      EnableControlAction(0, 2, true)
      -- block pause/menu keys explicitly (handled by NUI)
      DisableControlAction(0, 200, true)
      DisableControlAction(0, 199, true)
      Wait(0)
    else
      Wait(200)
    end
  end
end)

