# TheLifers HUD Free

**Free, open-source HUD for SixM servers** — health, armour, food, water, stamina, breath, an arc
speedometer and a cash / bank wallet, drawn as ring gauges. Every position, colour and rate is set in
`config.toml`, no code needed.

> ## 💼 Need something built for your server?
> **I offer SixM development services** — custom resources, UIs, jobs, housing, garages, economy,
> full server setups.
> **Contact me on Discord: `sergiu7.7`** (add me as a friend and send a message).

## Preview

![Vitals rings: health, armour, food, water, stamina](docs/rings.png)

![Cash and bank wallet](docs/wallet.png)

---

## Contents

1. [How it works](#how-it-works)
2. [Install](#install)
3. [Features](#features)
4. [Commands](#commands)
5. [Configuration reference](#configuration-reference)
6. [Colours](#colours)
7. [Items and heals](#items-and-heals)
8. [Water, breath and zones](#water-breath-and-zones)
9. [For developers: events and data](#for-developers-events-and-data)
10. [Testing](#testing)
11. [Troubleshooting](#troubleshooting)
12. [Limits](#limits)
13. [Licence and credits](#licence-and-credits)

---

## How it works

SixM has no client-side Lua. TheLifers HUD Free therefore works in two halves:

- **`main.lua` (server)** samples every playing character 10 times a second: vitals (`msix.players.vitals`),
  speed (`msix.world.player_pose`), vehicle seat (`msix.vehicles.seat_of`) and balance
  (`msix.economy.balance`). It keeps food, water, stamina and breath itself and saves food and water per
  character (`msix.characters.data`, key `needs`).
- **`ui/hud` (page)** only draws. It asks the server once for its layout and colours (`thelifers.hud.free.ready`)
  and then receives `thelifers.hud.free.state` events (about 5 a second, plus a heartbeat every 2 s so a late-loading
  page catches up).

The HUD is a `hud`-kind page, so it stays on screen together with other UI pages.

## Install

1. Copy the `thelifers.hud.free` folder into your server's `resources/` folder.
2. In `gameplay.toml` add it to the start list and grant its permissions:

```toml
[resources]
"start+" = ["thelifers.hud.free"]

[grants]
"thelifers.hud.free" = ["sessions.read", "vitals.read", "world.read", "vehicles.read", "characters.data",
             "inventory.manage", "ui.methods", "ui.events", "commands.register", "timers", "economy.read"]

[player_commands]
allowed = ["hud"]          # lets players toggle their HUD with /hud
```

3. **Restart the server** (a full restart, not only `resource restart`) and reconnect: new UI pages reach
   clients only after a restart.
4. Optional: hide the game's own HUD parts you replace, so they do not double up:

```toml
[client.hud]
hide = ["health", "armour", "money"]    # also available: wanted, weapon, area_name, vehicle_name, minimap
```

If another HUD already registers `/hud`, `/hud-needs` or `/hud-debug`, remove it first: a command name
can belong to only one resource.

### Permissions, and why

| Permission | Used for |
| --- | --- |
| `sessions.read` | list the players that are in the world |
| `vitals.read` | health and armour |
| `world.read` | speed, height (jumps, water) |
| `vehicles.read` | is the player in a seat (speedometer) |
| `characters.data` | save food and water per character |
| `inventory.manage` | remove the item when `/use <item>` is used (see [Items](#items-and-heals)) |
| `ui.methods`, `ui.events` | talk to the page |
| `commands.register` | `/hud`, `hud-needs`, `hud-debug` |
| `timers` | the sampling loop |
| `economy.read` | cash and bank (leave it out and the wallet simply hides) |

## Features

- Rings for health (values above the maximum show as `100 +25`), armour, food, water, stamina; breath
  appears only in water.
- Stamina worked out from movement: sprinting drains it, jumps and landed punches cost some, it regenerates
  when you rest. Food and drinks can lift it above 100 for a while.
- Food and water fall over time and are saved per character; after a respawn they are at least
  `respawn_minimum`.
- Items and heals that refill food, water and stamina.
- Speedometer: `auto`, `vehicle` or `always`, km/h or mph, redline colour, can be lifted above a map.
- Cash and bank from `msix.economy` (hidden if the balance cannot be read).
- Six screen positions for each block, scale, margin, low-value pulse, labels on/off.
- Fades out while another resource asks for it ([`thelifers.hud.free.suspend`](#for-developers-events-and-data)).
- Follows the size of the screen (designed for 1920×1080).

## Commands

| Command | Who | What it does |
| --- | --- | --- |
| `/hud` | players (add to `[player_commands] allowed`) | Hide or show your own HUD (screenshots, recording) |
| `hud-needs <food> <water>` | testing only | Set your food and water (0–100). Add to `[player_commands]` only while testing |
| `hud-debug` | testing / setup | Your position, speed, seat and the cause of your last heal |

## Configuration reference

After editing `config.toml`: `resource restart thelifers.hud.free`. A wrong value is clamped to its allowed range;
the log says so for colours.

### `[general]`

| Key | Default | Meaning |
| --- | --- | --- |
| `scale` | `1.0` | size of the whole HUD, 0.5 – 2.0 |
| `status_position` | `"bottom-center"` | the rings. One of `top-left`, `top-center`, `top-right`, `bottom-left`, `bottom-center`, `bottom-right` |
| `speedo_position` | `"bottom-right"` | the speedometer, same choices |
| `speedo_offset_y` | `270` | pixels the speedometer is lifted away from its edge (above a map). `0` = against the edge |
| `wallet_position` | `"top-left"` | cash and bank, same choices |
| `margin` | `28` | distance from the screen edge, pixels |
| `show_labels` | `false` | a small word under each ring |
| `show_values` | `true` | the number under each ring |
| `show_armour` | `true` | the armour ring (empty without armour) |
| `show_needs` | `true` | the food and water rings |
| `low_warning` | `20` | a ring pulses at or below this percent (`0` = never) |

### `[money]`

| Key | Default | Meaning |
| --- | --- | --- |
| `enabled` | `true` | show cash and bank |
| `currency` | `"USD"` | currency code used for `msix.economy.balance` |

### `[speedometer]`

| Key | Default | Meaning |
| --- | --- | --- |
| `enabled` | `true` | turn the speedometer off completely |
| `unit` | `"kmh"` | `"kmh"` or `"mph"` |
| `max_speed` | `280` | where the arc is full, in the unit above |
| `show` | `"auto"` | `"auto"` (when driving), `"vehicle"` (only seats the server knows), `"always"` |
| `auto_speed_mps` | `9.0` | `auto`: this speed (m/s) for a second counts as driving |
| `hold_seconds` | `5` | `auto`: stays up this long after you slow down (traffic lights) |

### `[stamina]`

Display only: it does not stop anyone from sprinting.

| Key | Default | Meaning |
| --- | --- | --- |
| `sprint_speed_mps` | `5.0` | faster than this on foot drains stamina |
| `vehicle_speed_mps` | `9.0` | faster than this is not a person running (car, fall): no drain |
| `drain_per_second` | `8` | |
| `regen_per_second` | `12` | |
| `regen_pause_seconds` | `1` | no recovery for this long after using stamina |
| `bonus_max` | `50` | food and drinks can lift stamina above 100 by up to this |
| `bonus_decay_per_second` | `2` | the extra fades at this speed |
| `jump_cost` | `10` | per jump (`0` = off) |
| `jump_height_m` | `0.45` | how high you must rise and fall to count as a jump |
| `punch_cost` | `6` | per punch that lands on another player (`0` = off) |

### `[needs]`

| Key | Default | Meaning |
| --- | --- | --- |
| `food_minutes` | `60` | minutes from full to empty |
| `water_minutes` | `45` | |
| `respawn_minimum` | `50` | after a respawn, food and water are at least this |

### `[breath]`

See [Water, breath and zones](#water-breath-and-zones).

## Colours

Every colour is `"#RRGGBB"` or `"#RRGGBBAA"` (the last two digits are opacity: `ff` solid, `00` invisible).
A mistyped colour is ignored and the server log names it.

| Section | Keys |
| --- | --- |
| `[colors.health]`, `armour`, `stamina`, `food`, `water`, `breath` | `fill` (the ring), `track` (the empty part) |
| `[colors.speedometer]` | `fill`, `track`, `number`, `unit`, `redline` |
| `[colors.text]` | `value`, `label`, `warning` |
| `[colors.panel]` | `back` (glass behind each ring and the wallet), `border` |

## Items and heals

Items listed under `[items.<id>]` refill food, water and stamina when a player uses them with
`/use <id>` from **roleplay.core** (TheLifers HUD Free listens to `roleplay.item.use`, removes one item, then
applies the effect). The ids are those of your shop resource.

```toml
[items.water]
water = 40            # added to water
stamina = 30          # added to stamina (can go above 100)
boost_seconds = 30    # stamina costs half for this long

[items.sandwich]
food = 35
stamina = 20
boost_seconds = 60
```

A heal can also count as eating (for example SixM's snack item): use the item, run `hud-debug`, copy the
*last heal cause* and add:

```toml
[heals."the-cause-you-copied"]
food = 25
stamina = 30
boost_seconds = 30
```

If you do not use roleplay.core, ignore `[items]`; the HUD still works.

## Water, breath and zones

SixM does not tell the server that a player is in water, so TheLifers HUD Free goes by height. Stand at the water's
edge, run `hud-debug` and read `z`.

| Key | Default | Meaning |
| --- | --- | --- |
| `enabled` | `true` | |
| `water_level` | `0.0` | z of the sea |
| `surface_margin_m` | `0.4` | at or below `water_level + this`: in the water (the ring appears) |
| `under_depth_m` | `0.8` | this far below the surface: head under, breath runs out |
| `seconds` | `30` | full to empty |
| `recover_seconds` | `4` | empty to full |

A pool or lake that is not at sea level:

```toml
[breath.zones.hotel_pool]
x = 0.0
y = 0.0
radius = 8.0
surface_z = 4.5
```

## For developers: events and data

**Hide the HUD while your UI is open.** Emit about once a second while it is open; the HUD returns 2.5 s
after the last event:

```lua
msix.emit("thelifers.hud.free.suspend", {session = session})
```

**What the page receives** (`thelifers.hud.free.state`, per player):

```json
{ "visible": true, "health": 78, "armour": 40, "stamina": 120, "food": 64, "water": 15,
  "breath": 55, "show_breath": true, "speed": 150, "show_speed": true,
  "cash": "$1,000.00", "bank": "$8,939.00" }
```

Values above 100 (health buffs, food boosts on stamina) are sent as they are and drawn as a full ring
with a `+n` badge.

**Saved data:** `characters.data` key `needs` = `{food, water}`.

**UI method:** `thelifers.hud.free.ready` returns the page layout and colours.

**Changing the design:** the page is plain HTML/CSS/JS (no build step): `ui/hud/index.html`, `hud.css`,
`hud.js`. CSP forbids inline scripts and styles, so keep them in the files. The server never needs to
change for a visual redesign.

## Testing

```
sixm-server --test-resource resources/thelifers.hud.free
```

`test.lua` runs 18 offline tests (vitals, speed, stamina, needs, items, breath, money, `/hud`,
`thelifers.hud.free.suspend`).

## Troubleshooting

| Problem | What to check |
| --- | --- |
| Nothing appears | full server restart and reconnect; the grant block in `gameplay.toml`; `resource_failed` in the log |
| `command 'hud' is already registered` | another HUD resource is running; stop it |
| No cash / bank | grant `economy.read`; check `[money] currency` |
| Speedometer never shows | `[speedometer] show`; try `"always"` to test |
| Breath ring wrong | set `water_level` with `hud-debug` (see above) |
| Game's own bars still visible | `[client.hud] hide = [...]` in `gameplay.toml` |
| Food/water not remembered | grant `characters.data` |

## Limits

- Stamina, food, water and breath are **display only**: SixM does not let a resource change sprinting or
  drowning.
- Breath goes by height above the water level, so it needs `water_level` (and zones) set for your map.
- Tested offline and on a real server load; always check the look on your own resolution.

## Licence and credits

MIT, see `LICENSE`: free to use, change and redistribute, also commercially. Please keep the credit.

Made by **sergiu7.7**.

**I do SixM development for hire** — custom resources, UI design, full server setups.
**Discord: `sergiu7.7`** — add me and write.
