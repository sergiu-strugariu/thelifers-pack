-- Offline tests:  sixm-server --test-resource resources/thelifers.hud.free
local function world(s, opts)
  opts = opts or {}
  local w = {speed = 0, z = 3, seat = nil, data = opts.data or {}, removed = {}, list = {
    {session = "s1", state = "active", character_id = "c1"}},
    vitals = {health = 150, max_health = 200, armor = 0, max_armor = 100, state = "alive"}}
  s:player({session = "s1", name = "Ada", character_id = "c1"})
  s:stub("session.list", function() return w.list end, "sessions.read")
  s:stub("players.vitals", function() return w.vitals end, "vitals.read")
  s:stub("world.player_pose", function() return {x = 0, y = 0, z = w.z, speed_mps = w.speed} end, "world.read")
  s:stub("vehicles.seat_of", function() return w.seat end, "vehicles.read")
  s:stub("characters.data.get", function(q) return w.data[q.character_id] end, "characters.data")
  s:stub("characters.data.set", function(q) w.data[q.character_id] = q.value; return true end, "characters.data")
  s:stub("inventory.remove", function(q) w.removed[#w.removed + 1] = q; return true end, "inventory.manage")
  s:stub("economy.balance", function(q) return {balance = q.kind == "cash" and 50000 or 250000} end, "economy.read")
  return w
end
local function hud(s)
  local m = s:messages({name = "thelifers.hud.free.state", to = "s1"})
  return m[#m] and m[#m].data
end
local function use(s, def_id, source)
  s:start()
  s.queue[#s.queue + 1] = {name = "roleplay.item.use", source = source or "roleplay.core",
                           payload = {character_id = "c1", item_id = "i1", def_id = def_id}}
  s:_deliver()
end

test("health, food, water and the speed reach the page", function(s)
  local w = world(s)
  w.speed = 10
  s:start(); s:advance(1400)
  local d = hud(s)
  test.eq({d.visible, d.health, d.food, d.water, d.speed, d.show_speed}, {true, 75, 100, 100, 36, true})
end)

test("running drains stamina; driving does not; resting restores it", function(s)
  local w = world(s)
  w.speed = 7
  s:start(); s:advance(5000)
  local tired = hud(s).stamina
  test.ok(tired < 70, "drained: " .. tired)
  w.speed = 0
  s:advance(5000)
  test.eq(hud(s).stamina, 100)
  w.speed, w.seat = 7, {vehicle_id = "v1"}
  s:advance(5000)
  test.eq(hud(s).stamina, 100)
end)

test("food and water fall over time and are saved", function(s)
  local w = world(s)
  s:start(); s:advance(5 * 60 * 1000)
  local d = hud(s)
  test.ok(d.food >= 91 and d.food <= 93, "food " .. d.food)
  test.ok(d.water >= 88 and d.water <= 90, "water " .. d.water)
  test.ok(w.data.c1 and w.data.c1.food < 93, "saved")
end)

test("saved values come back, and /use refills them", function(s)
  local w = world(s, {data = {c1 = {food = 10, water = 20}}})
  s:start(); s:advance(200)
  test.eq({hud(s).food, hud(s).water}, {10, 20})
  use(s, "water"); s:advance(200)
  test.eq({hud(s).water, hud(s).stamina, #w.removed}, {60, 130, 1})
  use(s, "sandwich"); s:advance(200)
  test.eq(hud(s).food, 45)
  use(s, "water", "someone.else"); s:advance(200)
  test.eq(#w.removed, 2, "only roleplay.core's event counts")
end)

test("leaving play hides the HUD and saves", function(s)
  local w = world(s)
  s:start(); s:advance(1000)
  w.list = {}
  s:advance(200)
  test.eq(hud(s), {visible = false})
  test.ok(w.data.c1, "saved")
end)

test("the page gets the colours; a mistyped one falls back", function(s)
  world(s)
  s:config({colors = {health = {fill = "red", track = "#112233"}}})
  local r = s:ui("thelifers.hud.free.ready", {}, "s1")
  test.ok(r.ok, r.message)
  test.eq({r.result.colors.health.fill, r.result.colors.health.track, r.result.colors.water.fill},
          {"#ff5c6c", "#112233", "#4fe0d0"})
end)

test("the test command sets food and water", function(s)
  world(s)
  s:start(); s:advance(200)
  test.eq(s:command("hud-needs", {"s1", "5", "6"}), "Food 5, water 6")
  s:advance(200)
  test.eq({hud(s).food, hud(s).water}, {5, 6})
end)

local function emit(s, name, payload)
  s.queue[#s.queue + 1] = {name = name, payload = payload, source = "server"}
  s:_deliver()
end
local function jump(s, w)
  for _, z in ipairs({3.4, 3.9, 4.0, 3.5, 3.0}) do w.z = z; s:advance(100) end
  s:advance(200)
end

test("a jump costs stamina; climbing stairs does not", function(s)
  local w = world(s)
  s:start(); s:advance(500)
  jump(s, w)
  test.ok(hud(s).stamina <= 92, "jumped: " .. hud(s).stamina)
  s:advance(3000)
  for i = 1, 20 do w.z = 3 + i * 0.2; s:advance(100) end
  test.eq(hud(s).stamina, 100)
end)

test("a punch that lands costs stamina; a shot does not", function(s)
  world(s)
  s:start(); s:advance(200)
  emit(s, "sixm.combat.hit", {kind = "firearm", attacker = "c1"}); s:advance(200)
  test.eq(hud(s).stamina, 100)
  emit(s, "sixm.combat.hit", {kind = "melee", attacker = "c1"}); s:advance(200)
  test.eq(hud(s).stamina, 94)
end)

test("the speedometer needs a vehicle", function(s)
  local w = world(s)
  w.speed = 4
  s:start(); s:advance(2000)
  test.eq(hud(s).show_speed, false, "running")
  w.seat = {vehicle_id = "v1"}; s:advance(1200)
  test.eq(hud(s).show_speed, true, "seated")
  w.seat, w.speed = nil, 0; s:advance(1500)
  test.eq(hud(s).show_speed, false, "out")
  w.speed = 20; s:advance(1500)
  test.eq(hud(s).show_speed, true, "a car the server did not spawn")
  w.speed = 0; s:advance(3000)
  test.eq(hud(s).show_speed, true, "held at a light")
  s:advance(3000)
  test.eq(hud(s).show_speed, false)
end)

test("breath shows in water, runs out under it and comes back", function(s)
  local w = world(s)
  s:start(); s:advance(300)
  test.eq(hud(s).show_breath, false)
  w.z = 0; s:advance(1000)
  test.eq({hud(s).show_breath, hud(s).breath}, {true, 100})
  w.z = -2; s:advance(15000)
  test.ok(hud(s).breath >= 45 and hud(s).breath <= 55, "half: " .. hud(s).breath)
  w.z = 3; s:advance(5000)
  test.eq({hud(s).show_breath, hud(s).breath}, {false, 100})
end)

test("a heal listed in config.toml counts as eating", function(s)
  local w = world(s, {data = {c1 = {food = 10, water = 10}}})
  s:config({heals = {snack = {food = 25}}})
  s:start(); s:advance(200)
  emit(s, "gameplay.player.vitals_changed", {character_id = "c1", health = 200, max_health = 200, armor = 0,
       max_armor = 100, state = "alive", cause = "snack"})
  s:advance(200)
  test.eq(hud(s).food, 35)
end)

test("/hud hides and shows", function(s)
  world(s)
  s:start(); s:advance(200)
  test.eq(s:command("hud", {"s1"}), "HUD hidden"); s:advance(300)
  test.eq(hud(s).visible, false)
  test.eq(s:command("hud", {"s1"}), "HUD shown"); s:advance(300)
  test.eq(hud(s).visible, true)
end)

test("cash and bank reach the page", function(s)
  world(s)
  s:stub("economy.balance", function(q) return {balance = q.kind == "cash" and 50000 or 250000} end, "economy.read")
  s:start(); s:advance(1400)
  local d = hud(s)
  test.eq({d.cash, d.bank}, {"$500.00", "$2,500.00"})
end)

test("the HUD keeps working if the bank cannot be read", function(s)
  world(s)
  s:stub("economy.balance", function() error("unavailable: down") end, "economy.read")
  s:start(); s:advance(1400)
  local d = hud(s)
  test.ok(d and d.visible, "still drawn")
  test.eq(d.cash, nil)
end)

test("another resource can hide the HUD with thelifers.hud.free.suspend", function(s)
  world(s)
  s:start(); s:advance(1400)
  test.eq(hud(s).visible, true)
  s:emit("thelifers.hud.free.suspend", {session = "s1"})
  s:advance(1200)
  test.eq(hud(s).visible, false)
  s:advance(4000)
  test.eq(hud(s).visible, true)
end)

test("a drink lifts stamina above 100 and the extra fades; health above its maximum is shown", function(s)
  local w = world(s)
  w.vitals.health = 250
  s:start(); s:advance(1400)
  test.eq(hud(s).health, 125)
  use(s, "water")
  s:advance(400)
  test.ok(hud(s).stamina > 100, "stamina above 100 after the drink")
  s:advance(30000)
  test.eq(hud(s).stamina, 100)
end)

test("/hud hides the HUD and shows it again", function(s)
  world(s)
  s:start(); s:advance(1400)
  s:command("hud", {"s1"})
  s:advance(400)
  test.eq(hud(s).visible, false)
  s:command("hud", {"s1"})
  s:advance(400)
  test.eq(hud(s).visible, true)
end)
