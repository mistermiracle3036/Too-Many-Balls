-- hook_harness.lua -- run the mod without a game.
--
--   luajit tests/hook_harness.lua        (from the kanto_balls folder)
--
-- WHY THIS EXISTS.  luajit -bl, `modkit gen2check` and `modkit validate`
-- are ALL static.  They passed 0.4.11 twice over: a `local CASE_ID`
-- declared below its own use compiled that use as a nil global, and the
-- Ball Case screen was pushed into a stack that was about to be cleared.
-- Neither is a syntax error, so "it compiles" was true and meaningless.
--
-- This loads main.lua against stub engine modules, runs it on BOTH
-- generations, and then actually PRESSES THE BUTTONS: every registered
-- hook is called, and the Ball Case screen is opened, moved through,
-- crafted from and closed.  A nil call anywhere in that path fails the
-- run instead of reaching a device.
--
-- Deliberately no love, no ROM, no engine checkout: ~1s, offline.

local failures, checks = {}, 0

local function check(ok, what)
  checks = checks + 1
  if not ok then failures[#failures + 1] = what end
end

local function pcheck(what, fn, ...)
  local ok, err = pcall(fn, ...)
  check(ok, what .. (ok and "" or (" -> " .. tostring(err))))
  return ok
end

--------------------------------------------------------------------- stubs

-- Every engine module main.lua requires.  Each one only needs the members
-- the mod actually touches; anything missing shows up as a nil call, which
-- is the entire point of the exercise.
local function engineStubs(generation, versionId, engineLine)
  local Bag = {
    add = function(save, id, qty)
      -- 99 per stack, as the real Bag.addTo refuses (0.9.3: the BOOMERANG
      -- refund-order test needs the refusal to be real).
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
    -- The PC half of lib/item_overflow.lua (0.8.15): save.pcItems.
    pcAdd = function(save, id, qty)
      save.pcItems = save.pcItems or {}
      save.pcItems[id] = (save.pcItems[id] or 0) + (qty or 1)
      return true
    end,
  }
  local pushed = {}
  return {
    ["src.inventory.Bag"] = Bag,
    -- 0.9.36: rows are RECORDED, so a test can assert what reaches the
    -- [ERRS] screen (rec.errs after loadMod).
    ["src.mods.Runtime"] = (function()
      local R = { rows = {} }
      R.reportError = function(id, msg)
        R.rows[#R.rows + 1] = tostring(id) .. ": " .. tostring(msg)
        return id, msg
      end
      R.emit = function() end
      return R
    end)(),
    ["src.core.GameVersion"] = {
      generation = function() return generation end,
      get = function() return versionId or (generation == 2 and "gold" or "red") end,
      engine = function() return engineLine or (generation == 2 and "gs" or "gen1") end,
    },
    -- The engine's Gen 1 ball set. NOT empty: the PREMIER award is gated
    -- on "is the thing bought a ball", and an empty table made every
    -- vanilla ball fail that test, so the award path could not be
    -- exercised at all.
    ["src.inventory.ItemEffects"] = {
      BALLS = { POKE_BALL = true, GREAT_BALL = true, ULTRA_BALL = true,
                MASTER_BALL = true, SAFARI_BALL = true },
    },
    ["src.pokemon.Pokemon"] = {
      heal = function(mon) mon.hp = 999 end,
    },
    ["src.pokemon.Boxes"] = {
      COUNT = 12,
      ensure = function(save)
        save.boxes = save.boxes or {}
        for i = 1, 12 do save.boxes[i] = save.boxes[i] or {} end
        return save.boxes
      end,
    },
    -- 0.9.36 (REQUESTS 2974): this used to stub src.core.gen2.FlagNames,
    -- a module engine v0.4.10 DELETED -- so the harness stayed green while
    -- every real boot posted "KURT flag name unresolved". The engine's
    -- replacement is FlagIds, which maps names out of the game's own
    -- constants (eventFlagOrder, 1-based, so id = index - 1). The REAL
    -- file is loaded when the engine checkout is beside this repo, so it
    -- cannot drift; the copy below is engine/src/core/gen2/FlagIds.lua
    -- (v0.4.10) for an offline run. The names and numbers themselves
    -- come from fakeGame's gen2Constants, with the DECOY (53) carried:
    -- the retro case sets only flag 43.
    ["src.core.gen2.FlagIds"] = (function()
      local real = loadfile("../../engine/src/core/gen2/FlagIds.lua")
      if real then return real() end
      local F = {}
      local function byName(constants, key)
        if type(constants) ~= "table" then error("no Gen 2 constants.lua", 3) end
        local order = constants[key]
        if type(order) ~= "table" then error("constants.lua has no " .. key, 3) end
        local map = {}
        for index, name in pairs(order) do
          if type(index) == "number" and type(name) == "string" then map[name] = index - 1 end
        end
        if next(map) == nil then error("constants.lua has an empty " .. key, 3) end
        return map
      end
      function F.events(c) return byName(c, "eventFlagOrder") end
      function F.engine(c) return byName(c, "engineFlagOrder") end
      return F
    end)(),
    ["src.core.gen2.Boxes"] = {
      NUM_BOXES = 14,
      box = function(save, index)
        save.boxes = save.boxes or {}
        save.boxes[index] = save.boxes[index] or {}
        return save.boxes[index]
      end,
      release = function(save, boxIndex, slot)
        local boxes = save.boxes or {}
        local box = boxes[boxIndex] or {}
        if not box[slot] then return false, "missing" end
        return true, table.remove(box, slot)
      end,
      releaseFromParty = function(save, slot)
        if not (save.party and save.party[slot]) then return false, "missing" end
        return true, table.remove(save.party, slot)
      end,
    },
    ["src.battle.gen2.Mon"] = {
      vanillaShiny = function() return false end,
      vanillaGender = function() return "male" end,
      -- 0.9.32: the FILTER CHIME wraps Mon.new; a test sets _G.__SHINY.
      new = function(_, species, level, opts)
        return { species = species, level = level, shiny = (opts and opts.shiny) or _G.__SHINY == true }
      end,
    },
    ["src.battle.BattleState"] = {
      ballMissMessage = function() return "vanilla miss" end,
    },
    -- EVERY function the real engine Chrome defines (engine v0.3.96,
    -- src/ui/gen2/Chrome.lua), and NOTHING else. This used to stub only
    -- box/print/cursor, so the 0.8.10 Ball Case UI -- which draws with
    -- paletteBox, paletteFill, printThrough, printRightThrough and
    -- cursorThrough, all real -- failed 8 checks on a fixture gap, not a
    -- bug. Listing the real set (not a catch-all __index) keeps an invented
    -- or misspelt primitive failing here, the way it would on a device.
    ["src.ui.gen2.Chrome"] = (function()
      local C = {}
      for _, name in ipairs({
        "box", "clear", "coinBalanceBox", "cursor", "cursorThrough",
        "letterbox", "moneyAndCoinBalanceBox", "moneyBalanceBox",
        "paletteBox", "paletteFill", "print", "printInverted", "printRight",
        "printRightThrough", "printThrough", "printWrapped", "textbox",
        "withClip", "withPanel", "positionLift",
      }) do C[name] = function() end end
      C.fitScale = function() return 1 end
      C.fitScaleFor = function() return 1 end
      C.fitOrigin = function() return 0, 0 end
      C.fitOriginFor = function() return 0, 0 end
      C.number = function(v) return tostring(v) end
      C.money = function(v) return "Y" .. tostring(v) end
      C.wrap = function(text) return { tostring(text) } end
      C.throughPalette = function() return {} end
      C.rawPalette = function() return {} end
      C.paletteGlyphs = function() return {} end
      return C
    end)(),
    ["src.ui.Screens"] = {
      push = function(game, id) pushed[#pushed + 1] = id return {} end,
      _pushed = pushed,
    },
    -- Gold's battle screen: the mod wraps ballPalette on it
    -- 0.9.0 ROUND 2: the useItem wrap (after-miss lines) lives on the same
    -- screen module.  This stub's useItem plays the real ball arm's ORDER:
    -- Catching.attempt (which emits battle.ball_thrown) runs BEFORE the
    -- queue is cleared and "ball-result" pushed (src/ui/gen2/BattleState.lua
    -- useItem), which is the whole reason the notes are inserted after.
    ["src.ui.gen2.BattleState"] = {
      ballPalette = function() return "PAL_BATTLE_OB_GRAY" end,
      animForMove = function(_, move) return move end,
      useItem = function(self, itemId)
        if self._attempt then self._attempt(itemId) end
        -- 0.9.3: and consumeItem spends the thrown ball AFTER the attempt,
        -- as the real arm does -- the order the BOOMERANG refund depends on.
        local inv = self._save and self._save.inventory
        if inv and (inv[itemId] or 0) > 0 then
          inv[itemId] = inv[itemId] - 1
          if inv[itemId] == 0 then inv[itemId] = nil end
        end
        self.queue = { { kind = "ball-result" }, { kind = "move" } }
      end,
    },
    ["src.world.gen2.World"] = {
      useFieldItem = function() return nil end,
      -- 0.9.10 DARK BALL: the engine's own encounter rolls are wrapped; a
      -- test passes a function to run "inside" the roll (battle.started).
      startScriptedBattle = function(_, record, wild) return record, wild end,
      tryWildEncounter = function(_, inside) if inside then inside() end return true end,
      tryFishing = function(_, inside) if inside then inside() end return true end,
      -- 0.9.12: like the engine (World.lua:5494-5503), a bite only marks the
      -- fishing state done; the battle starts LATER, from the text box.
      updateFishing = function(self, inside)
        if inside then inside() end
        if type(self) == "table" and self.fishing and self.fishing.phase == "bite" then
          self.fishing.phase = "done"
        end
      end,
      rockMonEncounter = function(_, index) return index or 0 end,
      tryHeadbutt = function(_, inside) if inside then inside() end return "battle" end,
      sweetScentEncounter = function(_, inside) if inside then inside() end return true end,
    },
    -- 0.9.5: lib/pc_nolimit.lua wraps the PC's own deposit.  The real one is
    -- tested against the engine in tests/pc_nolimit_engine_test.lua; this
    -- stub only refuses everything, so the wrap's own add is what lands.
    ["src.ui.gen2.ItemPcMenu"] = { pcAdd = function() return false end },
    -- 0.9.0: CHASE BALL's one-turn hold wraps tryEnemyFlee; the stub flees
    -- every runner, like ALWAYS_FLEE does for a roamer.
    ["src.battle.gen2.Battle"] = {
      tryEnemyFlee = function(self) return true end,
      -- 0.9.35: TELEPORT is found through this lookup; its run "teleports".
      moveEffectRecordFor = function(_, effect)
        if effect == "EFFECT_TELEPORT" then
          return { kind = "primary", run = function(self) self.fled = true end }
        end
        return nil
      end,
      -- 0.9.4: a move that returns before turnsTaken++ (Mirror Move with
      -- nothing to copy, Battle.lua useMove) -- does nothing at all here.
      useMove = function() end,
    },
    -- The real lists' shape (src/core/gen2/Roamers.lua): plain sets, with
    -- ALWAYS_FLEE a lookup by species name.
    ["src.core.gen2.Roamers"] = {
      ALWAYS_FLEE = { RAIKOU = true, ENTEI = true },
      OFTEN_FLEE = { CUBONE = true, ARTICUNO = true },
      SOMETIMES_FLEE = { EEVEE = true, DRATINI = true },
    },
    -- Kurt's handover reads the badge through the engine's own helper
    ["src.world.gen2.FieldMoves"] = {
      hasBadge = function(save, badge)
        local owned = save and save.player and save.player.badges
        return (owned and owned[badge]) and true or false
      end,
      isSurfing = function(state)
        return state == "surf" or state == "surf_pika"
      end,
    },
    ["src.core.Game2"] = { update = function() end },
    ["src.core.Game"] = { update = function() end },
    -- The purchase detection folded in from shop_events at 0.6.0 wraps
    -- BOTH Bag.add and Sound.play; without this stub the mod cannot even
    -- load, which is how the gap announced itself.
    ["src.core.Sound"] = { play = function() end },
    ["src.ui.gen2.MartMenu"] = {
      completePurchase = function(self) self.message = { pages = {} } end,
    },
  }
end

-- The mod API surface, capturing everything the mod registers so the
-- harness can call it back.
local function makeModApi(options, foundMods)
  local rec = {
    options = options or {},
    events = {}, hooks = {}, registries = {}, exports = {},
    screens = {}, logged = {},
  }
  local function registry(name)
    rec.registries[name] = rec.registries[name] or {}
    local store = rec.registries[name]
    return {
      register = function(_, id, value)
        -- Registry:register rejects a record already supplied by the cart.
        -- Use the live pre-entry item table model so Crystal's native
        -- GS_BALL reproduces the exact 0.8.0 startup failure.
        local base = name == "items" and rec.modGame
          and rec.modGame.data and rec.modGame.data.items
        if base and base[id] ~= nil then
          error(("%s already registered: %s"):format(name, id))
        end
        if name == "screens" then rec.screens[id] = value end
        store[id] = value
      end,
      patch = function(_, id, value) store[id] = value end,
      override = function(_, id, value) store[id] = value end,
      remove = function(_, id) store[id] = nil end,
    }
  end
  local content = setmetatable({}, {
    __index = function(t, name)
      local r = registry(name)
      rawset(t, name, r)
      return r
    end,
  })
  local mod = {
    content = content,
    exports = rec.exports,
    options = {
      define = function(_, rows) rec.optionRows = rows end,
      get = function(_, key) return rec.options[key] end,
    },
    events = {
      on = function(_, name, fn)
        rec.events[name] = rec.events[name] or {}
        table.insert(rec.events[name], fn)
      end,
    },
    hooks = {
      wrap = function(_, name, fn) rec.hooks[name] = fn end,
    },
    log = {
      info = function(_, ...) rec.logged[#rec.logged + 1] = { ... } end,
      warn = function(_, ...) rec.logged[#rec.logged + 1] = { ... } end,
    },
    find = function(id) return foundMods and foundMods[id] or nil end,
    -- mod:read (0.8.15 loads lib/item_overflow.lua through it).
    read = function(_, path)
      local f = assert(io.open(path, "rb"))
      local s = f:read("*a"); f:close()
      return s
    end,
    -- Real storage: the once-only guard on Kurt's handover is only
    -- meaningful if get/set actually round-trip.
    save = {
      get = function(_, key) return rec.saveStore[key] end,
      set = function(_, key, value) rec.saveStore[key] = value end,
    },
  }
  rec.saveStore = {}
  -- mod.game and mod.world are metatable reads in the real API
  -- (src/mods/Loader.lua), so they are here too -- and mod.game must be
  -- swappable mid-test, which is what rec.modGame is for.
  rec.queued = {}
  rec.worldLive = {
    daytime = "DAY",
    map = { def = { environment = "ROUTE" } },
  }
  -- Gen 2 event flags, as WorldAPI:getFlag hands them over: numeric ids,
  -- and an unset flag reads false rather than nil.
  rec.flags = {}
  rec.defaultWorld = {
    overworld = function() return rec.worldLive end,
    getFlag = function(_, id) return rec.flags[id] == true end,
    queueScript = function(_, rows)
      rec.queued[#rec.queued + 1] = rows
      return true
    end,
  }
  setmetatable(mod, { __index = function(_, key)
    if key == "game" then return rec.modGame end
    if key == "world" then return rec.modWorld or rec.defaultWorld end
    return nil
  end })
  return mod, rec
end

-- KURTS_HOUSE HOLDS TWO SPRITE_KURT OBJECTS, in every real Gen 2 game.
-- This fixture used to carry one, which is exactly why the harness stayed
-- green while 0.8.0/0.8.1 handed out no BALL CASE on any device: the
-- resolver demanded a single candidate and every real ROM offers two.
-- `kurtKey2` defaults to `kurtKey` because that is Gold and Silver's real
-- shape (two objects, one shared key); Crystal passes a second, different
-- key.
local function fakeGame(kurtKey, kurtKey2)
  local states = {}
  local stack = {}
  function stack:top() return states[#states] end
  function stack:push(state) states[#states + 1] = state end
  function stack:pop() return table.remove(states) end
  stack._states = states
  -- The cart's own apricorn records. Every Gen 2 game has all seven, and
  -- the dev shelf is presence-checked against data.items -- so a fixture
  -- without them silently proves nothing about it.
  local vanillaItems = {}
  for _, id in ipairs({
    "RED_APRICORN", "BLU_APRICORN", "YLW_APRICORN", "GRN_APRICORN",
    "WHT_APRICORN", "BLK_APRICORN", "PNK_APRICORN",
  }) do
    vanillaItems[id] = { id = id, price = 200, pocket = "ITEM" }
  end
  local game = {
    data = {
      items = vanillaItems, pokemon = {}, moves = {},
      gen2Marts = { lists = { { "POKE_BALL", "GREAT_BALL", "ULTRA_BALL" } } },
      gen2Palettes = { battleObjects = {} },
      -- The import's event flag order, the shape FlagIds reads: 1-based,
      -- holes as `false` (engine/tools/make_gold_manifest.py:1589). The
      -- indices are the real ones from engine/tests/fixture_data/
      -- gen2_event_flag_order.lua ([44] and [54], both lineages).
      gen2Constants = { eventFlagOrder = {
        [1] = "EVENT_TEMPORARY_UNTIL_MAP_RELOAD_1", [2] = false,
        [44] = "EVENT_CLEARED_SLOWPOKE_WELL",
        [54] = "EVENT_KURT_GAVE_YOU_LURE_BALL",
      } },
      gen2Maps = { KURTS_HOUSE = { objects = {
        { index = 1, sprite = "SPRITE_KURT",
          scriptKey = kurtKey or "55:45e3" },
        { index = 2, sprite = "SPRITE_TWIN", scriptKey = "not-kurt" },
        { index = 3, sprite = "SPRITE_SLOWPOKE", scriptKey = "also-not-kurt" },
        { index = 4, sprite = "SPRITE_KURT",
          scriptKey = kurtKey2 or kurtKey or "55:45e3" },
      } } },
      text = {},
    },
    save = { inventory = {}, party = {}, pokedex = { caught = {}, seen = {} } },
    stack = stack,
    input = { wasPressed = function(_, key) return key == _G.__PRESS end },
  }
  game.phase = "play"
  game.world = { map = {}, busy = function() return false end }
  return game
end

local function loadMod(generation, options, foundMods, versionId, engineLine)
  local stubs = engineStubs(generation, versionId, engineLine)
  local realRequire = require
  _G.require = function(name)
    -- REFUSE GEN 2 MODULES ON A GEN 1 GAME, exactly as the real loader
    -- does (crossGenerationDenial, engine/src/mods/Loader.lua:124): any
    -- `src.<x>.gen2.<y>` require, plus src.core.Game2. A refused require
    -- fails the whole entry chunk and the mod does not load at all.
    --
    -- This shim served the stub to BOTH generations, which is the only
    -- reason 0.8.0's unguarded `require("src.ui.gen2.Chrome")` passed
    -- every gen1 pass here while making the mod fail to load on Red,
    -- Blue and Yellow -- shipped, and reported by a player on 0.8.7.
    if generation == 1
        and (name:find("^src%.[%w_]+%.gen2%.") or name == "src.core.Game2") then
      error(name .. " is a Gen 2 engine module and this is a Gen 1 game", 0)
    end
    local stub = stubs[name]
    if stub then return stub end
    return realRequire(name)
  end
  local chunk = assert(loadfile("main.lua"))
  local entry = chunk()
  local mod, rec = makeModApi(options, foundMods)
  -- The real Game2 has already loaded cart items before it runs entry chunks.
  -- Crystal alone owns GS_BALL as a native story key item; modelling that
  -- base record is what makes this harness catch the 0.8.0 collision.
  if generation == 2 then
    rec.modGame = { data = { items = {} } }
    if versionId == "crystal" then
      rec.modGame.data.items.GS_BALL = {
        id = "GS_BALL", name = "GS BALL", pocket = "KEY_ITEM",
      }
    end
  end
  -- Runtime.emit was a no-op stub, which was fine while shop_events was a
  -- separate mod and this one only LISTENED. Now that the emit side lives
  -- here too, a no-op would let the whole purchase path "pass" while
  -- delivering nothing. Dispatch it to the registered listeners instead.
  stubs["src.mods.Runtime"].emit = function(name, payload)
    for _, fn in ipairs(rec.events[name] or {}) do fn(payload) end
  end
  local ok, err = pcall(entry, mod)
  _G.require = realRequire
  rec.stubs = stubs
  rec.errs = stubs["src.mods.Runtime"].rows
  return ok, err, rec
end

--------------------------------------------------------------- the passes

for _, gen in ipairs({ 1, 2 }) do
  for _, cheap in ipairs({ false, true }) do
    local label = ("gen%d cheap=%s"):format(gen, tostring(cheap))
    local ok, err, rec = loadMod(gen,
      { cheap_balls = cheap, canon_balls = true })
    check(ok, label .. " entry chunk -> " .. tostring(err))
    if ok then
      -- every ball that got an items record must also have a colour, or
      -- Pokeball Colors warns and the ball throws grey
      local items = rec.registries.items or {}
      check(next(items) ~= nil, label .. " registered no items")

      local canonOption
      for _, row in ipairs(rec.optionRows or {}) do
        if row.key == "canon_balls" then canonOption = row end
      end
      check(canonOption and canonOption.default == true,
        label .. " CANON BALL SET option missing or not default-on")
      check(canonOption and type(canonOption.description) == "string",
        label .. " CANON BALL SET has no compatibility description")

      local NEW_BALLS = {
        "LUXURY_BALL", "CHERISH_BALL", "QUICK_BALL", "TIMER_BALL",
        "NET_BALL", "DUSK_BALL", "REPEAT_BALL", "DREAM_BALL", "DIVE_BALL",
      }
      local GOLD_ONLY = {
        "QUICK_BALL", "TIMER_BALL", "NET_BALL", "DUSK_BALL",
        "REPEAT_BALL", "DREAM_BALL", "DIVE_BALL",
      }
      local ARTIFACT_BALLS = {
        "CAGE_BALL", "CRYSTAL_BALL", "STRANGE_BALL", "ORIGIN_BALL",
      }
      for _, id in ipairs(NEW_BALLS) do
        local record = items[id]
        if gen == 1 and id ~= "LUXURY_BALL" and id ~= "CHERISH_BALL" then
          check(record == nil, label .. " registered Gold-only " .. id)
        else
          check(record ~= nil, label .. " did not register " .. id)
          if record then
            local lines = {}
            for line in tostring(record.description):gmatch("[^\n]+") do
              lines[#lines + 1] = line
              check(#line <= 18,
                ("%s %s mart description is %d cols: %s")
                  :format(label, id, #line, line))
            end
            check(#lines == 2,
              label .. " " .. id .. " mart description is not two lines")
          end
        end
      end
      for _, id in ipairs(ARTIFACT_BALLS) do
        local record = items[id]
        check(record ~= nil, label .. " did not register artifact " .. id)
        if record then
          local lines = {}
          for line in tostring(record.description):gmatch("[^\n]+") do
            lines[#lines + 1] = line
            check(#line <= 18,
              ("%s %s description is %d cols: %s")
                :format(label, id, #line, line))
          end
          check(#lines == 2,
            label .. " " .. id .. " description is not two lines")
        end
      end
      if gen == 1 then
        local exported = {}
        for _, id in ipairs(rec.exports.balls or {}) do exported[id] = true end
        for _, id in ipairs(GOLD_ONLY) do
          check(not exported[id], label .. " exported Gold-only " .. id)
          check((rec.registries.balls or {})[id] == nil,
            label .. " made a Gen 1 ball record for " .. id)
        end
      end

      -- game.ready listeners: the pocket stamp, the shelves, the colours
      local game = fakeGame()
      rec.modGame = game
      for id in pairs(items) do
        game.data.items[id] = { id = id, price = 1 }
      end
      for _, fn in ipairs(rec.events["game.ready"] or {}) do
        pcheck(label .. " game.ready", fn, { game = game })
      end

      -- THE POCKET STAMP -- the 0.4.11 bug, caught here by asserting the
      -- outcome rather than trusting the code path ran.
      if gen == 2 then
        for id in pairs(items) do
          local def = game.data.items[id]
          -- CASING SCRAP is an ordinary ITEM (no stamp: nil reads as ITEM).
          local want = (id == "BALL_CASE") and "KEY_ITEM" or "BALL"
          if id == "CASING_SCRAP" or id == "OVERCLOCK_CASING"
              or id == "LURE_CAPSULE" or id == "FILTER_CHIME" then want = nil end
          check(def.pocket == want,
            ("%s %s pocket=%s want %s")
              :format(label, id, tostring(def.pocket), want))
        end
        -- 0.9.3: Gen 2's PACK and mart read canToss, not
        -- the registration's `tossable`.
        if game.data.items.BALL_CASE then
          check(game.data.items.BALL_CASE.canToss == false,
            label .. " BALL CASE can be tossed or sold (canToss not false)")
        end
        local stock = {}
        for _, id in ipairs(game.data.gen2Marts.lists[1]) do stock[id] = true end
        check(stock.LUXURY_BALL, label .. " Gold mart lacks LUXURY BALL")
        check(not stock.CHERISH_BALL,
          label .. " Gold mart incorrectly sells CHERISH BALL")
        for _, id in ipairs(GOLD_ONLY) do
          check(stock[id], label .. " Gold mart lacks " .. id)
        end
        for _, id in ipairs(ARTIFACT_BALLS) do
          check((stock[id] and true or false) == cheap,
            label .. " artifact shelf gate wrong for " .. id)
        end

        -- THE DEV APRICORN SHELF. Restored at 0.8.5; it shipped at 0.4.10
        -- and was stripped at 0.4.25 with no test to notice it had gone.
        for _, id in ipairs({
          "RED_APRICORN", "BLU_APRICORN", "YLW_APRICORN", "GRN_APRICORN",
          "WHT_APRICORN", "BLK_APRICORN", "PNK_APRICORN",
        }) do
          check((stock[id] and true or false) == cheap,
            label .. " apricorn dev shelf gate wrong for " .. id)
          if cheap then
            local def = game.data.items[id]
            check(def and def.price == 1,
              label .. " " .. id .. " is not priced 1 on the dev shelf")
          end
        end
        -- The BALL CASE rode this shelf until 0.4.25 and must not again:
        -- Kurt's handover is the earned source and works (0.8.4).
        check(not stock.BALL_CASE,
          label .. " the dev shelf sells the BALL CASE and undercuts Kurt")
      end

      if not cheap then
        check(items.LUXURY_BALL and items.LUXURY_BALL.price == 3000,
          label .. " LUXURY BALL price is not 3000")
        check(items.CHERISH_BALL and items.CHERISH_BALL.price == 0,
          label .. " CHERISH BALL should have no sale price")
        if gen == 2 then
          for _, id in ipairs(GOLD_ONLY) do
            check(items[id] and items[id].price == 1000,
              label .. " " .. id .. " price is not 1000")
          end
        end
      end

      -- pokemon.caught: HEAL restores, the mark gets written
      for _, fn in ipairs(rec.events["pokemon.caught"] or {}) do
        pcheck(label .. " pokemon.caught", fn,
          { ball = "HEAL_BALL", mon = { hp = 1, stats = { hp = 20 },
            moves = {}, status = "SLP" }, species = "PIDGEY", game = game })
      end

      local luxury = { hp = 1 }
      for _, fn in ipairs(rec.events["pokemon.caught"] or {}) do
        pcheck(label .. " luxury caught", fn,
          { ball = "LUXURY_BALL", mon = luxury,
            species = "EEVEE", game = game })
      end
      if gen == 2 then
        check(luxury.happiness == 120,
          label .. " LUXURY catch did not start at 120 happiness")
      else
        check(luxury.happiness == nil,
          label .. " LUXURY wrote a non-existent Gen 1 happiness field")
      end

      -- shop.purchased: the Premier award path
      for _, fn in ipairs(rec.events["shop.purchased"] or {}) do
        pcheck(label .. " shop.purchased", fn,
          { id = "POKE_BALL", qty = 10, game = game,
            save = game.save, data = game.data })
      end

      -- THE WHOLE PURCHASE PATH, END TO END, through the detection folded
      -- in from shop_events at 0.6.0.  The loop above hands the listener a
      -- payload directly, which proves the AWARD but says nothing about
      -- whether anything still produces that payload now the emitting half
      -- lives here.  This buys through the wrapped Bag.add, rings the
      -- wrapped till, and asks whether a PREMIER BALL actually appeared.
      do
        local g2 = fakeGame()
        for id in pairs(items) do g2.data.items[id] = { id = id, price = 1 } end
        -- Gold decides "is a ball" from the item's POCKET, so a vanilla
        -- POKE BALL needs the field the ROM extractor gives it.
        g2.data.items.POKE_BALL = { id = "POKE_BALL", price = 200,
                                    pocket = "BALL" }
        for _, fn in ipairs(rec.events["game.ready"] or {}) do
          pcall(fn, { game = g2 })
        end
        -- mod.game is the live game in the engine; 0.8.15's overflow
        -- helper reads the save from it.
        local priorModGame = rec.modGame
        rec.modGame = g2
        local Bag_ = rec.stubs["src.inventory.Bag"]
        local Sound_ = rec.stubs["src.core.Sound"]
        local before = g2.save.inventory.PREMIER_BALL or 0
        Bag_.add(g2.save, "POKE_BALL", 10, g2.data)   -- through the wrap
        pcheck(label .. " till rings", Sound_.play, g2.data, "Purchase")
        local after = g2.save.inventory.PREMIER_BALL or 0
        check(after == before + 1,
          ("%s buying 10 balls awarded %d PREMIER (expected 1)")
            :format(label, after - before))

        -- And a SELL must not award anything. Gold rings the same till on
        -- a sell, which is why the emitting half diffs the inventory
        -- instead of trusting the sound.
        local was = g2.save.inventory.PREMIER_BALL or 0
        Bag_.remove(g2.save, "POKE_BALL", 5)
        pcheck(label .. " till on sell", Sound_.play, g2.data, "Purchase")
        check((g2.save.inventory.PREMIER_BALL or 0) == was,
          label .. " a SELL awarded a PREMIER BALL")

        -- 0.8.15: a full BALL pocket sends the bonus to
        -- the PC instead of skipping it, and the clerk says so.
        local liveAdd = Bag_.add
        Bag_.add = function(save, id, qty, data)
          if id == "PREMIER_BALL" then return false end
          return liveAdd(save, id, qty, data)
        end
        local pcBefore = (g2.save.pcItems or {}).PREMIER_BALL or 0
        local bagBefore = g2.save.inventory.PREMIER_BALL or 0
        Bag_.add(g2.save, "POKE_BALL", 10, g2.data)
        pcheck(label .. " till rings (full pocket)", Sound_.play, g2.data, "Purchase")
        Bag_.add = liveAdd
        check(((g2.save.pcItems or {}).PREMIER_BALL or 0) == pcBefore + 1
            and (g2.save.inventory.PREMIER_BALL or 0) == bagBefore,
          label .. " full pocket: PREMIER bonus did not go to the PC")
        if gen == 1 then
          local t = g2.data.text and g2.data.text["_PokemartBoughtItemText"]
          check(type(t) == "string" and t:find("to your PC.", 1, true),
            label .. " full pocket: the clerk did not say it went to the PC")
          -- 0.9.34 (REQUESTS 1220, review :848): the till rings inside the
          -- receipt box's preSound, after the box paged its text.  The
          -- bonus line must land on THAT box, not the next purchase's.
          rec.stubs["src.render.TextBox"] = {
            substitute = function(_, t) return t end,
            paginate = function(t) return { { t } } end,
          }
          local box = { preSound = function() end, pages = { { "Here you are!" } }, maxCols = 18 }
          g2.stack:push(box)
          local realReq = require
          _G.require = function(n) return rec.stubs[n] or realReq(n) end
          Bag_.add(g2.save, "POKE_BALL", 10, g2.data)
          pcheck(label .. " till rings (live receipt)", Sound_.play, g2.data, "Purchase")
          _G.require = realReq
          g2.stack:pop()
          rec.stubs["src.render.TextBox"] = nil
          check(type(box.pages[1][1]) == "string" and box.pages[1][1]:find("PREMIER BALL", 1, true),
            label .. " the live receipt did not show this purchase's bonus")
          local shared = g2.data.text["_PokemartBoughtItemText"]
          check(not (type(shared) == "string" and shared:find("PREMIER", 1, true)),
            label .. " the bonus line was left for the NEXT purchase")
        end
        rec.modGame = priorModGame
      end

      -- every Gen 1 ball's attempt(), including the ones that replace
      -- the roll outright.
      --
      -- These two loops used to CALL the catch code and assert nothing
      -- about the result -- "it did not crash" and no more. A ball whose
      -- multiplier silently did nothing passed both. So KECLEON, whose
      -- whole 0.4.24 change is a multiplier, is checked by OUTCOME on
      -- both generations: the rate must actually move, and move by the
      -- same factor on each, or the two can drift apart unnoticed.
      local KECLEON_MULT = 1.5
      local BASE_RATE = 45
      local sawGen1Kecleon = false
      for id, record in pairs(rec.registries.balls or {}) do
        if type(record) == "table" and record.attempt then
          local ctx = {
            targetMon = { level = 10, species = "PIDGEY", status = "SLP",
                          hp = 5 },
            targetDef = { catchRate = BASE_RATE, baseStats = { speed = 100 },
                          evolutions = {} },
            rateOverride = nil,
            battle = { player = { mon = { species = "PIDGEY" } } },
            rng = function() return 1 end,
            vanillaAttempt = function() return true, 3 end,
          }
          pcheck(label .. " attempt " .. id, record.attempt, ctx)
          if id == "KECLEON_BALL" then
            sawGen1Kecleon = true
            check(ctx.rateOverride == BASE_RATE * KECLEON_MULT,
              ("%s KECLEON gen1 rate is %s, expected %s")
                :format(label, tostring(ctx.rateOverride),
                        tostring(BASE_RATE * KECLEON_MULT)))
          end
        end
      end
      if gen == 1 then
        check(sawGen1Kecleon,
          label .. " KECLEON registered no gen1 attempt -- the buff is gone")
        local balls = rec.registries.balls or {}
        -- 0.9.4: Gen 1 keeps the dex weight under
        -- dexEntry (RomExtractor extractPokemon).  PIDGEY is 1.8 lb = 18.
        if balls.DRIFT_BALL and balls.DRIFT_BALL.attempt then
          local dctx = {
            targetMon = { level = 10, species = "PIDGEY", hp = 5 },
            targetDef = { catchRate = BASE_RATE, dexEntry = { weight = 18 } },
            battle = { player = { mon = { species = "PIDGEY" } } },
            rng = function() return 1 end,
            vanillaAttempt = function() return false, 1 end,
          }
          pcheck(label .. " attempt DRIFT dexEntry", balls.DRIFT_BALL.attempt, dctx)
          check(dctx.rateOverride ~= nil and dctx.rateOverride > BASE_RATE,
            label .. " DRIFT gave no light-target bonus on a Gen 1 dexEntry weight")
        end
        local cageBattle = {}
        local function cageAttempt()
          local ctx = {
            battle = cageBattle, targetDef = { catchRate = BASE_RATE },
            rng = function() return 1 end,
            vanillaAttempt = function() return false, 1 end,
          }
          local caught, shakes = balls.CAGE_BALL.attempt(ctx)
          return caught, shakes, ctx.rateOverride
        end
        local caught1, _, rate1 = cageAttempt()
        check(caught1 == false and rate1 == nil,
          label .. " first Gen1 CAGE throw was not 1x")
        for _, fn in ipairs(rec.events["battle.ball_thrown"] or {}) do
          fn({ ball = "CAGE_BALL", battle = cageBattle, caught = false })
        end
        local caught2, _, rate2 = cageAttempt()
        check(caught2 == false and rate2 == 90,
          label .. " second Gen1 CAGE throw was not 2x")
        for _, fn in ipairs(rec.events["battle.ball_thrown"] or {}) do
          fn({ ball = "CAGE_BALL", battle = cageBattle, caught = false })
        end
        local caught3, shakes3 = cageAttempt()
        check(caught3 == true and shakes3 == 3,
          label .. " third Gen1 CAGE throw was not guaranteed")

        for index, want in ipairs({ 33.75, 45, 67.5, 90 }) do
          local calls = 0
          local ctx = {
            targetDef = { catchRate = BASE_RATE },
            rng = function(lo, hi)
              calls = calls + 1
              check(lo == 1 and hi == 4,
                label .. " Gen1 STRANGE RNG range was not 1..4")
              return index
            end,
            vanillaAttempt = function() return false, 1 end,
          }
          balls.STRANGE_BALL.attempt(ctx)
          check(ctx.rateOverride == want,
            label .. " Gen1 STRANGE multiplier outcome drifted")
          check(calls == 1,
            label .. " Gen1 STRANGE did not draw exactly once")
        end
        local originCaught, originShakes = balls.ORIGIN_BALL.attempt({})
        check(originCaught == true and originShakes == 3,
          label .. " Gen1 ORIGIN BALL was not guaranteed")
      end

      -- the Gen 2 catch.rate wrap, once per ball we own
      local hook = rec.hooks["catch.rate"]
      if gen == 2 then
        check(hook ~= nil, label .. " registered no catch.rate hook")
      end
      if hook then
        local sawGen2Kecleon = false
        for _, ball in ipairs(rec.exports.balls or {}) do
          local o = { catchRate = BASE_RATE, level = 10, species = "PIDGEY",
                      playerSpecies = "PIDGEY", status = "sleep",
                      random = function() return 0 end }
          pcheck(label .. " catch.rate " .. ball, hook,
            function() return false, 1 end, ball, nil, nil, o)
          if ball == "KECLEON_BALL" then
            sawGen2Kecleon = true
            -- The hook mutates o.catchRate in place; the engine reads it
            -- back out (Catching.lua:279).  UNCONDITIONAL, so no state
            -- in `o` can excuse it not having moved.
            --
            -- FLOORED here and not on Gen 1, which is correct for both:
            -- boostFlat floors because Gold's own multiply does
            -- (Catching.lua:279), while Gen 1's boost leaves the
            -- fraction alone because stockAttempt floors it downstream
            -- inside the wobble maths (src/battle/Catching.lua:62).
            -- 67 vs 67.5 is that difference and nothing more; the two
            -- generations are kept honest by sharing KECLEON_MULT, not
            -- by landing on the same byte.
            local want = math.floor(BASE_RATE * KECLEON_MULT)
            check(o.catchRate == want,
              ("%s KECLEON gen2 rate is %s, expected %s")
                :format(label, tostring(o.catchRate), tostring(want)))
          end
        end
        if gen == 2 then
          check(sawGen2Kecleon,
            label .. " KECLEON absent from exports.balls on gen 2")
        end
      end

      -- Outcome coverage for every 0.7.0 Gold catch arm.  Each assertion
      -- checks the rate byte the engine consumes, not merely that the hook
      -- returned without crashing.
      if gen == 2 and hook then
        local function rateFor(ball, extra, def)
          local o = { catchRate = BASE_RATE, species = "MAGIKARP",
                      status = nil, battle = { turn = 2 } }
          for k, v in pairs(extra or {}) do o[k] = v end
          -- `battle = false` means REMOVE it. A nil in `extra` cannot say
          -- that -- pairs() never yields a nil value, so the seeded default
          -- silently survives and a "field absent" case ends up testing the
          -- default instead of the absence. The first draft of the QUICK
          -- no-battle check did exactly that and passed for the wrong reason.
          if o.battle == false then o.battle = nil end
          o.def = def or { types = { "NORMAL" } }
          hook(function() return false, o.catchRate end,
            ball, nil, o.def, o)
          return o.catchRate
        end

        -- 0.9.4: the FIRST action reads turn 0 (runTurn
        -- increments after the throw), so only turn 0 is boosted.
        check(rateFor("QUICK_BALL", { battle = { turn = 0 } }) == 180,
          label .. " QUICK BALL did not reach 4x on the first action")
        check(rateFor("QUICK_BALL", { battle = { turn = 1 } }) == BASE_RATE,
          label .. " QUICK BALL boosted the second action")
        check(rateFor("QUICK_BALL", { battle = { turn = 2 } }) == BASE_RATE,
          label .. " QUICK BALL stayed boosted after turn 1")
        -- NO BATTLE AT ALL must not boost. The obvious spelling,
        -- `(o.battle and o.battle.turn) or 0`, defaults to turn 0, which
        -- satisfies `<= 1` -- so an engine that stops passing `battle`
        -- would turn QUICK into a universal 4x and nothing here noticed:
        -- this suite passed identically before and after that was fixed,
        -- which is the whole reason the case is pinned now.
        check(rateFor("QUICK_BALL", { battle = false }) == BASE_RATE,
          label .. " QUICK BALL boosted with no battle in opts")
        check(rateFor("QUICK_BALL", { battle = {} }) == BASE_RATE,
          label .. " QUICK BALL boosted with a battle carrying no turn")
        check(rateFor("TIMER_BALL", { battle = { turn = 0 } }) == BASE_RATE,
          label .. " TIMER BALL was not 1x on turn 0")
        check(rateFor("TIMER_BALL", { battle = { turn = 5 } }) == 90,
          label .. " TIMER BALL did not reach 2x on turn 5")
        check(rateFor("TIMER_BALL", { battle = { turn = 20 } }) == 180,
          label .. " TIMER BALL did not cap at 4x on turn 20")
        check(rateFor("NET_BALL", nil, { types = { "WATER" } }) == 135,
          label .. " NET BALL missed literal WATER type")
        check(rateFor("NET_BALL", nil, { types = { "BUG", "POISON" } }) == 135,
          label .. " NET BALL missed literal BUG type")
        check(rateFor("NET_BALL", nil, { types = { "FIRE" } }) == BASE_RATE,
          label .. " NET BALL boosted an unrelated type")

        rec.worldLive.daytime = "NITE"
        rec.worldLive.map.def.environment = "ROUTE"
        check(rateFor("DUSK_BALL") == 135,
          label .. " DUSK BALL missed NITE")
        rec.worldLive.daytime = "DAY"
        rec.worldLive.map.def.environment = "CAVE"
        check(rateFor("DUSK_BALL") == 135,
          label .. " DUSK BALL missed CAVE")
        rec.worldLive.map.def.environment = "DUNGEON"
        check(rateFor("DUSK_BALL") == 135,
          label .. " DUSK BALL missed DUNGEON")
        rec.worldLive.map.def.environment = "ROUTE"
        check(rateFor("DUSK_BALL") == BASE_RATE,
          label .. " DUSK BALL boosted a daytime route")
        -- 0.9.4: the clock (tod) decides, not the palette.
        rec.worldLive.tod = "NITE"
        rec.worldLive.daytime = "DAY"     -- a map pinned to day colours
        check(rateFor("DUSK_BALL") == 135,
          label .. " DUSK BALL missed night on a day-pinned map")
        rec.worldLive.tod = "DAY"
        rec.worldLive.daytime = "NITE"    -- a palette hook painting night
        check(rateFor("DUSK_BALL") == BASE_RATE,
          label .. " DUSK BALL boosted a night palette in the daytime")
        rec.worldLive.tod = nil
        rec.worldLive.daytime = "DAY"
        rec.modWorld = {}
        check(rateFor("DUSK_BALL") == BASE_RATE,
          label .. " DUSK BALL failed with no live world")
        rec.modWorld = nil

        game.save.pokedex.caught.MAGIKARP = true
        check(rateFor("REPEAT_BALL") == 135,
          label .. " REPEAT BALL missed caught species")
        game.save.pokedex.caught.MAGIKARP = nil
        check(rateFor("REPEAT_BALL") == BASE_RATE,
          label .. " REPEAT BALL boosted an uncaught species")

        check(rateFor("DREAM_BALL", { status = "sleep" }) == 180,
          label .. " DREAM BALL missed sleep")
        check(rateFor("DREAM_BALL", { status = "SLP" }) == 180,
          label .. " DREAM BALL missed SLP compatibility status")
        check(rateFor("DREAM_BALL", { status = "freeze" }) == BASE_RATE,
          label .. " DREAM BALL incorrectly boosted freeze")

        check(rateFor("DIVE_BALL", { fishing = true }) == 135,
          label .. " DIVE BALL missed fishing")
        game.save.playerState = "surf"
        check(rateFor("DIVE_BALL") == 135,
          label .. " DIVE BALL missed surf")
        game.save.playerState = "walk"
        check(rateFor("DIVE_BALL") == BASE_RATE,
          label .. " DIVE BALL boosted on land")
        -- 0.9.4: the live world wins over the save snapshot.
        rec.worldLive.playerState = "surf"
        check(rateFor("DIVE_BALL") == 135,
          label .. " DIVE BALL missed surfing before a save")
        rec.worldLive.playerState = "walk"
        game.save.playerState = "surf"
        check(rateFor("DIVE_BALL") == BASE_RATE,
          label .. " DIVE BALL stayed on after landing")
        rec.worldLive.playerState = nil
        game.save.playerState = "walk"

        check(rateFor("LUXURY_BALL") == BASE_RATE,
          label .. " LUXURY BALL changed catch odds")
        check(rateFor("CHERISH_BALL") == BASE_RATE,
          label .. " CHERISH BALL changed catch odds")
        check(rateFor("CRYSTAL_BALL") == BASE_RATE,
          label .. " CRYSTAL BALL changed its plain catch odds")

        local cageBattle = {}
        check(rateFor("CAGE_BALL", { battle = cageBattle }) == BASE_RATE,
          label .. " first CAGE throw was not 1x")
        for _, fn in ipairs(rec.events["battle.ball_thrown"] or {}) do
          fn({ ball = "CAGE_BALL", battle = cageBattle, caught = false })
        end
        check(rateFor("CAGE_BALL", { battle = cageBattle }) == 90,
          label .. " second CAGE throw was not 2x")
        for _, fn in ipairs(rec.events["battle.ball_thrown"] or {}) do
          fn({ ball = "CAGE_BALL", battle = cageBattle, caught = false })
        end
        do
          local o = { catchRate = BASE_RATE, battle = cageBattle }
          local caught, rate = hook(function() return false, o.catchRate end,
            "CAGE_BALL", nil, nil, o)
          check(caught == true and rate == 255,
            label .. " third CAGE throw was not guaranteed")
        end

        for index, want in ipairs({ 33, 45, 67, 90 }) do
          local calls = 0
          local got = rateFor("STRANGE_BALL", { random = function(n)
            calls = calls + 1
            check(n == 4, label .. " STRANGE RNG range was not four")
            return index - 1
          end })
          check(got == want,
            ("%s STRANGE outcome %d was %s, expected %d")
              :format(label, index, tostring(got), want))
          check(calls == 1,
            label .. " STRANGE did not draw exactly once")
        end
        check(rateFor("STRANGE_BALL", { random = false }) == BASE_RATE,
          label .. " STRANGE did not fail closed without battle RNG")

        do
          local o = { catchRate = BASE_RATE }
          local caught, rate = hook(function() return false, o.catchRate end,
            "ORIGIN_BALL", nil, nil, o)
          check(caught == true and rate == 255,
            label .. " ORIGIN BALL was not guaranteed")
        end
      end

      -- BAG HEADROOM, asserted as a NUMBER on both generations.
      --
      -- 0.4.30 corrected this from "one slot per registered ball" to
      -- "one slot per OBTAINABLE ball", after Red came out at vanilla
      -- 20 + 15 = 35 with eight of those slots standing for balls Red
      -- cannot get -- the six craft-tier balls and the two dev balls.
      -- Nobody could verify it on device (Gen 1's bag shows
      -- no capacity), so the arithmetic is pinned here instead.
      do
        local Bag_ = rec.stubs["src.inventory.Bag"]
        local pocket = (gen == 2) and "BALL" or "ITEM"
        local base = (gen == 2) and 12 or 20
        -- gen 1: seven shelf balls + PREMIER. Gold adds LUXURY, CHERISH,
        -- the craft tier and the seven canon balls.
        -- 0.9.0: + the 17 ROUND 2 balls on Gen 2 (all obtainable: a shelf
        -- or the BALL CASE).  0.9.2: 15 -- MAGMA/AQUA GREAT removed.
        -- 0.9.7: 16 -- + DARK BALL (a Rocket drop).
        -- 0.9.28: + SPORT BALL (a Bug-Catching Contest prize).
        local want = (gen == 2) and 51 or 8 -- includes 14 tactical loads
        if cheap then want = want + 6 end -- GS, BEAST and four artifacts
        local got = Bag_.capacity({}, pocket)
        check(got == base + want,
          ("%s ball headroom: capacity %s, expected %d (%d + %d)")
            :format(label, tostring(got), base + want, base, want))
        -- and it must leave OTHER pockets alone
        local other = Bag_.capacity({}, "KEY_ITEM")
        check(other == 20 or other == 25,
          label .. " headroom leaked into KEY_ITEM: " .. tostring(other))
      end

      -- exports other mods are promised
      check(type(rec.exports.requestBallSlots) == "function",
        label .. " requestBallSlots missing")
      if gen == 2 then
        check(type(rec.exports.registerBallPalette) == "function",
          label .. " registerBallPalette missing")
      end

      ------------------------------------------- LOCKED RECIPES
      -- The cross-mod unlock gate (save.recipeUnlocks).  The first
      -- tests could not reach the UNLOCKED half -- the default harness supplies no
      -- unlocks -- so this is the half that was never exercised, which
      -- is exactly where a gate goes wrong.
      if gen == 2 then
        local factory = rec.screens.KbBallCase
        local newFn = factory and ((type(factory) == "function") and factory
          or factory.new)
        if newFn then
          local function rowsWith(unlocks)
            local g = fakeGame()
            g.save.recipeUnlocks = unlocks
            local ok, s = pcall(newFn, g)
            if not (ok and s) then return nil end
            return s:rows(), g
          end

          local lockedRows = rowsWith(nil)
          check(lockedRows ~= nil, label .. " case failed with no unlocks")
          local unlockedRows = rowsWith({ ["route_aces:ace_ball"] = true })
          check(unlockedRows ~= nil, label .. " case failed with an unlock")

          if lockedRows and unlockedRows then
            local function hasAce(rows)
              for _, r in ipairs(rows) do
                if r.kind == "recipe" and r.recipe.id == "ACE_BALL" then
                  return true
                end
              end
              return false
            end
            check(not hasAce(lockedRows),
              label .. " ACE BALL is visible while LOCKED")
            check(hasAce(unlockedRows),
              label .. " ACE BALL stayed hidden after its unlock")
            check(#unlockedRows == #lockedRows + 1,
              label .. " unlocking changed the row count by more than one")

            -- An unlock nobody has a recipe for must be inert, and a
            -- garbage value must not read as unlocked.
            local junkRows = rowsWith({ ["nobody:nothing"] = true })
            check(junkRows and #junkRows == #lockedRows,
              label .. " an unrelated unlock key changed the list")
            local falseRows = rowsWith({ ["route_aces:ace_ball"] = false })
            check(falseRows and not hasAce(falseRows),
              label .. " a false unlock value counted as unlocked")

            -- And the gate must hold in craft(), not just in the list:
            -- hiding a row is not the same as refusing to make it.
            local g = fakeGame()
            g.save.recipeUnlocks = nil
            for _, id in ipairs({ "WHT_APRICORN", "BLU_APRICORN" }) do
              g.save.inventory[id] = 9
            end
            local aceRecipe
            for _, r in ipairs(unlockedRows) do
              if r.kind == "recipe" and r.recipe.id == "ACE_BALL" then
                aceRecipe = r.recipe
              end
            end
            check(aceRecipe ~= nil, label .. " could not find the ACE recipe")
            if aceRecipe and rec.exports.craftForTest then
              -- only if the mod ever exposes it; otherwise the row-level
              -- assertions above are the coverage
              rec.exports.craftForTest(g.save, g.data, aceRecipe)
              check((g.save.inventory.ACE_BALL or 0) == 0,
                label .. " craft() made a LOCKED recipe")
            end
          end
        end
      end

      -------------------------------------------- KECLEON'S PALETTE
      -- The ball's whole effect is here, so it is worth asserting in
      -- both directions: the target's own palette name in a battle, and
      -- its OWN colours when there is no enemy to copy (the heal
      -- machine calls this too, and a nil there draws unpaletted).
      if gen == 2 then
        local BS2 = rec.stubs["src.ui.gen2.BattleState"]
        local inBattle = { battle = { enemy = { species = "KECLEON" } } }
        check(BS2.ballPalette(inBattle, "KECLEON_BALL")
                == "PAL_BATTLE_OB_ENEMY",
          label .. " KECLEON did not take the target's palette")
        check(BS2.ballPalette({}, "KECLEON_BALL") == "PAL_KB_KECLEON",
          label .. " KECLEON has no fallback without an enemy")
        -- and it must not have hijacked anyone else's colour
        check(BS2.ballPalette(inBattle, "SNARE_BALL") == "PAL_KB_SNARE",
          label .. " KECLEON's rule leaked onto another ball")
        check(BS2.ballPalette(inBattle, "MOON_BALL")
                == "PAL_BATTLE_OB_GRAY",
          label .. " wrap swallowed a native ball's palette")
      end

      ------------------------------------------------- KURT'S HANDOVER
      -- The gate is "Kurt gave you something", read as a bag diff across
      -- his conversation.  Modelled here exactly as the probe saw it on
      -- the running game (0.4.19):
      --   first meeting -> he walks out and gives NOTHING
      --   the return    -> he hands over a LURE BALL and stays
      if gen == 2 then
        local started = rec.events["script.started"] or {}
        local ended = rec.events["script.ended"] or {}
        check(#started > 0, label .. " no script.started listener")
        check(#ended > 0, label .. " no script.ended listener")
        local KEY = "55:45e3"

        -- Run one Kurt conversation. `gift` is what he hands over during
        -- it, or nil for a conversation that gives nothing.
        local function kurtTalk(game, key, gift, completed)
          rec.modGame = game
          for _, fn in ipairs(started) do
            pcheck(label .. " kurt start", fn, { ctx = { scriptKey = key } })
          end
          if gift then
            game.save.inventory[gift] = (game.save.inventory[gift] or 0) + 1
          end
          for _, fn in ipairs(ended) do
            pcheck(label .. " kurt end", fn,
              { ctx = { scriptKey = key },
                completed = completed ~= false })
          end
        end

        -- THE FIRST MEETING: he gives nothing and leaves.  This is the
        -- bug reported on device at 0.4.14 and it must never pass.
        local firstMeeting = fakeGame()
        kurtTalk(firstMeeting, KEY, nil)
        check(firstMeeting.save.inventory.BALL_CASE == nil,
          label .. " KURT GAVE THE CASE ON THE FIRST MEETING")

        -- THE RETURN: he hands over the LURE BALL for the rescue.
        local rescue = fakeGame()
        kurtTalk(rescue, KEY, "LURE_BALL")
        check(rescue.save.inventory.BALL_CASE == 1,
          label .. " KURT DID NOT GIVE THE CASE ON HIS RETURN")
        check(rescue.save.inventory.CHERISH_BALL == 1,
          label .. " KURT DID NOT GIVE ONE CHERISH BALL WITH THE CASE")

        -- 0.8.15: a full BALL pocket sends the CHERISH
        -- BALL to the PC (0.8.14 dropped it). FRESH load: `rec` has
        -- already given its case.
        do
          local okC, errC, recC = loadMod(2, { cheap_balls = cheap,
            canon_balls = true })
          check(okC, label .. " cherish-overflow load: " .. tostring(errC))
          if okC then
            local g = fakeGame()
            recC.modGame = g
            for _, fn in ipairs(recC.events["game.ready"] or {}) do
              pcheck(label .. " cherish-overflow ready", fn, { game = g })
            end
            local BagC = recC.stubs["src.inventory.Bag"]
            local liveAddC = BagC.add
            BagC.add = function(save, id, qty, data)
              if id == "CHERISH_BALL" then return false end
              return liveAddC(save, id, qty, data)
            end
            for _, fn in ipairs(recC.events["script.started"] or {}) do
              pcheck(label .. " kurt start (full)", fn, { ctx = { scriptKey = KEY } })
            end
            g.save.inventory.LURE_BALL = (g.save.inventory.LURE_BALL or 0) + 1
            for _, fn in ipairs(recC.events["script.ended"] or {}) do
              pcheck(label .. " kurt end (full)", fn,
                { ctx = { scriptKey = KEY }, completed = true })
            end
            BagC.add = liveAddC
            check(g.save.inventory.BALL_CASE == 1,
              label .. " full BALL pocket: no CASE")
            check(g.save.inventory.CHERISH_BALL == nil
                and (g.save.pcItems or {}).CHERISH_BALL == 1,
              label .. " full BALL pocket: CHERISH BALL did not go to the PC")
          end
        end

        -- A NESTED SCRIPT DURING HIS CONVERSATION must not discard the
        -- bag snapshot. KURTS_HOUSE carries a MAPCALLBACK_OBJECTS in both
        -- lineages and a callback run emits its own started/ended pair
        -- (Vm:runCallback), so this is not hypothetical -- and the old
        -- code cleared the snapshot on EVERY script.started.
        --
        -- A FRESH LOAD, because `rec` has already handed out its case and
        -- `caseGiven` would bail this run before the snapshot is read --
        -- which would make the check pass for the wrong reason.
        local okN, errN, recN = loadMod(2, { cheap_balls = cheap,
          canon_balls = true })
        check(okN, label .. " nested-script entry chunk -> " .. tostring(errN))
        if okN then
          local nested = fakeGame()
          recN.modGame = nested
          for _, fn in ipairs(recN.events["game.ready"] or {}) do
            pcheck(label .. " nested ready", fn, { game = nested })
          end
          local startedN = recN.events["script.started"] or {}
          local endedN = recN.events["script.ended"] or {}
          for _, fn in ipairs(startedN) do
            pcheck(label .. " nested kurt start", fn,
              { ctx = { scriptKey = KEY } })
          end
          for _, fn in ipairs(startedN) do
            pcheck(label .. " nested callback start", fn,
              { ctx = { scriptKey = "55:45cd", kind = "callback" } })
          end
          for _, fn in ipairs(endedN) do
            pcheck(label .. " nested callback end", fn,
              { ctx = { scriptKey = "55:45cd", kind = "callback" },
                completed = true })
          end
          nested.save.inventory.LURE_BALL = 1
          for _, fn in ipairs(endedN) do
            pcheck(label .. " nested kurt end", fn,
              { ctx = { scriptKey = KEY }, completed = true })
          end
          check(nested.save.inventory.BALL_CASE == 1,
            label .. " a nested script during Kurt's talk lost the snapshot")
        end

        -- A SAVE ALREADY PAST THE GIFT. Kurt hands over nothing, because
        -- he handed the LURE BALL over before this mod was installed --
        -- the device case that made 0.8.3 report `!gift` twice. The
        -- rescue flag is set, so the case must still arrive.
        local okR, errR, recR = loadMod(2, { cheap_balls = cheap,
          canon_balls = true })
        check(okR, label .. " retro entry chunk -> " .. tostring(errR))
        if okR then
          local retro = fakeGame()
          recR.modGame = retro
          recR.flags[43] = true
          for _, fn in ipairs(recR.events["game.ready"] or {}) do
            pcheck(label .. " retro ready", fn, { game = retro })
          end
          for _, fn in ipairs(recR.events["script.started"] or {}) do
            pcheck(label .. " retro start", fn, { ctx = { scriptKey = KEY } })
          end
          for _, fn in ipairs(recR.events["script.ended"] or {}) do
            pcheck(label .. " retro end", fn,
              { ctx = { scriptKey = KEY }, completed = true })
          end
          -- flags[43] ALONE is set -- the rescue flag, not 53. If the
          -- resolver picks 53 ("Lure Ball already handed over") this
          -- fails, which is the 0.8.4 bug: a player back from the well
          -- with a full BALL pocket sets neither 53 nor a bag gain.
          check(retro.save.inventory.BALL_CASE == 1,
            label .. " no case on the rescue flag alone -- resolver "
              .. "picked the wrong event")
        end

        -- AND THE FLAG MUST NOT BE A FREE PASS. Same conversation, same
        -- lack of a gift, flag clear: this is the pre-rescue Kurt and the
        -- 0.4.14 bug if it awards.
        local okP, errP, recP = loadMod(2, { cheap_balls = cheap,
          canon_balls = true })
        check(okP, label .. " pre-rescue entry chunk -> " .. tostring(errP))
        if okP then
          local pre = fakeGame()
          recP.modGame = pre
          for _, fn in ipairs(recP.events["game.ready"] or {}) do
            pcheck(label .. " pre-rescue ready", fn, { game = pre })
          end
          for _, fn in ipairs(recP.events["script.started"] or {}) do
            pcheck(label .. " pre-rescue start", fn,
              { ctx = { scriptKey = KEY } })
          end
          for _, fn in ipairs(recP.events["script.ended"] or {}) do
            pcheck(label .. " pre-rescue end", fn,
              { ctx = { scriptKey = KEY }, completed = true })
          end
          check(pre.save.inventory.BALL_CASE == nil,
            label .. " KURT GAVE THE CASE BEFORE THE WELL WAS CLEARED")
        end

        -- ...and only ever once, however many gifts follow.
        kurtTalk(rescue, KEY, "MOON_BALL")
        kurtTalk(rescue, KEY, "FAST_BALL")
        check(rescue.save.inventory.BALL_CASE == 1,
          ("%s kurt gave %s cases, want exactly 1")
            :format(label, tostring(rescue.save.inventory.BALL_CASE)))
        check(rescue.save.inventory.CHERISH_BALL == 1,
          ("%s kurt gave %s cherish balls, want exactly 1")
            :format(label, tostring(rescue.save.inventory.CHERISH_BALL)))

        -- A full BALL pocket may reject CHERISH, but that must never roll
        -- back or block the KEY ITEM.  This models the two Bag.add calls
        -- independently and proves the second one's failure is ignored.
        rec.saveStore.caseGiven = nil
        local Bag_ = rec.stubs["src.inventory.Bag"]
        local liveAdd = Bag_.add
        Bag_.add = function(save, id, qty, data)
          if id == "CHERISH_BALL" then return false end
          return liveAdd(save, id, qty, data)
        end
        local fullGift = fakeGame()
        kurtTalk(fullGift, KEY, "LURE_BALL")
        Bag_.add = liveAdd
        check(fullGift.save.inventory.BALL_CASE == 1,
          label .. " full BALL pocket blocked Kurt's CASE")
        check(fullGift.save.inventory.CHERISH_BALL == nil,
          label .. " failed CHERISH add nevertheless changed inventory")
        check(rec.saveStore.caseGiven == true,
          label .. " failed CHERISH add left the CASE handover unrecorded")

        -- THE CODA MUST NOT BE SPOKEN INSIDE script.ended.
        -- Reported from device at 0.4.20: both lines flashed past,
        -- because the box went up while the VM was still unwinding and
        -- the player's A press from Kurt's own dialogue was still in
        -- flight.  It is now deferred until World:busy() is false, and
        -- these assertions are what stop it drifting back.
        check(#rec.queued == 0,
          label .. " CODA SPOKE IMMEDIATELY, it must wait for a quiet world")

        local Game2Stub = rec.stubs["src.core.Game2"]
        local busyWorld = { busy = function() return true end }
        local calmWorld = { busy = function() return false end }

        pcheck(label .. " coda held while busy", Game2Stub.update,
          { world = busyWorld }, 0.016)
        check(#rec.queued == 0,
          label .. " CODA FIRED INTO A BUSY WORLD")

        pcheck(label .. " coda drains when calm", Game2Stub.update,
          { world = calmWorld }, 0.016)
        check(#rec.queued == 1,
          ("%s coda did not speak on a quiet frame (queued %d)")
            :format(label, #rec.queued))

        -- ...and only once, not every frame thereafter.
        pcheck(label .. " coda not repeated", Game2Stub.update,
          { world = calmWorld }, 0.016)
        check(#rec.queued == 1,
          label .. " CODA REPEATED on later frames")

        -- Every line must fit the box: two lines of <= 18 columns.
        -- An over-length line soft-wraps and SCROLLS rather than
        -- clipping, which is the other half of "too fast".
        for _, rows in ipairs(rec.queued) do
          for _, row in ipairs(rows) do
            if row[1] == "text" then
              for line in tostring(row[2]):gmatch("[^\n]+") do
                check(#line <= 18,
                  ("%s coda line is %d cols (max 18): %s")
                    :format(label, #line, line))
              end
            end
          end
        end

        -- Another NPC handing over an item must never trigger it.
        local otherNpc = fakeGame()
        kurtTalk(otherNpc, "55:0000", "POTION")
        check(otherNpc.save.inventory.BALL_CASE == nil,
          label .. " another NPC handed over the case")

        -- An ABANDONED conversation must not count, even with a gift:
        -- completed=false is a whiteout or a script that died.
        local abandoned = fakeGame()
        kurtTalk(abandoned, KEY, "LURE_BALL", false)
        check(abandoned.save.inventory.BALL_CASE == nil,
          label .. " an abandoned conversation handed over the case")
      end

      ----------------------------------------------- THE DEFERRED PUSH
      -- Regression test for the second 0.4.11 bug.  PackMenu clears the
      -- WHOLE stack right after useFieldItem returns truthy, so pushing
      -- the screen inline built and destroyed it in one breath.  The
      -- contract is therefore precise: useFieldItem must claim the item
      -- WITHOUT pushing, and the push must happen on the next Game2
      -- update.  Assert both halves, or a future edit can quietly move
      -- the push back inline and look fine.
      if gen == 2 then
        local WorldStub = rec.stubs["src.world.gen2.World"]
        local Game2Stub = rec.stubs["src.core.Game2"]
        local Screens = rec.stubs["src.ui.Screens"]
        local pushed = Screens._pushed
        for i = #pushed, 1, -1 do pushed[i] = nil end

        local worldSelf = { game = game }
        local claimed = select(2, pcall(WorldStub.useFieldItem,
          worldSelf, "BALL_CASE"))
        check(claimed ~= nil, label .. " useFieldItem did not claim the case")
        check(#pushed == 0,
          label .. " PUSHED INLINE -- the stack clear will eat it")

        pcheck(label .. " Game2.update flush", Game2Stub.update, game, 0.016)
        check(#pushed == 1 and pushed[1] == "KbBallCase",
          label .. " deferred push did not open the case")

        -- and an unrelated item must still reach vanilla
        local passed = select(2, pcall(WorldStub.useFieldItem,
          worldSelf, "BICYCLE"))
        check(passed == nil,
          label .. " wrap swallowed an item it does not own")
      end

      ------------------------------------------------------ THE BALL CASE
      -- The part no static check can see: open the screen and press
      -- every button on it.
      if gen == 2 then
        local factory = rec.screens.KbBallCase
        check(factory ~= nil, label .. " no KbBallCase screen registered")
        if factory then
          local newFn = (type(factory) == "function") and factory
            or factory.new
          check(type(newFn) == "function", label .. " screen has no new()")
          if type(newFn) == "function" then
            -- Stock every apricorn generously: the harness must not
            -- assume WHICH recipes exist or what order they sit in.
            -- Hard-coding SNARE's inputs here is what broke this test
            -- the moment the craft tier reordered the rows -- correctly,
            -- but the assertion should have been about "a recipe", not
            -- about that recipe.
            local APRICORNS = { "RED_APRICORN", "BLU_APRICORN",
              "YLW_APRICORN", "GRN_APRICORN", "WHT_APRICORN",
              "BLK_APRICORN", "PNK_APRICORN" }
            local function apricornTotal(save)
              local n = 0
              for _, id in ipairs(APRICORNS) do
                n = n + (save.inventory[id] or 0)
              end
              return n
            end
            for _, id in ipairs(APRICORNS) do
              game.save.inventory[id] = 9
            end

            local okNew, screen = pcall(newFn, game)
            check(okNew and screen ~= nil,
              label .. " screen new() -> " .. tostring(screen))
            if okNew and screen then
              for _, key in ipairs({ "down", "up", "a", "b" }) do
                _G.__PRESS = key
                pcheck(label .. " case update " .. key, screen.update, screen)
                pcheck(label .. " case draw after " .. key,
                  screen.draw, screen)
              end
              _G.__PRESS = nil

              -- EVERY row must craft: walk them all, and for each one
              -- assert a ball appeared and apricorns were spent.  This
              -- is what catches a recipe whose inputs name an item id
              -- that does not exist, which no static check can see.
              local rowCount = 0
              local s = select(2, pcall(newFn, game))
              if s then
                local rows = s:rows()
                rowCount = #rows
                check(rowCount >= 1, label .. " case lists no rows")
                -- Rows are TAGGED now (kind = recipe|stow|take|cancel).
                -- Craft only the recipe rows; the action rows have their
                -- own assertions below.
                -- THE MESSAGE BOX IS 20 WIDE WITH BORDERS, so 18
                -- columns of text, and an over-length line does not
                -- clip -- it soft-wraps and scrolls, which is what the
                -- coda assertion above already exists to stop.  The
                -- craft line interpolates a ball NAME, so it is the one
                -- message that grows every time a recipe is added:
                -- "Made a CATALYST BALL!" was 21 and shipped that way.
                -- Checked after EVERY press, not just the crafts.
                local msgSeen = 0
                local function checkMessage(what)
                  local m = s.message
                  if not m then return end
                  msgSeen = msgSeen + 1
                  check(#m <= 3,
                    ("%s %s message is %d lines (box fits 3)")
                      :format(label, what, #m))
                  for _, line in ipairs(m) do
                    check(#line <= 18,
                      ("%s %s message line is %d cols (max 18): %s")
                        :format(label, what, #line, line))
                  end
                end

                local recipeRows, sawStow, sawTake, sawCancel = 0, false, false, false
                for i, row in ipairs(rows) do
                  if row.kind == "stow" then sawStow = true end
                  if row.kind == "take" then sawTake = true end
                  if row.kind == "cancel" then sawCancel = true end
                  if row.kind == "recipe" then
                    recipeRows = recipeRows + 1
                    local recipe = row.recipe
                    s.index = i
                    s.message = nil
                    local before = apricornTotal(game.save)
                    local hadBall = game.save.inventory[recipe.id] or 0
                    -- 0.8.12: A asks "Make this ball?"
                    -- first.  B, and NO + A, must spend nothing.
                    s.confirm = nil
                    for _, back in ipairs({ { "b" }, { "down", "a" } }) do
                      _G.__PRESS = "a"
                      pcheck(label .. " ask " .. tostring(recipe.id), s.update, s)
                      check(s.confirm ~= nil,
                        label .. " A on a stocked recipe asked nothing: "
                          .. tostring(recipe.id))
                      for _, key in ipairs(back) do
                        _G.__PRESS = key
                        pcheck(label .. " decline " .. key, s.update, s)
                        pcheck(label .. " draw while asking", s.draw, s)
                      end
                      _G.__PRESS = nil
                      check(s.confirm == nil and s.message == nil,
                        label .. " declining left a question or message")
                      check(apricornTotal(game.save) == before
                          and (game.save.inventory[recipe.id] or 0) == hadBall,
                        label .. " declining " .. back[#back] .. " spent or made: "
                          .. tostring(recipe.id))
                    end
                    _G.__PRESS = "a"
                    pcheck(label .. " ask " .. tostring(recipe.id), s.update, s)
                    pcheck(label .. " draw the question", s.draw, s)
                    pcheck(label .. " craft " .. tostring(recipe.id),
                      s.update, s)
                    _G.__PRESS = nil
                    check((game.save.inventory[recipe.id] or 0) > hadBall,
                      label .. " craft made no " .. tostring(recipe.id))
                    check(apricornTotal(game.save) < before,
                      label .. " craft spent no apricorns for "
                        .. tostring(recipe.id))
                    checkMessage("craft " .. tostring(recipe.id))
                  end
                end
                check(recipeRows >= 1, label .. " case lists no recipes")
                check(sawStow and sawTake and sawCancel,
                  label .. " case is missing STOW/TAKE/CANCEL rows")

                -- EVERY ROW MUST BE REACHABLE ON SCREEN.  Until 0.8.12 the
                -- case drew every row at once and could hold nine; since
                -- it shows FOUR rows at y 3,5,7,9 and scrolls
                -- (Case:rows clamps `scroll`).  0.9.0 took the list to 13
                -- rows, past the old nine-row ceiling this assertion used
                -- to pin, so it now pins the thing that matters instead:
                -- whichever row is lit sits inside the four-row window.
                for i = 1, rowCount do
                  s.index = i
                  s.message, s.confirm = nil, nil
                  s:rows()
                  local slot = i - (s.scroll or 0)
                  check(slot >= 1 and slot <= 4,
                    ("%s row %d of %d is off screen (scroll %s)")
                      :format(label, i, rowCount, tostring(s.scroll)))
                  pcheck(label .. " draw row " .. i, s.draw, s)
                end

                ------------------------------------------ STOW / TAKE
                local function rowIndex(kind)
                  for i, r in ipairs(s:rows()) do
                    if r.kind == kind then return i end
                  end
                end
                local function press(kind)
                  s.index = rowIndex(kind)
                  s.message = nil
                  _G.__PRESS = "a"
                  pcheck(label .. " case " .. kind, s.update, s)
                  _G.__PRESS = nil
                  checkMessage(kind)
                end

                local ballsBefore = 0
                for _, id in ipairs(rec.exports.balls or {}) do
                  ballsBefore = ballsBefore + (game.save.inventory[id] or 0)
                end
                check(ballsBefore > 0,
                  label .. " nothing was crafted to stow")

                press("stow")
                local leftInBag = 0
                for _, id in ipairs(rec.exports.balls or {}) do
                  leftInBag = leftInBag + (game.save.inventory[id] or 0)
                end
                check(leftInBag == 0,
                  label .. " STOW left balls in the bag")
                -- apricorns must NOT be stowed: they are vanilla items
                check(apricornTotal(game.save) > 0,
                  label .. " STOW took the apricorns too")
                -- and neither may the case itself, or it strands them
                check(game.save.inventory.BALL_CASE == nil
                        or game.save.inventory.BALL_CASE > 0,
                  label .. " STOW swallowed the BALL CASE")

                press("take")
                local backInBag = 0
                for _, id in ipairs(rec.exports.balls or {}) do
                  backInBag = backInBag + (game.save.inventory[id] or 0)
                end
                check(backInBag == ballsBefore,
                  ("%s TAKE BACK returned %d of %d")
                    :format(label, backInBag, ballsBefore))

                -- THE ONE THAT COSTS REAL ITEMS: a full pocket must
                -- return what fits and keep the rest, losing nothing.
                press("stow")
                local vanillaAdd = rec.stubs["src.inventory.Bag"].add
                rec.stubs["src.inventory.Bag"].add = function() return false end
                press("take")
                rec.stubs["src.inventory.Bag"].add = vanillaAdd
                local stranded = 0
                for _, id in ipairs(rec.exports.balls or {}) do
                  stranded = stranded + (game.save.inventory[id] or 0)
                end
                check(stranded == 0,
                  label .. " TAKE BACK added into a full pocket")
                press("take")
                local recovered = 0
                for _, id in ipairs(rec.exports.balls or {}) do
                  recovered = recovered + (game.save.inventory[id] or 0)
                end
                check(recovered == ballsBefore,
                  ("%s FULL POCKET LOST BALLS: %d of %d came back")
                    :format(label, recovered, ballsBefore))

                -- 0.8.14 ( #1): ONE blocked type must not
                -- strand the types after it.  Block the first stowed type
                -- only; every other type comes back, the blocked one stays
                -- in the case and returns on the next TAKE BACK.
                local held = {}
                for _, id in ipairs(rec.exports.balls or {}) do
                  if (game.save.inventory[id] or 0) > 0 then held[#held + 1] = id end
                end
                if #held >= 2 then
                  local first = held[1]
                  press("stow")
                  rec.stubs["src.inventory.Bag"].add = function(save, id, qty, data)
                    if id == first then return false end
                    return vanillaAdd(save, id, qty, data)
                  end
                  press("take")
                  rec.stubs["src.inventory.Bag"].add = vanillaAdd
                  local later = 0
                  for i = 2, #held do later = later + (game.save.inventory[held[i]] or 0) end
                  check(later > 0 and (game.save.inventory[first] or 0) == 0,
                    label .. " TAKE BACK stopped at the first blocked type")
                  press("take")
                  local all = 0
                  for _, id in ipairs(rec.exports.balls or {}) do
                    all = all + (game.save.inventory[id] or 0)
                  end
                  check(all == ballsBefore,
                    ("%s blocked-type TAKE BACK lost balls: %d of %d")
                      :format(label, all, ballsBefore))
                else
                  check(false, label .. " blocked-type test needs two ball types stocked")
                end

                -- 0.9.3: TAKE BACK walks what is STOWED.
                -- A ball stowed under a bigger BALL_IDS (CANON BALL SET on,
                -- or a test build's id) comes back while SOME mod registers
                -- it, and one nobody registers stays in the case, not lost.
                do
                  game.data.items.KB_TEST_FOREIGN = { id = "KB_TEST_FOREIGN", name = "FOREIGN" }
                  local stow = rec.saveStore.stowed or {}
                  stow.KB_TEST_FOREIGN = 2
                  stow.KB_TEST_UNREGISTERED = 3
                  rec.saveStore.stowed = stow
                  local before = game.save.inventory.KB_TEST_FOREIGN or 0
                  -- canReturn asks mod.game.data, as on device.
                  local priorModGame = rec.modGame
                  rec.modGame = game
                  press("take")
                  rec.modGame = priorModGame
                  check((game.save.inventory.KB_TEST_FOREIGN or 0) == before + 2,
                    label .. " TAKE BACK skipped a stowed id outside BALL_IDS")
                  check(game.save.inventory.KB_TEST_UNREGISTERED == nil
                      and (rec.saveStore.stowed or {}).KB_TEST_UNREGISTERED == 3,
                    label .. " TAKE BACK dropped or misplaced an unregistered stowed id")
                  game.save.inventory.KB_TEST_FOREIGN = nil
                  rec.saveStore.stowed.KB_TEST_UNREGISTERED = nil
                  game.data.items.KB_TEST_FOREIGN = nil
                end

                -- COUNT, not just contents.  checkMessage returns early
                -- on a nil message, so if a press ever stopped setting
                -- one the width check would pass by inspecting nothing.
                -- One per recipe crafted, plus the five action presses
                -- above (stow, take, stow, take-into-full, take).
                check(msgSeen >= recipeRows + 5,
                  ("%s only %d messages checked, expected >= %d")
                    :format(label, msgSeen, recipeRows + 5))
              end

              -- THE FAILURE PATH THAT COSTS MATERIALS: a full pocket must
              -- consume nothing.
              local full = fakeGame()
              full.data.items = game.data.items
              for _, id in ipairs(APRICORNS) do
                full.save.inventory[id] = 9
              end
              local stocked = apricornTotal(full.save)
              local restoreAdd = rec.stubs["src.inventory.Bag"].add
              rec.stubs["src.inventory.Bag"].add = function() return false end
              local okFull, s2 = pcall(newFn, full)
              if okFull and s2 then
                -- try EVERY recipe against a full pocket, not just one
                for i = 1, math.max(1, rowCount) do
                  s2.index = i
                  s2.message = nil
                  s2.confirm = nil
                  _G.__PRESS = "a"
                  pcheck(label .. " case craft when pack full",
                    s2.update, s2)
                  -- 0.8.12: the first A may only ask; YES + A crafts.
                  if s2.confirm then
                    pcheck(label .. " case craft when pack full (YES)",
                      s2.update, s2)
                    check(s2.message ~= nil,
                      label .. " YES with a full pack said nothing")
                  end
                  _G.__PRESS = nil
                end
                check(apricornTotal(full.save) == stocked,
                  label .. " FULL POCKET ATE THE APRICORNS")
              end
              rec.stubs["src.inventory.Bag"].add = restoreAdd
            end
          end
        end
      end

      -------------------------------------------- CRYSTAL BALL REVIEW
      do
        local factory = rec.screens.KbCrystalReview
        local newFn = factory and ((type(factory) == "function") and factory
          or factory.new)
        -- GEN 2 ONLY. The screen draws through Chrome, and Chrome cannot
        -- be required at all on a Gen 1 game -- so registering it there
        -- would hand Screens.push a factory whose draw calls into nil.
        -- The CRYSTAL BALL still catches on Gen 1; it just has no review.
        if gen == 1 then
          check(newFn == nil,
            label .. " CRYSTAL review is registered on Gen 1, where its "
              .. "renderer cannot be loaded")
        else
          check(type(newFn) == "function",
            label .. " CRYSTAL review screen is not registered")
        end
        if type(newFn) == "function" then
          local function addDisplayData(g)
            g.data.pokemon.PIKACHU = { name = "PIKACHU" }
            g.data.moves.THUNDERBOLT = { name = "THUNDERBOLT", pp = 15 }
          end
          local function press(screen, key)
            _G.__PRESS = key
            pcheck(label .. " crystal press " .. key, screen.update, screen)
            _G.__PRESS = nil
          end
          local function reviewFor(g, mon)
            local s = newFn(g, { record = { game = g, mon = mon } })
            s:update() -- arm; the opening A press may not choose anything
            return s
          end

          -- KEEP is the default and can never change storage.
          local keepGame = fakeGame()
          addDisplayData(keepGame)
          local keepMon = { species = "PIKACHU", nickname = "SPARKY",
            level = 12, dvs = { hp = 10, attack = 12, defense = 9,
              speed = 15, special = 11 }, moves = {
              { id = "THUNDERBOLT", pp = 12, maxPp = 15 },
            } }
          keepGame.save.party[1] = keepMon
          local keep = reviewFor(keepGame, keepMon)
          pcheck(label .. " crystal details draw", keep.draw, keep)
          -- 0.8.12: KEEP / RELEASE / MOVES; MOVES is a page, B comes back.
          press(keep, "up")
          check(keep.choice == 3, label .. " up from KEEP did not wrap to MOVES")
          press(keep, "a")
          check(keep.page == 2, label .. " MOVES opened no page")
          pcheck(label .. " crystal moves draw", keep.draw, keep)
          press(keep, "b")
          check(keep.page == 1, label .. " B on MOVES did not come back")
          press(keep, "down")
          check(keep.choice == 1, label .. " down from MOVES did not wrap to KEEP")
          press(keep, "a")
          check(keepGame.save.party[1] == keepMon,
            label .. " KEEP changed the caught Pokemon")
          check(keepGame.save.inventory.CRYSTAL_BALL == nil,
            label .. " KEEP incorrectly refunded the ball")

          -- RELEASE is two-step: selecting it only opens confirmation.
          local releaseGame = fakeGame()
          addDisplayData(releaseGame)
          local releaseMon = { species = "PIKACHU", level = 8,
            dvs = {}, moves = {} }
          releaseGame.save.party[1] = releaseMon
          local release = reviewFor(releaseGame, releaseMon)
          press(release, "down")
          press(release, "a")
          check(releaseGame.save.party[1] == releaseMon,
            label .. " selecting RELEASE removed before confirmation")
          check(releaseGame.save.inventory.CRYSTAL_BALL == nil,
            label .. " selecting RELEASE refunded before confirmation")
          pcheck(label .. " crystal release question draw", release.draw, release)
          press(release, "b")
          check(releaseGame.save.party[1] == releaseMon,
            label .. " cancelling RELEASE changed the catch")
          -- 0.8.12: the game's YES/NO -- NO + A backs out too.
          press(release, "a")
          press(release, "down")
          press(release, "a")
          check(releaseGame.save.party[1] == releaseMon
              and releaseGame.save.inventory.CRYSTAL_BALL == nil
              and not release.confirm and not release.message,
            label .. " NO on the RELEASE question changed the catch")
          press(release, "a")
          press(release, "a")
          check(#releaseGame.save.party == 0,
            label .. " confirmed RELEASE left the party catch")
          check(releaseGame.save.inventory.CRYSTAL_BALL == 1,
            label .. " confirmed RELEASE did not refund one ball")
          check(release.message and release.message[2] == "POKEMON released.",
            label .. " confirmed RELEASE gave no success message")

          -- The same exact-identity rule works when vanilla boxed it.
          local boxGame = fakeGame()
          addDisplayData(boxGame)
          local boxMon = { species = "PIKACHU", level = 9,
            dvs = {}, moves = {} }
          boxGame.save.boxes = { {}, { boxMon } }
          local boxed = reviewFor(boxGame, boxMon)
          press(boxed, "down")
          press(boxed, "a")
          press(boxed, "a")
          check(#boxGame.save.boxes[2] == 0,
            label .. " RELEASE left the exact boxed catch")
          check(boxGame.save.inventory.CRYSTAL_BALL == 1,
            label .. " boxed RELEASE did not refund one ball")

          -- If the refund cannot fit, removal is forbidden.
          local fullGame = fakeGame()
          addDisplayData(fullGame)
          local fullMon = { species = "PIKACHU", level = 10,
            dvs = {}, moves = {} }
          fullGame.save.party[1] = fullMon
          local fullReview = reviewFor(fullGame, fullMon)
          local liveAdd = rec.stubs["src.inventory.Bag"].add
          rec.stubs["src.inventory.Bag"].add = function() return false end
          press(fullReview, "down")
          press(fullReview, "a")
          press(fullReview, "a")
          rec.stubs["src.inventory.Bag"].add = liveAdd
          check(fullGame.save.party[1] == fullMon,
            label .. " failed refund still removed the catch")
          check(fullGame.save.inventory.CRYSTAL_BALL == nil,
            label .. " failed refund changed inventory")
          check(fullReview.message
              and fullReview.message[2] == "POKEMON kept.",
            label .. " failed refund did not say the catch was kept")

          -- 0.8.13: a held item comes back with the ball,
          -- from the party and from a box; no room for the item refuses the
          -- release and leaves the save exactly as it was.
          local function itemCase(where)
            local g = fakeGame()
            addDisplayData(g)
            local m = { species = "PIKACHU", level = 9, dvs = {}, moves = {},
              item = "METAL_COAT" }
            if where == "box" then
              g.save.boxes = g.save.boxes or {}
              g.save.boxes[1] = { m }
            else
              g.save.party[1] = m
            end
            return g, m
          end
          for _, where in ipairs({ "party", "box" }) do
            local g, m = itemCase(where)
            local r = reviewFor(g, m)
            press(r, "down"); press(r, "a"); press(r, "a")
            local gone = where == "box" and #(g.save.boxes[1]) == 0
              or where == "party" and #g.save.party == 0
            check(gone, label .. " " .. where .. " RELEASE with item left the catch")
            check(g.save.inventory.CRYSTAL_BALL == 1
                and g.save.inventory.METAL_COAT == 1,
              label .. " " .. where .. " RELEASE did not return ball AND item")
            check(r.message and r.message[1] == "Ball and item"
                and r.message[2] == "returned.",
              label .. " " .. where .. " RELEASE with item said the wrong thing")
          end
          do
            local g, m = itemCase("party")
            local r = reviewFor(g, m)
            local liveAdd = rec.stubs["src.inventory.Bag"].add
            rec.stubs["src.inventory.Bag"].add = function(save, id, qty, data)
              if id == "METAL_COAT" then return false end
              return liveAdd(save, id, qty, data)
            end
            press(r, "down"); press(r, "a"); press(r, "a")
            rec.stubs["src.inventory.Bag"].add = liveAdd
            check(g.save.party[1] == m and m.item == "METAL_COAT",
              label .. " full item pocket still released the catch")
            check(g.save.inventory.CRYSTAL_BALL == nil
                and g.save.inventory.METAL_COAT == nil,
              label .. " full item pocket left a refund behind")
            check(r.message and r.message[2] == "POKEMON kept.",
              label .. " full item pocket did not say the catch was kept")
          end

          -- Ambiguous identity must fail safe before either mutation.
          local duplicateGame = fakeGame()
          addDisplayData(duplicateGame)
          local duplicateMon = { species = "PIKACHU", level = 11,
            dvs = {}, moves = {} }
          duplicateGame.save.party = { duplicateMon, duplicateMon }
          local duplicate = reviewFor(duplicateGame, duplicateMon)
          press(duplicate, "down")
          press(duplicate, "a")
          press(duplicate, "a")
          check(#duplicateGame.save.party == 2,
            label .. " ambiguous identity removed a Pokemon")
          check(duplicateGame.save.inventory.CRYSTAL_BALL == nil,
            label .. " ambiguous identity refunded a ball")

          -- pokemon.caught only queues; the screen waits for the engine's
          -- generation-specific quiet-world condition.
          local qGame = fakeGame()
          addDisplayData(qGame)
          local qMon = { species = "PIKACHU", level = 7,
            dvs = {}, moves = {} }
          qGame.save.party[1] = qMon
          local Screens_ = rec.stubs["src.ui.Screens"]
          for i = #Screens_._pushed, 1, -1 do Screens_._pushed[i] = nil end
          for _, fn in ipairs(rec.events["pokemon.caught"] or {}) do
            fn({ ball = "CRYSTAL_BALL", mon = qMon,
              species = "PIKACHU", game = qGame })
          end
          if gen == 2 then
            qGame.world.busy = function() return true end
            rec.stubs["src.core.Game2"].update(qGame, 0.016)
            check(#Screens_._pushed == 0,
              label .. " CRYSTAL review opened while Gen2 world was busy")
            qGame.world.busy = function() return false end
            rec.stubs["src.core.Game2"].update(qGame, 0.016)
          else
            local ow = { transitioning = true }
            qGame.overworld = ow
            qGame.stack:push(ow)
            rec.stubs["src.core.Game"].update(qGame, 0.016)
            check(#Screens_._pushed == 0,
              label .. " CRYSTAL review opened during Gen1 transition")
            ow.transitioning = false
            rec.stubs["src.core.Game"].update(qGame, 0.016)
          end
          check(#Screens_._pushed == 1
              and Screens_._pushed[1] == "KbCrystalReview",
            label .. " CRYSTAL review did not open on a quiet frame")
        end
      end
    end
  end
end

-------------------------------------------------------- every Gen 2 ROM

-- Gold, Silver and Crystal are explicit fixtures, with deliberately
-- different Kurt keys. This proves the handoff follows live map identity
-- instead of accidentally continuing to pass on Gold's historical key.
--
-- The `kurt2` values are the real second SPRITE_KURT object: Gold and
-- Silver repeat the same key on both objects, Crystal does not. Both keys
-- are taken from the imported map caches, not invented.
for _, version in ipairs({
  { id = "gold", engine = "gs", kurt = "55:45e3" },
  { id = "silver", engine = "gs", kurt = "silver:kurt" },
  { id = "crystal", engine = "crystal",
    kurt = "63:6178", kurt2 = "63:63bd" },
}) do
  local label = "gen2 " .. version.id
  local ok, err, rec = loadMod(2,
    { cheap_balls = true, canon_balls = true }, nil,
    version.id, version.engine)
  check(ok, label .. " entry chunk -> " .. tostring(err))
  if ok then
    local items = rec.registries.items or {}
    if version.id == "crystal" then
      check(items.GS_BALL == nil,
        label .. " replaced Crystal's native GS BALL story item")
    else
      check(items.GS_BALL ~= nil,
        label .. " did not register the throwable GS BALL")
    end

    local game = fakeGame(version.kurt, version.kurt2)
    rec.modGame = game
    for id in pairs(rec.registries.items or {}) do
      game.data.items[id] = { id = id, price = 1 }
    end
    for _, fn in ipairs(rec.events["game.ready"] or {}) do
      pcheck(label .. " game.ready", fn, { game = game })
    end

    for _, fn in ipairs(rec.events["script.started"] or {}) do
      pcheck(label .. " Kurt start", fn,
        { ctx = { scriptKey = version.kurt } })
    end
    game.save.inventory.LURE_BALL = 1
    for _, fn in ipairs(rec.events["script.ended"] or {}) do
      pcheck(label .. " Kurt end", fn,
        { ctx = { scriptKey = version.kurt }, completed = true })
    end
    check(game.save.inventory.BALL_CASE == 1,
      label .. " did not resolve Kurt and award the BALL CASE")
    check(game.save.inventory.CHERISH_BALL == 1,
      label .. " did not award Kurt's CHERISH BALL")

    -- The OTHER Kurt object must count too. On Crystal the two objects
    -- run genuinely different scripts, so a resolver that quietly picks
    -- one of them would still pass every check above.
    if version.kurt2 then
      local ok2, err2, rec2 = loadMod(2,
        { cheap_balls = true, canon_balls = true }, nil,
        version.id, version.engine)
      check(ok2, label .. " second-Kurt entry chunk -> " .. tostring(err2))
      if ok2 then
        local g2 = fakeGame(version.kurt, version.kurt2)
        rec2.modGame = g2
        for id in pairs(rec2.registries.items or {}) do
          g2.data.items[id] = { id = id, price = 1 }
        end
        for _, fn in ipairs(rec2.events["game.ready"] or {}) do
          pcheck(label .. " second-Kurt ready", fn, { game = g2 })
        end
        for _, fn in ipairs(rec2.events["script.started"] or {}) do
          pcheck(label .. " second-Kurt start", fn,
            { ctx = { scriptKey = version.kurt2 } })
        end
        g2.save.inventory.LURE_BALL = 1
        for _, fn in ipairs(rec2.events["script.ended"] or {}) do
          pcheck(label .. " second-Kurt end", fn,
            { ctx = { scriptKey = version.kurt2 }, completed = true })
        end
        check(g2.save.inventory.BALL_CASE == 1,
          label .. " did not recognise the second SPRITE_KURT object")
      end
    end

    local stock = {}
    for _, id in ipairs(game.data.gen2Marts.lists[1]) do stock[id] = true end
    for _, id in ipairs({
      "CAGE_BALL", "CRYSTAL_BALL", "STRANGE_BALL", "ORIGIN_BALL",
    }) do
      check(stock[id], label .. " dev shelf lacks " .. id)
    end
    check((stock.GS_BALL == true) == (version.id ~= "crystal"),
      label .. " GS BALL shelf ownership is wrong")

    local cap = rec.stubs["src.inventory.Bag"].capacity({}, "BALL")
    local expected = version.id == "crystal" and 68 or 69 -- 14 tactical loads + SPORT (0.9.28)
    check(cap == expected,
      ("%s dev headroom is %s, expected %d")
        :format(label, tostring(cap), expected))
  end
end

---------------------------------------------------------------- coexistence

-- Gold must yield all seven shared ids either when the player disables the
-- set or when a Gold-capable Custom Poke Balls mod is present.  LUXURY and
-- CHERISH remain ours, and the reduced headroom is 12 native + 13 ours.
for _, mode in ipairs({ "option-off", "custom-pokeballs" }) do
  local options = { cheap_balls = false, canon_balls = mode ~= "option-off" }
  local found = mode == "custom-pokeballs"
    and { custom_pokeballs = { exports = {} } } or nil
  local label = "gen2 coexistence " .. mode
  local ok, err, rec = loadMod(2, options, found)
  check(ok, label .. " entry chunk -> " .. tostring(err))
  if ok then
    local ids = {
      "QUICK_BALL", "TIMER_BALL", "NET_BALL", "DUSK_BALL",
      "REPEAT_BALL", "DREAM_BALL", "DIVE_BALL",
    }
    local items = rec.registries.items or {}
    local exported = {}
    for _, id in ipairs(rec.exports.balls or {}) do exported[id] = true end
    check(items.LUXURY_BALL ~= nil, label .. " lost LUXURY BALL")
    check(items.CHERISH_BALL ~= nil, label .. " lost CHERISH BALL")
    for _, id in ipairs(ids) do
      check(items[id] == nil, label .. " registered shared id " .. id)
      check(not exported[id], label .. " exported shared id " .. id)
    end

    local game = fakeGame()
    rec.modGame = game
    for id in pairs(items) do game.data.items[id] = { id = id, price = 1 } end
    for _, fn in ipairs(rec.events["game.ready"] or {}) do
      pcheck(label .. " game.ready", fn, { game = game })
    end
    local stock = {}
    for _, id in ipairs(game.data.gen2Marts.lists[1]) do stock[id] = true end
    check(stock.LUXURY_BALL, label .. " mart lost LUXURY BALL")
    check(not stock.CHERISH_BALL, label .. " mart sells CHERISH BALL")
    for _, id in ipairs(ids) do
      check(not stock[id], label .. " stocked shared id " .. id)
    end

    local cap = rec.stubs["src.inventory.Bag"].capacity({}, "BALL")
    check(cap == 56,
      ("%s headroom is %s, expected 56 (12 + 13 + 31 ROUND 2)")
        :format(label, tostring(cap)))
  end
end

------------------------------------------------------------------- ROUND 2
-- 0.9.0: the 17 approved balls that need no other mod.  Every
-- assertion is on an OUTCOME -- the rate byte the engine reads, the bag,
-- the foe's HP, the flee answer, the queued line -- never "it ran".
do
  local label = "round2 crystal"
  local ok, err, rec = loadMod(2, { cheap_balls = false, canon_balls = true },
    nil, "crystal", "crystal")
  check(ok, label .. " entry chunk -> " .. tostring(err))
  if ok then
    local ROUND2 = {
      "FEATHER_BALL", "WING_BALL", "JET_BALL", "LEADEN_BALL", "GIGATON_BALL",
      "SNEAK_BALL", "FISHING_BALL", "BOOST_BALL", "BOOMERANG_BALL",
      "BOMB_BOMB_BALL", "CHASE_BALL", "STONE_BALL", "MAGMA_BALL",
      "AQUA_BALL", "PLASMA_BALL", "DARK_BALL", "SPORT_BALL",
    }
    -- 0.9.2: removed; must never register again by accident.
    for _, gone in ipairs({ "MAGMA_GREAT_BALL", "AQUA_GREAT_BALL" }) do
      check((rec.registries.items or {})[gone] == nil,
        label .. " still registers removed " .. gone)
    end
    check(((rec.registries.items or {}).BOOMERANG_BALL or {}).name == "BOOMRANGBALL",
      label .. " BOOMERANG_BALL name is not BOOMRANGBALL")
    check(((rec.registries.items or {}).BOMB_BOMB_BALL or {}).name == "BOMBOMB BALL",
      label .. " BOMB_BOMB_BALL name is not BOMBOMB BALL")
    local items = rec.registries.items or {}
    for _, id in ipairs(ROUND2) do
      local r = items[id]
      check(r ~= nil, label .. " did not register " .. id)
      if r then
        -- PACK prints names at x 8 of 20 (PackMenu LIST_X): 12 columns.
        check(#r.name <= 12,
          ("%s %s name is %d cols (max 12)"):format(label, id, #r.name))
        local n = 0
        for line in tostring(r.description):gmatch("[^\n]+") do
          n = n + 1
          check(#line <= 18, ("%s %s desc line %d cols"):format(label, id, #line))
        end
        check(n == 2, label .. " " .. id .. " description is not two lines")
      end
    end

    -- Shelves: GREAT/ULTRA shops get the ordinary ones, the herb shop gets
    -- SNEAK, Mahogany (both lists) gets FISHING, nobody sells a craft ball.
    local game = fakeGame()
    game.data.gen2Marts.lists = {
      { "POKE_BALL", "GREAT_BALL", "ULTRA_BALL" },
      { "ENERGYPOWDER", "ENERGY_ROOT", "HEAL_POWDER", "REVIVAL_HERB" },
      { "TINYMUSHROOM", "SLOWPOKETAIL", "POKE_BALL", "POTION" },
      { "RAGECANDYBAR", "GREAT_BALL", "SUPER_POTION" },
      { "POTION", "ANTIDOTE" },
    }
    rec.modGame = game
    for id in pairs(items) do game.data.items[id] = { id = id, price = 1,
      name = items[id].name } end
    for _, fn in ipairs(rec.events["game.ready"] or {}) do
      pcheck(label .. " game.ready", fn, { game = game })
    end
    local function stocked(i)
      local s = {}
      for _, id in ipairs(game.data.gen2Marts.lists[i]) do s[id] = true end
      return s
    end
    local great, herb, mah1, mah2, early =
      stocked(1), stocked(2), stocked(3), stocked(4), stocked(5)
    for _, id in ipairs({ "BOOST_BALL", "BOOMERANG_BALL", "BOMB_BOMB_BALL",
        "CHASE_BALL", "STONE_BALL", "MAGMA_BALL",
        "AQUA_BALL", "PLASMA_BALL" }) do
      check(great[id], label .. " GREAT shelf lacks " .. id)
      check(not early[id], label .. " early mart sells " .. id)
    end
    check(herb.SNEAK_BALL and not great.SNEAK_BALL,
      label .. " SNEAK BALL is not the herb shop's alone")
    check(mah1.FISHING_BALL and mah2.FISHING_BALL and not great.FISHING_BALL,
      label .. " FISHING BALL is not Mahogany's alone")
    for i = 1, 5 do  -- 0.9.7: a Rocket drop, never a shelf
      check(not stocked(i).DARK_BALL, label .. " a shelf sells DARK BALL")
      -- 0.9.28: the contest prize, never a shelf (developer: no shelf).
      check(not stocked(i).SPORT_BALL, label .. " a shelf sells SPORT BALL")
    end
    check(game.data.items.SPORT_BALL.pocket == "BALL", label .. " SPORT_BALL pocket")
    for _, id in ipairs({ "FEATHER_BALL", "WING_BALL", "JET_BALL",
        "LEADEN_BALL", "GIGATON_BALL" }) do
      for i = 1, 5 do
        check(not stocked(i)[id], label .. " a shelf sells craft ball " .. id)
      end
      check(game.data.items[id].pocket == "BALL", label .. " " .. id .. " pocket")
    end
    -- Gold throw palette: each has its own row, body on pal2.
    for _, id in ipairs(ROUND2) do
      local pal = rec.stubs["src.ui.gen2.BattleState"].ballPalette({}, id)
      check(type(pal) == "string" and pal:find("^PAL_KB_"),
        label .. " " .. id .. " throws grey: " .. tostring(pal))
    end

    -- Catch multipliers, on the rate byte.
    local hook = rec.hooks["catch.rate"]
    local BASE = 40
    local function rate(ball, def, extra)
      local o = { catchRate = BASE, species = "MAGIKARP",
                  battle = { turn = 2 }, mon = { volatile = { turnsTaken = 1 } } }
      for k, v in pairs(extra or {}) do o[k] = v end
      if o.battle == false then o.battle = nil end
      if o.mon == false then o.mon = nil end
      o.def = def or { types = { "NORMAL" }, baseStats = { speed = 50 } }
      hook(function() return false, o.catchRate end, ball, o.mon, o.def, o)
      return o.catchRate
    end
    local flier = { types = { "NORMAL", "FLYING" }, baseStats = { speed = 56 } }
    local fast = { types = { "GROUND" }, baseStats = { speed = 120 } }
    local slow = { types = { "GROUND" }, baseStats = { speed = 95 } }
    for ball, m in pairs({ FEATHER_BALL = 2, WING_BALL = 3, JET_BALL = 4 }) do
      check(rate(ball, flier) == BASE * m, label .. " " .. ball .. " missed a FLYING type")
      check(rate(ball, fast) == BASE * m, label .. " " .. ball .. " missed speed 120")
      check(rate(ball, slow) == BASE, label .. " " .. ball .. " boosted speed 95")
      check(rate(ball, { types = { "GROUND" } }) == BASE,
        label .. " " .. ball .. " boosted with no base stats")
    end
    local fresh = { mon = { volatile = {} } }
    check(rate("LEADEN_BALL", nil, fresh) == 80, label .. " LEADEN missed an unmoved foe")
    check(rate("LEADEN_BALL", nil, { mon = {} }) == 80,
      label .. " LEADEN missed a foe with no volatile yet")
    check(rate("LEADEN_BALL") == BASE, label .. " LEADEN boosted a foe that moved")
    check(rate("LEADEN_BALL", nil, { status = "sleep" }) == 80,
      label .. " LEADEN missed a sleeping foe")
    check(rate("LEADEN_BALL", nil, { mon = false }) == BASE,
      label .. " LEADEN boosted with no live mon")
    check(rate("GIGATON_BALL", nil, fresh) == 120, label .. " GIGATON unmoved not 3x")
    check(rate("GIGATON_BALL", nil, { status = "sleep" }) == 160,
      label .. " GIGATON asleep not 4x")
    check(rate("GIGATON_BALL") == BASE, label .. " GIGATON boosted a moved foe")
    -- 0.9.4: a move that never reached turnsTaken++ still
    -- counts as having moved.
    do
      local foeMon = { volatile = {} }
      rec.stubs["src.battle.gen2.Battle"].useMove({}, foeMon, {}, "MIRROR_MOVE")
      check(rate("LEADEN_BALL", nil, { mon = foeMon }) == BASE,
        label .. " LEADEN boosted after a failed Mirror Move")
      check(rate("GIGATON_BALL", nil, { mon = foeMon }) == BASE,
        label .. " GIGATON boosted after a failed Mirror Move")
    end
    check(rate("BOOST_BALL") == 60, label .. " BOOST not 1.5x")
    check(rate("SPORT_BALL") == 60 and rate("SPORT_BALL", flier) == 60,
      label .. " SPORT not 1.5x everywhere")
    for _, b in ipairs({ "SNEAK_BALL", "FISHING_BALL", "BOOMERANG_BALL", "BOMB_BOMB_BALL" }) do
      check(rate(b) == BASE, label .. " " .. b .. " is not plain odds")
    end
    check(rate("CHASE_BALL", nil, { species = "EEVEE" }) == 120,
      label .. " CHASE missed a runner")
    check(rate("CHASE_BALL", nil, { species = "ABRA" }) == 120,
      label .. " CHASE missed ABRA")
    check(rate("CHASE_BALL", nil, { species = "PIDGEY" }) == BASE,
      label .. " CHASE boosted a non-runner")
    check(rate("CHASE_BALL", nil, { species = "RAIKOU", catchRate = 3 }) == 3,
      label .. " CHASE raised a legendary's catch rate above 3")
    local rock = { types = { "ROCK", "GROUND" } }
    check(rate("STONE_BALL", rock) == 120, label .. " STONE not 3x on ROCK")
    check(rate("STONE_BALL", rock, { battle = { turn = 0 } }) == BASE,
      label .. " STONE boosted on the first turn")
    check(rate("STONE_BALL", rock, { battle = false }) == BASE,
      label .. " STONE boosted with no battle (must fail closed)")
    check(rate("STONE_BALL") == BASE, label .. " STONE boosted a non-ROCK")
    local function typed(t) return { types = { t } } end
    for ball, case in pairs({
      MAGMA_BALL = { { "FIRE", "GROUND", "ROCK" }, 100 },
      AQUA_BALL = { { "WATER", "ICE" }, 100 },
      PLASMA_BALL = { { "ELECTRIC", "STEEL" }, 100 },
    }) do
      for _, t in ipairs(case[1]) do
        check(rate(ball, typed(t)) == case[2],
          ("%s %s on %s is %s, want %d"):format(label, ball, t,
            tostring(rate(ball, typed(t))), case[2]))
      end
      check(rate(ball, typed("NORMAL")) == BASE, label .. " " .. ball .. " boosted NORMAL")
    end

    -- After a miss: the useItem wrap + battle.ball_thrown, end to end.
    local Screen = rec.stubs["src.ui.gen2.BattleState"]
    local Battle2 = rec.stubs["src.battle.gen2.Battle"]
    local function throw(ball, foe, caught)
      local battle = { enemy = foe }
      local screen = { _save = game.save, _attempt = function()
        for _, fn in ipairs(rec.events["battle.ball_thrown"] or {}) do
          fn({ ball = ball, battle = battle, caught = caught, mon = foe })
        end
      end }
      Screen.useItem(screen, ball)
      return screen, battle
    end
    local function lines(screen)
      local out = {}
      for i, ev in ipairs(screen.queue) do
        out[i] = ev
        if ev.text then
          local n = 0
          for line in ev.text:gmatch("[^\n]+") do
            n = n + 1
            check(#line <= 18, label .. " after-miss line too wide: " .. line)
          end
          check(n <= 2, label .. " after-miss text is over two lines")
        end
      end
      return out
    end

    game.save.inventory.BOOMERANG_BALL = 3
    local s1 = throw("BOOMERANG_BALL", { hp = 10, maxHp = 20 }, false)
    local q1 = lines(s1)
    check(game.save.inventory.BOOMERANG_BALL == 3,
      label .. " BOOMERANG was not given back on a miss")
    check(q1[1].kind == "ball-result" and q1[2].kind == "message",
      label .. " BOOMERANG line is not right after the ball result")
    throw("BOOMERANG_BALL", { hp = 10, maxHp = 20 }, true)
    check(game.save.inventory.BOOMERANG_BALL == 2,
      label .. " BOOMERANG came back on a CATCH")
    -- 0.9.3: a miss from a full stack of 99 stays 99 in the
    -- PACK and sends nothing to the PC -- refunded AFTER the spend.
    game.save.inventory.BOOMERANG_BALL = 99
    game.save.pcItems = game.save.pcItems or {}
    local pcBoom = game.save.pcItems.BOOMERANG_BALL or 0
    local s99 = throw("BOOMERANG_BALL", { hp = 10, maxHp = 20 }, false)
    check(game.save.inventory.BOOMERANG_BALL == 99
        and (game.save.pcItems.BOOMERANG_BALL or 0) == pcBoom,
      label .. " BOOMERANG at 99 went to the PC or was lost")
    check(s99.queue[2] and s99.queue[2].text == "The ball came\nback to you!",
      label .. " BOOMERANG at 99 said the wrong line")
    game.save.inventory.BOOMERANG_BALL = 2

    local foe = { hp = 40, maxHp = 80, item = "BERRY" }
    game.data.items.BERRY = { id = "BERRY", name = "BERRY" }
    local s2 = throw("SNEAK_BALL", foe, false)
    check(foe.item == nil and (game.save.inventory.BERRY or 0) == 1,
      label .. " SNEAK did not take the held item")
    local q2 = lines(s2)
    check(q2[2] and q2[2].text and q2[2].text:find("BERRY", 1, true),
      label .. " SNEAK line does not name the item")
    local s2b = throw("SNEAK_BALL", { hp = 40, maxHp = 80 }, false)
    check(#s2b.queue == 2, label .. " SNEAK spoke with no item to take")

    local bomb = { hp = 40, maxHp = 80 }
    local s3 = throw("BOMB_BOMB_BALL", bomb, false)
    check(bomb.hp == 30, label .. " BOMB-BOMB did not take 1/8 max HP (40 -> 30)")
    local q3 = lines(s3)
    check(q3[2] and q3[2].kind == "damage" and q3[2].side == "enemy"
        and q3[2].hp == 30, label .. " BOMB-BOMB queued no HP-bar damage event")
    local low = { hp = 3, maxHp = 80 }
    throw("BOMB_BOMB_BALL", low, false)
    check(low.hp == 1, label .. " BOMB-BOMB went below 1 HP or did nothing")
    throw("BOMB_BOMB_BALL", low, false)
    check(low.hp == 1, label .. " BOMB-BOMB knocked out a 1 HP foe")

    local _, chased = throw("CHASE_BALL", { species = "RAIKOU", hp = 1, maxHp = 1 }, false)
    check(Battle2.tryEnemyFlee(chased) == false,
      label .. " CHASE did not stop the roamer fleeing that turn")
    check(Battle2.tryEnemyFlee(chased) == true,
      label .. " CHASE hold lasted past one turn")
    local _, chased2 = throw("CHASE_BALL", { species = "RAIKOU" }, false)
    for _, fn in ipairs(rec.events["battle.turn_ended"] or {}) do
      fn({ battle = chased2 })
    end
    check(Battle2.tryEnemyFlee(chased2) == true,
      label .. " CHASE hold survived turn_ended")
    -- 0.9.35 (Desk balls-review-1220 Q1): a held ABRA's TELEPORT fails that
    -- turn with the engine's own "But it failed!"; the next turn it works.
    do
      local _, held = throw("CHASE_BALL", { species = "ABRA" }, false)
      local said = {}
      held.player = held.player or {}
      held.sideOf = function(self, m) return m == self.player and "player" or "enemy" end
      held.markMissed = function(self) self.missed = true end
      held.romText = function(_, id) return id end
      held.emit = function(_, e) said[#said + 1] = e.text end
      local foe = held.enemy or {}
      local tele = Battle2.moveEffectRecordFor(nil, "EFFECT_TELEPORT")
      tele.run(held, held.player)
      check(held.fled == true, label .. " the hold stopped the PLAYER's own TELEPORT")
      held.fled = nil
      tele = Battle2.moveEffectRecordFor(nil, "EFFECT_TELEPORT")
      tele.run(held, foe)
      check(held.fled == nil and held.missed and said[#said] == "ButItFailedText",
        label .. " a held ABRA still TELEPORTED away")
      for _, fn in ipairs(rec.events["battle.turn_ended"] or {}) do fn({ battle = held }) end
      Battle2.moveEffectRecordFor(nil, "EFFECT_TELEPORT").run(held, foe)
      check(held.fled == true, label .. " TELEPORT stayed blocked past the turn")
      check(Battle2.moveEffectRecordFor(nil, "EFFECT_SKETCH") == nil,
        label .. " the TELEPORT guard touched another effect")
    end
    local _, plain = throw("CHASE_BALL", { species = "PIDGEY" }, false)
    check(Battle2.tryEnemyFlee(plain) == true,
      label .. " CHASE pinned a non-runner (should not touch it)")

    -- Ordinary balls through the same wrap: no lines added.
    local s5 = throw("POKE_BALL", { hp = 1, maxHp = 1 }, false)
    check(#s5.queue == 2, label .. " a vanilla ball got an after-miss line")

    -- The BALL CASE ladder: WING needs a FEATHER, says so when short, and
    -- consumes it when made.
    local caseFactory = rec.registries.screens and rec.registries.screens.KbBallCase
    local newFn = caseFactory and (caseFactory.new or caseFactory)
    check(type(newFn) == "function", label .. " no BALL CASE screen")
    if type(newFn) == "function" then
      local g = fakeGame()
      for id in pairs(items) do g.data.items[id] = { id = id, name = items[id].name } end
      for _, c in ipairs({ "WHT", "BLU", "YLW", "BLK", "GRN" }) do
        g.save.inventory[c .. "_APRICORN"] = 5
      end
      local s = newFn(g)
      local wing
      for i, r in ipairs(s:rows()) do
        if r.recipe and r.recipe.id == "WING_BALL" then wing = i end
      end
      check(wing ~= nil, label .. " WING BALL recipe missing from the case")
      if wing then
        s.index = wing
        pcheck(label .. " draw WING row", s.draw, s)
        s:make(s:rows()[wing].recipe)
        check(s.message and s.message[2] == "FEATHER BALL.",
          label .. " WING short of a FEATHER did not name it: "
            .. tostring(s.message and s.message[2]))
        check((g.save.inventory.WING_BALL or 0) == 0,
          label .. " WING was made without a FEATHER")
        g.save.inventory.FEATHER_BALL = 1
        s.message = nil
        s:make(s:rows()[wing].recipe)
        check(g.save.inventory.WING_BALL == 1 and g.save.inventory.FEATHER_BALL == nil
            and g.save.inventory.WHT_APRICORN == 4,
          label .. " WING did not consume FEATHER + WHT")
      end
    end
  end
end

--------------------------------------------------------------- DARK BALL
-- 0.9.7: 3x; a Rocket win can drop one; a catch calls
-- Shadow Pokemon's markShadow unless legendary, story or snagGuarded.
do
  local label = "dark ball"
  local marked = {}
  local shadowExports = {
    markShadow = function(mon, def)
      marked[#marked + 1] = { mon = mon, source = def and def.source }
      return true
    end,
  }
  local found = { shadow_pokemon = { id = "shadow_pokemon", exports = shadowExports } }
  local ok, err, rec = loadMod(2, { cheap_balls = false, canon_balls = true },
    found, "crystal", "crystal")
  check(ok, label .. " entry chunk -> " .. tostring(err))
  if ok then
    check(rec.exports._round2Mult("DARK_BALL", {}, {}) == 3,
      label .. " multiplier is not 3")
    local game = fakeGame()
    game.data.pokemon = game.data.pokemon or {}
    game.data.pokemon.RATTATA = { catchRate = 255 }
    game.data.pokemon.LUGIA = { catchRate = 3 }
    rec.modGame = game
    local function fire(name, p)
      for _, fn in ipairs(rec.events[name] or {}) do pcheck(label .. " " .. name, fn, p) end
    end

    -- The catch.  0.9.10: an ordinary wild battle is one that starts
    -- INSIDE an engine encounter roll (the wrapped World stub runs `inside`).
    local W = rec.stubs["src.world.gen2.World"]
    local function startIn(fnName, b, bt)
      W[fnName]({}, function()
        fire("battle.started", { battle = b, kind = "wild", battleType = bt })
      end)
    end
    local b1 = {}
    startIn("tryWildEncounter", b1, 0)
    local rat = { species = "RATTATA" }
    fire("pokemon.caught", { battle = b1, mon = rat, ball = "DARK_BALL" })
    check(#marked == 1 and marked[1].mon == rat
        and marked[1].source == "kanto_balls:dark_ball",
      label .. " plain catch was not sent to markShadow")
    fire("pokemon.caught", { battle = b1, mon = { species = "RATTATA" }, ball = "ULTRA_BALL" })
    check(#marked == 1, label .. " an ULTRA catch was marked")
    fire("pokemon.caught", { battle = b1, mon = { species = "LUGIA" }, ball = "DARK_BALL" })
    check(#marked == 1, label .. " a legendary was marked")
    fire("pokemon.caught", { battle = b1, mon = { species = "RATTATA", snagGuard = "x" },
      ball = "DARK_BALL" })
    check(#marked == 1, label .. " a snagGuarded Pokemon was marked")
    -- A forced battle type (FORCEITEM 10) is a story battle.
    local b2 = {}
    startIn("tryWildEncounter", b2, 10)
    fire("pokemon.caught", { battle = b2, mon = { species = "RATTATA" }, ball = "DARK_BALL" })
    check(#marked == 1, label .. " a FORCEITEM catch was marked")
    -- a battle a mod or script starts itself (Gloom
    -- Patrol's PIKABLU via World:startBattle; a script's startbattle) is
    -- a story battle -- it is not inside any engine encounter roll.
    local b3 = {}
    fire("battle.started", { battle = b3, kind = "wild", battleType = 0 })
    fire("pokemon.caught", { battle = b3, mon = { species = "RATTATA" }, ball = "DARK_BALL" })
    check(#marked == 1, label .. " a mod-started wild catch was marked")
    -- The roll's depth does not leak: after it returns, a mod battle is
    -- story again; each engine roll is ordinary.
    -- the bite's battle starts AFTER updateFishing returns.
    local b4 = {}
    W.updateFishing({ fishing = { phase = "bite", wild = { species = "MAGIKARP" } } })
    fire("battle.started", { battle = b4, kind = "wild", battleType = 4 })
    fire("pokemon.caught", { battle = b4, mon = { species = "RATTATA" }, ball = "DARK_BALL" })
    check(#marked == 2, label .. " a fishing-bite catch was not marked")
    -- A frame of fishing with no bite leaves nothing pending.
    W.updateFishing({ fishing = { phase = "wait" } })
    local bNo = {}
    fire("battle.started", { battle = bNo, kind = "wild", battleType = 0 })
    fire("pokemon.caught", { battle = bNo, mon = { species = "RATTATA" }, ball = "DARK_BALL" })
    check(#marked == 2, label .. " a fishing frame with no bite made the next battle ordinary")
    -- Rock Smash: a rolled mon (index > 0) makes the script's battle ordinary;
    -- a roll of 0 does not.
    W.rockMonEncounter({}, 0)
    local bR0 = {}
    fire("battle.started", { battle = bR0, kind = "wild", battleType = 0 })
    fire("pokemon.caught", { battle = bR0, mon = { species = "RATTATA" }, ball = "DARK_BALL" })
    check(#marked == 2, label .. " a Rock Smash miss made the next battle ordinary")
    W.rockMonEncounter({}, 98)
    local bR = {}
    fire("battle.started", { battle = bR, kind = "wild", battleType = 0 })
    fire("pokemon.caught", { battle = bR, mon = { species = "RATTATA" }, ball = "DARK_BALL" })
    check(#marked == 3, label .. " a Rock Smash catch was not marked")
    table.remove(marked)  -- keep the counts below as they were
    for _, fnName in ipairs({ "tryHeadbutt", "sweetScentEncounter" }) do
      local b = {}
      startIn(fnName, b, fnName == "tryHeadbutt" and 8 or 0)
      fire("pokemon.caught", { battle = b, mon = { species = "RATTATA" }, ball = "DARK_BALL" })
    end
    check(#marked == 4, label .. " Headbutt / Sweet Scent catches were not marked")
    local b5 = {}
    fire("battle.started", { battle = b5, kind = "wild", battleType = 0 })
    fire("pokemon.caught", { battle = b5, mon = { species = "RATTATA" }, ball = "DARK_BALL" })
    check(#marked == 4, label .. " the encounter depth leaked past its roll")
    -- An error inside a roll still restores the depth.
    check(not pcall(W.tryWildEncounter, {}, function() error("boom") end),
      label .. " an erroring roll swallowed its error")
    local b6 = {}
    fire("battle.started", { battle = b6, kind = "wild", battleType = 0 })
    fire("pokemon.caught", { battle = b6, mon = { species = "RATTATA" }, ball = "DARK_BALL" })
    check(#marked == 4, label .. " an erroring roll left the depth raised")
    -- Shadow Pokemon absent: an ordinary catch, no error.
    found.shadow_pokemon = nil
    fire("pokemon.caught", { battle = b4, mon = { species = "RATTATA" }, ball = "DARK_BALL" })
    check(#marked == 4, label .. " marked with Shadow Pokemon absent")
    -- markShadow throwing must not escape.
    found.shadow_pokemon = { exports = { markShadow = function() error("boom") end } }
    fire("pokemon.caught", { battle = b4, mon = { species = "RATTATA" }, ball = "DARK_BALL" })

    -- The drop.  love.math.random is pinned for the roll.
    local hadLove = rawget(_G, "love")
    love = hadLove or { math = {} }
    love.math = love.math or {}
    local realRandom = love.math.random
    local roll = 1
    love.math.random = function() return roll end
    local function rocketWin(classId, extra)
      local battle = { events = {}, trainer = { classId = classId } }
      for k, v in pairs(extra or {}) do battle[k] = v end
      function battle:emit(e) self.events[#self.events + 1] = e end
      fire("battle.ended", { battle = battle, result = "win" })
      return battle
    end
    game.save.inventory.DARK_BALL = nil
    local won = rocketWin("GRUNTM")
    check(game.save.inventory.DARK_BALL == 1, label .. " GRUNTM win did not drop one")
    check(won.events[1] and won.events[1].text == "The ROCKET dropped\na DARK BALL!",
      label .. " drop line missing")
    for line in ((won.events[1] or {}).text or ""):gmatch("[^\n]+") do
      check(#line <= 18, label .. " drop line over 18 cols")
    end
    rocketWin("EXECUTIVEF")
    check(game.save.inventory.DARK_BALL == 2, label .. " EXECUTIVEF win did not drop one")
    rocketWin("YOUNGSTER")
    check(game.save.inventory.DARK_BALL == 2, label .. " a YOUNGSTER dropped one")
    rocketWin("GRUNTF", { inBattleTowerBattle = true })
    check(game.save.inventory.DARK_BALL == 2, label .. " a Battle Tower win dropped one")
    local lost = { events = {}, trainer = { classId = "GRUNTM" } }
    function lost:emit(e) self.events[#self.events + 1] = e end
    fire("battle.ended", { battle = lost, result = "lose" })
    check(game.save.inventory.DARK_BALL == 2, label .. " a loss dropped one")
    roll = 2
    local miss = rocketWin("GRUNTM")
    check(game.save.inventory.DARK_BALL == 2 and #miss.events == 0,
      label .. " a failed roll dropped one")
    -- 0.9.15 SAVE TEST:
    --  the room check is a dry run that changes nothing ...
    local function invCopy()
      local t = {}
      for k, v in pairs(game.save.inventory) do t[k] = v end
      return t
    end
    local before = invCopy()
    check(rec.exports._darkDropFits() == true, label .. " room check said full with room")
    local after = invCopy()
    local unchanged = true
    for k, v in pairs(before) do if after[k] ~= v then unchanged = false end end
    for k, v in pairs(after) do if before[k] ~= v then unchanged = false end end
    check(unchanged and game.save.pcItems == nil or unchanged,
      label .. " the room check changed the bag")
    -- ... and with PACK and PC both refusing, no roll is taken at all.
    local B = rec.stubs["src.inventory.Bag"]
    local IPM = rec.stubs["src.ui.gen2.ItemPcMenu"]
    local add0, pc0, ipm0 = B.add, B.pcAdd, IPM.pcAdd
    B.add = function() return false end
    B.pcAdd = function() return false end
    IPM.pcAdd = function() return false end
    local rolled = false
    love.math.random = function() rolled = true; return 1 end
    roll = 1
    local full = rocketWin("GRUNTM")
    check(not rolled, label .. " the drop was rolled with no room")
    check(#full.events == 0 and game.save.inventory.DARK_BALL == 2,
      label .. " a full-storage Rocket win showed or changed something")
    B.add, B.pcAdd, IPM.pcAdd = add0, pc0, ipm0
    love.math.random = function() return roll end
    love.math.random = realRandom
    love = hadLove
  end
end

------------------------------------------------------- SPORT BALL PRIZE
-- 0.9.28 (REQUESTS 2138): five SPORT BALLS after every Bug-Catching
-- Contest, win or lose, with the officer's two pages once the world is quiet.
-- SAVE TEST: given once per contest, and a reload before the quiet frame
-- drops the gift together with the line.
do
  local label = "sport prize"
  local ok, err, rec = loadMod(2, { cheap_balls = false, canon_balls = true },
    nil, "crystal", "crystal")
  check(ok, label .. " entry chunk -> " .. tostring(err))
  if ok then
    local items = rec.registries.items or {}
    local game = fakeGame()
    rec.modGame = game
    for id in pairs(items) do game.data.items[id] = { id = id, price = 1, name = items[id].name } end
    for _, fn in ipairs(rec.events["game.ready"] or {}) do pcheck(label .. " ready", fn, { game = game }) end
    local Game2Stub = rec.stubs["src.core.Game2"]
    local busy = { world = { busy = function() return true end } }
    local calm = { world = { busy = function() return false end } }
    local inv = game.save.inventory
    check(#(rec.events["bug_contest.scored"] or {}) == 1, label .. " no bug_contest.scored listener")
    local function contest(place)
      for i = #rec.queued, 1, -1 do rec.queued[i] = nil end
      for _, fn in ipairs(rec.events["bug_contest.scored"] or {}) do
        pcheck(label .. " scored", fn, { place = place, score = 0, results = {} })
      end
    end
    -- A loss (place 0): nothing during the results script, then 5 and the line.
    contest(0)
    pcheck(label .. " busy frame", Game2Stub.update, busy, 0.016)
    check((inv.SPORT_BALL or 0) == 0 and #rec.queued == 0,
      label .. " gave or spoke while the officer's script ran")
    pcheck(label .. " quiet frame", Game2Stub.update, calm, 0.016)
    check(inv.SPORT_BALL == 5, label .. " a loss did not give 5 SPORT BALLS")
    local spoke = rec.queued[1]
    check(spoke and #spoke == 2, label .. " the officer's two pages did not queue")
    for _, row in ipairs(spoke or {}) do
      local n = 0
      for line in tostring(row[2]):gmatch("[^\n]+") do
        n = n + 1
        check(#line <= 18, label .. " line over 18: " .. line)
      end
      check(n <= 2, label .. " page over two lines")
    end
    pcheck(label .. " second quiet frame", Game2Stub.update, calm, 0.016)
    check(inv.SPORT_BALL == 5, label .. " the prize was given twice")
    -- A win: five more, kept.
    contest(1)
    pcheck(label .. " win frame", Game2Stub.update, calm, 0.016)
    check(inv.SPORT_BALL == 10, label .. " a win did not give 5 more")
    -- Reload before the quiet frame: neither the balls nor the line.
    contest(2)
    for _, fn in ipairs(rec.events["save.loading"] or {}) do pcheck(label .. " load", fn, {}) end
    pcheck(label .. " after load", Game2Stub.update, calm, 0.016)
    check(inv.SPORT_BALL == 10 and #rec.queued == 0, label .. " a reload kept a half prize")
  end
end

------------------------------------------------------- KURT'S BENCH
-- 0.9.29 (REQUESTS 1603, developer via the Desk 2026-12-08): RE-SHELL from
-- the case anywhere, only into a held Ball, the Ball used up + 500P, never
-- an egg; BUY BALLS only in KURTS_HOUSE, 3 of Kurt's seven at 1500P + 1
-- rarer, refilled at the daily reset.  SAVE TEST: nothing is spent on a
-- refusal; the old Ball never comes back.
do
  local label = "kurt bench"
  local ok, err, rec = loadMod(2, { cheap_balls = false, canon_balls = true },
    nil, "crystal", "crystal")
  check(ok, label .. " entry chunk -> " .. tostring(err))
  if ok then
    local items = rec.registries.items or {}
    local game = fakeGame()
    rec.modGame = game
    for id in pairs(items) do game.data.items[id] = { id = id, price = 1, name = items[id].name } end
    for _, id in ipairs({ "LEVEL_BALL", "LURE_BALL", "MOON_BALL", "FRIEND_BALL",
        "LOVE_BALL", "HEAVY_BALL", "FAST_BALL", "POKE_BALL", "PARK_BALL" }) do
      game.data.items[id] = { id = id, name = (id:gsub("_", " ")) }
    end
    for _, fn in ipairs(rec.events["game.ready"] or {}) do pcheck(label .. " ready", fn, { game = game }) end
    local Bag_ = rec.stubs["src.inventory.Bag"]
    local realPocket = Bag_.pocketOf
    Bag_.pocketOf = function(id) return tostring(id):find("_BALL$") and "BALL" or "ITEM" end
    local newFn = rec.registries.screens and rec.registries.screens.KbBallCase
    newFn = newFn and (newFn.new or newFn)
    check(type(newFn) == "function", label .. " no KbBallCase screen")
    if type(newFn) == "function" then
      local save = game.save
      save.player = { money = 1000 }
      save.inventory.HEAVY_BALL = 1
      save.inventory.PARK_BALL = 5
      save.party = {
        { species = "SLOWPOKE", nickname = "SLOWPOKE", caughtBall = "POKE_BALL" },
        { species = "TOGEPI", isEgg = true },
      }
      local function kinds(s)
        local k = {}
        for _, r in ipairs(s:rows()) do k[r.kind] = true end
        return k
      end
      -- Anywhere: RE-SHELL yes, BUY BALLS no.
      game.world.map = { id = "AZALEA_TOWN" }
      local s = newFn(game)
      local k = kinds(s)
      check(k.reshell and not k.buy, label .. " RE-SHELL not anywhere, or BUY outside Kurt's")
      game.world.map = { id = "KURTS_HOUSE" }
      check(kinds(newFn(game)).buy, label .. " BUY BALLS missing in KURTS_HOUSE")

      -- Pokemon list skips the egg; Ball list = held Balls, not its own, no PARK.
      s:enter({ kind = "mon" })
      local mons = s:rows()
      check(#mons == 2 and mons[1].kind == "mon" and mons[1].slot == 1,
        label .. " Pokemon list wrong (egg listed?)")
      local shells = s:shellChoices(save.party[1])
      check(#shells == 1 and shells[1] == "HEAVY_BALL", label .. " shell choices wrong: "
        .. table.concat(shells, ","))

      -- Not enough money: nothing spent, ball kept.
      save.player.money = 499
      s:reshell(1, "HEAVY_BALL")
      check(save.inventory.HEAVY_BALL == 1 and save.player.money == 499
          and save.party[1].caughtBall == "POKE_BALL", label .. " short of money still spent")
      -- Paid: the Ball and 500P go, the mark moves, no POKE BALL back.
      save.player.money = 1000
      s.message, s.pages = nil, nil
      s:reshell(1, "HEAVY_BALL")
      check(save.party[1].caughtBall == "HEAVY_BALL", label .. " mark did not move")
      check(save.inventory.HEAVY_BALL == nil and save.player.money == 500,
        label .. " did not take the Ball and 500P")
      check((save.inventory.POKE_BALL or 0) == 0, label .. " the old Ball came back")
      check(s.message and s.message[1] == "New shell, same" and s.pages and #s.pages == 1
          and s.pages[1][2] == "right on the lid.", label .. " approved R1/R2 not shown")
      -- A Ball no longer held: refused, nothing spent.
      s:reshell(1, "HEAVY_BALL")
      check(save.player.money == 500, label .. " re-shelled with no Ball held")
      -- An egg is never re-shelled.
      save.inventory.LURE_BALL = 1
      s:reshell(2, "LURE_BALL")
      check(save.inventory.LURE_BALL == 1 and save.party[2].caughtBall == nil,
        label .. " re-shelled an egg")

      -- Stock: 3 distinct of the seven at 1500 + 1 rarer at its price.
      save.dailyReset = { remaining = 1, day = 5 }
      local stock = rec.exports._kurtStock(save)
      local seven = { LEVEL_BALL = 1, LURE_BALL = 1, MOON_BALL = 1, FRIEND_BALL = 1,
        LOVE_BALL = 1, HEAVY_BALL = 1, FAST_BALL = 1 }
      local rare = { KECLEON_BALL = 2500, SNARE_BALL = 2500, CATALYST_BALL = 2500, CRADLE_BALL = 3500 }
      local seen, nSeven = {}, 0
      for i, it in ipairs(stock.items) do
        if i <= 3 then
          check(seven[it.id] and it.price == 1500 and not seen[it.id],
            label .. " Apricorn slot wrong: " .. tostring(it.id))
          nSeven = nSeven + 1
        else
          check(rare[it.id] == it.price, label .. " rarer slot wrong: " .. tostring(it.id))
        end
        seen[it.id] = true
      end
      check(#stock.items == 4 and nSeven == 3, label .. " stock is not 3 + 1")
      -- Same day: same stock.  Buy one; it sells out; money short refuses.
      check(rec.exports._kurtStock(save).items[1].id == stock.items[1].id, label .. " stock redrawn same day")
      s:enter({ kind = "buy" })
      local first = stock.items[1]
      save.player.money = 1499
      s:buy(first)
      check((save.inventory[first.id] or 0) == (first.id == "LURE_BALL" and 1 or 0)
          and save.player.money == 1499, label .. " short of money still bought")
      save.player.money = 2000
      local had = save.inventory[first.id] or 0
      s:buy(first)
      check(save.inventory[first.id] == had + 1 and save.player.money == 500,
        label .. " buy did not take 1500P for one Ball")
      local listed = false
      for _, r in ipairs(s:rows()) do if r.id == first.id then listed = true end end
      check(not listed, label .. " a sold Ball is still on the shelf")
      save.player.money = 2000
      s:buy(first)
      check(save.player.money == 2000, label .. " sold the same Ball twice")
      -- Full pocket: refused, nothing spent.
      local realAdd = Bag_.add
      Bag_.add = function() return false end
      local second = stock.items[2]
      s:buy(second)
      Bag_.add = realAdd
      check(save.player.money == 2000, label .. " a full pocket still charged")
      -- Next day: a fresh stock with nothing sold.
      save.dailyReset.day = 6
      local fresh = rec.exports._kurtStock(save)
      local anySold = false
      for _, it in ipairs(fresh.items) do if it.sold then anySold = true end end
      check(fresh.day == 6 and not anySold, label .. " stock did not refill on a new day")
      -- Shelf opens with the approved K1/K2.
      local s2 = newFn(game)
      for i, r in ipairs(s2:rows()) do if r.kind == "buy" then s2.index = i end end
      _G.__PRESS = "a"
      pcheck(label .. " press BUY", s2.update, s2)
      _G.__PRESS = nil
      check(s2.sub and s2.sub.kind == "buy" and s2.message and s2.message[1] == "KURT's shelf:"
          and s2.message[2] == "made by hand." and s2.pages and s2.pages[1][1] == "New stock"
          and s2.pages[1][2] == "comes each day.", label .. " K1/K2 not shown on opening the shelf")
      -- Every bench page fits the text box: 18 columns, 2 lines.
      for _, line in ipairs({ "New shell, same", "old partner.", "Your SEALS stay",
          "right on the lid.", "KURT's shelf:", "made by hand.", "New stock", "comes each day.",
          "Move a POKeMON to", "another BALL.", "KURT's own BALLS,", "new each day.",
          "Uses up the BALL", "and 500P.", "You have no other", "BALL to use.",
          "You don't have", "enough money.", "Sold out today.", "Re-shell it?" }) do
        check(#line <= 18, label .. " line over 18: " .. line)
      end
    end
    Bag_.pocketOf = realPocket
  end
end

------------------------------------------------------- DARK BALL CLEANSE
-- 0.9.8 (2026-11-30): Kurt teaches the cleanse once
-- (1 DARK -> 1 ULTRA), then a hidden BALL CASE row does it.  Leans: catch
-- Self-interested 1 x first 3; swap Selfless 1, first swap only.
-- SAVE TEST: the DARK BALL is never taken without the ULTRA being paid.
do
  local label = "dark cleanse"
  local leans = {}
  local api = {
    -- Shaped like Trainer-Journey's ethosApply return (main.lua:3692-3720).
    leanSelfInterested = function(w, tag) leans[#leans + 1] = { "SI", w, tag }; return { ok = true, applied = true } end,
    leanSelfless = function(w, tag) leans[#leans + 1] = { "SL", w, tag }; return { ok = true, applied = true } end,
  }
  local found = { trainer_journey = { exports = { trainer_journey = api } } }
  local KURT = "63:6178"
  local ok, err, rec = loadMod(2, { cheap_balls = false, canon_balls = true },
    found, "crystal", "crystal")
  check(ok, label .. " entry chunk -> " .. tostring(err))
  if ok then
    local items = rec.registries.items or {}
    local game = fakeGame(KURT, "63:63bd")
    rec.modGame = game
    for id in pairs(items) do game.data.items[id] = { id = id, price = 1, name = items[id].name } end
    game.data.items.ULTRA_BALL = game.data.items.ULTRA_BALL or { id = "ULTRA_BALL", name = "ULTRA BALL" }
    for _, fn in ipairs(rec.events["game.ready"] or {}) do pcheck(label .. " ready", fn, { game = game }) end
    local Game2Stub = rec.stubs["src.core.Game2"]
    local calm = { world = { busy = function() return false end } }
    local function talkKurt()
      for _, fn in ipairs(rec.events["script.started"] or {}) do
        pcheck(label .. " Kurt start", fn, { ctx = { scriptKey = KURT } })
      end
      for _, fn in ipairs(rec.events["script.ended"] or {}) do
        pcheck(label .. " Kurt end", fn, { ctx = { scriptKey = KURT }, completed = true })
      end
      for i = #rec.queued, 1, -1 do rec.queued[i] = nil end
      pcheck(label .. " coda drain", Game2Stub.update, calm, 0.016)
    end
    local inv = game.save.inventory
    -- The rescue conversation hands over the case (and must NOT cleanse,
    -- even with a DARK BALL in the bag).
    inv.DARK_BALL = 2
    for _, fn in ipairs(rec.events["script.started"] or {}) do
      pcheck(label .. " Kurt start", fn, { ctx = { scriptKey = KURT } })
    end
    inv.LURE_BALL = 1
    for _, fn in ipairs(rec.events["script.ended"] or {}) do
      pcheck(label .. " Kurt end", fn, { ctx = { scriptKey = KURT }, completed = true })
    end
    pcheck(label .. " handover coda", Game2Stub.update, calm, 0.016)
    check(inv.BALL_CASE == 1, label .. " no BALL CASE from the rescue talk")
    check(inv.DARK_BALL == 2, label .. " the handover talk cleansed a DARK BALL")

    local newFn = rec.registries.screens and rec.registries.screens.KbBallCase
    newFn = newFn and (newFn.new or newFn)
    local function cleanseRow(s)
      for i, r in ipairs(s:rows()) do
        if r.recipe and r.recipe.cleanse then return i, r end
      end
    end
    if type(newFn) == "function" then
      check(cleanseRow(newFn(game)) == nil, label .. " CLEANSE row shown before Kurt taught it")
    end

    -- Kurt teaches: one DARK in, one ULTRA out, the row unlocks, one lean.
    local ultra0 = inv.ULTRA_BALL or 0
    talkKurt()
    check(inv.DARK_BALL == 1 and (inv.ULTRA_BALL or 0) == ultra0 + 1,
      label .. " Kurt's cleanse did not trade 1 DARK for 1 ULTRA")
    check(type(game.save.recipeUnlocks) == "table"
        and game.save.recipeUnlocks["kanto_balls:cleanse"] == true,
      label .. " Kurt did not teach the CLEANSE row")
    local spoke = rec.queued[1]
    check(spoke and #spoke == 5, label .. " Kurt's five teaching pages did not queue")
    for _, row in ipairs(spoke or {}) do
      local n = 0
      for line in tostring(row[2]):gmatch("[^\n]+") do
        n = n + 1
        check(#line <= 18, label .. " Kurt line over 18: " .. line)
      end
      check(n <= 2, label .. " Kurt page over two lines")
    end
    check(#leans == 1 and leans[1][1] == "SL" and leans[1][2] == 1
        and leans[1][3] == "kanto_balls:dark_ball:swap1",
      label .. " first swap did not lean Selfless 1 (swap1)")

    -- Taught already: Kurt does nothing more.
    talkKurt()
    check(inv.DARK_BALL == 1 and #rec.queued == 0, label .. " Kurt cleansed a second time")

    -- The case row now does it; no second lean.
    if type(newFn) == "function" then
      local s = newFn(game)
      local i, row = cleanseRow(s)
      check(i ~= nil, label .. " CLEANSE row missing after Kurt taught it")
      if row then
        local ultra1 = inv.ULTRA_BALL or 0
        s:make(row.recipe)
        check((inv.DARK_BALL or 0) == 0 and inv.ULTRA_BALL == ultra1 + 1,
          label .. " the case row did not trade 1 DARK for 1 ULTRA")
        check(s.message and s.message[1] == "Made an" and s.message[2] == "ULTRA BALL!",
          label .. " case row message wrong")
        s:make(row.recipe)
        check(inv.ULTRA_BALL == ultra1 + 1, label .. " the case row traded with no DARK BALL")
        check(#leans == 1, label .. " a later swap leaned again")
        -- SAVE TEST: a full ULTRA stack refuses, and the DARK BALL stays.
        inv.DARK_BALL, inv.ULTRA_BALL = 1, 99
        s:make(row.recipe)
        check(inv.DARK_BALL == 1 and inv.ULTRA_BALL == 99,
          label .. " a refused case trade took the DARK BALL")

        -- 0.9.13 SAVE TEST: a BALL pocket full of KINDS.
        -- A slot-counting bag: BALL holds 2 kinds, 99 per stack.
        local B = rec.stubs["src.inventory.Bag"]
        local saved = { add = B.add, slots = B.slots, capacity = B.capacity, pocketOf = B.pocketOf }
        local function pocketOf(id) return tostring(id):find("_BALL$") and "BALL" or "ITEM" end
        local function slots(sv, _, pocket)
          local n = 0
          for id, c in pairs(sv.inventory) do if c and c > 0 and pocketOf(id) == pocket then n = n + 1 end end
          return n
        end
        B.pocketOf = function(id) return pocketOf(id) end
        B.slots = slots
        B.capacity = function(_, pocket) return pocket == "BALL" and 2 or 20 end
        B.add = function(sv, id, qty)
          qty = qty or 1
          local have = sv.inventory[id]
          if not have and slots(sv, nil, pocketOf(id)) >= (pocketOf(id) == "BALL" and 2 or 20) then return false end
          if (have or 0) + qty > 99 then return false end
          sv.inventory[id] = (have or 0) + qty
          return true
        end
        local function snapshot()
          local t = {}
          for k, v in pairs(inv) do t[k] = v end
          return t
        end
        local function same(a, b)
          for k, v in pairs(a) do if b[k] ~= v then return false end end
          for k, v in pairs(b) do if a[k] ~= v then return false end end
          return true
        end
        -- (1) the last DARK BALL frees the slot: one-for-one works, after a YES.
        for k in pairs(inv) do inv[k] = nil end
        inv.BALL_CASE, inv.DARK_BALL, inv.POKE_BALL = 1, 1, 5
        local _, ready = s:readiness(row.recipe)
        check(ready == true, label .. " CLEANSE with the last DARK BALL read as PACK FULL")
        s:make(row.recipe)
        check(inv.ULTRA_BALL == 1 and (inv.DARK_BALL or 0) == 0 and inv.POKE_BALL == 5,
          label .. " CLEANSE refused a one-for-one that fits")
        -- (2) two DARK BALLs: nothing frees a slot, so it refuses and the bag
        -- is EXACTLY as it was (the put-back).
        for k in pairs(inv) do inv[k] = nil end
        inv.BALL_CASE, inv.DARK_BALL, inv.POKE_BALL = 1, 2, 5
        local before2 = snapshot()
        local _, ready2 = s:readiness(row.recipe)
        check(ready2 == false, label .. " a full pocket with 2 DARK BALLs read as ready")
        s:make(row.recipe)
        check(same(before2, inv), label .. " a refused CLEANSE changed the bag")
        -- (3) the ladder: WING from the last FEATHER + an apricorn, pocket full.
        local wingRow
        for _, r in ipairs(s:rows()) do if r.recipe and r.recipe.id == "WING_BALL" then wingRow = r end end
        if wingRow then
          for k in pairs(inv) do inv[k] = nil end
          inv.BALL_CASE, inv.FEATHER_BALL, inv.POKE_BALL, inv.WHT_APRICORN = 1, 1, 5, 1
          s:make(wingRow.recipe)
          check(inv.WING_BALL == 1 and (inv.FEATHER_BALL or 0) == 0 and (inv.WHT_APRICORN or 0) == 0,
            label .. " WING from the last FEATHER on a full pocket was refused (lead 2974)")
        end
        for k, v in pairs(saved) do B[k] = v end
      end
    end

    -- 0.9.9: the case is NOUSE in battle.
    check(game.data.items.BALL_CASE and game.data.items.BALL_CASE.battleMenu == "ITEMMENU_NOUSE",
      label .. " BALL CASE is usable in battle (battleMenu not NOUSE)")
    -- 0.9.9: a soft reset drops a pending CRYSTAL BALL review.
    for _, fn in ipairs(rec.events["pokemon.caught"] or {}) do
      pcheck(label .. " crystal caught", fn, { battle = {}, mon = { species = "RATTATA" },
        species = "RATTATA", ball = "CRYSTAL_BALL", game = game })
    end
    check(rec.exports._pendingCrystalCount() == 1, label .. " CRYSTAL BALL catch was not queued")
    for _, fn in ipairs(rec.events["save.loading"] or {}) do pcheck(label .. " save.loading", fn, { raw = {} }) end
    check(rec.exports._pendingCrystalCount() == 0,
      label .. " a CRYSTAL BALL review survived loading another save")

    -- 0.9.14: catches while Trainer Journey is OFF spend no tags.
    local tj = found.trainer_journey
    found.trainer_journey = nil
    for _ = 1, 3 do
      for _, fn in ipairs(rec.events["pokemon.caught"] or {}) do
        pcheck(label .. " caught (no Journey)", fn, { battle = {}, mon = { species = "RATTATA" }, ball = "DARK_BALL" })
      end
    end
    found.trainer_journey = tj
    -- Catch leans: the first three DARK BALL catches only (with Journey on).
    for _ = 1, 4 do
      for _, fn in ipairs(rec.events["pokemon.caught"] or {}) do
        pcheck(label .. " caught", fn, { battle = {}, mon = { species = "RATTATA" }, ball = "DARK_BALL" })
      end
    end
    local si = {}
    for _, l in ipairs(leans) do if l[1] == "SI" then si[#si + 1] = l[3] end end
    check(#si == 3 and si[1] == "kanto_balls:dark_ball:catch1"
        and si[3] == "kanto_balls:dark_ball:catch3",
      label .. " catch leans were not catch1..3 exactly (" .. #si .. ")")
  end

  -- 0.9.11: the ILEX shrine action (Shadow Pokemon's addShrineAction).
  do
    local added
    local foundS = {
      trainer_journey = found.trainer_journey,
      shadow_pokemon = { exports = { addShrineAction = function(def) added = def; return true end } },
    }
    local okS, errS, recS = loadMod(2, { cheap_balls = false, canon_balls = true },
      foundS, "crystal", "crystal")
    check(okS, label .. " shrine entry chunk -> " .. tostring(errS))
    if okS then
      local g = fakeGame(KURT, "63:63bd")
      recS.modGame = g
      for _, fn in ipairs(recS.events["game.ready"] or {}) do pcheck(label .. " shrine ready", fn, { game = g }) end
      check(added and added.id == "kanto_balls:cleanse", label .. " shrine action not registered on game.ready")
      if added then
        local inv = g.save.inventory
        check(added.available(g) == false, label .. " shrine offered with no DARK BALL")
        inv.DARK_BALL, inv.ULTRA_BALL = 2, 0
        local before = #leans
        check(added.available(g) == true, label .. " shrine not offered with a DARK BALL")
        local pages = added.run(g)
        check(#pages == 3 and pages[3] == "You learned how to\nCLEANSE in a CASE.",
          label .. " first shrine cleanse did not teach (" .. #pages .. " pages)")
        for _, p in ipairs(pages) do
          local n = 0
          for line in p:gmatch("[^\n]+") do n = n + 1; check(#line <= 18, label .. " shrine line > 18: " .. line) end
          check(n <= 2, label .. " shrine page over two lines")
        end
        check(inv.DARK_BALL == 1 and inv.ULTRA_BALL == 1, label .. " shrine did not trade 1 DARK for 1 ULTRA")
        check(g.save.recipeUnlocks and g.save.recipeUnlocks["kanto_balls:cleanse"] == true,
          label .. " shrine did not teach the CLEANSE row")
        check(#leans == before + 1 and leans[#leans][3] == "kanto_balls:dark_ball:swap1",
          label .. " shrine's first swap did not lean Selfless once")
        pages = added.run(g)
        check(#pages == 2 and (inv.DARK_BALL or 0) == 0 and inv.ULTRA_BALL == 2,
          label .. " taught shrine cleanse wrong (" .. #pages .. " pages)")
        -- SAVE TEST: PACK and PC both refuse -> nothing taken, no pages.
        inv.DARK_BALL, inv.ULTRA_BALL = 1, 99
        local B = recS.stubs["src.inventory.Bag"]
        local IPM = recS.stubs["src.ui.gen2.ItemPcMenu"]
        local pc0, ipm0, kb = B.pcAdd, IPM.pcAdd, IPM._kbPcOriginals
        B.pcAdd = function() return false end
        IPM.pcAdd = function() return false end
        local okRun, refused = pcall(added.run, g)
        B.pcAdd, IPM.pcAdd = pc0, ipm0
        check(okRun and #refused == 0 and inv.DARK_BALL == 1,
          label .. " a refused shrine trade took the DARK BALL")
      end
    end
  end

  -- SAVE TEST: Kurt's trade with nowhere to put the ULTRA keeps the DARK.
  local ok2, err2, rec2 = loadMod(2, { cheap_balls = false, canon_balls = true,
    vanilla_bag_limits = true }, found, "crystal", "crystal")
  check(ok2, label .. " limits entry chunk -> " .. tostring(err2))
  if ok2 then
    local g = fakeGame(KURT, "63:63bd")
    rec2.modGame = g
    g.save.inventory.DARK_BALL, g.save.inventory.ULTRA_BALL = 1, 99
    -- PACK full AND PC full: both stubs refuse.
    local B = rec2.stubs["src.inventory.Bag"]
    local IPM = rec2.stubs["src.ui.gen2.ItemPcMenu"]
    local pc0, ipm0 = B.pcAdd, IPM.pcAdd
    B.pcAdd = function() return false end
    IPM.pcAdd = function() return false end
    local where = rec2.exports._cleanseOneDarkBall(g.save)
    B.pcAdd, IPM.pcAdd = pc0, ipm0
    check(where == nil and g.save.inventory.DARK_BALL == 1 and g.save.inventory.ULTRA_BALL == 99,
      label .. " a refused Kurt trade took the DARK BALL (where=" .. tostring(where) .. ")")
    check(not (g.save.recipeUnlocks and g.save.recipeUnlocks["kanto_balls:cleanse"]),
      label .. " a refused Kurt trade still taught the row")
  end
end

------------------------------------------- LIVING WITH THE LAND (0.9.16)
-- with TMC Extras' livingWithTheLand(game) true, the BALL CASE
-- is put in the PACK on the first map, and the case shows the short early
-- list.  Mode off must be today's case to the row.  SAVE TEST: the gift and
-- the crafts never lose or double an item.
do
  local label = "lwl"
  local modeOn = false
  local career = nil
  local profReg, profTags, profPoints = nil, {}, 0
  local found = {
    tmc_extras = { exports = { tmc_extras = {
      living_with_the_land_version = 1,
      livingWithTheLand = function(game) return modeOn end,
    } } },
    trainer_journey = { exports = { trainer_journey = {
      getCareer = function() return career end,
      -- Shaped like Trainer-Journey main.lua registerProfession /
      -- awardProfessionOnce (idempotent per sourceTag).
      registerProfession = function(def) profReg = def; return def end,
      awardProfessionOnce = function(id, pts, tag)
        if profTags[tag] then return { ok = true, duplicate = true } end
        profTags[tag] = id; profPoints = profPoints + pts
        return { ok = true, awarded = pts }
      end,
    } } },
  }
  local function boot(foundMods)
    local ok, err, rec = loadMod(2, { cheap_balls = false, canon_balls = true },
      foundMods, "crystal", "crystal")
    check(ok, label .. " entry chunk -> " .. tostring(err))
    if not ok then return nil end
    local items = rec.registries.items or {}
    local game = fakeGame("63:6178", "63:63bd")
    rec.modGame = game
    for id in pairs(items) do game.data.items[id] = { id = id, price = 1, name = items[id].name } end
    game.data.items.POKE_BALL = { id = "POKE_BALL", name = "POKe BALL",
      description = "An item for catch-<NEXT>ing POK\195\169MON." }
    for _, id in ipairs({ "FRIEND_BALL", "HEAVY_BALL", "LURE_BALL" }) do
      game.data.items[id] = game.data.items[id] or { id = id, name = id:gsub("_", " ") }
    end
    game.save.player = { badges = {} }
    for _, fn in ipairs(rec.events["game.ready"] or {}) do pcheck(label .. " ready", fn, { game = game }) end
    local f = rec.registries.screens and rec.registries.screens.KbBallCase
    f = f and (f.new or f)
    return rec, game, f
  end
  local function rowIds(newFn, game)
    local out = {}
    for _, r in ipairs(newFn(game):rows()) do
      if r.recipe then out[#out + 1] = r.recipe.id .. (r.recipe.cleanse and "*" or "") end
    end
    return table.concat(out, ",")
  end
  local function enterMap(rec, game, id)
    game.world.map = { id = id }
    pcheck(label .. " update " .. id, rec.stubs["src.core.Game2"].update, game, 0.016)
  end
  local TODAY = "CATALYST_BALL,DRIFT_BALL,SNARE_BALL,KECLEON_BALL,CRADLE_BALL,"
    .. "FEATHER_BALL,WING_BALL,JET_BALL,LEADEN_BALL,GIGATON_BALL"
    -- The tactical rows whose inputs exist in this harness's item data (the
    -- others need HARD STONE, STARDUST, HEAL POWDER or Apricorn Farm's
    -- FRS/EMB APRICORN and stay hidden; section J covers them).
    .. ",LULL_BALL,LULL_BALL_OC"

  -- A. Mode off (TMC Extras absent, then present and OFF): no gift, and the
  -- case lists exactly today's rows.
  for _, mods in ipairs({ {}, found }) do
    modeOn = false
    local rec, game, newFn = boot(mods)
    if rec then
      enterMap(rec, game, "PLAYERS_HOUSE_2F")
      enterMap(rec, game, "NEW_BARK_TOWN")
      check(game.save.inventory.BALL_CASE == nil, label .. " mode OFF put a BALL CASE in the PACK")
      check(#rec.queued == 0, label .. " mode OFF queued a line")
      check(type(newFn) == "function" and rowIds(newFn, game) == TODAY,
        label .. " mode OFF rows differ from today's: " .. (newFn and rowIds(newFn, game) or "?"))
      -- 0.9.17 ("Run BALLMAKER for every player"): with Journey present the
      -- profession registers with the mode off too; no craft, no points.
      if mods == found then
        check(profReg and profReg.name == "BALLMAKER", label .. " mode OFF did not register BALLMAKER")
      else
        check(profReg == nil, label .. " BALLMAKER registered with no Trainer Journey")
      end
      check(profPoints == 0, label .. " mode OFF earned points with no craft")
      profReg = nil
    end
  end

  -- B. Mode on: the case on the first map, one line, once.
  modeOn, career = true, nil
  local rec, game, newFn = boot(found)
  if rec then
    enterMap(rec, game, "PLAYERS_HOUSE_2F")
    check(game.save.inventory.BALL_CASE == 1, label .. " no BALL CASE on the first map")
    check(#rec.queued == 1 and rec.queued[1][1][2] == "A BALL CASE was\nput in your PACK.",
      label .. " the case line did not queue as approved")
    check(rec.saveStore.lwlCaseGiven == true and rec.saveStore.caseGiven == nil,
      label .. " the early case set the wrong flags")
    enterMap(rec, game, "PLAYERS_HOUSE_2F")
    enterMap(rec, game, "NEW_BARK_TOWN")
    check(game.save.inventory.BALL_CASE == 1 and #rec.queued == 1, label .. " the case was given twice")
    -- The start kit came with the case, once.
    check(game.save.inventory.RED_APRICORN == 2 and game.save.inventory.PNK_APRICORN == 2,
      label .. " start kit: 2 RED + 2 PNK APRICORN with the case")
    -- A save that had the early case before the kit existed gets it on its
    -- next map, once; after Kurt it gets nothing.
    local inv0 = game.save.inventory
    inv0.RED_APRICORN, inv0.PNK_APRICORN = nil, nil
    rec.saveStore.lwlKit = nil
    rec.saveStore.caseGiven = true
    enterMap(rec, game, "ROUTE_29")
    check(inv0.RED_APRICORN == nil, label .. " start kit given after Kurt")
    rec.saveStore.caseGiven = nil
    enterMap(rec, game, "ROUTE_30")
    enterMap(rec, game, "ROUTE_31")
    check(inv0.RED_APRICORN == 2 and inv0.PNK_APRICORN == 2, label .. " start kit not given once to an older save")
    inv0.RED_APRICORN, inv0.PNK_APRICORN = nil, nil
    -- 0.9.30 (REQUESTS 2255 #7): a kit half-refused for room before Kurt's
    -- handover still delivers its missing half afterwards, once.
    rec.saveStore.lwlKit = { RED_APRICORN = true }
    rec.saveStore.caseGiven = true
    enterMap(rec, game, "ROUTE_32")
    check(inv0.PNK_APRICORN == 2 and inv0.RED_APRICORN == nil,
      label .. " half a start kit was not finished after Kurt")
    enterMap(rec, game, "ROUTE_33")
    check(inv0.PNK_APRICORN == 2, label .. " the kit's second half came twice")
    rec.saveStore.caseGiven = nil
    inv0.RED_APRICORN, inv0.PNK_APRICORN = nil, nil

    -- C. The start set (2026-12-02): POKE, HEAL, NEST,
    -- PREMIER, NET; a POKE BALL SMITH also has FRIEND and DRIFT (design 4B).
    local START = "POKE_BALL,HEAL_BALL,NEST_BALL,PREMIER_BALL,NET_BALL"
    check(rowIds(newFn, game) == START, label .. " start set wrong: " .. rowIds(newFn, game))
    career = "POKE_BALL_SMITH"
    check(rowIds(newFn, game) == START .. ",FRIEND_BALL,DRIFT_BALL",
      label .. " smith head start wrong: " .. rowIds(newFn, game))
    career = nil
    game.save.player.badges.ZEPHYR = true
    check(rowIds(newFn, game) == START, label .. " a badge opened rows: " .. rowIds(newFn, game))
    -- NET needs its item (CANON BALL SET off = no NET BALL): row hidden.
    local net = game.data.items.NET_BALL
    game.data.items.NET_BALL = nil
    check(rowIds(newFn, game) == "POKE_BALL,HEAL_BALL,NEST_BALL,PREMIER_BALL",
      label .. " NET row shown with no NET BALL item")
    game.data.items.NET_BALL = net

    -- D. Crafting is the profession: each NEW kind = 1 point, repeats none.
    -- 3 kinds open HEAVY + LURE, 5 open FRIEND + DRIFT.  Never lose an
    -- Apricorn on a full pocket.
    local inv = game.save.inventory
    local s = newFn(game)
    local function make(id)
      for _, r in ipairs(s:rows()) do
        if r.recipe and r.recipe.id == id then s:make(r.recipe) return true end
      end
      return false
    end
    inv.RED_APRICORN, inv.PNK_APRICORN, inv.YLW_APRICORN = 4, 1, 1
    inv.GRN_APRICORN, inv.WHT_APRICORN, inv.BLK_APRICORN, inv.BLU_APRICORN = 2, 1, 1, 2
    local Bag_ = rec.stubs["src.inventory.Bag"]
    local realAdd = Bag_.add
    Bag_.add = function() return false end
    make("POKE_BALL")
    Bag_.add = realAdd
    check(inv.RED_APRICORN == 4 and inv.POKE_BALL == nil, label .. " a full pocket ate the RED APRICORN")
    check(profPoints == 0, label .. " a refused craft earned profession XP")
    for _ = 1, 4 do make("POKE_BALL") end
    check(inv.POKE_BALL == 4 and inv.RED_APRICORN == nil, label .. " 4 RED did not make 4 POKE BALLS")
    check(profPoints == 1, label .. " repeats earned profession XP (" .. profPoints .. ")")
    check(profReg and profReg.name == "BALLMAKER" and profReg.owner == "kanto_balls"
        and profReg.thresholds[2] == 3 and profReg.thresholds[3] == 5
        and profReg.thresholds[4] == 10
        and profReg.rankNames[1] == "APPRENTICE" and profReg.rankNames[2] == "JOURNEYMAN"
        and profReg.rankNames[3] == "BALLWRIGHT" and profReg.rankNames[4] == "MASTER BALL-SMITH",
      label .. " BALLMAKER not registered as approved")
    make("HEAL_BALL")
    check(not rowIds(newFn, game):find("HEAVY_BALL"), label .. " 2 kinds opened HEAVY")
    make("NET_BALL")
    check(inv.NET_BALL == 1 and inv.BLU_APRICORN == 1 and inv.GRN_APRICORN == 1,
      label .. " NET BALL recipe wrong")
    check(rowIds(newFn, game) == START .. ",HEAVY_BALL,LURE_BALL",
      label .. " 3 kinds did not open HEAVY and LURE: " .. rowIds(newFn, game))
    make("HEAVY_BALL")
    check(not rowIds(newFn, game):find("FRIEND_BALL"), label .. " 4 kinds opened FRIEND")
    make("LURE_BALL")
    check(rowIds(newFn, game) == START .. ",HEAVY_BALL,LURE_BALL,FRIEND_BALL,DRIFT_BALL",
      label .. " 5 kinds did not open FRIEND and DRIFT: " .. rowIds(newFn, game))
    check(profPoints == 5, label .. " 5 kinds did not make 5 profession points (" .. profPoints .. ")")
    make("FRIEND_BALL")
    check(inv.FRIEND_BALL == 1 and s.message and s.message[2] == "FRIEND BALL!",
      label .. " FRIEND BALL craft wrong")
    -- A reload re-syncs without double counting (tags are per kind).
    for _, fn in ipairs(rec.events["game.ready"] or {}) do pcheck(label .. " ready again", fn, { game = game }) end
    check(profPoints == 6, label .. " a reload changed the profession points (" .. profPoints .. ")")
    -- 0.9.30 (REQUESTS 2255 #4): CONTINUE adopts the slot after game.ready
    -- and emits save.loaded; a craft recorded there that Journey never saw
    -- is paid then, once.
    check(#(rec.events["save.loaded"] or {}) >= 1, label .. " no BALLMAKER sync on save.loaded")
    local fc = rec.saveStore.lwlFirstCrafts
    if type(fc) == "table" then
      fc.KB_TEST_KIND = true
      for _, fn in ipairs(rec.events["save.loaded"] or {}) do pcheck(label .. " save.loaded", fn, {}) end
      check(profPoints == 7, label .. " CONTINUE missed a recorded craft (" .. profPoints .. ")")
      for _, fn in ipairs(rec.events["save.loaded"] or {}) do pcheck(label .. " save.loaded again", fn, {}) end
      check(profPoints == 7, label .. " CONTINUE counted a craft twice (" .. profPoints .. ")")
      fc.KB_TEST_KIND = nil
    else
      check(false, label .. " lwlFirstCrafts not in the save store")
    end

    -- E. Kurt (more recipes and the apricorn farm;
    -- CHERISH kept): no second case, the whole
    -- book, the orchard key, the CHERISH BALL, three lines.
    local KURT = "63:6178"
    for i = #rec.queued, 1, -1 do rec.queued[i] = nil end
    for _, fn in ipairs(rec.events["script.started"] or {}) do
      pcheck(label .. " Kurt start", fn, { ctx = { scriptKey = KURT } })
    end
    inv.LURE_BALL = (inv.LURE_BALL or 0) + 1   -- his own gift in the talk
    for _, fn in ipairs(rec.events["script.ended"] or {}) do
      pcheck(label .. " Kurt end", fn, { ctx = { scriptKey = KURT }, completed = true })
    end
    enterMap(rec, game, "KURTS_HOUSE")
    check(inv.BALL_CASE == 1, label .. " Kurt handed over a second case")
    check(rec.saveStore.caseGiven == true, label .. " Kurt did not open the whole book")
    check(game.save.recipeUnlocks and game.save.recipeUnlocks["kanto_balls:orchard"] == true,
      label .. " Kurt did not open the orchard")
    check((inv.CHERISH_BALL or 0) == 1, label .. " no CHERISH BALL from Kurt")
    local spoke = rec.queued[1]
    check(spoke and #spoke == 3 and spoke[1][2] == "So you've been\nmaking BALLS?",
      label .. " Kurt's Living with the Land lines did not queue")
    local full = rowIds(newFn, game)
    check(full == "POKE_BALL,HEAL_BALL,NEST_BALL,PREMIER_BALL,NET_BALL,HEAVY_BALL,LURE_BALL,FRIEND_BALL,"
        .. TODAY, label .. " after Kurt the book is not whole: " .. full)

    -- F. Mode switched off later: today's rows exactly.
    modeOn = false
    check(rowIds(newFn, game) == TODAY, label .. " mode switched off kept early rows")

    -- F2. (REQUESTS 1934 #2) A case handed over with the mode off left no
    -- orchard key; any later completed talk with Kurt opens it.
    modeOn = true
    game.save.recipeUnlocks["kanto_balls:orchard"] = nil
    for _, fn in ipairs(rec.events["script.started"] or {}) do
      pcheck(label .. " Kurt again start", fn, { ctx = { scriptKey = KURT } })
    end
    for _, fn in ipairs(rec.events["script.ended"] or {}) do
      pcheck(label .. " Kurt again end", fn, { ctx = { scriptKey = KURT }, completed = true })
    end
    check(game.save.recipeUnlocks["kanto_balls:orchard"] == true,
      label .. " a later Kurt talk did not open the orchard (1934 #2)")
    check(inv.BALL_CASE == 1, label .. " a later Kurt talk handed over a second case")
    modeOn = false
  end

  -- G. A full key pocket: no case, reported once, tried again next map; a
  -- continue counts as entering the map again.
  modeOn = true
  local rec2, game2 = boot(found)
  if rec2 then
    local Bag_ = rec2.stubs["src.inventory.Bag"]
    local realAdd = Bag_.add
    Bag_.add = function() return false end
    enterMap(rec2, game2, "PLAYERS_HOUSE_2F")
    enterMap(rec2, game2, "NEW_BARK_TOWN")
    Bag_.add = realAdd
    check(game2.save.inventory.BALL_CASE == nil and #rec2.queued == 0, label .. " a refused add still spoke")
    for _, fn in ipairs(rec2.events["save.loading"] or {}) do pcheck(label .. " load", fn, {}) end
    enterMap(rec2, game2, "NEW_BARK_TOWN")
    check(game2.save.inventory.BALL_CASE == 1, label .. " a continue on the same map did not retry the case")
    -- Already carrying one (dev shelf): marked, nothing added, no line.
    local rec3, game3 = boot(found)
    if rec3 then
      game3.save.inventory.BALL_CASE = 1
      enterMap(rec3, game3, "PLAYERS_HOUSE_2F")
      check(game3.save.inventory.BALL_CASE == 1 and #rec3.queued == 0 and rec3.saveStore.lwlCaseGiven == true,
        label .. " a carried case was doubled or announced")
    end
  end

  -- H. A throwing livingWithTheLand reads as OFF.
  local bad = { tmc_extras = { exports = { tmc_extras = {
    livingWithTheLand = function() error("boom") end } } } }
  local rec4, game4, newFn4 = boot(bad)
  if rec4 then
    enterMap(rec4, game4, "PLAYERS_HOUSE_2F")
    check(game4.save.inventory.BALL_CASE == nil, label .. " an erroring flag read as ON")
    check(newFn4 and rowIds(newFn4, game4) == TODAY, label .. " an erroring flag changed the rows")
  end

  -- I. 0.9.17 ("Run BALLMAKER for every player"): with the
  -- mode OFF a first craft earns a BALLMAKER point, a repeat does not, and
  -- the case keeps today's full rows (the unlock ladder stays mode-only).
  modeOn, career = false, nil
  profReg, profTags, profPoints = nil, {}, 0
  local rec5, game5, newFn5 = boot(found)
  if rec5 and newFn5 then
    check(rowIds(newFn5, game5) == TODAY, label .. " mode OFF rows changed in 0.9.17")
    local inv5 = game5.save.inventory
    inv5.WHT_APRICORN, inv5.YLW_APRICORN = 2, 2
    local s5 = newFn5(game5)
    local function make5(id)
      for _, r in ipairs(s5:rows()) do
        if r.recipe and r.recipe.id == id then s5:make(r.recipe) return true end
      end
      return false
    end
    check(make5("DRIFT_BALL"), label .. " mode OFF DRIFT row missing")
    check(profPoints == 1, label .. " mode OFF first craft earned " .. profPoints .. " points, want 1")
    make5("DRIFT_BALL")
    check(profPoints == 1, label .. " mode OFF repeat craft earned a point")
    check((inv5.DRIFT_BALL or 0) == 2, label .. " mode OFF crafts lost a ball")
  end

  -- J. The tactical rows: with every input an item, all 14 show after
  -- today's rows; the recipes are as picked; the "+" takes one more CASING
  -- SCRAP; a short craft takes nothing; FROST/EMBER hide without Apricorn Farm.
  modeOn, career = false, nil
  local rec6, game6, newFn6 = boot(found)
  if rec6 and newFn6 then
    for _, id in ipairs({ "HARD_STONE", "STARDUST", "HEAL_POWDER", "FRS_APRICORN", "EMB_APRICORN" }) do
      game6.data.items[id] = { id = id, name = (id:gsub("_", " ")) }
    end
    local want = "SLAG_BALL,SLAG_BALL_OC,FLASH_BALL,FLASH_BALL_OC,LULL_BALL,LULL_BALL_OC,"
      .. "FROST_BALL,FROST_BALL_OC,EMBER_BALL,EMBER_BALL_OC,"
      .. "AURA_BALL,AURA_BALL_OC"
    local ids = rowIds(newFn6, game6)
    check(ids:sub(-#want) == want, label .. " tactical rows: " .. ids)
    -- BOUNCE stays out until its blueprint unlock exists in the save.
    check(not ids:find("BOUNCE", 1, true), label .. " BOUNCE shows without its blueprint")
    game6.save.recipeUnlocks = { ["kanto_balls:bounce_blueprint"] = true }
    local withBp = rowIds(newFn6, game6)
    check(withBp:find("EMBER_BALL_OC,BOUNCE_BALL,BOUNCE_BALL_OC,AURA_BALL", 1, true),
      label .. " BOUNCE with its blueprint: " .. withBp)
    local s6 = newFn6(game6)
    local byId = {}
    for _, r in ipairs(s6:rows()) do if r.recipe then byId[r.recipe.id] = r.recipe end end
    local function same(a, b)
      for k, v in pairs(a) do if b[k] ~= v then return false end end
      for k, v in pairs(b) do if a[k] ~= v then return false end end
      return true
    end
    local expect = {
      SLAG_BALL = { BLK_APRICORN = 1, HARD_STONE = 1, CASING_SCRAP = 1 },
      SLAG_BALL_OC = { BLK_APRICORN = 1, HARD_STONE = 1, CASING_SCRAP = 2 },
      FLASH_BALL = { YLW_APRICORN = 1, STARDUST = 1, CASING_SCRAP = 1 },
      FLASH_BALL_OC = { YLW_APRICORN = 1, STARDUST = 1, CASING_SCRAP = 2 },
      LULL_BALL = { PNK_APRICORN = 1, GRN_APRICORN = 1, CASING_SCRAP = 1 },
      LULL_BALL_OC = { PNK_APRICORN = 1, GRN_APRICORN = 1, CASING_SCRAP = 2 },
      FROST_BALL = { FRS_APRICORN = 1, CASING_SCRAP = 1 },
      FROST_BALL_OC = { FRS_APRICORN = 1, CASING_SCRAP = 2 },
      EMBER_BALL = { EMB_APRICORN = 1, CASING_SCRAP = 1 },
      EMBER_BALL_OC = { EMB_APRICORN = 1, CASING_SCRAP = 2 },
      BOUNCE_BALL = { WHT_APRICORN = 1, CASING_SCRAP = 1 },
      BOUNCE_BALL_OC = { WHT_APRICORN = 1, CASING_SCRAP = 2 },
      AURA_BALL = { WHT_APRICORN = 1, HEAL_POWDER = 1 },
      AURA_BALL_OC = { WHT_APRICORN = 1, HEAL_POWDER = 1, CASING_SCRAP = 1 },
    }
    for id, inputs in pairs(expect) do
      check(byId[id] and same(byId[id].inputs, inputs), label .. " recipe " .. id)
    end
    check(byId.EMBER_BALL and byId.EMBER_BALL.made[1] == "Made an"
      and byId.AURA_BALL_OC.made[2] == "AURA BALL+!", label .. " tactical made lines")
    local inv6 = game6.save.inventory
    inv6.BLK_APRICORN, inv6.HARD_STONE, inv6.CASING_SCRAP = 1, 1, 1
    s6:make(byId.SLAG_BALL_OC)
    check((inv6.SLAG_BALL_OC or 0) == 0 and inv6.CASING_SCRAP == 1 and inv6.BLK_APRICORN == 1
      and inv6.HARD_STONE == 1, label .. " a short SLAG BALL+ took something")
    check(s6.message and s6.message[2] == "CASING SCRAP.", label .. " short of scrap says so")
    inv6.CASING_SCRAP = 2
    s6:make(byId.SLAG_BALL_OC)
    check(inv6.SLAG_BALL_OC == 1 and (inv6.CASING_SCRAP or 0) == 0 and (inv6.BLK_APRICORN or 0) == 0
      and (inv6.HARD_STONE or 0) == 0, label .. " SLAG BALL+ craft")
    -- OVERCLOCK CASING (REQUESTS 1836): one counts as one CASING SCRAP; free
    -- scrap is spent first; short by one, nothing is taken.
    local oc = rec6.registries.items.OVERCLOCK_CASING
    check(oc and oc.name == "OC CASING" and oc.fullName == "OVERCLOCK CASING" and oc.price == 400
      and #oc.name <= 12, label .. " OVERCLOCK CASING record")
    if oc then
      local f1, f2 = oc.description:match("^([^\n]+)\n([^\n]+)$")
      check(f1 and #f1 <= 18 and #f2 <= 18, label .. " OVERCLOCK CASING description")
    end
    local before = inv6.SLAG_BALL_OC or 0
    inv6.BLK_APRICORN, inv6.HARD_STONE, inv6.CASING_SCRAP, inv6.OVERCLOCK_CASING = 1, 1, 1, 3
    s6:make(byId.SLAG_BALL_OC)
    check(inv6.SLAG_BALL_OC == before + 1 and (inv6.CASING_SCRAP or 0) == 0
      and inv6.OVERCLOCK_CASING == 2, label .. " a casing did not stand in for scrap, scrap first")
    inv6.BLK_APRICORN, inv6.HARD_STONE, inv6.CASING_SCRAP, inv6.OVERCLOCK_CASING = 1, 1, nil, 2
    s6:make(byId.SLAG_BALL_OC)
    check(inv6.SLAG_BALL_OC == before + 2 and (inv6.OVERCLOCK_CASING or 0) == 0,
      label .. " two casings did not make a SLAG BALL+")
    inv6.BLK_APRICORN, inv6.HARD_STONE, inv6.CASING_SCRAP, inv6.OVERCLOCK_CASING = 1, 1, nil, 1
    s6:make(byId.SLAG_BALL_OC)
    check(inv6.SLAG_BALL_OC == before + 2 and inv6.OVERCLOCK_CASING == 1 and inv6.BLK_APRICORN == 1
      and inv6.HARD_STONE == 1, label .. " one casing short still took something")
    inv6.BLK_APRICORN, inv6.HARD_STONE, inv6.OVERCLOCK_CASING = nil, nil, nil
    inv6.SLAG_BALL_OC = before   -- later checks count from here
    -- TECHNOLOGY by strength: each "+" row stays listed, refuses below its
    -- level with "Needs more / TECHNOLOGY." and takes nothing; plain rows and
    -- a Journey with no number never refuse.
    check(byId.LULL_BALL_OC.tech == 25 and byId.AURA_BALL_OC.tech == 25
      and byId.FLASH_BALL_OC.tech == 35 and byId.FROST_BALL_OC.tech == 35
      and byId.EMBER_BALL_OC.tech == 35 and byId.BOUNCE_BALL_OC.tech == 35
      and byId.SLAG_BALL_OC.tech == 50 and byId.SLAG_BALL.tech == nil,
      label .. " TECHNOLOGY levels by strength")
    local tjApi = found.trainer_journey.exports.trainer_journey
    local techPts
    tjApi.getSkill = function(key)
      assert(key == "technology")
      return techPts and { points = techPts } or nil
    end
    techPts = 49
    check(rowIds(newFn6, game6):find("SLAG_BALL_OC", 1, true), label .. " a + row hid below its TECHNOLOGY")
    inv6.BLK_APRICORN, inv6.HARD_STONE, inv6.CASING_SCRAP = 1, 1, 2
    s6.message = nil
    s6:make(byId.SLAG_BALL_OC)
    check(inv6.SLAG_BALL_OC == 1 and inv6.CASING_SCRAP == 2 and inv6.BLK_APRICORN == 1,
      label .. " SLAG BALL+ made at TECHNOLOGY 49")
    check(s6.message and s6.message[1] == "Needs more" and s6.message[2] == "TECHNOLOGY.",
      label .. " short of TECHNOLOGY says so")
    -- 0.9.30 (REQUESTS 2255 #11): A on that row says so at once, no YES/NO.
    do
      local inv7 = inv6
      inv7.BLK_APRICORN, inv7.HARD_STONE, inv7.CASING_SCRAP = 1, 1, 2
      local s7 = newFn6(game6)
      local at
      for i, r in ipairs(s7:rows()) do
        if r.recipe and r.recipe.id == "SLAG_BALL_OC" then at = i end
      end
      check(at ~= nil, label .. " SLAG BALL+ row missing for the A test")
      if at then
        s7.index = at
        _G.__PRESS = "a"
        pcheck(label .. " press A on a TECHNOLOGY-short row", s7.update, s7)
        _G.__PRESS = nil
        check(s7.confirm == nil and s7.message and s7.message[2] == "TECHNOLOGY.",
          label .. " a TECHNOLOGY-short row asked YES/NO")
      end
      inv7.BLK_APRICORN, inv7.HARD_STONE, inv7.CASING_SCRAP = 1, 1, 2
    end
    inv6.SLAG_BALL = 0
    s6:make(byId.SLAG_BALL)
    check(inv6.SLAG_BALL == 1, label .. " a plain row asked for TECHNOLOGY")
    inv6.BLK_APRICORN, inv6.HARD_STONE, inv6.CASING_SCRAP = 1, 1, 2
    techPts = 50
    s6:make(byId.SLAG_BALL_OC)
    check(inv6.SLAG_BALL_OC == 2, label .. " SLAG BALL+ refused at TECHNOLOGY 50")
    inv6.BLK_APRICORN, inv6.HARD_STONE, inv6.CASING_SCRAP = 1, 1, 2
    techPts = nil
    s6:make(byId.SLAG_BALL_OC)
    check(inv6.SLAG_BALL_OC == 3, label .. " a Journey with no number refused a + Ball")
    tjApi.getSkill = function() error("offline") end
    inv6.BLK_APRICORN, inv6.HARD_STONE, inv6.CASING_SCRAP = 1, 1, 2
    s6:make(byId.SLAG_BALL_OC)
    check(inv6.SLAG_BALL_OC == 4, label .. " an erroring Journey refused a + Ball")
    tjApi.getSkill = nil
    game6.data.items.FRS_APRICORN = nil
    check(not rowIds(newFn6, game6):find("FROST_BALL", 1, true), label .. " FROST rows show without FRS APRICORN")
    -- Swapping an ingredient: an id put at the front of a slot takes over
    -- once it is an item, and the stand-in answers until then.
    local slag = byId.SLAG_BALL
    slag.slots[2] = { 1, "KB_TEST_ORE", "HARD_STONE" }
    newFn6(game6):rows()
    check(slag.inputs.HARD_STONE == 1 and not slag.inputs.KB_TEST_ORE, label .. " stand-in answers first")
    game6.data.items.KB_TEST_ORE = { id = "KB_TEST_ORE", name = "TEST ORE" }
    newFn6(game6):rows()
    check(slag.inputs.KB_TEST_ORE == 1 and not slag.inputs.HARD_STONE, label .. " new ore takes over")
    slag.slots[2] = { 1, "HARD_STONE" }
    game6.data.items.KB_TEST_ORE = nil
  end
end

--------------------------------------------------------------------- report

---------------------------------------------------------- tactical loads (#38)
do
  local integrations = {}
  local ok, err, rec = loadMod(2, { canon_balls = true }, integrations, "crystal", "crystal")
  check(ok, "tactical Crystal entry: " .. tostring(err))
  if ok then
    local game = fakeGame()
    rec.modGame = game
    local screenType = rec.stubs["src.ui.gen2.BattleState"]
    local emit = rec.stubs["src.mods.Runtime"].emit
    local tick = rec.stubs["src.core.Game2"].update
    local inv = game.save.inventory
    -- The player holds the BALL CASE (Living with the Land off), so CASING
    -- SCRAP is usable and a breakout draws once for it.
    inv.BALL_CASE = 1
    local function battle()
      local b = {
        wild = true, turn = 0, events = {}, stages = { enemy = {} },
        player = { hp = 100, maxHp = 100 }, enemy = { species = "DITTO", hp = 100, maxHp = 100 },
      }
      -- Model exactly the method surface the mod calls, including its event
      -- and boolean. The real clamp and Mist checks still need an engine run.
      function b:changeStage(target, stat, delta)
        assert(target == self.enemy)
        local stages = self.stages.enemy
        local old = stages[stat] or 0
        stages[stat] = math.max(-6, math.min(6, old + delta))
        if stages[stat] == old then return false end
        table.insert(self.events, { kind = "stage", side = "enemy", stat = stat, stages = stages[stat] - old })
        return true
      end
      function b:changeStageAgainstMist(source, target, stat, delta)
        assert(source == self.player)
        if self.mist then return false end
        return self:changeStage(target, stat, delta)
      end
      return b
    end

    -- Supply only the listed RNG draws, in order. The continuation simulates
    -- a vanilla result; it need not draw a byte. Observe both returns and calls.
    -- A real wild breakout (rate > 0) also draws once for CASING SCRAP; that
    -- draw is answered 99 (no scrap) unless `scrapRoll` is given.
    local function toss(b, id, rolls, vanillaCaught, def, scrapRoll)
      local calls, draws, caught, rate = 0, 0, nil, nil
      local salvageDraw = false
      b.random = function(n)
        draws = draws + 1
        if rolls[draws] == nil and salvageDraw and draws == #rolls + 1 then
          return scrapRoll or 99
        end
        assert(n == 100 and rolls[draws] ~= nil, "unexpected RNG draw for " .. id)
        return rolls[draws]
      end
      local opts = { battle = b, mon = b.enemy, def = def or {}, species = b.enemy.species,
        catchRate = 40, random = b.random }
      local screen = { battle = b, save = game.save, _save = game.save, _attempt = function()
        caught, rate = rec.hooks["catch.rate"](function(_, _, _, o)
          calls = calls + 1
          return vanillaCaught == true, o.catchRate
        end, id, b.enemy, opts.def, opts)
        salvageDraw = not caught and type(rate) == "number" and rate > 0 and b.wild == true
          and b.trainer == nil
        emit("battle.ball_thrown", { battle = b, ball = id, mon = b.enemy, caught = caught, rate = rate })
      end }
      screenType.useItem(screen, id)
      b.turn = b.turn + 1
      emit("battle.turn_ended", { battle = b, turn = b.turn })
      check(draws == #rolls + (salvageDraw and 1 or 0), id .. " RNG count")
      return { queue = screen.queue, caught = caught, rate = rate, calls = calls }
    end
    local function canRun(b)
      local wrap = rec.hooks["battle.run"]
      return wrap and wrap(function() return false end, { battle = b }) or false
    end
    local function page(t, i, line)
      return t.queue[i] and t.queue[i].text == line
    end
    local function effect(label, test)
      pcheck("tactical " .. label, test)
    end

    effect("registration and multipliers", function()
      local pure = rec.exports._round2Mult
      local redOk, _, red = loadMod(1, {})
      check(redOk, "tactical Gen 1 control loads")
      for _, row in ipairs({
        { "SLAG", "STEEL", 3, 3.5 }, { "FLASH", "NORMAL", 3, 3.5 },
        { "LULL", "NORMAL", 1, 1 }, { "FROST", "WATER", 3, 3 },
        { "EMBER", "GRASS", 3, 3 }, { "BOUNCE", "NORMAL", 1.3, 1.6 },
        { "AURA", "NORMAL", 1.5, 1.5 },
      }) do
        for tier = 1, 2 do
          local id = row[1] .. (tier == 2 and "_BALL_OC" or "_BALL")
          local name = row[1] .. (tier == 2 and " BALL+" or " BALL")
          local item = rec.registries.items[id]
          check(item and item.name == name and #name <= 12, id .. " Bag label")
          if row[1] == "SLAG" and tier == 1 then
            -- Full-names rule: the two squeezed names carry their full ones;
            -- a name that fits carries none.
            local boom = rec.registries.items.BOOMERANG_BALL
            local bomb = rec.registries.items.BOMB_BOMB_BALL
            check(boom and boom.fullName == "BOOMERANG BALL", "BOOMERANG BALL has no fullName")
            check(bomb and bomb.fullName == "BOMB-BOMB BALL", "BOMB-BOMB BALL has no fullName")
            local cat = rec.registries.items.CATALYST_BALL
            check(cat and cat.name == "CATALYSTBALL" and cat.fullName == "CATALYST BALL",
              "CATALYST BALL: 12-column name + fullName")
            -- Every registered name fits the PACK's 12 columns.
            for rid, r in pairs(rec.registries.items) do
              check(type(r.name) ~= "string" or #r.name <= 12, rid .. " name over 12: " .. tostring(r.name))
            end
            check(item and item.fullName == nil, "SLAG BALL got a fullName it does not need")
          end
          if item then
            local first, second = item.description:match("^([^\n]+)\n([^\n]+)$")
            check(first and #first <= 18 and #second <= 18, id .. " Bag description")
          end
          check(not red.registries.items[id], id .. " absent on Red")
          local def = { types = { row[2] }, baseStats = { speed = 100 } }
          check(pure(id, {}, def) == row[tier + 2], id .. " multiplier")
          local t = toss(battle(), id, tier == 2 and { 99 } or {}, true, def)
          check(t.caught and t.calls == 1 and t.rate == math.floor(40 * row[tier + 2]),
            id .. " catch hook rate and success pair")
        end
      end
      for _, suffix in ipairs({ "_BALL", "_BALL_OC" }) do
        local m = suffix == "_BALL" and 3 or 3.5
        check(pure("SLAG" .. suffix, {}, { types = { "ROCK" } }) == m, "SLAG rock")
        check(pure("SLAG" .. suffix, {}, {}) == 1, "SLAG neutral")
        -- Rock/Steel, or base Defense 100+ (2026-12-03).
        check(pure("SLAG" .. suffix, {}, { types = { "NORMAL" }, baseStats = { defense = 100 } }) == m,
          "SLAG base Defense 100 counts")
        check(pure("SLAG" .. suffix, {}, { types = { "NORMAL" }, baseStats = { defense = 99 } }) == 1,
          "SLAG base Defense 99 does not")
        check(pure("FLASH" .. suffix, { species = "ABRA" }, {}) == m, "FLASH runner")
        check(pure("FLASH" .. suffix, {}, { types = { "FLYING" }, baseStats = { speed = 99 } }) == 1,
          "FLASH slow non-runner")
      end
    end)

    effect("Seals dust rendering route", function()
      local calls = {}
      local screen = {
        turnFor = function(_, side) assert(side == "player"); return 0 end,
        startAnim = function(_, key, opts)
          calls[#calls + 1] = key
          check(opts.turn == 0 and opts.isMove, "dust respects battle-scene setting")
          return false -- no Seals script installed
        end,
      }
      check(screenType.animForMove(screen, "KB_CONFETTI", "player") == false
        and calls[1] == "pokeball_seals_POP", "optional registered Seals POP")
      screen.startAnim = function(_, key) return key == "pokeball_seals_POP" end
      check(screenType.animForMove(screen, "KB_CONFETTI", "player") == true, "Seals script plays")
      check(screenType.animForMove(screen, "TACKLE", "enemy") == "TACKLE",
        "ordinary animation delegates")
    end)

    effect("season lookup", function()
      for _, row in ipairs({ { "FROST", "ICE", "winter" }, { "EMBER", "FIRE", "summer" } }) do
        for _, suffix in ipairs({ "_BALL", "_BALL_OC" }) do
          local id = row[1] .. suffix
          local function rate(kind)
            return toss(battle(), id, suffix == "_BALL" and {} or { 99 }, true, { types = { kind } }).rate
          end
          integrations.seasons = { exports = { season = function() return row[3], "override" end } }
          check(rate(row[2]) == 140 and rate("NORMAL") == 40, id .. " season and type together")
          integrations.seasons.exports.season = function() return "spring" end
          check(rate(row[2]) == 120, id .. " off-season")
          integrations.seasons.exports.season = function() error("offline") end
          check(rate(row[2]) == 120, id .. " failed Seasons read")
          integrations.seasons = nil
          check(rate(row[2]) == 120, id .. " without Seasons")
        end
      end
    end)

    effect("SLAG breakout", function()
      for _, oc in ipairs({ false, true }) do
        local b = battle()
        toss(b, oc and "SLAG_BALL_OC" or "SLAG_BALL", oc and { 99 } or {})
        check(b.stages.enemy.defense == (oc and -2 or -1), "SLAG Defense")
        check((b.stages.enemy.attack or 0) == (oc and 1 or 0), "SLAG Attack")
        check(b.enemy.defense == nil and b.enemy.attack == nil, "SLAG changes only battle stages")
      end
    end)

    effect("FLASH breakout", function()
      for _, oc in ipairs({ false, true }) do
        local b = battle()
        toss(b, oc and "FLASH_BALL_OC" or "FLASH_BALL", oc and { 99 } or {})
        check(b.stages.enemy.accuracy == (oc and -2 or -1), "FLASH Accuracy")
        check(not canRun(battle()) and canRun(b) and not canRun(b), "FLASH one player escape")
      end
      local b = battle()
      toss(b, "FLASH_BALL", {})
      emit("battle.turn_ended", { battle = b, turn = 2 })
      check(not canRun(b), "unused FLASH expires after next turn")
    end)

    effect("LULL breakout", function()
      local b = battle()
      check(toss(b, "LULL_BALL", {}).rate == 40, "LULL first throw")
      check(toss(b, "LULL_BALL_OC", { 99 }).rate == 60, "LULL Standard adds 0.5")
      check(toss(b, "LULL_BALL", {}).rate == 90, "LULL plus adds 0.75")
      for i = 1, 8 do toss(b, "LULL_BALL_OC", { 99 }) end
      check(toss(b, "LULL_BALL_OC", { 99 }).rate == 180, "LULL plus cap")
      check(toss(b, "LULL_BALL", {}).rate == 160, "LULL Standard cap")
      check(toss(battle(), "LULL_BALL", {}).rate == 40, "LULL battle isolation")
      local standard = battle()
      for i = 1, 10 do toss(standard, "LULL_BALL", {}) end
      check(toss(standard, "LULL_BALL_OC", { 99 }).rate == 160, "Standard cannot bank excess mist")
      emit("battle.ended", { battle = { battle = b }, result = "caught" })
      check(toss(b, "LULL_BALL", {}).rate == 40, "LULL screen-only catch cleanup")
    end)

    for _, kind in ipairs({ "FROST", "EMBER" }) do
      effect(kind .. " chip", function()
        for _, oc in ipairs({ false, true }) do
          local b = battle()
          local id = kind .. (oc and "_BALL_OC" or "_BALL")
          local rolls = oc and { 99 } or {}
          toss(b, id, rolls)
          check(b.enemy.hp == (oc and 85 or 90), id .. " chip percent")
          b.enemy.hp = 2
          toss(b, id, rolls)
          check(b.enemy.hp == 1, id .. " floor from 2 HP")
          toss(b, id, rolls)
          check(b.enemy.hp == 1, id .. " floor from 1 HP")
          b.enemy.hp = 50
          toss(b, id, rolls, true)
          check(b.enemy.hp == 50, id .. " catch skips chip")
        end
      end)
    end

    effect("BOUNCE after spend", function()
      for _, oc in ipairs({ false, true }) do
        local id = oc and "BOUNCE_BALL_OC" or "BOUNCE_BALL"
        local function rolls(roll) return oc and { 99, roll } or { roll } end
        for _, n in ipairs({ 1, 99 }) do
          local limit = oc and 75 or 60
          inv[id] = n
          local t = toss(battle(), id, rolls(limit - 1))
          check(inv[id] == n and not (game.save.pcItems or {})[id], id .. " Bag refund at " .. n)
          check(page(t, 2, "The ball came\nback to you!"), id .. " refund page after result")
          toss(battle(), id, rolls(limit))
          check((inv[id] or 0) == n - 1, id .. " missed refund boundary at " .. n)
          inv[id] = n
          toss(battle(), id, oc and { 99 } or {}, true)
          check((inv[id] or 0) == n - 1, id .. " no refund on catch")
        end
      end
    end)

    -- Brush (80..99) draws once more: 50+ is a BERRY, below 50 a CASING SCRAP.
    local function forced(b, id, slot, brushRoll)
      local t = toss(b, id, slot >= 80 and { 0, slot, brushRoll or 99 } or { 0, slot }, true)
      check(t.caught == false and t.rate == 0 and t.calls == 0, id .. " replaces a guaranteed catch")
      check(t.queue[1].kind == "ball-result", id .. " kept result first")
      return t
    end

    effect("Confetti Dud 0..34", function()
      for _, slot in ipairs({ 0, 34 }) do
        local b = battle()
        local t = forced(b, "SLAG_BALL_OC", slot)
        check(b.stages.enemy.accuracy == -1 and not b.stages.enemy.defense
          and not b.stages.enemy.attack, "Confetti replaces SLAG")
        check(page(t, 2, "The shell popped\ninto bright dust!")
            and page(t, 3, "Wild foe blinks!\nAccuracy fell!"), "Confetti M1/M2")
        check(t.queue[2] and t.queue[2].moveAnim == "KB_CONFETTI", "Confetti visual")
      end
      local b = battle()
      b.mist = true
      local t = forced(b, "AURA_BALL_OC", 34)
      check(not b.stages.enemy.accuracy and not page(t, 3, "Wild foe blinks!\nAccuracy fell!"),
        "Confetti does not announce a blocked drop")
    end)

    effect("Smoke Pop 35..59", function()
      for _, slot in ipairs({ 35, 59 }) do
        local b = battle()
        local t = forced(b, "LULL_BALL_OC", slot)
        check(t.queue[2] and t.queue[2].moveAnim == "SMOKESCREEN", "Smoke Pop visual")
        check(canRun(b) and not canRun(b), "Smoke Pop single escape")
        check(toss(b, "LULL_BALL", {}).rate == 40, "Smoke Pop skips LULL stacking")
      end
    end)

    effect("Static Kickback 60..79", function()
      for _, hp in ipairs({ 100, 2, 1 }) do
        local b = battle()
        b.player.hp = hp
        local t = forced(b, "FROST_BALL_OC", hp == 100 and 60 or 79)
        check(b.player.hp == math.max(1, hp - 5) and b.enemy.hp == 100, "Static active lead floor")
        check(t.queue[2] and t.queue[2].moveAnim == "THUNDERSHOCK", "Static spark at " .. hp)
      end
    end)

    effect("Brush Ricochet 80..99", function()
      local b = battle()
      game.stack:push({ battle = b })
      for _, slot in ipairs({ 80, 99 }) do
        inv.BOUNCE_BALL_OC = 1
        local t = forced(b, "BOUNCE_BALL_OC", slot)
        check(not inv.BOUNCE_BALL_OC, "Brush skips refund")
        check(page(t, 2, "The ball bounced\ninto tall grass!")
            and page(t, 3, "A loose BERRY\nrolled out!"), "Brush M3/M4")
      end
      tick(game, 0)
      check(not inv.BERRY, "Brush waits through battle")
      game.stack:pop()
      tick(game, 0)
      tick(game, 0)
      check(inv.BERRY == 2, "Brush pays both drops exactly once")
    end)

    effect("Brush full storage and retry", function()
      local b = battle()
      game.stack:push({ battle = b })
      local t = forced(b, "AURA_BALL_OC", 80)
      check(page(t, 3, "A loose BERRY\nrolled out!"), "Brush earns pending drop")
      tick(game, 0)
      game.stack:pop()
      local bag = rec.stubs["src.inventory.Bag"]
      local menu = rec.stubs["src.ui.gen2.ItemPcMenu"]
      local originalAdd, originalPc, originalMenu = bag.add, bag.pcAdd, menu.pcAdd
      bag.add = function() return false end
      bag.pcAdd = function() return false end
      menu.pcAdd = function() return false end
      local prior = inv.BERRY
      tick(game, 0)
      check(inv.BERRY == prior and rec.saveStore.tacticalBrushOwed == 1, "full storage keeps debt")
      game.stack:push({})
      tick(game, 0)
      game.stack:pop()
      local pcPaid = 0
      local function accept(_, id, qty)
        assert(id == "BERRY" and qty == 1)
        pcPaid = pcPaid + qty
        return true
      end
      bag.pcAdd, menu.pcAdd = accept, accept
      tick(game, 0)
      tick(game, 0)
      bag.add, bag.pcAdd, menu.pcAdd = originalAdd, originalPc, originalMenu
      check(pcPaid == 1 and rec.saveStore.tacticalBrushOwed == 0 and inv.BERRY == prior,
        "Brush uses PC precisely once")
      local last = rec.queued[#rec.queued]
      check(last and last[1][2] == "No room. It went\nto your PC.", "Brush shows PC destination")
    end)

    effect("CASING SCRAP salvage", function()
      local function hasLine(t, line)
        for _, ev in ipairs(t.queue or {}) do if ev.text == line then return true end end
        return false
      end
      local LINE = "You picked up a\nCASING SCRAP!"
      local b = battle()
      game.stack:push({ battle = b })
      rec.saveStore.tacticalScrapOwed = nil
      local t = toss(b, "POKE_BALL", {}, false, nil, 34)
      check(rec.saveStore.tacticalScrapOwed == 1 and hasLine(t, LINE), "scrap at 34 (rank 0)")
      t = toss(b, "POKE_BALL", {}, false, nil, 35)
      check(rec.saveStore.tacticalScrapOwed == 1 and not hasLine(t, LINE), "no scrap at 35 (rank 0)")
      t = toss(b, "POKE_BALL", {}, true, nil, 0)
      check(rec.saveStore.tacticalScrapOwed == 1, "a catch leaves no scrap")
      b.wild = false
      t = toss(b, "POKE_BALL", {}, false, nil, 0)
      check(rec.saveStore.tacticalScrapOwed == 1, "a trainer battle leaves no scrap")
      b.wild = true
      -- 0.9.30 (REQUESTS 2255 #9): Pokemon Snag flips wild on for a snag
      -- throw at a trainer's Pokemon; the trainer record still says no.
      b.trainer = { name = "GRUNT" }
      t = toss(b, "POKE_BALL", {}, false, nil, 0)
      check(rec.saveStore.tacticalScrapOwed == 1, "a snag throw at a trainer leaves no scrap")
      b.trainer = nil
      -- No scrap, and no draw for it, until the player can use it: without
      -- the BALL CASE, or with Living with the Land on before Kurt.
      local function noScrapDraw(label)
        local draws = 0
        b.random = function() draws = draws + 1 return 0 end
        local before = rec.saveStore.tacticalScrapOwed
        rec.hooks["catch.rate"](function() return false, 40 end, "POKE_BALL", b.enemy, {},
          { battle = b, mon = b.enemy, catchRate = 40, random = b.random })
        emit("battle.ball_thrown", { battle = b, ball = "POKE_BALL", mon = b.enemy, caught = false, rate = 40 })
        check(draws == 0 and rec.saveStore.tacticalScrapOwed == before, label)
      end
      inv.BALL_CASE = nil
      noScrapDraw("no scrap without the BALL CASE")
      inv.BALL_CASE = 1
      integrations.tmc_extras = { exports = { tmc_extras = { livingWithTheLand = function() return true end } } }
      rec.saveStore.caseGiven = nil
      noScrapDraw("no scrap before Kurt with Living with the Land on")
      rec.saveStore.caseGiven = true
      local drew = 0
      b.random = function() drew = drew + 1 return 0 end
      emit("battle.ball_thrown", { battle = b, ball = "POKE_BALL", mon = b.enemy, caught = false, rate = 40 })
      check(drew == 1 and rec.saveStore.tacticalScrapOwed == 2, "scrap after Kurt with Living with the Land on")
      rec.saveStore.tacticalScrapOwed = 1
      integrations.tmc_extras, rec.saveStore.caseGiven = nil, nil
      for rank, cut in pairs({ [1] = 43, [2] = 50, [3] = 58, [4] = 65 }) do
        integrations.trainer_journey = { exports = { trainer_journey = {
          getProfession = function() return { rank = rank } end } } }
        local before = rec.saveStore.tacticalScrapOwed
        toss(b, "POKE_BALL", {}, false, nil, cut - 1)
        toss(b, "POKE_BALL", {}, false, nil, cut)
        check(rec.saveStore.tacticalScrapOwed == before + 1, "rank " .. rank .. " scrap boundary " .. cut)
      end
      integrations.trainer_journey = nil
      -- Brush below 50 rolls out a CASING SCRAP instead of a BERRY.
      inv.BOUNCE_BALL_OC = 1
      local before = rec.saveStore.tacticalScrapOwed
      local berries = rec.saveStore.tacticalBrushOwed or 0
      t = forced(b, "BOUNCE_BALL_OC", 80, 49)
      check(page(t, 3, "A CASING SCRAP\nrolled out!") and rec.saveStore.tacticalScrapOwed == before + 1
        and (rec.saveStore.tacticalBrushOwed or 0) == berries, "Brush scrap at 49")
      local owed = rec.saveStore.tacticalScrapOwed
      local held = inv.CASING_SCRAP or 0
      tick(game, 0)
      check((inv.CASING_SCRAP or 0) == held, "scrap waits through battle")
      game.stack:pop()
      tick(game, 0)
      tick(game, 0)
      check(inv.CASING_SCRAP == held + owed and rec.saveStore.tacticalScrapOwed == 0,
        "scrap paid once after battle")
    end)

    effect("Brush gives a BERRY while scrap is not usable", function()
      local b = battle()
      inv.BALL_CASE = nil
      inv.BOUNCE_BALL_OC = 1
      local scrap, berries = rec.saveStore.tacticalScrapOwed or 0, rec.saveStore.tacticalBrushOwed or 0
      local t = forced(b, "BOUNCE_BALL_OC", 80, 0)
      check(page(t, 3, "A loose BERRY\nrolled out!") and (rec.saveStore.tacticalScrapOwed or 0) == scrap
        and rec.saveStore.tacticalBrushOwed == berries + 1, "Brush BERRY without the BALL CASE")
      rec.saveStore.tacticalBrushOwed = berries
      inv.BALL_CASE = 1
    end)

    effect("rank reduces only overclock risk", function()
      local b = battle()
      for rank = 0, 4 do
        integrations.trainer_journey = { exports = { trainer_journey = {
          getProfession = function(id) assert(id == "ballmaker"); return { rank = rank } end,
        } } }
        local threshold = 20 - 2 * rank
        local hit = toss(b, "AURA_BALL_OC", { threshold - 1, 60 }, true)
        local safe = toss(b, "AURA_BALL_OC", { threshold }, true)
        check(not hit.caught and hit.calls == 0 and safe.caught and safe.calls == 1,
          "BALLMAKER rank " .. rank .. " risk boundary")
        check(toss(b, "AURA_BALL", {}, true).caught, "Standard has no misfire roll")
      end
      integrations.trainer_journey = nil
    end)

    effect("AURA catch leaves both owners' fields alone", function()
      for _, id in ipairs({ "AURA_BALL", "AURA_BALL_OC" }) do
        local b = battle()
        local mon = b.enemy
        mon.heartGauge, mon.heartGaugeMax = 700, 1000
        mon.dvs, mon.stats, mon.ability = { attack = 7 }, { defense = 35 }, "STATIC"
        local t = toss(b, id, id == "AURA_BALL_OC" and { 99 } or {}, true)
        check(t.caught and t.rate == 60 and t.calls == 1, id .. " wild-only capture")
        check(mon.heartGauge == 700 and mon.heartGaugeMax == 1000 and mon.hp == 100
          and mon.dvs.attack == 7 and mon.stats.defense == 35 and mon.ability == "STATIC"
          and next(b.stages.enemy) == nil, id .. " unchanged catch data")
      end
    end)

    effect("AURA opens a Shadow's heart once it is caught", function()
      local calls = {}
      integrations.shadow_pokemon = { exports = { openHeart = function(mon, share, key)
        calls[#calls + 1] = { mon = mon, share = share, key = key }
        return true, 0.5
      end } }
      local shadow = { species = "SNEASEL", shadow = true }
      emit("pokemon.caught", { mon = shadow, ball = "AURA_BALL", destination = "party" })
      emit("pokemon.caught", { mon = shadow, ball = "AURA_BALL_OC", destination = "box" })
      check(#calls == 2 and calls[1].mon == shadow and calls[1].share == 0.25
        and calls[2].share == 0.40 and calls[1].key == "kanto_balls:aura_ball"
        and calls[2].key == "kanto_balls:aura_ball", "AURA shares and key")
      emit("pokemon.caught", { mon = { shadow = false }, ball = "AURA_BALL" })
      emit("pokemon.caught", { mon = { shadow = true }, ball = "POKE_BALL" })
      emit("battle.ball_thrown", { battle = battle(), mon = shadow, ball = "AURA_BALL", caught = false, rate = 0 })
      check(#calls == 2, "AURA opens nothing for a non-Shadow, another Ball or a breakout")
      integrations.shadow_pokemon = { exports = { openHeart = function() error("boom") end } }
      local okE = pcall(emit, "pokemon.caught", { mon = shadow, ball = "AURA_BALL" })
      check(okE, "AURA survives an erroring openHeart")
      integrations.shadow_pokemon = { exports = {} }
      check(pcall(emit, "pokemon.caught", { mon = shadow, ball = "AURA_BALL" }), "AURA with an old Shadow Pokemon")
      integrations.shadow_pokemon = nil
      check(pcall(emit, "pokemon.caught", { mon = shadow, ball = "AURA_BALL_OC" }), "AURA without Shadow Pokemon")
    end)

    effect("guards, stale events and ordinary catches", function()
      local b = battle()
      b.wild = false
      local t = toss(b, "FROST_BALL_OC", {}, false, { types = { "ICE" } })
      check(t.rate == 40 and b.enemy.hp == 100, "trainer synthetic callback gives no tactics")
      b.wild = true
      emit("battle.ball_thrown", { battle = b, mon = b.enemy, ball = "FROST_BALL_OC", caught = false })
      check(b.enemy.hp == 100, "upstream catch veto has no ticket")
      local record = b.enemy
      local caught, rate = rec.hooks["catch.rate"](function() return false, 0 end, "FROST_BALL",
        record, {}, { battle = b, mon = record, catchRate = 40 })
      emit("battle.ball_thrown", { battle = b, mon = record, ball = "FROST_BALL", caught = caught, rate = rate })
      check(caught == false and rate == 0 and record.hp == 100, "downstream veto kept both returns")
      toss(b, "FROST_BALL", {})
      emit("battle.ball_thrown", { battle = b, mon = b.enemy, ball = "FROST_BALL", caught = false })
      check(b.enemy.hp == 90, "duplicate miss ignored")
      toss(b, "FROST_BALL", {}, true)
      check(b.enemy.hp == 90, "caught event leaves HP alone")
    end)
  end
end

------------------------------------------------------------ CAPSULES
-- 0.9.32 (REQUESTS 1511; Desk balls-capsules-1511): LURE CAPSULE leans the
-- next 5 wild rolls to the rarer slot; FILTER CHIME keeps caught species away
-- for 250 steps unless shiny.  SAVE TEST: a use spends exactly one, and a
-- use with none held spends nothing and starts nothing.
do
  local label = "capsules"
  local ok, err, rec = loadMod(2, { cheap_balls = false, canon_balls = true },
    nil, "crystal", "crystal")
  check(ok, label .. " entry chunk -> " .. tostring(err))
  if ok then
    local items = rec.registries.items or {}
    check(items.LURE_CAPSULE and items.LURE_CAPSULE.name == "LURE CAPSULE", label .. " LURE CAPSULE not registered")
    check(items.FILTER_CHIME and items.FILTER_CHIME.name == "FILTER CHIME", label .. " FILTER CHIME not registered")
    local game = fakeGame()
    rec.modGame = game
    for id in pairs(items) do game.data.items[id] = { id = id, price = 1, name = items[id].name } end
    for _, fn in ipairs(rec.events["game.ready"] or {}) do pcheck(label .. " ready", fn, { game = game }) end
    local cap = rec.exports._capsules
    check(cap and cap.use, label .. " no capsule export")
    local inv = game.save.inventory
    local world = { game = game }
    if cap and cap.use then
      -- Nothing held: nothing starts.
      check(cap.use(world, "LURE_CAPSULE") == nil and rec.saveStore.lureLeft == nil,
        label .. " a LURE with none held started")
      inv.LURE_CAPSULE = 2
      check(cap.use(world, "LURE_CAPSULE") == "repel_used", label .. " LURE use result")
      check(inv.LURE_CAPSULE == 1 and rec.saveStore.lureLeft == 5, label .. " LURE spent one and set 5")
    end
    -- The roll: two rolls, the rarer slot kept, one count per wild roll.
    local roll = rec.hooks["encounter.roll"]
    check(type(roll) == "function", label .. " encounter.roll not wrapped")
    if roll then
      local seq, calls
      local function nextRoll() calls = calls + 1 return seq[calls] end
      seq, calls = { { species = 16, slot = 1 }, { species = 19, slot = 4 } }, 0
      local enc = roll(nextRoll, {}, { kind = "wild" })
      check(enc and enc.slot == 4 and calls == 2 and rec.saveStore.lureLeft == 4,
        label .. " LURE did not keep the rarer of two rolls")
      seq, calls = { { species = 19, slot = 5 }, { species = 16, slot = 2 } }, 0
      enc = roll(nextRoll, {}, { kind = "wild" })
      check(enc and enc.slot == 5 and rec.saveStore.lureLeft == 3, label .. " LURE swapped a rarer roll away")
      seq, calls = { { species = 16, slot = 1 }, { species = 19, slot = 4 } }, 0
      enc = roll(nextRoll, {}, { kind = "script" })
      check(enc and enc.slot == 1 and calls == 1 and rec.saveStore.lureLeft == 3,
        label .. " LURE touched a scripted encounter")
      rec.saveStore.lureLeft = 1
      seq, calls = { { species = 16, slot = 1 }, { species = 19, slot = 4 } }, 0
      roll(nextRoll, {}, { kind = "wild" })
      seq, calls = { { species = 16, slot = 1 }, { species = 19, slot = 4 } }, 0
      enc = roll(nextRoll, {}, { kind = "wild" })
      check(rec.saveStore.lureLeft == 0 and enc.slot == 1 and calls == 1, label .. " LURE ran past 5")
    end
    -- The CHIME.
    if cap and cap.use then
      inv.FILTER_CHIME = 1
      check(cap.use(world, "FILTER_CHIME") == "repel_used" and inv.FILTER_CHIME == nil
        and rec.saveStore.chimeSteps == 250, label .. " CHIME use did not spend one and set 250")
      -- Its two lines play once the world is quiet and no screen is open.
      local Game2Stub = rec.stubs["src.core.Game2"]
      game.stack = { top = function() return nil end, push = function() end }
      rec.queued = {}
      pcall(Game2Stub.update, { world = { busy = function() return false end }, stack = game.stack }, 0)
      local q = rec.queued[#rec.queued]
      check(q and q[1][2] == "The CHIME hums.\nCommon foes keep" and q[2][2] == "clear for 250\nquiet steps.",
        label .. " CHIME lines did not play as designed (250)")
    end
    local species = rec.hooks["encounter.species"]
    local Mon = rec.stubs["src.battle.gen2.Mon"]
    check(type(species) == "function", label .. " encounter.species not wrapped")
    if species then
      game.save.pokedex = { seen = {}, caught = { [16] = true } }
      local function same(e) return e end
      local function meet(sp, shiny)
        species(same, { species = sp, level = 5 }, { kind = "wild" })
        _G.__SHINY = shiny
        local m = Mon.new(game.data, sp, 5, { wild = true })
        _G.__SHINY = nil
        return m
      end
      check(meet(16) == nil, label .. " a caught species came through the CHIME")
      check(meet(19) ~= nil, label .. " an uncaught species was kept away")
      check(meet(16, true) ~= nil, label .. " a shiny caught species was kept away")
      -- A scripted battle of a caught species is never touched.
      species(same, { species = 16, level = 5 }, { kind = "script" })
      check(Mon.new(game.data, 16, 5, { wild = true }) ~= nil, label .. " the CHIME dropped a scripted mon")
      -- Steps count down; at 0 caught species come back.
      for _, fn in ipairs(rec.events["world.stepped"] or {}) do fn({}) end
      check(rec.saveStore.chimeSteps == 249, label .. " a step did not count the CHIME down")
      rec.saveStore.chimeSteps = 1
      for _, fn in ipairs(rec.events["world.stepped"] or {}) do fn({}) end
      check(rec.saveStore.chimeSteps == 0 and meet(16) ~= nil, label .. " the CHIME outlived 250 steps")
    end
  end
end

------------------------------------------------------------ CRADLE AFTER MIMIC
-- 0.9.34 (REQUESTS 1220, review :1235): the engine's clearVolatile writes
-- volatile.mimicMoves back over mon.moves after the catch; the level-1 set
-- the CRADLE BALL gives must survive it.
do
  local label = "cradle mimic"
  local ok, err, rec = loadMod(2, { cheap_balls = false, canon_balls = true },
    nil, "crystal", "crystal")
  check(ok, label .. " entry chunk -> " .. tostring(err))
  if ok then
    local game = fakeGame()
    rec.modGame = game
    game.data.pokemon.ABRA = { growthRate = "MEDIUM_SLOW", baseStats = { hp = 25 } }
    local Mon = rec.stubs["src.battle.gen2.Mon"]
    Mon.growthFor = function() return {} end
    Mon.experienceForLevel = function() return 0 end
    Mon.movesAtLevel = function() return { { id = "TELEPORT" } } end
    Mon.stats = function() return { hp = 11 } end
    local mon = { species = "ABRA", level = 30, dvs = {}, moves = { { id = "MIMIC" } },
      volatile = { mimicMoves = { { id = "PSYCHIC" } } } }
    local realReq = require
    _G.require = function(n) return rec.stubs[n] or realReq(n) end
    for _, fn in ipairs(rec.events["pokemon.caught"] or {}) do
      pcheck(label .. " caught", fn, { ball = "CRADLE_BALL", mon = mon, species = "ABRA", game = game })
    end
    _G.require = realReq
    -- What completeBattle -> clearVolatile then does (gen2/Battle.lua clearVolatile).
    if mon.volatile and mon.volatile.mimicMoves then mon.moves = mon.volatile.mimicMoves end
    check(mon.level == 1 and mon.moves[1] and mon.moves[1].id == "TELEPORT",
      label .. " the pre-catch moves came back over the level-1 set")
  end
end

------------------------------------------- REQUESTS 2974: KURT'S FLAG
-- 0.9.35 posted "KURT flag name unresolved" to [ERRS] on every boot on
-- engine v0.4.10, because it required src.core.gen2.FlagNames, which that
-- engine deleted -- and this harness stubbed the deleted module, so it
-- never saw it. Three checks:
--   (a) no stub here names an engine module that does not exist,
--   (b) a normal Gen 2 boot posts NO [ERRS] row, and the retro case (a
--       save past the LURE BALL, flag 43 alone) still gets the case,
--   (c) a game whose constants genuinely lack the name DOES report it,
--       once, however many times game.ready fires.
do
  -- (a) only when the engine checkout sits beside this repo.
  if io.open("../../engine/src/core/gen2/FlagIds.lua", "r") then
    for name in pairs(engineStubs(2, "crystal", "gs")) do
      if name:find("^src%.") then
        local path = "../../engine/" .. name:gsub("%.", "/") .. ".lua"
        local f = io.open(path, "r")
        if f then f:close() end
        check(f ~= nil, "STALE STUB: " .. name .. " is not in engine/src")
      end
    end
  end

  for _, ver in ipairs({ "crystal", "gold" }) do
    local label = "2974 " .. ver
    local ok, err, rec = loadMod(2, { canon_balls = true }, nil, ver)
    check(ok, label .. " entry chunk -> " .. tostring(err))
    if ok then
      local game = fakeGame()
      rec.modGame = game
      rec.flags[43] = true
      for _, fn in ipairs(rec.events["game.ready"] or {}) do
        pcheck(label .. " ready", fn, { game = game })
      end
      -- Kurt's rows only: fakeGame carries no shop maps, so the two
      -- "GEN2: no <shelf> shop found" rows are this fixture's gap, not a
      -- boot fault (the Live set's real [ERRS] list has neither:
      -- exchange/outbox/dev-notes-2973/ERRS_ROWS_LIVE_SET_2026-12-17.md).
      for _, row in ipairs(rec.errs) do
        check(not row:find("^kanto_balls: KURT"),
          label .. " boot posted an [ERRS] row: " .. row)
      end
      for _, fn in ipairs(rec.events["script.started"] or {}) do
        pcheck(label .. " kurt start", fn, { ctx = { scriptKey = "55:45e3" } })
      end
      for _, fn in ipairs(rec.events["script.ended"] or {}) do
        pcheck(label .. " kurt end", fn,
          { ctx = { scriptKey = "55:45e3" }, completed = true })
      end
      check(game.save.inventory.BALL_CASE == 1,
        label .. " no case from Kurt on the rescue flag alone")
    end

    local okM, errM, recM = loadMod(2, { canon_balls = true }, nil, ver)
    check(okM, label .. " missing-flag entry chunk -> " .. tostring(errM))
    if okM then
      local game = fakeGame()
      game.data.gen2Constants.eventFlagOrder[44] = false
      recM.modGame = game
      for _ = 1, 3 do
        for _, fn in ipairs(recM.events["game.ready"] or {}) do
          pcheck(label .. " missing-flag ready", fn, { game = game })
        end
      end
      local n = 0
      for _, row in ipairs(recM.errs) do
        if row == "kanto_balls: KURT flag name unresolved" then n = n + 1 end
      end
      check(n == 1, ("%s a missing flag reported %d times, want 1"):format(label, n))
      -- ...and the bag diff still carries the return conversation.
      for _, fn in ipairs(recM.events["script.started"] or {}) do
        pcheck(label .. " fallback start", fn, { ctx = { scriptKey = "55:45e3" } })
      end
      game.save.inventory.LURE_BALL = 1
      for _, fn in ipairs(recM.events["script.ended"] or {}) do
        pcheck(label .. " fallback end", fn,
          { ctx = { scriptKey = "55:45e3" }, completed = true })
      end
      check(game.save.inventory.BALL_CASE == 1,
        label .. " the bag-diff fallback no longer gives the case")
    end
  end
end

print(("hook_harness: %d checks, %d failures"):format(checks, #failures))
for _, f in ipairs(failures) do print("  FAIL " .. f) end
os.exit(#failures == 0 and 0 or 1)
