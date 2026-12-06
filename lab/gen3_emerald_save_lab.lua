-- Pre-phone save test for Too Many Balls on Emerald (REQUESTS 1653), run
-- BEFORE any Gen 3 build.  Headless: the engine's own modkit harness, its
-- mod loader, Gen 3 item schema, bag, save serializer and .sav encoder.
-- No ROM, no game window.
--   cd engine && luajit ../Shop-Tools---Custom-Balls/lab/gen3_emerald_save_lab.lua
--
-- It checks the design in exchange/outbox/too-many-balls/gen3-round1-2026-12-06.md
-- section 5: fixed item numbers that a second mod cannot shift, a caught
-- Pokemon's ball surviving the save, a .sav export falling back to POKe BALL,
-- and the POKE_BALLS pocket grown by seven.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local Loader = require("src.mods.Loader")
local Version = require("src.core.GameVersion")
local Versions = require("src.import.gba.versions")
local Profile = require("src.core.game3.profile")

local PACK = (os.getenv("APPDATA") or "") .. "/pokemon-love2d/emerald/data/generated/gba/items/pack.lua"

local BALLS = {
  { "QUICK_BALL", 1108 }, { "DUSK_BALL", 1124 }, { "HEAL_BALL", 1140 }, { "DREAM_BALL", 1156 },
  { "CHERISH_BALL", 1172 }, { "MOON_BALL", 1188 }, { "FAST_BALL", 1204 },
}

local function ballsBody()
  local lines = { "local mod = ..." }
  for _, b in ipairs(BALLS) do
    lines[#lines + 1] = ([[mod.content.items:register("%s", { id = "%s", index = %d, name = "%s", price = 1000, pocket = "POKE_BALLS" })]])
      :format(b[1], b[1], b[2], (b[1]:gsub("_", " ")))
    lines[#lines + 1] = ([[mod.content.balls:register("%s", { multiplier = 10 })]]):format(b[1])
  end
  return table.concat(lines, "\n")
end

local function manifest(id)
  return ('{"id":"%s","name":"%s","version":"1.0.0","api":2,"games":["gen3"],"entry":"main.lua"}')
    :format(id, id)
end

local function boot(withDummy)
  Version.set("emerald")
  Versions.select("emerald")
  Profile.reset()
  T.sdk.captureRuntime()
  local files = {
    ["mods/kanto_balls/manifest.json"] = manifest("kanto_balls"),
    ["mods/kanto_balls/main.lua"] = ballsBody(),
  }
  if withDummy then
    -- Another mod's items, no fixed index, sorting BEFORE ours: the case
    -- where first-free numbering would shift ours if we had no index.
    files["mods/aaa_other/manifest.json"] = manifest("aaa_other")
    files["mods/aaa_other/main.lua"] = [[
local mod = ...
mod.content.items:register("AAA_THING", { id = "AAA_THING", name = "AAA THING", price = 10, pocket = "ITEMS" })
mod.content.items:register("ABC_THING", { id = "ABC_THING", name = "ABC THING", price = 10, pocket = "ITEMS" })
]]
  end
  local data = T.sdk.gen3Data()
  -- The real Emerald item table from the game's own imported cache, so our
  -- numbers sit among Emerald's real ones, exactly as in the game, where
  -- data.gen3Items IS ItemsData (src/core/Game3.lua:318).
  local ItemsData = require("src.core.game3.items_data")
  local f = assert(io.open(PACK, "rb"), "Emerald item pack not found: " .. PACK)
  local src = f:read("*a"); f:close()
  local pack = assert(load(src, "@pack.lua", "t", {}))()
  ItemsData.installPack(pack)
  data.gen3Items = ItemsData
  local loader = Loader.new({ fs = T.sdk.memfs(files), generation = 3, version = "emerald", dev = true })
  local ok, err = pcall(loader.load, loader, data)
  T.check(ok, "loads" .. (withDummy and " with another mod" or "") .. ": " .. tostring(err))
  T.eq(loader.mods.kanto_balls and loader.mods.kanto_balls.failed, nil, "kanto_balls stays loaded")
  for _, e in ipairs(loader.errors or {}) do print("  loader error: " .. tostring(e)) end
  local Compat = require("src.mods.Gen3Compat")
  Compat.applyMerged({ data = data, options = {} })
  return data
end

local Schemas = require("src.mods.Schemas")
local Catching = require("src.core.game3.battle.catching")

-- 1. Fixed numbers, alone and with another mod's items loaded first.
for _, withDummy in ipairs({ false, true }) do
  local data = boot(withDummy)
  for _, b in ipairs(BALLS) do
    local num = Schemas.gen3View.itemNum(data.gen3Items, b[1])
    T.eq(num, b[2], b[1] .. " number" .. (withDummy and " with another mod" or ""))
    T.check(num and Catching.isBall(num), b[1] .. " is a ball")
    T.eq(num and num % 16, 4, b[1] .. " number reads as POKe BALL in 4 bits")
  end
  T.sdk.restoreRuntime()
end

-- 2. Bag, pocket and the save, on the loaded game.
local data = boot(false)
local ItemsData = require("src.core.game3.items_data")
local Bag = require("src.core.game3.bag")
ItemsData.applyProfile("emerald")
local DUSK = BALLS[2][2]
T.eq(ItemsData.pocketOf(DUSK), "POKE_BALLS", "DUSK BALL goes in the POKE_BALLS pocket")
local cap = ItemsData.CAPACITY.POKE_BALLS
T.eq(cap, 16, "Emerald's own POKE_BALLS pocket holds 16")

local bag = Bag.new()
for n = 1, 12 do T.check(Bag.add(bag, n, 1), "native ball " .. n .. " fits") end
local fitted = 0
for _, b in ipairs(BALLS) do if Bag.add(bag, b[2], 1) then fitted = fitted + 1 end end
T.eq(fitted, 4, "without the pocket grown, only 4 of the 7 fit")
local before = 0
for _, s in ipairs(bag.pockets.POKE_BALLS or {}) do before = before + (s.count or s.qty or 1) end

ItemsData.CAPACITY.POKE_BALLS = cap + #BALLS   -- what the design's applyProfile wrap does
for _, b in ipairs(BALLS) do Bag.add(bag, b[2], 1) end
T.eq(#(bag.pockets.POKE_BALLS or {}), 19, "grown pocket holds all 12 natives and the 7")
for _, b in ipairs(BALLS) do T.check(Bag.has(bag, b[2], 1), b[1] .. " is in the bag") end
T.check(Bag.add(bag, DUSK, 5), "a stack of an existing kind still adds when the pocket is full of kinds")

-- 3. The JSON save: bag and a Pokemon caught in DUSK BALL read back.
local S = require("src.core.SaveSerializer")
local save = { bag = bag, party = { { species = 1, level = 5, pokeball = DUSK, personality = 1, otId = 2,
  exp = 135, moves = { 33 }, pp = { 35 }, hp = 20, nickname = "", ivs = {}, evs = {} } } }
local back = S.decode(S.encode(save))
T.check(back and back.party[1].pokeball == DUSK, "caught ball survives the JSON save")
local dusk
for _, s in ipairs(back.bag.pockets.POKE_BALLS) do if s.id == DUSK then dusk = s end end
T.check(dusk ~= nil, "DUSK BALL survives in the saved bag")
local SchemaFR = require("src.core.game3.save_schema_firered")
local m = { pokeball = DUSK }
SchemaFR.ensureMonBall(m)
T.eq(m.pokeball, DUSK, "the save schema keeps a mod ball number")

-- 4. A .sav export writes 4 bits: our number must come out as POKe BALL.
local okG, Gen3Save = pcall(require, "src.save_convert.Gen3Save")
if okG and Gen3Save.encodeBoxMon and Gen3Save.decodeBoxMon then
  local okE, raw = pcall(Gen3Save.encodeBoxMon, back.party[1])
  local okD, mon = false, nil
  if okE then okD, mon = pcall(Gen3Save.decodeBoxMon, raw) end
  T.check(okE and okD and type(mon) == "table", ".sav encode/decode of the mon: "
    .. tostring(okE and (okD and type(mon)) or raw) .. " raw " .. tostring(okE and #raw))
  if okE and okD and type(mon) == "table" then T.eq(mon.pokeball, 4, ".sav export reads POKe BALL") end
else
  T.check(false, "Gen3Save encoder not reachable: " .. tostring(Gen3Save))
end

T.sdk.restoreRuntime()
T.finish("too many balls emerald save lab")
