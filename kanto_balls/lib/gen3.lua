-- Too Many Balls on Gen 3 (Emerald).  main.lua hands over to this file on a
-- Gen 3 boot and returns; nothing of the Gen 1/2 code runs there.
--
-- Seven balls, the developer's picks (2026-12-06): QUICK, DUSK, HEAL,
-- DREAM, CHERISH, MOON, FAST.  Every engine seam below was read at engine
-- v0.4.9; file:line cites rot on a bump, so search the function name.
--
-- ITEM NUMBERS ARE FIXED and must never change: they are in players' bags
-- and in mon.pokeball.  Without `index` a mod item gets the first free
-- number in sorted order (src/mods/Schemas.lua, gen3 item index pass),
-- which moves whenever another mod adds items.  Each number has
-- n % 16 == 4, so a .sav export (src/save_convert/Gen3Save.lua, pokeball
-- % 16) writes a POKe BALL, the same fallback link and the Box use.
-- The band 1108-1204 is recorded in exchange/CONTRACTS.md.
-- lab/gen3_emerald_save_lab.lua and lab/gen3_build_lab.lua test all this.
return function(mod, VERSION)
  local function report(fmt, ...)
    local msg = ("kanto_balls %s gen3: " .. fmt):format(VERSION, ...)
    local okR, Runtime = pcall(require, "src.mods.Runtime")
    if okR and Runtime and Runtime.reportError then
      pcall(Runtime.reportError, "kanto_balls", msg)
    end
  end

  local ItemsData = require("src.core.game3.items_data")
  local Catching = require("src.core.game3.battle.catching")

  local BALLS = {
    { id = "QUICK_BALL",   num = 1108, name = "QUICK BALL",   price = 1000,
      desc = "Best at the start\nof a wild battle.",
      color = { body = { 72, 176, 232 }, accent = { 240, 208, 64 } } },
    { id = "DUSK_BALL",    num = 1124, name = "DUSK BALL",    price = 1000,
      desc = "Good at night or\ninside dark caves.",
      color = { body = { 64, 120, 72 }, accent = { 32, 40, 48 } } },
    { id = "HEAL_BALL",    num = 1140, name = "HEAL BALL",    price = 300,
      desc = "The catch arrives\nfully healed.",
      color = { body = { 232, 160, 196 }, accent = { 248, 238, 244 } } },
    { id = "DREAM_BALL",   num = 1156, name = "DREAM BALL",   price = 1000,
      desc = "Best on a sleeping\nPOKeMON.",
      color = { body = { 224, 144, 200 }, accent = { 120, 72, 152 } } },
    -- Not sold (Desk balls-g3-shelves): a keepsake with no giver on
    -- Emerald yet.  Registered so one that arrives some other way stays a
    -- ball.
    { id = "CHERISH_BALL", num = 1172, name = "CHERISH BALL", price = 0,
      desc = "A rare keepsake.\nPlain catch odds.", unsold = true,
      color = { body = { 224, 48, 56 }, accent = { 88, 24, 40 } } },
    { id = "MOON_BALL",    num = 1188, name = "MOON BALL",    price = 1200,
      desc = "Good on those that\ntake a MOON STONE.",
      color = { body = { 60, 68, 128 }, accent = { 232, 208, 96 } } },
    { id = "FAST_BALL",    num = 1204, name = "FAST BALL",    price = 1000,
      desc = "Good on very fast\nPOKeMON.",
      color = { body = { 232, 148, 48 }, accent = { 248, 232, 152 } } },
  }
  local BY_ID, BY_NUM = {}, {}
  for k, b in ipairs(BALLS) do
    b.slot = k
    BY_ID[b.id], BY_NUM[b.num] = b, b
  end

  ------------------------------------------------------------------------
  -- REGISTRATION.  battleUsage copies the POKe BALL's own, so the bag
  -- offers USE in battle exactly as it does for a native ball.
  ------------------------------------------------------------------------
  local pokeUsage
  do
    local okI, info = pcall(ItemsData.info, 4)
    pokeUsage = okI and type(info) == "table" and tonumber(info.battleUsage) or nil
  end
  for _, b in ipairs(BALLS) do
    mod.content.items:register(b.id, {
      id = b.id, index = b.num, name = b.name, price = b.price,
      pocket = "POKE_BALLS", description = b.desc, battleUsage = pokeUsage,
    })
    mod.content.balls:register(b.id, { multiplier = 10 })
  end
  mod.exports.gen3Items = {}
  for _, b in ipairs(BALLS) do mod.exports.gen3Items[b.id] = b.num end

  ------------------------------------------------------------------------
  -- CATCH RULES.  A mod ball's `multiplier` is flat
  -- (Catching.ballMultiplier), and catchOdds reads Catching.ballMultiplier
  -- through the module table, so one wrap there gives every rule.  Values
  -- are x10, as in Catching.BALL_BONUS.  Each rule FAILS CLOSED: a missing
  -- field means "no boost", never a boost.
  ------------------------------------------------------------------------
  local function sessionOf(session)
    if session then return session end
    local okR, R = pcall(require, "src.core.game3.runtime")
    return okR and R and R.getSession and R.getSession() or nil
  end
  local function speciesOf(foe)
    local mon = foe and foe.mon
    return tonumber(foe and (foe.species or (mon and (mon.species or mon.speciesId))))
  end

  local RULES = {}
  -- The turn counter starts at 0 (battle/state.lua) and is raised BEFORE
  -- the turn's actions run (battle/init.lua, st.turn = st.turn + 1 then
  -- open_turn), so the first throw reads 1.
  -- TODO/CONFIRM on device that a first-turn throw is boosted and a
  -- second-turn throw is not.
  RULES.QUICK_BALL = function(_, st)
    local turn = st and tonumber(st.turn)
    if turn and turn == 1 then return 40 end
  end
  -- Night by Crystal's clock (NITE 18:00-03:59), on games with a clock
  -- (Rtc.enabled); or a cave battle background.
  RULES.DUSK_BALL = function(_, st, session)
    local okT, Rtc = pcall(require, "src.core.game3.rtc")
    local s = sessionOf(session)
    if okT and Rtc and Rtc.enabled and Rtc.enabled(s) then
      -- 0.9.30 (REQUESTS 2255): the GAME's hour -- host time plus the
      -- save's clock offset (Rtc.calcLocalTime, pokeemerald rtc.c) -- not
      -- the host's own (Rtc.getInfo).
      local h
      if Rtc.calcLocalTime then
        local okL, t = pcall(Rtc.calcLocalTime, s)
        h = okL and type(t) == "table" and tonumber(t.hours) or nil
      else
        local info = Rtc.getInfo(s)
        h = info and tonumber(info.hour)
      end
      if h and (h >= 18 or h < 4) then return 30 end
    end
    local okB, BattleBg = pcall(require, "src.core.game3.battle.bg")
    local okC, cave = pcall(function() return BattleBg.TERRAIN.CAVE end)
    if okB and okC and cave ~= nil and st and st.terrain == cave then return 30 end
  end
  RULES.DREAM_BALL = function(foe)
    local status = foe and (foe.status or (foe.mon and foe.mon.status))
    local s = status and tostring(status):upper()
    if s == "SLP" or s == "SLEEP" then return 40 end
  end
  RULES.MOON_BALL = function(foe)
    local mon = foe and foe.mon
    local stone = ItemsData.toNumericId("MOON_STONE")
    if not (mon and stone) then return nil end
    local Evolution = require("src.core.game3.evolution")
    local target = Evolution.itemCheck(mon, stone)
    if target and target ~= 0 then return 40 end
  end
  RULES.FAST_BALL = function(foe)
    local species = speciesOf(foe)
    if not species then return nil end
    local Pokemon = require("src.core.game3.pokemon")
    local base = Pokemon.stats(species)
    local spe = base and tonumber(base.spe)
    if spe and spe >= 100 then return 40 end
  end

  Catching._kbOriginals = Catching._kbOriginals
    or { ballMultiplier = Catching.ballMultiplier }
  local baseMultiplier = Catching._kbOriginals.ballMultiplier
  Catching.ballMultiplier = function(itemId, foe, st, session, ...)
    local num = ItemsData.toNumericId(itemId) or tonumber(itemId)
    local b = num and BY_NUM[num]
    -- 0.9.30 (REQUESTS 2255): tryCatch counts a throw at catchAttempts[ball
    -- - 1] just before this runs, and the TV reports read only slots 1-11,
    -- so a custom throw counted for nothing.  Move it to the POKe BALL slot
    -- (3), the same fallback as trade and export.  A move, so a second call
    -- for the same throw moves nothing.
    if b and type(st) == "table" and type(st.battleResults) == "table" then
      local at = st.battleResults.catchAttempts
      local n = type(at) == "table" and tonumber(at[num - 1]) or 0
      if n > 0 then
        at[3] = math.min(255, (tonumber(at[3]) or 0) + n)
        at[num - 1] = nil
      end
    end
    local rule = b and RULES[b.id]
    if rule then
      local ok, m = pcall(rule, foe, st, session)
      if not ok then report("%s rule: %s", b.id, tostring(m)) end
      if ok and type(m) == "number" then return m end
    end
    return baseMultiplier(itemId, foe, st, session, ...)
  end

  -- HEAL BALL: the engine's own nurse heal, on the one caught Pokemon.
  mod.events:on("pokemon.caught", function(p)
    if not (p and p.mon and BY_NUM[tonumber(p.ballId) or -1] == BY_ID.HEAL_BALL) then return end
    local ok, err = pcall(function()
      require("src.core.game3.party").healAll({ p.mon })
    end)
    if not ok then report("HEAL BALL: %s", tostring(err)) end
  end)

  -- TRADE (0.9.31, REQUESTS 2255 #6, Desk balls-review-2255): the link
  -- packer clamps the ball to 1-12 (src/link/Protocol.lua packMon3,
  -- clampInt), so 1124 arrived as 12, a PREMIER BALL.  Send a POKe BALL.
  -- Only the packed copy changes; the player's own mon keeps its ball.
  -- The manifest declares `network` and affects_link for this wrap.
  do
    local okP, Protocol = pcall(require, "src.link.Protocol")
    if okP and type(Protocol) == "table" and type(Protocol.packMon3) == "function" then
      Protocol._kbOriginals = Protocol._kbOriginals or { packMon3 = Protocol.packMon3 }
      local basePack = Protocol._kbOriginals.packMon3
      Protocol.packMon3 = function(mon, ...)
        local packed = basePack(mon, ...)
        if type(packed) == "table" and type(mon) == "table"
            and BY_NUM[tonumber(mon.pokeball) or -1] then
          packed.pokeball = 4
        end
        return packed
      end
    else
      report("TRADE: Protocol.packMon3 not found")
    end
  end

  -- CARTRIDGE EXPORT (0.9.31, REQUESTS 2255 #1 #2, Desk balls-review-2255):
  -- a real Emerald has no item 1108-1204, so on the EXPORTED copy every
  -- custom Ball in the Bag and the item PC becomes a POKe BALL, added to
  -- the POKe BALL stack (full stacks of 99 / 999 start another).  The
  -- modded save is never touched: the export reads a copy.  Fewer kinds
  -- also means the BALL pocket fits the cartridge's 16 slots again.
  -- Gen3Save codecs are cached per layout (M.codec), and SaveConvert calls
  -- Gen3Save.forVersion(v).exportPort, so the Emerald codec is wrapped once.
  local function isOurs(id)
    if BY_ID[id] then return true end
    local n = tonumber(id) or ItemsData.toNumericId(id)
    return n ~= nil and BY_NUM[n] ~= nil
  end
  local function isPoke(id)
    return id == 4 or id == "POKE_BALL" or (tonumber(id) or ItemsData.toNumericId(id)) == 4
  end
  -- A stack's size is `qty` in the port save the exporter reads and `count`
  -- in some live lists; read either, write the field the stack already has.
  local function sizeOf(it) return tonumber(it.qty) or tonumber(it.count) or 0 end
  local function setSize(it, n)
    if it.count ~= nil and it.qty == nil then it.count = n else it.qty = n end
  end
  local function foldList(list, cap)
    if type(list) ~= "table" then return list end
    local out, moved, pokeAt = {}, 0, nil
    for _, it in ipairs(list) do
      if type(it) == "table" and isOurs(it.id) then
        moved = moved + sizeOf(it)
      else
        local copy = it
        if type(it) == "table" then
          copy = {}
          for k, v in pairs(it) do copy[k] = v end
          if isPoke(it.id) and not pokeAt then pokeAt = copy end
        end
        out[#out + 1] = copy
      end
    end
    if moved <= 0 then return out end
    if pokeAt then
      local have = sizeOf(pokeAt)
      local add = math.min(math.max(0, cap - have), moved)
      setSize(pokeAt, have + add)
      moved = moved - add
    end
    while moved > 0 do
      local n = math.min(cap, moved)
      out[#out + 1] = { id = 4, qty = n }   -- 4 = POKe BALL's item number
      moved = moved - n
    end
    return out
  end
  local function exportCopy(save)
    if type(save) ~= "table" then return save end
    local out = {}
    for k, v in pairs(save) do out[k] = v end
    if type(save.bag) == "table" and type(save.bag.pockets) == "table" then
      local bag = {}
      for k, v in pairs(save.bag) do bag[k] = v end
      bag.pockets = {}
      for key, list in pairs(save.bag.pockets) do bag.pockets[key] = foldList(list, 99) end
      out.bag = bag
    end
    if type(save.storage) == "table" and type(save.storage.items) == "table" then
      local st = {}
      for k, v in pairs(save.storage) do st[k] = v end
      st.items = foldList(save.storage.items, 999)
      out.storage = st
    end
    return out
  end
  mod.exports._gen3ExportCopy = exportCopy   -- lab hook
  do
    local okS, G3S = pcall(require, "src.save_convert.Gen3Save")
    local okC, codec = false, nil
    if okS and type(G3S) == "table" and type(G3S.forVersion) == "function" then
      okC, codec = pcall(G3S.forVersion, "emerald")
    end
    if okC and type(codec) == "table" and type(codec.exportPort) == "function" then
      codec._kbOriginals = codec._kbOriginals or { exportPort = codec.exportPort }
      local baseExport = codec._kbOriginals.exportPort
      codec.exportPort = function(save, ...)
        local okE, copy = pcall(exportCopy, save)
        if not okE then
          report("EXPORT: %s", tostring(copy))
          copy = save
        end
        return baseExport(copy, ...)
      end
    else
      report("EXPORT: Emerald save codec not found")
    end
  end

  ------------------------------------------------------------------------
  -- POCKET.  ItemsData.applyProfile refills CAPACITY from the profile and
  -- reruns on every bag open, so the growth is added after each run, on
  -- top, never set.  Emerald 16 -> 23.
  ------------------------------------------------------------------------
  local GROW = #BALLS
  local function grow()
    local cap = tonumber(ItemsData.CAPACITY and ItemsData.CAPACITY.POKE_BALLS)
    if cap and ItemsData._kbGrownTo ~= cap then
      ItemsData.CAPACITY.POKE_BALLS = cap + GROW
      ItemsData._kbGrownTo = cap + GROW
    end
  end
  ItemsData._kbOriginals = ItemsData._kbOriginals
    or { applyProfile = ItemsData.applyProfile }
  local baseApply = ItemsData._kbOriginals.applyProfile
  ItemsData.applyProfile = function(...)
    local r = { baseApply(...) }
    ItemsData._kbGrownTo = nil
    grow()
    return (table.unpack or unpack)(r)
  end
  grow()

  ------------------------------------------------------------------------
  -- MARTS (Desk balls-g3-shelves): the Crystal rule.  Every shop list that
  -- already sells a GREAT or ULTRA BALL also sells the six, chosen by what
  -- the shelf holds rather than by mart id.  The decoration shop is
  -- skipped: its numbers are decorations, not items.  A copy is returned,
  -- so the engine's own list is never changed.
  ------------------------------------------------------------------------
  local Marts = require("src.core.game3.marts")
  local SHELF = {}
  for _, id in ipairs({ "HEAL_BALL", "QUICK_BALL", "DUSK_BALL", "DREAM_BALL", "MOON_BALL", "FAST_BALL" }) do
    SHELF[#SHELF + 1] = BY_ID[id].num
  end
  local GREAT = ItemsData.toNumericId("GREAT_BALL") or 3
  local ULTRA = ItemsData.toNumericId("ULTRA_BALL") or 2
  Marts._kbOriginals = Marts._kbOriginals or { itemsFor = Marts.itemsFor }
  local baseItemsFor = Marts._kbOriginals.itemsFor
  Marts.itemsFor = function(key, ...)
    local items, e = baseItemsFor(key, ...)
    if type(items) ~= "table" then return items, e end
    if type(e) == "table" and (e.martType == "DECOR" or e.kind == "decorations") then
      return items, e
    end
    local have, sells = {}, false
    for _, n in ipairs(items) do
      have[n] = true
      if n == GREAT or n == ULTRA then sells = true end
    end
    if not sells then return items, e end    local out = {}
    for i, n in ipairs(items) do out[i] = n end
    for _, n in ipairs(SHELF) do
      if not have[n] then out[#out + 1] = n end
    end
    return out, e
  end

  ------------------------------------------------------------------------
  -- ART.  No image ships.  lib/gen3_ball_art.lua (Pokeball Colors,
  -- REQUESTS 1657/1719, approved 2026-12-06) is a per-pixel recipe over the
  -- player's own POKe BALL art: the throw column of the ball sheet (16x48:
  -- closed, opening, open) and the item-4 Bag picture (24x24).  Records
  -- are XXYYRRGGBB; alpha stays the base pixel's.  Closed frames:
  -- puppydrum64's Gen 3 Pokeball icon sheet (DeviantArt 831886732; Gen 3
  -- rips by Pnick0509), credited in THIRD_PARTY_NOTICES.md.
  --
  -- The base is read from the engine CACHE, never from Ui.ballSheet(),
  -- which Pokeball Colors wraps to return a recoloured sheet.
  ------------------------------------------------------------------------
  local RECIPE = assert(load(assert(mod:read("lib/gen3_ball_art.lua")),
    "@kanto_balls/lib/gen3_ball_art", "t", {}))()

  local function cacheBytes(rel)
    local okD, Dataset = pcall(require, "src.core.game3.dataset")
    local cache = okD and Dataset and Dataset.cache and Dataset.cache()
    local d = cache and cache.read and cache:read(rel)
    if type(d) == "string" and #d > 0 then return d end
    local okC, CacheFs = pcall(require, "src.import.CacheFs")
    if okC and CacheFs then
      d = CacheFs.read and CacheFs.read(rel)
      if type(d) == "string" and #d > 0 then return d end
      d = CacheFs.readActive and CacheFs.readActive(rel)
      if type(d) == "string" and #d > 0 then return d end
    end
    return nil
  end

  -- Cut a w x h block at (x0, y0) out of a sheet sw pixels wide.
  local function cut(bytes, sw, x0, y0, w, h)
    local rows = {}
    for y = 0, h - 1 do
      local at = ((y0 + y) * sw + x0) * 4
      rows[#rows + 1] = bytes:sub(at + 1, at + w * 4)
    end
    local out = table.concat(rows)
    if #out ~= w * h * 4 then return nil end
    return out
  end

  local BallOpen = require("src.core.game3.battle.ball_open")
  local throwBase, iconBase
  local function readThrowBase()
    if throwBase ~= nil then return throwBase or nil end
    throwBase = false
    local d = BallOpen.data and BallOpen.data()
    local okE, Extract = pcall(require, "src.import.gba.extract_island1")
    if not (d and d.ballSheet and d.ballSheetW and okE and Extract and Extract.CACHE_ROOT) then
      report("no ball sheet in the cache; re-import the ROM")
      return nil
    end
    local bytes = cacheBytes(Extract.CACHE_ROOT .. "/" .. BallOpen.CACHE_SUB .. "/" .. d.ballSheet)
    -- POKe BALL is column 0 (BallOpen.ballIdForItem(4) == 0).
    throwBase = bytes and #bytes >= d.ballSheetW * d.ballSheetH * 4
      and cut(bytes, d.ballSheetW, 0, 0, 16, 48) or false
    if not throwBase then report("ball sheet unreadable") end
    return throwBase or nil
  end
  local okRB, RseBag = pcall(require, "src.ui.game3.rse.bag_chrome")
  local function readIconBase()
    if iconBase ~= nil then return iconBase or nil end
    iconBase = false
    local m = okRB and RseBag and RseBag.manifest and RseBag.manifest()
    local icons = m and m.icons
    if not (icons and icons.rgba and icons.w == 24) then
      report("no Bag icon sheet in the cache")
      return nil
    end
    local bytes = cacheBytes(icons.rgba)
    iconBase = bytes and cut(bytes, 24, 0, 4 * 24, 24, 24) or false
    if not iconBase then report("Bag icon sheet unreadable") end
    return iconBase or nil
  end

  -- Apply a recipe string over base bytes w pixels wide.
  local function applyRecipe(base, w, recipe)
    local px = {}
    for i = 1, #base do px[i] = base:byte(i) end
    for rec in recipe:gmatch("%x%x%x%x%x%x%x%x%x%x") do
      local x, y = tonumber(rec:sub(1, 2), 16), tonumber(rec:sub(3, 4), 16)
      local at = (y * w + x) * 4
      if at + 4 <= #px then
        px[at + 1] = tonumber(rec:sub(5, 6), 16)
        px[at + 2] = tonumber(rec:sub(7, 8), 16)
        px[at + 3] = tonumber(rec:sub(9, 10), 16)
      end
    end
    local parts = {}
    for i = 1, #px, 4096 do
      parts[#parts + 1] = string.char((table.unpack or unpack)(px, i, math.min(i + 4095, #px)))
    end
    return table.concat(parts)
  end

  local ART = {}       -- id -> { throw = bytes, icon = bytes }, unrecoloured
  local function artFor(id)
    if ART[id] ~= nil then return ART[id] or nil end
    local r = RECIPE.balls and RECIPE.balls[id]
    local tb, ib = readThrowBase(), readIconBase()
    if not (r and tb and ib) then return nil end   -- not cached: retry later
    ART[id] = { throw = applyRecipe(tb, 16, r.throw), icon = applyRecipe(ib, 24, r.icon) }
    return ART[id]
  end

  -- Contract "Gen 3 mod-ball art hooks" (exchange/CONTRACTS.md): the art
  -- UNrecoloured, for Pokeball Colors' BALL COLORS designer.
  mod.exports.gen3BallArt = function(ballId)
    local b = BY_ID[ballId] or BY_NUM[tonumber(ballId) or -1]
    if not b then return nil end
    local ok, art = pcall(artFor, b.id)
    if not (ok and art) then return nil end
    return { throw = art.throw, icon = art.icon }
  end

  -- The player's BALL COLORS, when Pokeball Colors is there and has some
  -- for this ball: fn(r, g, b) per pixel, re-baked only when key changes.
  local function colorMap(id)
    local pbc = mod.find and mod.find("pokeball_colors")
    local f = pbc and pbc.exports and pbc.exports.gen3ColorMap
    if type(f) ~= "function" then return nil end
    local ok, fn, key = pcall(f, id)
    if ok and type(fn) == "function" then return fn, tostring(key) end
    return nil
  end
  local function recolour(bytes, fn)
    local px = {}
    for i = 1, #bytes do px[i] = bytes:byte(i) end
    for i = 1, #px, 4 do
      if px[i + 3] > 0 then
        local r, g, b = fn(px[i], px[i + 1], px[i + 2])
        px[i] = math.max(0, math.min(255, math.floor(tonumber(r) or px[i])))
        px[i + 1] = math.max(0, math.min(255, math.floor(tonumber(g) or px[i + 1])))
        px[i + 2] = math.max(0, math.min(255, math.floor(tonumber(b) or px[i + 2])))
      end
    end
    local parts = {}
    for i = 1, #px, 4096 do
      parts[#parts + 1] = string.char((table.unpack or unpack)(px, i, math.min(i + 4095, #px)))
    end
    return table.concat(parts)
  end
  mod.exports._gen3Recolour = recolour   -- for lab/gen3_build_lab.lua

  local IMG = {}       -- id -> { key, throw = Image, quads, icon = Image }
  local function imagesFor(id)
    if not (love and love.image and love.graphics) then return nil end
    local art = artFor(id)
    if not art then return nil end
    local fn, key = colorMap(id)
    key = key or ""
    local hit = IMG[id]
    if hit and hit.key == key then return hit end
    local throw, icon = art.throw, art.icon
    if fn then
      local ok, t, i = pcall(function() return recolour(throw, fn), recolour(icon, fn) end)
      if ok then throw, icon = t, i else report("colour map %s: %s", id, tostring(t)) end
    end
    local function image(bytes, w, h)
      local okD, data = pcall(love.image.newImageData, w, h, "rgba8", bytes)
      local okI, img = false, nil
      if okD and data then okI, img = pcall(love.graphics.newImage, data) end
      if okI and img then img:setFilter("nearest", "nearest") return img end
      return nil
    end
    local t, i = image(throw, 16, 48), image(icon, 24, 24)
    if not (t and i) then return nil end
    local quads = {}
    for f = 0, 2 do quads[f] = love.graphics.newQuad(0, f * 16, 16, 16, 16, 48) end
    IMG[id] = { key = key, throw = t, quads = quads, icon = i }
    return IMG[id]
  end

  -- Throw, send-out and summary.  BallOpen.ballIdForItem maps items 1-12
  -- only; ours get ids 1001-1007, which reach nothing but Ui.ballQuad
  -- (catch_seq, intro_seq, switch_seq via Anim.ballIdOf, summary_menu).
  -- BallOpen.start / startParticles index local tables by that id, so
  -- they are handed a POKe BALL instead: the burst stays the POKe BALL's.
  local SENT = 1000
  BallOpen._kbOriginals = BallOpen._kbOriginals or {
    ballIdForItem = BallOpen.ballIdForItem,
    start = BallOpen.start, startParticles = BallOpen.startParticles,
  }
  local O = BallOpen._kbOriginals
  BallOpen.ballIdForItem = function(item, ...)
    local b = BY_NUM[tonumber(item) or -1]
    if b then return SENT + b.slot end
    return O.ballIdForItem(item, ...)
  end
  BallOpen.start = function(side, x, y, ballItem, ...)
    if BY_NUM[tonumber(ballItem) or -1] then ballItem = 4 end
    return O.start(side, x, y, ballItem, ...)
  end
  BallOpen.startParticles = function(x, y, ballItem, ...)
    if BY_NUM[tonumber(ballItem) or -1] then ballItem = 4 end
    return O.startParticles(x, y, ballItem, ...)
  end

  local Ui = require("src.core.game3.battle.ui")
  Ui._kbOriginals = Ui._kbOriginals or { ballQuad = Ui.ballQuad }
  local baseQuad = Ui._kbOriginals.ballQuad
  Ui.ballQuad = function(ballId, frame, ...)
    local id = math.floor(tonumber(ballId) or 0)
    local b = id > SENT and BALLS[id - SENT]
    if b then
      local ok, set = pcall(imagesFor, b.id)
      if not ok then report("throw art %s: %s", b.id, tostring(set)) end
      if ok and set then
        local f = math.max(0, math.min(2, math.floor(tonumber(frame) or 0)))
        return set.throw, set.quads[f], id
      end
      return baseQuad(0, frame, ...)   -- no art yet: a POKe BALL
    end
    return baseQuad(ballId, frame, ...)
  end

  -- Bag, shop and item PC picture (Emerald draws these by item number).
  if okRB and type(RseBag) == "table" and RseBag.drawItemIcon then
    RseBag._kbOriginals = RseBag._kbOriginals or { drawItemIcon = RseBag.drawItemIcon }
    local baseIcon = RseBag._kbOriginals.drawItemIcon
    RseBag.drawItemIcon = function(index, x, y, rotation, ox, oy, ...)
      local b = BY_NUM[tonumber(index) or -1]
      if b then
        local ok, set = pcall(imagesFor, b.id)
        if not ok then report("Bag art %s: %s", b.id, tostring(set)) end
        if ok and set then
          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.draw(set.icon, x, y, rotation or 0, 1, 1, ox or 0, oy or 0)
          return
        end
        return baseIcon(4, x, y, rotation, ox, oy, ...)
      end
      return baseIcon(index, x, y, rotation, ox, oy, ...)
    end
  end

  ------------------------------------------------------------------------
  -- Default colours for Pokeball Colors (heal machine, party, battle-start
  -- row, PokeNav Condition), as on Gen 1/2.  Ungated: without it nothing
  -- happens.
  ------------------------------------------------------------------------
  mod.events:on("game.ready", function()
    local pbc = mod.find and mod.find("pokeball_colors")
    local f = pbc and pbc.exports and pbc.exports.registerColors
    if type(f) ~= "function" then return end
    local colors = {}
    for _, b in ipairs(BALLS) do colors[b.id] = b.color end
    local ok, err = pcall(f, colors)
    if not ok then report("registerColors: %s", tostring(err)) end
  end)
end
