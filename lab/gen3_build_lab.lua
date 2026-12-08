-- Build test for Too Many Balls on Emerald: the REAL mod files (manifest,
-- main.lua, lib/) booted on the engine's own loader over Emerald's real
-- item table and cache.  Headless, no ROM, no game window.
--   cd engine && luajit ../Shop-Tools---Custom-Balls/lab/gen3_build_lab.lua
-- Covers: numbers and records, each catch rule, the HEAL heal, the pocket
-- growth, the shelves, the throw-art ids, and the art bake against the
-- recipe.  Not covered: drawing (no love here) and a real battle.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local Loader = require("src.mods.Loader")
local Version = require("src.core.GameVersion")
local Versions = require("src.import.gba.versions")
local Profile = require("src.core.game3.profile")

local APP = (os.getenv("APPDATA") or "") .. "/pokemon-love2d/emerald/"
local MOD = "../Shop-Tools---Custom-Balls/kanto_balls/"

local function readFile(p)
  local f = io.open(p, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close()
  return s
end

-- The engine cache, served from the game's own imported files.
package.loaded["src.core.game3.dataset"] = {
  cache = function()
    return { read = function(_, rel) return readFile(APP .. rel) end }
  end,
}

local files = {}
for _, rel in ipairs({ "manifest.json", "main.lua", "lib/gen3.lua", "lib/gen3_ball_art.lua",
    "lib/item_overflow.lua", "lib/pc_nolimit.lua" }) do
  files["mods/kanto_balls/" .. rel] = assert(readFile(MOD .. rel), "missing " .. rel)
end

Version.set("emerald")
Versions.select("emerald")
Profile.reset()
T.sdk.captureRuntime()
local data = T.sdk.gen3Data()
local ItemsData = require("src.core.game3.items_data")
local pack = assert(load(assert(readFile(APP .. "data/generated/gba/items/pack.lua")), "@pack", "t", {}))()
ItemsData.installPack(pack)
data.gen3Items = ItemsData
local loader = Loader.new({ fs = T.sdk.memfs(files), generation = 3, version = "emerald", dev = true })
local ok, err = pcall(loader.load, loader, data)
T.check(ok, "loads: " .. tostring(err))
T.eq(loader.mods.kanto_balls and loader.mods.kanto_balls.failed, nil, "kanto_balls stays loaded")
for _, e in ipairs(loader.errors or {}) do print("  loader error: " .. tostring(e)) end
require("src.mods.Gen3Compat").applyMerged({ data = data, options = {} })
local EX = loader.exports.kanto_balls or {}
T.eq(EX.version, "0.9.31", "exports carry the version")

local Schemas = require("src.mods.Schemas")
local Catching = require("src.core.game3.battle.catching")
local NUM = {
  QUICK_BALL = 1108, DUSK_BALL = 1124, HEAL_BALL = 1140, DREAM_BALL = 1156,
  CHERISH_BALL = 1172, MOON_BALL = 1188, FAST_BALL = 1204,
}
local PRICE = { QUICK_BALL = 1000, DUSK_BALL = 1000, HEAL_BALL = 300, DREAM_BALL = 1000,
  CHERISH_BALL = 0, MOON_BALL = 1200, FAST_BALL = 1000 }
local pokeInfo = ItemsData.info(4)

-- 1. Records.
for id, n in pairs(NUM) do
  T.eq(Schemas.gen3View.itemNum(data.gen3Items, id), n, id .. " number")
  T.check(Catching.isBall(n), id .. " is a ball")
  local info = ItemsData.info(n)
  T.check(info ~= nil, id .. " has an item record")
  if info then
    T.eq(tonumber(info.price), PRICE[id], id .. " price")
    T.eq(ItemsData.pocketOf(n), "POKE_BALLS", id .. " pocket")
    T.eq(tonumber(info.battleUsage), tonumber(pokeInfo and pokeInfo.battleUsage), id .. " usable in battle like a POKe BALL")
  end
  T.eq(EX.gen3Items and EX.gen3Items[id], n, id .. " in exports.gen3Items")
end

-- 2. Catch rules (x10).  The clock is stubbed so the test does not depend
-- on the hour it runs at.
-- 0.9.30 (REQUESTS 2255 #5): the HOST clock and the GAME clock (host plus
-- the save's offset, calcLocalTime) are stubbed apart; `hour` is the game's.
local hour, clock, hostHour = 12, true, 12
package.loaded["src.core.game3.rtc"] = {
  enabled = function() return clock end,
  getInfo = function() return { hour = hostHour } end,
  calcLocalTime = function() return { hours = hour, minutes = 0, seconds = 0, days = 0 } end,
}
local BattleBg = require("src.core.game3.battle.bg")
local CAVE = BattleBg.TERRAIN.CAVE
local GRASS = BattleBg.TERRAIN.GRASS
T.check(CAVE ~= nil and CAVE ~= GRASS, "Emerald has a CAVE terrain id")
local function mult(id, foe, st) return Catching.ballMultiplier(NUM[id], foe or {}, st or {}, {}) end
local plain = { species = 1, mon = { species = 1, level = 5 } }       -- Bulbasaur
T.eq(mult("QUICK_BALL", plain, { turn = 1 }), 40, "QUICK first turn x4")
T.eq(mult("QUICK_BALL", plain, { turn = 2 }), 10, "QUICK second turn x1")
T.eq(mult("QUICK_BALL", plain, {}), 10, "QUICK unknown turn x1 (fails closed)")
T.eq(mult("DUSK_BALL", plain, { terrain = GRASS }), 10, "DUSK noon in grass x1")
T.eq(mult("DUSK_BALL", plain, { terrain = CAVE }), 30, "DUSK in a cave x3")
hour = 21
T.eq(mult("DUSK_BALL", plain, { terrain = GRASS }), 30, "DUSK at 21:00 x3")
hour = 3
T.eq(mult("DUSK_BALL", plain, { terrain = GRASS }), 30, "DUSK at 03:00 x3")
hour = 4
T.eq(mult("DUSK_BALL", plain, { terrain = GRASS }), 10, "DUSK at 04:00 x1")
hour, clock = 21, false
T.eq(mult("DUSK_BALL", plain, { terrain = GRASS }), 10, "DUSK with no clock x1")
clock, hour = true, 12
hostHour = 21
T.eq(mult("DUSK_BALL", plain, { terrain = GRASS }), 10, "DUSK reads the game's noon, not the host's 21:00")
hour, hostHour = 21, 12
T.eq(mult("DUSK_BALL", plain, { terrain = GRASS }), 30, "DUSK reads the game's 21:00, not the host's noon")
hour = 12
-- 0.9.30 (REQUESTS 2255 #10): a custom throw counts in the POKe BALL slot
-- the TV reports read, once, however often the odds are asked.
do
  local st = { battleResults = { catchAttempts = { [NUM.QUICK_BALL - 1] = 1, [3] = 2 } } }
  mult("QUICK_BALL", plain, st)
  mult("QUICK_BALL", plain, st)
  T.eq(st.battleResults.catchAttempts[3], 3, "a QUICK throw counts as a POKe BALL throw")
  T.eq(st.battleResults.catchAttempts[NUM.QUICK_BALL - 1], nil, "the off-table slot is emptied")
end
-- 0.9.31 (REQUESTS 2255 #6): a trade sends a custom-ball catch as a POKe
-- BALL, and leaves the player's own mon alone.
do
  local Protocol = require("src.link.Protocol")
  T.check(Protocol._kbOriginals and Protocol.packMon3 ~= Protocol._kbOriginals.packMon3,
    "the trade packer is wrapped")
  local mon = { species = 1, level = 5, pokeball = NUM.DUSK_BALL, personality = 1, otId = 1 }
  local okP, packed = pcall(Protocol.packMon3, mon)
  T.check(okP, "packMon3 ran in the lab: " .. tostring(packed))
  if okP then
    T.eq(packed.pokeball, 4, "a DUSK BALL catch trades as a POKe BALL")
    T.eq(mon.pokeball, NUM.DUSK_BALL, "the player's mon keeps its DUSK BALL")
    local vanilla = { species = 1, level = 5, pokeball = 2, personality = 1, otId = 1 }
    T.eq(Protocol.packMon3(vanilla).pokeball, 2, "an ULTRA BALL catch trades unchanged")
  end
end
-- 0.9.31 (REQUESTS 2255 #1 #2): the exported copy carries POKe BALLS where
-- the custom Balls were; the save itself is untouched.
do
  local copyFn = EX._gen3ExportCopy
  T.check(type(copyFn) == "function", "export copy exported for the lab")
  local G3S = require("src.save_convert.Gen3Save")
  local codec = G3S.forVersion("emerald")
  T.check(codec._kbOriginals and codec.exportPort ~= codec._kbOriginals.exportPort,
    "the Emerald export is wrapped")
  if type(copyFn) == "function" then
    local pocket = { { id = 4, qty = 95 }, { id = NUM.QUICK_BALL, qty = 10 },
      { id = "DUSK_BALL", qty = 3 }, { id = 2, qty = 1 } }
    local pc = { { id = NUM.HEAL_BALL, count = 5 }, { id = 13, count = 2 } }
    local save = { bag = { pockets = { POKE_BALLS = pocket } }, storage = { items = pc, boxes = {} } }
    local out = copyFn(save)
    local p = out.bag.pockets.POKE_BALLS
    T.eq(#p, 3, "bag: POKe stack, ULTRA, one new POKe stack (" .. #p .. ")")
    T.eq(p[1].qty, 99, "bag: the POKe BALL stack fills to 99")
    T.eq(p[2].id, 2, "bag: the ULTRA BALL keeps its place")
    T.eq(p[3].id, 4, "bag: the rest start a new POKe BALL stack")
    T.eq(p[3].qty, 9, "bag: 95 + 13 = 99 + 9, nothing lost")
    local q = out.storage.items
    T.eq(#q, 2, "PC: one other item and one POKe BALL stack")
    T.eq(q[2].id, 4, "PC: HEAL BALLS become POKe BALLS")
    T.eq(q[2].qty, 5, "PC: all five")
    T.eq(#pocket, 4, "the save's own pocket is untouched")
    T.eq(pocket[1].qty, 95, "the save's own POKe stack is untouched")
    T.eq(pocket[2].id, NUM.QUICK_BALL, "the save keeps its QUICK BALLS")
    T.eq(save.storage.items[1].id, NUM.HEAL_BALL, "the save keeps its PC HEAL BALLS")
    T.check(out.storage.boxes == save.storage.boxes, "boxes pass through")
  end
  -- End to end: the engine's own .sav export (SaveConvert.exportSav, the
  -- path the menu uses) on the imported Emerald cache, then its own import.
  -- The cartridge must hold no item over Emerald's ITEMS_COUNT.
  local SaveConvert = require("src.save_convert.SaveConvert")
  local appdata = os.getenv("APPDATA")
  local dir = appdata and (appdata:gsub("\\", "/") .. "/pokemon-love2d/emerald")
  if dir then SaveConvert.setGen3CacheDir("emerald", dir) end
  local port = {
    bag = { pockets = { POKE_BALLS = { { id = 4, qty = 5 }, { id = NUM.QUICK_BALL, qty = 10 } } } },
    storage = { items = { { id = NUM.HEAL_BALL, qty = 3 } }, boxes = {} },
    party = {}, map = "EM_LITTLEROOT_TOWN", x = 10, y = 10, facing = "down",
  }
  local okX, bytes, note = pcall(SaveConvert.exportSav, port, "emerald", nil)
  if not (okX and type(bytes) == "string") then
    print("  NOT RUN end-to-end export: " .. tostring(okX and note or bytes))
  else
    local okI, back = pcall(SaveConvert.importSav, bytes, nil, "emerald")
    T.check(okI and type(back) == "table", "the exported cartridge imports: " .. tostring(back))
    if okI and type(back) == "table" then
      local maxId, poke = 0, 0
      local function scan(list)
        for _, it in ipairs(type(list) == "table" and list or {}) do
          local n = tonumber(it.id) or ItemsData.toNumericId(it.id) or 0
          if n > maxId then maxId = n end
          if n == 4 then poke = poke + (tonumber(it.qty or it.count) or 0) end
        end
      end
      for _, list in pairs((back.bag and back.bag.pockets) or {}) do scan(list) end
      scan(back.storage and back.storage.items)
      T.check(maxId > 0 and maxId < 1108, "no custom item number on the cartridge (max " .. maxId .. ")")
      T.eq(poke, 18, "5 + 10 QUICK + 3 HEAL arrive as 18 POKe BALLS")
    end
  end
end
T.eq(mult("DREAM_BALL", { species = 1, status = "SLP", mon = { species = 1 } }), 40, "DREAM asleep x4")
T.eq(mult("DREAM_BALL", plain), 10, "DREAM awake x1")
T.eq(mult("FAST_BALL", { species = 101, mon = { species = 101, level = 30 } }), 40, "FAST on Electrode x4")
T.eq(mult("FAST_BALL", plain), 10, "FAST on Bulbasaur x1")
T.eq(mult("MOON_BALL", { species = 35, mon = { species = 35, level = 10 } }), 40, "MOON on Clefairy x4")
T.eq(mult("MOON_BALL", plain), 10, "MOON on Bulbasaur x1")
T.eq(mult("HEAL_BALL", plain), 10, "HEAL plain x1")
T.eq(mult("CHERISH_BALL", plain), 10, "CHERISH plain x1")
T.eq(Catching.ballMultiplier(2, plain, {}, {}), 20, "native ULTRA BALL unchanged")
local foe = { species = 1, mon = { species = 1, level = 5, hp = 20, maxHp = 20 } }
T.check(Catching.catchOdds(NUM.QUICK_BALL, foe, { turn = 1 }, {}) > Catching.catchOdds(4, foe, { turn = 1 }, {}),
  "QUICK's boost reaches the catch odds")

-- 3. HEAL BALL heals the caught Pokemon.
local healed = { species = 1, hp = 1, maxHp = 20, status = "PSN", moves = { 33 }, pp = { 0 }, maxPp = { 35 } }
require("src.mods.Runtime").emit("pokemon.caught", { mon = healed, ballId = NUM.HEAL_BALL, ball = "HEAL_BALL" })
T.eq(healed.hp, 20, "HEAL BALL restores HP")
T.eq(healed.status, nil, "HEAL BALL clears status")
T.eq(healed.pp[1], 35, "HEAL BALL restores PP")
local other = { species = 1, hp = 1, maxHp = 20 }
require("src.mods.Runtime").emit("pokemon.caught", { mon = other, ballId = NUM.DUSK_BALL, ball = "DUSK_BALL" })
T.eq(other.hp, 1, "another ball does not heal")

-- 4. The pocket grows by 7, once, however often the profile is applied.
ItemsData.applyProfile("emerald")
T.eq(ItemsData.CAPACITY.POKE_BALLS, 23, "POKE_BALLS pocket holds 23")
ItemsData.applyProfile("emerald")
T.eq(ItemsData.CAPACITY.POKE_BALLS, 23, "a second applyProfile does not grow it twice")

-- 5. Shelves.
local Marts = require("src.core.game3.marts")
local greatList = { 4, 3, 22, 14 }
Marts._byKey = {
  great = { items = greatList },
  ultra = { items = { 2, 21 } },
  plain = { items = { 4, 13, 14 } },
  decor = { items = { 1, 2, 3, 4 }, martType = "DECOR", kind = "decorations" },
}
local function has(list, n) for _, v in ipairs(list) do if v == n then return true end end return false end
local g = Marts.itemsFor("great")
for _, id in ipairs({ "HEAL_BALL", "QUICK_BALL", "DUSK_BALL", "DREAM_BALL", "MOON_BALL", "FAST_BALL" }) do
  T.check(has(g, NUM[id]), id .. " on a GREAT BALL shelf")
  T.check(has(Marts.itemsFor("ultra"), NUM[id]), id .. " on an ULTRA BALL shelf")
  T.check(not has(Marts.itemsFor("plain"), NUM[id]), id .. " not on an early shelf")
end
T.check(not has(g, NUM.CHERISH_BALL), "CHERISH is not sold")
T.eq(#g, 10, "great shelf: 4 own + 6 new")
T.eq(#greatList, 4, "the engine's own list is left unchanged")
T.eq(#Marts.itemsFor("decor"), 4, "decoration shop untouched")
T.eq(#Marts.itemsFor("great"), 10, "no duplicates on a second open")
Marts._byKey = nil

-- 6. Throw art ids, and the burst handed a POKe BALL.
local BallOpen = require("src.core.game3.battle.ball_open")
T.eq(BallOpen.ballIdForItem(NUM.QUICK_BALL), 1001, "QUICK throw id")
T.eq(BallOpen.ballIdForItem(NUM.FAST_BALL), 1007, "FAST throw id")
T.eq(BallOpen.ballIdForItem(4), 0, "POKe BALL throw id unchanged")
local seen
local realStart = BallOpen._kbOriginals.start
BallOpen._kbOriginals.start = function(_, _, _, item) seen = item end
BallOpen.start(1, 0, 0, NUM.DUSK_BALL)
T.eq(seen, 4, "the open burst gets a POKe BALL for our ball")
BallOpen.start(1, 0, 0, 3)
T.eq(seen, 3, "a native ball passes through")
BallOpen._kbOriginals.start = realStart

-- 7. Art: base from the cache, recipe applied, alpha kept.
local Rse = require("src.ui.game3.rse.bag_chrome")
local realManifest = Rse.manifest
Rse.manifest = function()
  return assert(load(assert(readFile(APP .. "data/generated/gba/rse/bag/manifest.lua")), "@m", "t", {}))()
end
local recipe = assert(load(readFile(MOD .. "lib/gen3_ball_art.lua"), "@r", "t", {}))()
for id in pairs(NUM) do
  local art = EX.gen3BallArt and EX.gen3BallArt(id)
  T.check(art ~= nil, id .. " art bakes")
  if art then
    T.eq(#art.throw, 16 * 48 * 4, id .. " throw size")
    T.eq(#art.icon, 24 * 24 * 4, id .. " icon size")
    for _, part in ipairs({ { "throw", 16 }, { "icon", 24 } }) do
      local bytes, w, bad, n = art[part[1]], part[2], 0, 0
      for rec in recipe.balls[id][part[1]]:gmatch("%x%x%x%x%x%x%x%x%x%x") do
        n = n + 1
        local x, y = tonumber(rec:sub(1, 2), 16), tonumber(rec:sub(3, 4), 16)
        local at = (y * w + x) * 4
        local r, gg, b = bytes:byte(at + 1, at + 3)
        if r ~= tonumber(rec:sub(5, 6), 16) or gg ~= tonumber(rec:sub(7, 8), 16)
            or b ~= tonumber(rec:sub(9, 10), 16) then bad = bad + 1 end
      end
      T.check(n > 0 and bad == 0, ("%s %s: %d recipe pixels, %d wrong"):format(id, part[1], n, bad))
    end
  end
end
T.eq(EX.gen3BallArt(NUM.DUSK_BALL) and #EX.gen3BallArt(NUM.DUSK_BALL).throw, 16 * 48 * 4, "art by item number too")
T.eq(EX.gen3BallArt("POKE_BALL"), nil, "no art for a ball that is not ours")
local dusk = EX.gen3BallArt("DUSK_BALL")
local quick = EX.gen3BallArt("QUICK_BALL")
T.check(dusk and quick and dusk.throw ~= quick.throw, "two balls bake different art")
-- Alpha is the base pixel's: transparent corners stay transparent.
T.eq(dusk and dusk.throw:byte(4), 0, "throw corner stays transparent")
T.eq(dusk and dusk.icon:byte(4), 0, "icon corner stays transparent")
-- The colour map is applied to opaque pixels only.
local swapped = EX._gen3Recolour(dusk.icon, function(r, g2, b) return b, g2, r end)
T.check(swapped ~= dusk.icon, "a colour map changes the picture")
T.eq(swapped:sub(1, 4), dusk.icon:sub(1, 4), "a colour map leaves transparent pixels")
Rse.manifest = realManifest

T.sdk.restoreRuntime()
T.finish("too many balls emerald build lab")
