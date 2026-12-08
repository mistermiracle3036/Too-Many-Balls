-- Pre-phone save test for the tactical Balls and CASING SCRAP.
-- Runs the engine's own save writer and reader (src/core/SaveSerializer.lua)
-- over a save holding every new item id, in the Bag, the item PC and the
-- per-mod bucket, then reads it back and compares every value.
--   cd engine && luajit ../Shop-Tools---Custom-Balls/lab/save_roundtrip_tactical.lua
package.path = "./?.lua;" .. package.path
local S = require("src.core.SaveSerializer")

local NEW = { "CASING_SCRAP", "OVERCLOCK_CASING", "SPORT_BALL",   -- OVERCLOCK_CASING: 0.9.26; SPORT_BALL: 0.9.28
  "LURE_CAPSULE", "FILTER_CHIME" }                                   -- capsules: 0.9.32
for _, k in ipairs({ "SLAG", "FLASH", "LULL", "FROST", "EMBER", "BOUNCE", "AURA" }) do
  NEW[#NEW + 1] = k .. "_BALL"
  NEW[#NEW + 1] = k .. "_BALL_OC"
end

local fails, checks = 0, 0
local function check(ok, what)
  checks = checks + 1
  if not ok then fails = fails + 1; print("FAIL " .. what) end
end

-- An "old" save: what 0.9.17 wrote (no new ids, no owed keys).
local old = {
  inventory = { POKE_BALL = 5, DRIFT_BALL = 2, BLK_APRICORN = 3 },
  bagOrder = { "POKE_BALL", "DRIFT_BALL", "BLK_APRICORN" },
  pcItems = { ULTRA_BALL = 1 },
  modData = { kanto_balls = { caseGiven = true, lwlFirstCrafts = { DRIFT_BALL = true } } },
}
local oldBack = S.decode(S.encode(old))
check(oldBack and oldBack.inventory.DRIFT_BALL == 2 and oldBack.modData.kanto_balls.caseGiven == true,
  "0.9.17 save reads back")
check(oldBack and oldBack.modData.kanto_balls.tacticalScrapOwed == nil
  and oldBack.modData.kanto_balls.tacticalBrushOwed == nil, "old save has no owed keys (reads as 0)")

-- A save after this build: every new id in the Bag (99 and 1) and the PC,
-- owed scrap and berries, and a caught Pokemon in each new Ball.
local new = {
  inventory = {}, bagOrder = {}, pcItems = {},
  party = {},
  modData = { kanto_balls = { caseGiven = true, tacticalScrapOwed = 3, tacticalBrushOwed = 2,
    lwlCaseGiven = true, lwlKit = { RED_APRICORN = true, PNK_APRICORN = true },
    lureLeft = 3, chimeSteps = 120,   -- 0.9.32 capsules mid-use
    -- 0.9.29 Kurt's shelf: today's stock, one sold.
    kurtStock = { day = 7, items = {
      { id = "LEVEL_BALL", price = 1500, sold = 1 }, { id = "MOON_BALL", price = 1500 },
      { id = "FAST_BALL", price = 1500 }, { id = "CRADLE_BALL", price = 3500 } } } } },
  player = { money = 12345 },
}
for i, id in ipairs(NEW) do
  new.inventory[id] = (i % 2 == 0) and 99 or 1
  new.bagOrder[#new.bagOrder + 1] = id
  new.pcItems[id] = i
  new.party[#new.party + 1] = { species = "GEODUDE", level = 10, caughtBall = id }
end
local text = S.encode(new)
local back = S.decode(text)
check(back ~= nil, "new save decodes")
if back then
  for i, id in ipairs(NEW) do
    check(back.inventory[id] == new.inventory[id], "Bag " .. id)
    check(back.bagOrder[i] == id, "Bag order " .. id)
    check(back.pcItems[id] == i, "PC " .. id)
    check(back.party[i].caughtBall == id, "caughtBall " .. id)
  end
  check(back.modData.kanto_balls.tacticalScrapOwed == 3 and back.modData.kanto_balls.tacticalBrushOwed == 2,
    "owed scrap and berries survive")
  check(back.modData.kanto_balls.lwlKit.RED_APRICORN == true and back.modData.kanto_balls.lwlKit.PNK_APRICORN == true,
    "start kit record survives")
  check(back.modData.kanto_balls.lureLeft == 3 and back.modData.kanto_balls.chimeSteps == 120,
    "capsule counters survive")
  local ks = back.modData.kanto_balls.kurtStock
  check(ks and ks.day == 7 and #ks.items == 4 and ks.items[1].sold == 1 and ks.items[2].sold == nil
      and ks.items[4].id == "CRADLE_BALL" and ks.items[4].price == 3500, "Kurt's stock survives in order")
  check(back.player.money == 12345, "money survives a re-shell fee")
  check(S.encode(back) == text, "second write is byte-identical")
  -- 0.9.30 (REQUESTS 2255 #12): the bucket lives where Game2:adoptSave binds
  -- it (save.modData), and the Gen 2 loader's own Save.normalize keeps it.
  local okN, Save = pcall(require, "src.core.gen2.Save")
  if okN and Save.normalize then
    local okR, norm = pcall(Save.normalize, S.decode(text))
    norm = (okR and type(norm) == "table") and norm or nil
    check(norm and norm.modData and norm.modData.kanto_balls
      and norm.modData.kanto_balls.tacticalScrapOwed == 3
      and norm.modData.kanto_balls.kurtStock and norm.modData.kanto_balls.kurtStock.day == 7,
      "Save.normalize keeps the kanto_balls bucket (" .. tostring(okR and "ran" or norm) .. ")")
  else
    check(false, "src.core.gen2.Save did not load")
  end
end
print(("save_roundtrip_tactical: %d checks, %d failures"):format(checks, fails))
os.exit(fails == 0 and 0 or 1)
