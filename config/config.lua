Config = {}

-- ==========================================================
-- Permissions
-- ==========================================================
-- Mode:
--  - "twopoint" (default): uses twopoint.* ACE nodes
--  - "vmenu": uses vMenu.* ACE nodes (legacy)
Config.Permissions = {
  Mode = "twopoint",
  Prefix = "twopoint.adminmenu"
}


-- ==========================================================
-- TwoPoint Admin Menu (vMenu-compatible ACE permissions)
-- ==========================================================
Config.Menu = {
  NoClipCommand = "tpnoclip",
  NoClipKeyDefault = "F2",
  Command = "tpmenu",
  KeyMapping = {
    Enabled = true,
    DefaultKey = "F1" -- default open key (users can rebind in FiveM keybinds)
  },

  -- NOTE:
  -- This menu uses vMenu ACE nodes so you can KEEP your existing permissions.cfg.
  -- We intentionally do NOT implement time/weather features.

  ClearAreaRadius = 60.0,

  -- Weapon permissions strategy:
  -- If you already use per-weapon vMenu nodes, you can set RequireWeaponAll=false
  -- and add entries to WeaponAceMap (or just keep RequireWeaponAll=true for admins).
  Weapons = {
    RequireWeaponAll = true, -- recommended (matches most admin setups)
    WeaponAllAce = "vMenu.WeaponOptions.All"
  },

  -- Optional: allow these additional ace nodes to open the menu
  OpenMenuAces = { "vMenu.MiscSettings.Menu", "vMenu.Everything" },
}

-- ==========================================================
-- Death Manager
-- ==========================================================
Config.Death = {
  DeadTitle = "You died",
  DeadSubtitle = "Press ~INPUT_CONTEXT~ to revive here or ~INPUT_RELOAD~ to respawn at a hospital",

  Keys = {
    ReviveOnGround = 38,      -- E
    RespawnHospital = 45      -- R
  },

  ReviveHealth = 200,
  ReviveArmor  = 0,
  ClearBloodAndDamage = true,

  DeathDetectDelayMs = 250,
  ReviveCooldownSeconds = 5,

  Hospitals = {
    { label = "Pillbox Hill Medical Center", coords = vector3(307.3, -594.8, 43.3), heading = 70.0 },
    { label = "Sandy Shores Medical Center", coords = vector3(1839.6, 3672.9, 34.3), heading = 210.0 },
    { label = "Paleto Bay Medical Center", coords = vector3(-247.4, 6331.4, 32.4), heading = 225.0 },
  }
}

-- ==========================================================
-- Realistic Stamina (IRL-style)
-- ==========================================================
Config.Stamina = {
  Enabled = true,
  Mode = "realistic", -- "realistic" or "gta"

  MaxStamina = 100.0,
  StaminaSpeedUsage = 25,

  EnableClipSet = true,
  TiredClipSet = 'move_m@depressed@a',
  StartClipSetThreshold = 5,
  ResetClipSetThreshold = 25,

  TiredEffects = true,
  TiredEffectsThreshold = 25,

  TiredShakeEffect = true,
  TiredShakeIntensity = 0.05,

  DisableJumping = true,
  DisableJumpingThreshold = 10,  -- set -1 to disable while tired clipset is active

  -- GTA mode extras
  DrainStamOnJumping = true,
  DrainStamOnJumpingMultiplier = 0.5,
  DrainStamOnClimbing = true,
  DrainStamOnClimbingMultiplier = 0.2,

  -- IRL-mode tuning
  Realistic = {
    Max = 100.0,

    Drain = {
      Sprint = 6.0,
      Run    = 2.4,
      Jog    = 1.1,
      Swim   = 3.2,
      Climb  = 6.5,
    },

    JumpDrain = 1.3,

    Regen = {
      Idle    = 3.8,
      Walk    = 2.6,
      Vehicle = 5.0
    },

    RegenDelayAfterHardMs = 900,

    Fatigue = {
      Enabled = true,
      Gain = { Sprint = 0.090, Run = 0.045, Swim = 0.060, Climb = 0.110 },
      Recover = { Idle = 0.030, Walk = 0.020, Vehicle = 0.045 },

      RegenPenaltyAtMax = 0.65,
      DrainBonusAtMax   = 0.35,
    },

    ExhaustedThreshold = 2.5,
    SprintLockSeconds  = 8,
  },
}

-- ==========================================================
-- Server moderation (optional bans)
-- ==========================================================
Config.Moderation = {
  EnableBans = false,
  BanStorageFile = "bans.json",   -- stored via SaveResourceFile
  DefaultTempBanMinutes = 60
}


-- ==========================================================
-- vMenu Compatibility (optional import of existing lists)
-- ==========================================================
Config.Compat = {
  ImportFromVMenu = false,        -- read lists from vMenu if it is installed (no vMenu code used)
  VMenuResource = "vMenu",       -- resource name
  -- These filenames match standard vMenu config layout. If your vMenu uses different names, change them here.
  VehiclesFile = "config/vehicles.json",
  WeaponsFile  = "config/weapons.json",
  PedsFile     = "config/peds.json",
  TeleportsFile= "config/teleportlocations.json",
}


-- ==========================================================
-- Internal Lists (vMenu-style) - stored inside this resource
-- ==========================================================
-- If enabled, the menu will read these files from THIS resource instead of depending on vMenu being installed.
-- We import your provided vMenu data into these automatically.
Config.InternalLists = {
  Enabled = true,
  AddonsFile = "config/addons.json",       -- vehicles/peds/weapons
  LocationsFile = "config/locations.json", -- teleports/blips
}

-- ==========================================================
-- Persistent Saved Items (JSON files stored inside this resource)
-- ==========================================================
Config.Storage = {
  Enabled = true,
  Vehicles = "data/saved_vehicles.json",
  Loadouts = "data/saved_loadouts.json",
  Locations = "data/saved_locations.json",
  Outfits = "data/saved_outfits.json",
  Peds = "data/saved_peds.json",
  Bans = "data/bans.json",
}


Config.UI = {
  Title = "TwoPoint Admin Menu",
  Accent = "#9df87a", -- used by NUI (optional)
}


-- ==========================================================
-- vMenu Client-Save Import (KVP)
-- ==========================================================
-- vMenu stores certain "saved" items client-side in FiveM KVP (%appdata%\CitizenFX\kvs).
-- This importer reads those client-local saves (when present) and exposes them inside TwoPoint AdminMenu.
-- NOTE: This is PER-PLAYER and PER-PC. If they never used vMenu on that PC, there is nothing to import.
Config.VMenuImport = {
    Enabled = true,
    Resource = "vMenu",                 -- resource name used by vMenu for KVP namespace
    Prefixes = { "vmenu_", "vMenu_", "vmenu:", "vMenu:" }, -- scan multiple prefixes for better coverage
    MaxEntriesPerPrefix = 400,          -- safety cap per prefix
    MergeIntoSavedLists = true,         -- shows up in Saved tab as "[vMenu] ..."
    TagPrefix = "[vMenu] ",             -- display prefix for imported entries
}
