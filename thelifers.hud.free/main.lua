-- thelifers.hud.free: a ring-gauge HUD for SixM. SixM has no client-side Lua, so the server reads each player's
-- health, armour, speed and seat, keeps food, water and stamina itself, and sends the numbers to the
-- page in ui/hud, which only draws them.

local cfg = msix.config or {}

local TICK_MS = 100          -- how often players are sampled (short enough to catch a jump)
local SEND_MS = 200          -- the fastest the HUD is updated (5 a second; SixM allows 20 events a second)
local SLOW_MS = 1000         -- health and seat are re-read this often
local HEARTBEAT_MS = 2000    -- resend even when nothing changed, so a page that loaded late catches up
local SAVE_MS = 30000        -- food and water are written to the character this often
local NEEDS_KEY = "needs"

-- ---- settings -----------------------------------------------------------------------------------
local function section(t, name) return type(t[name]) == "table" and t[name] or {} end
local function number(v, default, min, max)
  v = tonumber(v) or default
  return math.max(min, math.min(max, v))
end
local function boolean(v, default) if type(v) == "boolean" then return v end return default end
local function choice(v, default, allowed)
  for _, a in ipairs(allowed) do if v == a then return v end end
  return default
end

local general, speedo, stam, needs_cfg = section(cfg, "general"), section(cfg, "speedometer"),
                                         section(cfg, "stamina"), section(cfg, "needs")
local POSITIONS = {"top-left", "top-center", "top-right", "bottom-left", "bottom-center", "bottom-right"}

local unit = choice(speedo.unit, "mph", {"mph", "kmh"})
local UNIT_FACTOR = unit == "kmh" and 3.6 or 2.236936
local speed_show = choice(speedo.show, "auto", {"always", "auto", "vehicle"})
local speedo_on = boolean(speedo.enabled, true)
local auto_speed = number(speedo.auto_speed_mps, 9, 1, 100)
local hold_ms = number(speedo.hold_seconds, 5, 0, 60) * 1000
local ENTER_MS = 1000        -- "auto": this long at driving speed before it counts

local sprint_speed = number(stam.sprint_speed_mps, 5, 1, 50)
local vehicle_speed = number(stam.vehicle_speed_mps, 9, 2, 200)
local drain = number(stam.drain_per_second, 8, 0, 100)
local regen = number(stam.regen_per_second, 12, 0, 100)
local bonus_max = number(stam.bonus_max, 50, 0, 200)       -- stamina can go above 100 by this much (food, drinks)
local bonus_decay = number(stam.bonus_decay_per_second, 2, 0, 100)
local function clamp_s(v) return math.max(0, math.min(100 + bonus_max, v)) end

local jump_cost = number(stam.jump_cost, 10, 0, 100)
local jump_height = number(stam.jump_height_m, 0.45, 0.2, 3)
local punch_cost = number(stam.punch_cost, 6, 0, 100)
local pause_ms = number(stam.regen_pause_seconds, 1, 0, 30) * 1000

local breath_cfg = section(cfg, "breath")
local breath_on = boolean(breath_cfg.enabled, true)
local water_level = number(breath_cfg.water_level, 0, -10000, 10000)
local surface_margin = number(breath_cfg.surface_margin_m, 0.4, 0, 5)
local under_depth = number(breath_cfg.under_depth_m, 0.8, 0.1, 10)
local breath_per_s = 100 / number(breath_cfg.seconds, 30, 1, 3600)
local recover_per_s = 100 / number(breath_cfg.recover_seconds, 4, 0.5, 600)
local zones = section(breath_cfg, "zones")     -- pools and lakes above or below sea level

local heals = section(cfg, "heals")

local food_per_s = 100 / (number(needs_cfg.food_minutes, 60, 1, 100000) * 60)
local water_per_s = 100 / (number(needs_cfg.water_minutes, 45, 1, 100000) * 60)
local respawn_minimum = number(needs_cfg.respawn_minimum, 50, 0, 100)

local items = section(cfg, "items")

local money_cfg = section(cfg, "money")
local money_on = boolean(money_cfg.enabled, true)
local currency = type(money_cfg.currency) == "string" and money_cfg.currency or "USD"

-- Cents -> "$1,234.50"; nil when the balance cannot be read.
local function money(character_id, kind)
  local ok, r = pcall(msix.economy.balance, {character_id = character_id, currency = currency, kind = kind})
  local cents = ok and type(r) == "table" and math.tointeger(r.balance)
  if not cents then return nil end
  local sign, n = cents < 0 and "-" or "", math.abs(cents)
  local whole = tostring(n // 100):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
  return string.format("%s$%s.%02d", sign, whole, n % 100)
end

local DEFAULT_COLORS = {
  health = {fill = "#ff5c6c", track = "#ffffff1a"},
  armour = {fill = "#5cb8ff", track = "#ffffff1a"},
  stamina = {fill = "#b6f35c", track = "#ffffff1a"},
  food = {fill = "#ffb347", track = "#ffffff1a"},
  water = {fill = "#4fe0d0", track = "#ffffff1a"},
  breath = {fill = "#9ad1ff", track = "#ffffff1a"},
  speedometer = {fill = "#4fe0d0", track = "#ffffff1a", number = "#ffffff", unit = "#9aa7b5", redline = "#ff5c6c"},
  text = {value = "#ffffff", label = "#9aa7b5", warning = "#ff5c6c"},
  panel = {back = "#0d1218cc", border = "#ffffff1f"},
}

local function is_colour(v)
  if type(v) ~= "string" then return false end
  local hex = v:match("^#(%x+)$")
  return hex ~= nil and (#hex == 6 or #hex == 8)
end

local function colours()
  local given, out = section(cfg, "colors"), {}
  for part, defaults in pairs(DEFAULT_COLORS) do
    local mine = section(given, part)
    out[part] = {}
    for key, default in pairs(defaults) do
      local v = mine[key]
      if v ~= nil and not is_colour(v) then
        msix.log.warn("config.toml: colors." .. part .. "." .. key .. " is not #RRGGBB or #RRGGBBAA, using " .. default)
      end
      out[part][key] = is_colour(v) and v or default
    end
  end
  return out
end

-- What the page needs to draw itself.
local page_config = {
  scale = number(general.scale, 1, 0.5, 2),
  status_position = choice(general.status_position, "bottom-center", POSITIONS),
  speedo_position = choice(general.speedo_position, "bottom-right", POSITIONS),
  speedo_offset_y = number(general.speedo_offset_y, 270, -1000, 1000),
  wallet_position = choice(general.wallet_position, "top-left", POSITIONS),
  margin = number(general.margin, 28, 0, 400),
  show_labels = boolean(general.show_labels, false),
  show_values = boolean(general.show_values, true),
  show_armour = boolean(general.show_armour, true),
  show_needs = boolean(general.show_needs, true),
  low_warning = number(general.low_warning, 20, 0, 100),
  unit = unit,
  max_speed = number(speedo.max_speed, unit == "kmh" and 260 or 160, 10, 1000),
  colors = colours(),
}

-- ---- per player ---------------------------------------------------------------------------------
local players = {}   -- session -> record of the character that session is playing

local function pct(v, max)
  if type(v) ~= "number" or type(max) ~= "number" or max <= 0 then return 0 end
  return math.max(0, math.min(100, math.ceil(v * 100 / max)))
end
local function clamp(v) return math.max(0, math.min(100, v)) end
-- health above its maximum (a buff) is shown too, up to 100 + 200
local function pct_over(v, max)
  if type(v) ~= "number" or type(max) ~= "number" or max <= 0 then return 0 end
  return math.max(0, math.min(300, math.ceil(v * 100 / max)))
end

local function save(p)
  if not p.loaded or not p.dirty then return end   -- never overwrite saved values we could not read
  local ok, err = pcall(msix.characters.data.set, {character_id = p.character_id, key = NEEDS_KEY,
                                                   value = {food = p.food, water = p.water}})
  if ok then p.dirty = false else msix.log.warn("could not save food and water:", err) end
end

local function new_record(character_id, now)
  local p = {character_id = character_id, food = 100, water = 100, stamina = 100, breath = 100, last = now,
             rest_until = 0, boost_until = 0, fast_ms = 0, drive_until = 0,
             next_slow = 0, next_save = now + SAVE_MS, next_send = 0}
  local ok, saved = pcall(msix.characters.data.get, {character_id = character_id, key = NEEDS_KEY})
  p.loaded = ok
  if ok and type(saved) == "table" then
    p.food = clamp(tonumber(saved.food) or 100)
    p.water = clamp(tonumber(saved.water) or 100)
  elseif not ok then
    msix.log.warn("could not load food and water:", saved)
  end
  return p
end

local function refresh_slow(p)
  local ok, v = pcall(msix.players.vitals, {character_id = p.character_id})
  if ok and type(v) == "table" then p.vitals = v end
  local seen, seat = pcall(msix.vehicles.seat_of, {character_id = p.character_id})
  p.seated = seen and seat ~= nil
  if money_on then p.cash, p.bank = money(p.character_id, "cash"), money(p.character_id, "bank") end
end

local function spend(p, amount, now)
  if amount <= 0 then return end
  if now < p.boost_until then amount = amount / 2 end   -- after food or drink, effort costs half
  p.stamina = clamp(p.stamina - amount)
  p.rest_until = now + pause_ms
end

-- The water surface at this place: a zone from config.toml, else the sea.
local function surface_at(x, y)
  for _, z in pairs(zones) do
    if type(z) == "table" and tonumber(z.x) and tonumber(z.y) and tonumber(z.surface_z) then
      local dx, dy, r = x - z.x, y - z.y, tonumber(z.radius) or 10
      if dx * dx + dy * dy <= r * r then return tonumber(z.surface_z) end
    end
  end
  return water_level
end

-- A jump is a quick rise that comes back down. Stairs and hills go up without falling back.
local function watch_jump(p, z, now)
  local prev, j = p.z, p.jump
  if j then
    j.peak = math.max(j.peak, z)
    if j.peak - j.base >= jump_height and z <= j.peak - 0.25 then
      spend(p, jump_cost, now)
      p.jump = nil
    elseif now - j.at > 1200 then
      p.jump = nil
    end
  elseif prev and z - prev >= 0.12 and z - prev < 3 then   -- 3 m in one sample is a teleport
    p.jump = {base = prev, peak = z, at = now}
  end
end

local function update(session, p, now)
  local dt = math.max(0, math.min(1000, now - p.last)) / 1000
  p.last = now
  if now >= p.next_slow then
    refresh_slow(p)
    p.next_slow = now + SLOW_MS
  end

  local ok, pose = pcall(msix.world.player_pose, {session = session})
  pose = ok and type(pose) == "table" and pose or {}
  local mps = tonumber(pose.speed_mps) or 0
  local x, y, z = tonumber(pose.x), tonumber(pose.y), tonumber(pose.z)
  local v = p.vitals or {}
  local dead = v.state == "dead"

  -- driving: a seat the server knows, or (for the game's own cars) driving speed kept up for a moment
  local falling = z and p.z and dt > 0 and math.abs(z - p.z) / dt > 8
  if mps >= auto_speed and not falling then p.fast_ms = p.fast_ms + dt * 1000 else p.fast_ms = 0 end
  if p.fast_ms >= ENTER_MS then p.drive_until = now + hold_ms end
  local driving = p.seated or now < p.drive_until

  local in_water, under = false, false
  if breath_on and z and not dead and not driving then
    local surface = surface_at(x or 0, y or 0)
    in_water = z <= surface + surface_margin
    under = z <= surface - under_depth
  end

  if z and not dead and not driving and not in_water and mps <= vehicle_speed then
    watch_jump(p, z, now)
  else
    p.jump = nil
  end
  p.z = z

  if not dead and dt > 0 then
    local food, water = p.food, p.water
    p.food = clamp(p.food - food_per_s * dt)
    p.water = clamp(p.water - water_per_s * dt)
    if p.food ~= food or p.water ~= water then p.dirty = true end
    if not driving and mps > sprint_speed and mps <= vehicle_speed then
      spend(p, drain * dt, now)
    elseif now >= p.rest_until then
      if p.stamina < 100 then p.stamina = math.min(100, p.stamina + regen * dt) end
    end
    if p.stamina > 100 then p.stamina = math.max(100, p.stamina - bonus_decay * dt) end   -- the extra fades
    p.breath = clamp(p.breath + (under and -breath_per_s or recover_per_s) * dt)
  elseif dead then
    p.breath = 100
  end
  if now >= p.next_save then
    save(p)
    p.next_save = now + SAVE_MS
  end

  local show_speed = speedo_on and (speed_show == "always"
    or (speed_show == "vehicle" and p.seated)
    or (speed_show == "auto" and driving)) or false

  local data = {
    visible = not p.hidden and now >= (p.suspend_until or 0),
    health = dead and 0 or pct_over(v.health, v.max_health),
    armour = pct(v.armor, v.max_armor),
    stamina = math.floor(p.stamina + 0.5),
    food = math.ceil(p.food),
    water = math.ceil(p.water),
    breath = math.ceil(p.breath),
    show_breath = breath_on and (in_water or p.breath < 100),
    speed = show_speed and math.floor(mps * UNIT_FACTOR + 0.5) or 0,
    show_speed = show_speed,
    cash = p.cash,
    bank = p.bank,
  }
  local key = table.concat({tostring(data.visible), data.health, data.armour, data.stamina, data.food, data.water,
                            data.breath, tostring(data.show_breath), data.speed, tostring(show_speed), tostring(p.cash), tostring(p.bank)}, ",")
  if now >= p.next_send or (key ~= p.sent and now >= (p.sent_at or 0) + SEND_MS) then
    local sent = pcall(msix.ui.emit, {to = session, name = "thelifers.hud.free.state", data = data})
    if sent then p.sent, p.sent_at, p.next_send = key, now, now + HEARTBEAT_MS end
  end
end

local function tick()
  local now = msix.time.now_ms()
  local playing = {}
  for _, s in ipairs(msix.session.list() or {}) do
    if s.state == "active" and s.character_id then
      playing[s.session] = true
      local p = players[s.session]
      if not p or p.character_id ~= s.character_id then   -- joined, or switched character
        if p then save(p) end
        p = new_record(s.character_id, now)
        players[s.session] = p
      end
      update(s.session, p, now)
    end
  end
  for session, p in pairs(players) do
    if not playing[session] then   -- left, or back at the character menu
      save(p)
      pcall(msix.ui.emit, {to = session, name = "thelifers.hud.free.state", data = {visible = false}})
      players[session] = nil
    end
  end
end

msix.timer.every(TICK_MS, tick)

-- Any resource can hide the HUD for a while (a menu, a cutscene, a full-screen page) by emitting
--   msix.emit("thelifers.hud.free.suspend", {session = <session>})
-- every second or so while it is open. The HUD comes back 2.5 s after the last event.
msix.on("thelifers.hud.free.suspend", function(e)
  local p = type(e) == "table" and players[e.session]
  if p then p.suspend_until = msix.time.now_ms() + 2500 end
end)

local function by_character(character_id)
  for session, p in pairs(players) do
    if p.character_id == character_id then return p, session end
  end
end

-- ---- events -------------------------------------------------------------------------------------
-- Food, water or a drink was taken: refill, and give its stamina boost.
local function nourish(p, effect, now)
  p.food = clamp(p.food + (tonumber(effect.food) or 0))
  p.water = clamp(p.water + (tonumber(effect.water) or 0))
  p.stamina = clamp_s(p.stamina + (tonumber(effect.stamina) or 0))
  local boost = tonumber(effect.boost_seconds) or 0
  if boost > 0 then p.boost_until = math.max(p.boost_until, now + boost * 1000) end
  p.dirty = true
  save(p)
end

msix.on("gameplay.player.vitals_changed", function(e)
  local p = by_character(e.character_id)
  if not p then return end
  local before = p.vitals and p.vitals.health
  p.vitals = {health = e.health, max_health = e.max_health, armor = e.armor, max_armor = e.max_armor, state = e.state}
  if before and e.health and e.health > before then   -- a heal: remember why, and count it if config.toml lists it
    p.last_heal = tostring(e.cause)
    local effect = heals[p.last_heal]
    if type(effect) == "table" then nourish(p, effect, msix.time.now_ms()) end
  end
end)

-- A punch that landed on a player (SixM does not report swings that miss, or hits on NPCs).
msix.on("sixm.combat.hit", function(e)
  if e.kind ~= "melee" then return end
  local p = by_character(e.attacker)
  if p then spend(p, punch_cost, msix.time.now_ms()) end
end)

msix.on("gameplay.player.respawned", function(e)
  local p = by_character(e.character_id)
  if not p then return end
  p.food, p.water = math.max(p.food, respawn_minimum), math.max(p.water, respawn_minimum)
  p.stamina, p.breath, p.dirty, p.next_slow = 100, 100, true, 0
  p.z, p.jump = nil, nil
end)

local function save_now(e)
  local p = e and e.character_id and by_character(e.character_id)
  if p then save(p) end
end
msix.on("session.character_deactivated", save_now)
msix.on("session.suspended", save_now)

-- roleplay.core's /use <item>: take one from the inventory, then refill.
msix.on("roleplay.item.use", function(e, info)
  if not info or info.source ~= "roleplay.core" then return end
  local effect, p = items[e.def_id], by_character(e.character_id)
  if type(effect) ~= "table" or not p then return end
  local ok, err = pcall(msix.inventory.remove, {item_id = e.item_id, quantity = 1})
  if not ok then msix.log.warn("could not use", e.def_id, err); return end
  nourish(p, effect, msix.time.now_ms())
end)

-- ---- the page asks for its colours and layout ---------------------------------------------------
msix.commands.register("thelifers-hud-free-ready", "UI method thelifers.hud.free.ready", function()
  msix.ui.call()   -- raises unless a page is calling
  return page_config
end)
msix.ui.register_method({method = "thelifers.hud.free.ready", command = "thelifers-hud-free-ready"})

-- For testing: set your own food and water. Players cannot run it unless you add "hud-needs" to
-- [player_commands] allowed in gameplay.toml. Remove it from there when you have finished testing.
msix.commands.register("hud-needs", "hud-needs <food 0-100> <water 0-100>", function(args)
  local p = players[args[1]]
  local food, water = tonumber(args[2]), tonumber(args[3])
  if not p then return "No character is playing on that session" end
  if not food or not water then return "Usage: hud-needs <food> <water>" end
  p.food, p.water, p.dirty = clamp(food), clamp(water), true
  save(p)
  return "Food " .. math.ceil(p.food) .. ", water " .. math.ceil(p.water)
end)

-- /hud: hide or show your own HUD, for the cinematic camera, screenshots and recording.
msix.commands.register("hud", "hud: hide or show the HUD", function(args)
  local p = players[args[1]]
  if not p then return "No character is playing on that session" end
  p.hidden = not p.hidden
  return p.hidden and "HUD hidden" or "HUD shown"
end)

-- For setting up config.toml: where you are and what the HUD sees.
msix.commands.register("hud-debug", "hud-debug: position, speed, seat and the last heal", function(args)
  local p = players[args[1]]
  if not p then return "No character is playing on that session" end
  local ok, pose = pcall(msix.world.player_pose, {session = args[1]})
  if not ok or type(pose) ~= "table" then return "You are not in the world yet" end
  return string.format("x %.1f, y %.1f, z %.2f, speed %.1f m/s, seat %s, last heal cause: %s", pose.x or 0, pose.y or 0,
                       pose.z or 0, pose.speed_mps or 0, p.seated and "yes" or "no", p.last_heal or "none yet")
end)
