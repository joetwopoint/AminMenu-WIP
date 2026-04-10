# TwoPoint_AdminMenu

TwoPoint Development **admin menu** with a modern, lightweight **NUI theme** while keeping the **vMenu-style workflow** (categories, pickers, quick actions).

✅ Uses **ACE permissions** from this resource’s `config/permissions.cfg` (no vMenu required)  
✅ Vehicle spawner shows **ALL vehicles (default GTA + addon)** and merges everything into **default class categories**  
✅ Top-left header shows **sv_hostname** + your **FiveM name**  
✅ Replaceable logo  
✅ Includes: NoClip + basic Player/Weapons/Vehicles/World tools

---

## Install
1) Drag `TwoPoint_AdminMenu` into your resources folder  
2) In `server.cfg`, add:

```cfg
# Load the ACE permissions for this menu
exec @TwoPoint_AdminMenu/config/permissions.cfg

# Start the menu
ensure TwoPoint_AdminMenu
```

> If you already use another permissions file, you can copy the ACE lines into it instead.

---

## Open the menu
- Command: `/tpmenu`
- Default keybind: **F1** (players can rebind in FiveM keybind settings)

---

## Logo + Header
- **Server name** is pulled automatically from `sv_hostname`
- **Player name** is your FiveM name
- Replace the logo at:
  - `TwoPoint_AdminMenu/html/images/logo.png`

---

## Vehicles
- The menu builds the vehicle list from the game runtime and will include:
  - **Default GTA vehicles**
  - **Addon vehicles**
- Vehicles are merged into vMenu-style categories (Compacts, Sedans, SUVs, Sports, Super, etc.)
- Category access is controlled by ACE nodes in `config/permissions.cfg`

---

## Troubleshooting
- If “no permission” shows for everyone, make sure you added:
  - `exec @TwoPoint_AdminMenu/config/permissions.cfg`
- If the menu opens but you can still control your player while typing:
  - make sure you’re on the latest build and that no other resource is forcibly keeping NUI input enabled

---

## TwoPoint Development
Branding + UI are designed to match the TwoPoint ecosystem. 
