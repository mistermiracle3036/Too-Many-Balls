-- Plain-Lua test for luajit (no engine), modeled on kanto_balls/tests/hook_harness.lua.
-- Fails on kanto_balls 0.9.36; passes once main.lua.patch is applied.
--
-- Usage:
--   luajit sleep_field_time_test.lua [kanto_balls_dir]
-- Example (from workspace root):
--   luajit exchange/inbox/sleep-time-159-antigravity/kanto_balls/sleep_field_time_test.lua Shop-Tools---Custom-Balls/kanto_balls

local root = arg[1] or "Shop-Tools---Custom-Balls/kanto_balls"

local passed, failed = 0, 0
local function check(name, cond, detail)
  if cond then
    passed = passed + 1
  else
    failed = failed + 1
    io.stderr:write("FAIL: " .. name .. (detail and (" (" .. tostring(detail) .. ")") or "") .. "\n")
  end
end

-- Engine stubs matching kanto_balls/tests/hook_harness.lua (Gen 2 Crystal).
local Bag = {
  add = function(save, id, qty)
    if (save.inventory[id] or 0) + (qty or 1) > 99 then return false end
    save.inventory[id] = (save.inventory[id] or 0) + (qty or 1)
    return true
  end,
  remove = function(save, id, qty)
    local left = (save.inventory[id] or 0) - (qty or 1)
    save.inventory[id] = left > 0 and left or nil
  end,
  capacity = function(_, pocket) return pocket == "BALL" and 12 or 20 end,
  slots = function() return 0 end,
  pocketOf = function() return "ITEM" end,
  pcAdd = function(save, id, qty)
    save.pcItems = save.pcItems or {}
    save.pcItems[id] = (save.pcItems[id] or 0) + (qty or 1)
    return true
  end,
}

local stubs = {
  ["src.inventory.Bag"] = Bag,
  ["src.mods.Runtime"] = { reportError = function() end, emit = function() end },
  ["src.core.GameVersion"] = {
    generation = function() return 2 end,
    get = function() return "crystal" end,
    engine = function() return "gs" end,
  },
  ["src.inventory.ItemEffects"] = {
    BALLS = { POKE_BALL = true, GREAT_BALL = true, ULTRA_BALL = true, MASTER_BALL = true, SAFARI_BALL = true },
  },
  ["src.pokemon.Pokemon"] = { heal = function(mon) mon.hp = 999 end },
  ["src.pokemon.Boxes"] = { COUNT = 12, ensure = function(save) save.boxes = save.boxes or {}; return save.boxes end },
  ["src.core.gen2.FlagIds"] = {
    events = function() return { EVENT_GAVE_KURT_APRICORNS = 43 } end,
    engine = function() return {} end,
  },
  ["src.core.gen2.Boxes"] = {
    NUM_BOXES = 14,
    box = function(save, index) save.boxes = save.boxes or {}; save.boxes[index] = save.boxes[index] or {}; return save.boxes[index] end,
    release = function() return false end,
    releaseFromParty = function() return false end,
  },
  ["src.battle.gen2.Mon"] = {
    vanillaShiny = function() return false end,
    vanillaGender = function() return "male" end,
    new = function(_, species, level) return { species = species, level = level } end,
  },
  ["src.battle.BattleState"] = { ballMissMessage = function() return "vanilla miss" end },
  ["src.ui.gen2.Chrome"] = setmetatable({
    fitScale = function() return 1 end,
    fitScaleFor = function() return 1 end,
    fitOrigin = function() return 0, 0 end,
    fitOriginFor = function() return 0, 0 end,
    number = function(v) return tostring(v) end,
    money = function(v) return "Y" .. tostring(v) end,
    wrap = function(text) return { tostring(text) } end,
    throughPalette = function() return {} end,
    rawPalette = function() return {} end,
    paletteGlyphs = function() return {} end,
  }, { __index = function() return function() end end }),
  ["src.ui.Screens"] = { push = function() return {} end },
  ["src.ui.gen2.BattleState"] = {
    ballPalette = function() return "PAL_BATTLE_OB_GRAY" end,
    animForMove = function(_, move) return move end,
    useItem = function() end,
  },
  ["src.world.gen2.World"] = {
    useFieldItem = function() return nil end,
    startScriptedBattle = function(_, record, wild) return record, wild end,
    tryWildEncounter = function(_, inside) if inside then inside() end return true end,
    tryFishing = function(_, inside) if inside then inside() end return true end,
    updateFishing = function() end,
    rockMonEncounter = function(_, index) return index or 0 end,
    tryHeadbutt = function(_, inside) if inside then inside() end return "battle" end,
    sweetScentEncounter = function(_, inside) if inside then inside() end return true end,
  },
  ["src.ui.gen2.ItemPcMenu"] = { pcAdd = function() return false end },
  ["src.battle.gen2.Battle"] = {
    tryEnemyFlee = function() return true end,
    moveEffectRecordFor = function() return nil end,
    useMove = function() end,
  },
  ["src.core.gen2.Roamers"] = { ALWAYS_FLEE = { RAIKOU = true, ENTEI = true }, OFTEN_FLEE = {}, SOMETIMES_FLEE = {} },
  ["src.world.gen2.FieldMoves"] = { hasBadge = function() return false end, isSurfing = function() return false end },
  ["src.core.Game2"] = { update = function() end },
  ["src.core.Game"] = { update = function() end },
  ["src.core.Sound"] = { play = function() end },
  ["src.ui.gen2.MartMenu"] = { completePurchase = function(self) self.message = { pages = {} } end },
}

for name, modTable in pairs(stubs) do
  package.preload[name] = function() return modTable end
end

local providers = {}
local function setLand(fn)
  if not fn then
    providers.living_with_the_land = nil
  else
    providers.living_with_the_land = {
      exports = { living_with_the_land = { fieldClock = fn } },
    }
  end
end

local hooks, events, saveStore = {}, {}, {}
local worldLive = {
  tod = "DAY",
  daytime = "DAY",
  map = { def = { environment = "ROUTE" } },
}
local fakeGame = {
  save = { inventory = {}, dailyReset = { day = 5 }, player = { money = 1000, badges = {} } },
  data = { items = {}, gen2Constants = { eventFlagOrder = { [44] = "EVENT_GAVE_KURT_APRICORNS" } } },
}

local registry = { register = function() end, patch = function() end, override = function() end, remove = function() end }
local mod = {
  id = "kanto_balls",
  path = root,
  game = fakeGame,
  world = {
    overworld = function() return worldLive end,
    getFlag = function() return false end,
    setFlag = function() end,
    queueScript = function() return true end,
    warpTo = function() return true end,
    spawnNpc = function() return "npc" end,
    removeNpc = function() return true end,
    npc = function() return nil end,
  },
  content = setmetatable({}, { __index = function() return registry end }),
  exports = {},
  -- Correction on intake: CANON BALL SET is default-on and the DUSK BALL
  -- is only this mod's ball with it on (main.lua:208). Answering false to
  -- every option turned it off, so every rate stayed 45 before AND after.
  options = { define = function() end,
    get = function(_, key) if key == "canon_balls" then return true end return false end },
  events = { on = function(_, k, f) events[k] = events[k] or {}; table.insert(events[k], f) end },
  hooks = { wrap = function(_, k, f) hooks[k] = f end },
  log = { info = function() end, warn = function() end, error = function() end },
  find = function(id) return providers[id] end,
  read = function(_, rel)
    local h = assert(io.open(root .. "/" .. rel, "rb"))
    local s = h:read("*a"); h:close(); return s
  end,
  save = {
    get = function(_, k) return saveStore[k] end,
    set = function(_, k, v) saveStore[k] = v end,
  },
}

local init = assert(loadfile(root .. "/main.lua"))()
init(mod)

local catchRateHook = assert(hooks["catch.rate"], "catch.rate hook registered")
local function runDusk(o)
  local baseRate = o.catchRate or 45
  o.catchRate = baseRate
  catchRateHook(function(_, _, _, opts) return false, opts.catchRate end, "DUSK_BALL", o.mon, o.def, o)
  return o.catchRate
end

-- 1. Done means (1): event noon (world.tod="DAY") + field 19:00 (battle.timeOfDay=2) -> DUSK BALL gets x3 in grass.
worldLive.tod = "DAY"
worldLive.daytime = "DAY"
worldLive.map = { def = { environment = "ROUTE" } }
local r1 = runDusk({ catchRate = 45, battle = { timeOfDay = 2 } })
check("event noon + field 19:00 (battle.timeOfDay=2): DUSK BALL gets x3 in grass", r1 == 135, "rate=" .. tostring(r1))

-- 2. Done means (2a): event night (world.tod="NITE") + field noon (battle.timeOfDay=1) -> NO x3 outdoors.
worldLive.tod = "NITE"
worldLive.daytime = "NITE"
worldLive.map = { def = { environment = "ROUTE" } }
local r2 = runDusk({ catchRate = 45, battle = { timeOfDay = 1 } })
check("event night + field noon (battle.timeOfDay=1): no x3 outdoors", r2 == 45, "rate=" .. tostring(r2))

-- 3. Done means (2b): event night + field noon (battle.timeOfDay=1) -> x3 in a dark cave.
worldLive.tod = "NITE"
worldLive.daytime = "DAY"
worldLive.map = { def = { environment = "CAVE" } }
local r3 = runDusk({ catchRate = 45, battle = { timeOfDay = 1 } })
check("event night + field noon (battle.timeOfDay=1): x3 in CAVE", r3 == 135, "rate=" .. tostring(r3))

-- 4. Fallback when battle.timeOfDay is absent:
--    (a) Land fieldClock returns NITE while world.tod is DAY -> x3.
worldLive.tod = "DAY"
worldLive.daytime = "DAY"
worldLive.map = { def = { environment = "ROUTE" } }
setLand(function() return { version = 1, shifted = true, minutes = 1140, hour = 19, minute = 0, period = "NITE", eventMinutes = 720, offset = 420 } end)
local r4a = runDusk({ catchRate = 45, battle = {} })
check("no battle.timeOfDay + fieldClock=NITE: x3 in grass", r4a == 135, "rate=" .. tostring(r4a))

--    (b) Land absent -> falls back to world.tod (DAY -> no x3; NITE -> x3).
setLand(nil)
local r4b = runDusk({ catchRate = 45, battle = {} })
check("no battle.timeOfDay + Land absent + world.tod=DAY: no x3", r4b == 45, "rate=" .. tostring(r4b))
worldLive.tod = "NITE"
local r4c = runDusk({ catchRate = 45, battle = {} })
check("no battle.timeOfDay + Land absent + world.tod=NITE: x3", r4c == 135, "rate=" .. tostring(r4c))

--    (c) fieldClock returns nil -> falls back to world.tod (DAY -> no x3).
worldLive.tod = "DAY"
setLand(function() return nil end)
local r4d = runDusk({ catchRate = 45, battle = {} })
check("no battle.timeOfDay + fieldClock=nil + world.tod=DAY: no x3", r4d == 45, "rate=" .. tostring(r4d))

-- 5. Stays unchanged: Kurt's daily stock (save.dailyReset.day) is untouched by fieldClock shift.
local kurtStock = mod.exports._kurtStock
if type(kurtStock) == "function" then
  setLand(nil)
  local s1 = kurtStock(fakeGame.save)
  setLand(function() return { version = 1, shifted = true, minutes = 1140, hour = 19, minute = 0, period = "NITE", eventMinutes = 720, offset = 420 } end)
  local s2 = kurtStock(fakeGame.save)
  check("kurtStock unchanged by sleep (same day, same stock)",
    s1 == s2 and s1.day == 5 and #s1.items == 4)
end

-- 6. No save or clock field written by DUSK_BALL catch rate evaluation.
check("no clock or save field written by DUSK_BALL", saveStore.field_offset_v1 == nil)

print(string.format("kanto_balls sleep field time test: %d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
