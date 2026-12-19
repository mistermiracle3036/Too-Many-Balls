-- UNVERIFIED | none
-- Too Many Balls  (mod id: kanto_balls -- the display name changed at
-- 0.4.3 when the balls reached Johto; the ID never changes, it is in
-- players' save bags, in mon.caughtBall and in the zip name)
--
-- Custom balls for gen1recomp, on BOTH generations since 0.4.0: Red/
-- Blue/Yellow (Gen 1) and Gold/Silver/Crystal (Gen 2). This mod is also meant to be
-- READABLE: each ball is one self-contained pattern with the engine
-- file/line it was verified against (Gen 1 paths against engine 0.1.75,
-- Gen 2 paths against 0.1.78), so it can be copied into your own mod
-- and changed.
--
--   PREMIER  no catch code at all + listening to another mod's event
--   NEST     an attempt() that multiplies the catch rate from battle
--            state (the target's level)
--   MOON     an attempt() that queries engine species data (evolutions)
--            -- Gen 1 only: Gold has its own native MOON BALL
--   HEAL     no attempt() -- reacts to the pokemon.caught event instead
--   FAST     an attempt() reading the target's BASE stats
--            -- Gen 1 only: Gold has its own native FAST BALL
--   MIRROR   an attempt() reading YOUR side of the battle, not theirs
--   SILPH    an attempt() that replaces the roll outright, and can fail
--
-- Two more are registered but never sold without the [DEV] CHEAP BALLS
-- option, which also drops every price to 1.  They are not earned
-- content yet. BEAST exists on every boot; the throwable GS record exists
-- everywhere except Crystal, where the cart owns GS_BALL as a story key
-- item. Outside Crystal, one obtained under the flag keeps its pocket, its
-- name and its behaviour after the flag goes off (0.4.9; before that,
-- gating the registration orphaned it into the ITEMS pocket):
--
--   GS       no attempt() at all -- the reward is the persisted MARK
--            (mon.caughtBall), which kanto_ribbons reads
--   BEAST    an attempt() that reads live species data to decide what
--            counts as legendary, instead of a hardcoded list
--
-- HOW THE TWO GENERATIONS DIFFER (all verified against 0.1.78 source):
--
-- On Gen 1 a ball needs three registrations (see registerBall below):
--   1. mod.content.balls:register(id, record)   -- the catch behavior
--   2. mod.content.items:register(id, record)   -- the bag/mart item
--   3. ItemEffects.BALLS[id] = true             -- bag "toss" targeting
-- and a text_pointers mart patch to be obtainable.
--
-- On Gold none of those seams carry the behavior:
--   * The throw site (src/ui/gen2/BattleState.lua:2684 on engine
--     0.1.79; :2578 on 0.1.78) hands Catching.attempt a FLAT opts table
--     with no `data` key -- re-verified on both -- so a
--     record in the merged `balls` registry never reaches the roll.
--     What IS live is the `catch.rate` hook -- its own comment
--     (src/battle/gen2/Catching.lua:344-348) says a mod that edits
--     o.catchRate changes the roll exactly as on Red, and one that
--     returns `caught, rate` replaces it outright.  Confirmed on
--     device with a read-only probe (g2probe 0.1.0): the hook fires
--     per throw and o carries catchRate/level/species/playerSpecies/
--     evolveItem/weight/gender -- and NO base stats, which is why
--     FAST BALL could not port even if Gold didn't already have one.
--     So ALL Gen 2 catch behavior lives in ONE catch.rate wrap below.
--   * The items registry has no Gen 2 row in Schemas.GEN2, so it
--     merges into the SHARED data.items that Gold reads -- but the
--     schema has no `pocket` field, and src/ui/gen2/BattleState.lua
--     :useItem only treats pocket == "BALL" as a ball.  We stamp
--     `pocket` onto our merged records at game.ready (the same
--     post-merge pattern FAFF0x's mods use for def.icon).
--   * Mart shelves: data.gen2Marts has NO registry (one of the
--     twelve unrouted gen2* tables), but it is a plain table of
--     lists (MartMenu.inventory reads marts.lists[martId+1]) that
--     src/world/gen2/World.lua holds BY REFERENCE -- so a
--     presence-checked append at game.ready stocks a real shelf.
--     We append only to lists that already sell GREAT/ULTRA balls,
--     so early-game marts stay vanilla, and never touch what other
--     mods added.  When the engine grows a marts registry this block
--     should move onto it.
--   * pokemon.caught fires on Gold with the same payload
--     (src/ui/gen2/BattleState.lua:2291), so HEAL and the caughtBall
--     mark port for free.
--
-- (Renamed from `example_balls` at 0.2.0.  Same repo, same lockstep
-- versioning with shop_events.)

return function(mod)
  local VERSION = "0.9.38-web.2"
  -- 0.9.1: 0.9.0 with two comments reworded for modkit's MK301 lint;
  -- 0.9.0 was pushed but never built.
  -- 0.9.0: ROUND 2, the first batch of the approved new balls
  -- (17, all Gen 2): the ROUND2 table beside BALL_IDS.
  mod.exports.version = VERSION
  -- 0.9.23: GEN 3 (Emerald) is a separate file and nothing below runs
  -- there; the Gen 1/2 code requires modules a Gen 3 game does not have.
  if require("src.core.GameVersion").generation() == 3 then
    return assert(load(assert(mod:read("lib/gen3.lua")),
      "@kanto_balls/lib/gen3"))()(mod, VERSION)
  end
  -- 0.8.15: item overflow goes to the PC (decision
  -- exchange/decisions/2026-11-19-item-overflow-goes-to-the-pc.md). The
  -- shared master, byte for byte; never edit lib/item_overflow.lua.
  local Overflow = assert(load(assert(mod:read("lib/item_overflow.lua")),
    "@kanto_balls/lib/item_overflow"))()

  -- Which generation THIS boot is -- fixed for the whole run, the same
  -- call the loader itself uses (src/mods/Loader.lua:242).  Registries
  -- merge once after the entry chunks, so "what to register" has to be
  -- decided here, not at game.ready; this is the one place a
  -- generation check beats capability detection.
  local GameVersion = require("src.core.GameVersion")
  local GEN2 = GameVersion.generation() == 2
  -- Crystal already owns GS_BALL as the story key item used by the
  -- Goldenrod/Ilex Forest Celebi quest (rom_manifest_crystal.json and
  -- tests/gen2_crystal_story_test.lua). Registering our throwable record
  -- under that same id collides with the cart item before the mod can load;
  -- overriding or pocket-stamping it would instead break the story. Gold,
  -- Silver and every Gen 1 game have no such native record.
  -- Test the data capability rather than the edition name: Game2 fills
  -- game.data.items before mods:load(game.data) (Game2.lua:930-995), and
  -- Crystal is currently the only supported cart whose item table contains
  -- this id. This also remains correct if another edition gains the story
  -- item later.
  local activeItems = mod.game and mod.game.data and mod.game.data.items
  local NATIVE_GS_BALL = GEN2
    and activeItems and activeItems.GS_BALL ~= nil or false

  local Bag = require("src.inventory.Bag")
  local Runtime = require("src.mods.Runtime")
  -- Gen 1 engine modules.  On a Gold boot the compat layer serves both
  -- as inert siblings (verified: gen2check reports no finding for
  -- either), and every USE below is gated on generation -- required
  -- unconditionally so the static scan can follow where they go.
  local ItemEffects = require("src.inventory.ItemEffects")
  local Pokemon = require("src.pokemon.Pokemon")
  local Screens = require("src.ui.Screens")
  -- CHROME IS GEN 2 ONLY, AND THE LOADER ENFORCES THAT.  Requiring any
  -- `src.<x>.gen2.<y>` module on a Gen 1 game is REFUSED outright --
  -- crossGenerationDenial, src/mods/Loader.lua:124 -- and a refused
  -- require fails the whole entry chunk, so the mod does not load at all.
  --
  -- 0.8.0 hoisted this to the top level unguarded, on the reasoning that
  -- Chrome is "a shared, stateless GB renderer despite its historical
  -- gen2 path".  That may even be true of the code; it is irrelevant,
  -- because the denial is on the module PATH and never looks inside.
  -- The result shipped in 0.8.7: kanto_balls FAILED to load on Red, Blue
  -- and Yellow, reported by a player.  0.6.1 had it right -- the require
  -- sat inside `if GEN2 then` and was never reached on Gen 1.
  --
  -- Making it lazy would not help.  The shim denies at require TIME
  -- whenever that is, so a require inside :draw() only moves the failure
  -- from a clear load error to a crash mid-game.  It has to not happen.
  local Chrome
  if GEN2 then Chrome = require("src.ui.gen2.Chrome") end
  local ReviewBoxes
  local ReviewMon
  if GEN2 then
    local Boxes2 = require("src.core.gen2.Boxes")
    local Mon2 = require("src.battle.gen2.Mon")
    ReviewBoxes = Boxes2
    ReviewMon = Mon2
  end

  ----------------------------------------------------------------------
  -- OPTIONS -- read at LOAD time, which is only legal because of the
  -- order in src/mods/Loader.lua: Loader:load calls _loadState() (which
  -- fills loader.modOptions from the persisted options file) at line 940,
  -- BEFORE the loop at 963 that runs each mod's entry chunk.  So a get()
  -- here returns the player's stored value, not a default.
  --
  -- define() MUST come before get(): options.get falls back to a row's
  -- `default` by looking it up in loader.optionSchemas[modId], and that
  -- table is empty until define() populates it.  Get first and a
  -- first-run player -- who has nothing stored -- reads nil instead of
  -- the default.  (nil is falsy so this one would happen to work, but
  -- the next option with a true default would not.)
  --
  -- Row shape verified against ManagerState:buildOptionRows: a toggle is
  -- { key, type = "toggle", label, default } and renders ON/OFF.
  ----------------------------------------------------------------------
  mod.options:define({
    { key = "cheap_balls", type = "toggle",
      label = "[DEV] CHEAP BALLS", default = false },
    -- The faithfulness escape hatch for the bag headroom below.  It
    -- defaults to the GENEROUS direction on purpose: mod options do not
    -- persist on a Gold boot (engine bug -- the manager writes Gold's
    -- nested options block, the loader reads the top-level one), so a
    -- Gold-only player cannot change this, and the one state nobody
    -- should be stuck in is the one where the mod's own balls will not
    -- fit in the bag.
    { key = "vanilla_bag_limits", type = "toggle",
      label = "VANILLA BAG LIMITS", default = false },
    { key = "canon_balls", type = "toggle",
      label = "CANON BALL SET", default = true,
      description = "Turn OFF if Custom Poke Balls owns these on Gen 2." },
  })

  -- Everything this flag changes -- prices, which balls exist, which
  -- shelves carry them -- is decided during THIS entry chunk and folded
  -- into the merged registries afterwards (the merge loop runs after
  -- every entry chunk in Loader:load).  Nothing re-reads it later, so
  -- toggling the option takes effect only after a full quit and relaunch.
  local CHEAP = mod.options:get("cheap_balls") == true
  -- Internal refunds are inventory mutations, not mart purchases. The
  -- purchase detector checks this while its Bag.add wrapper is active.
  local suppressPurchaseTracking = false

  -- The seven ids below belong to Custom Poke Balls on Gen 1.  On Gold
  -- they are ours only while that mod has no Gold build loaded and the
  -- player has left CANON BALL SET enabled.  `custom_pokeballs` is an
  -- optional dependency in manifest.json specifically to order its entry
  -- chunk first without requiring it (Loader.lua:_order, 744-748), so this
  -- load-time mod.find cannot race a future Gold port.
  local CANON_BALLS = GEN2
    and mod.options:get("canon_balls") ~= false
    and mod.find("custom_pokeballs") == nil

  -- Ownership, declared so other mods (notably pokeball_colors) can
  -- check at runtime instead of via a handoff note.  This mod owns
  -- these ball records WHOLE -- record fields AND their colors.  No
  -- other mod should register a color for these ids; we publish ours
  -- into pokeball_colors ourselves at the bottom of this file.
  --
  -- MOON and FAST are Gen 1 only: Gold ships native Apricorn balls
  -- under the SAME ids (measured from tools/rom_manifest_gold.json,
  -- exactly those two collide), and our mechanics happen to match the
  -- modern canon for both -- so on Gold the natives simply stand and
  -- we register nothing.  Never change a shipped id to dodge this:
  -- SILPH_BALL etc. are in players' save bags and in mon.caughtBall.
  local BALL_IDS = {
    "PREMIER_BALL", "NEST_BALL", "HEAL_BALL", "MIRROR_BALL", "SILPH_BALL",
    -- The first CRAFTED ball (briefs/BALL_CRAFT_TIER.md).  Registered on
    -- both generations so it exists everywhere, but only obtainable on
    -- Gold, where apricorns do: Gen 1 has no apricorn items at all.  The
    -- Gen 1 acquisition route is an open design question, so for now it
    -- sits in the same "exists, not obtainable" state as GS and BEAST --
    -- and for the same reason, it is registered rather than gated, or a
    -- traded/imported one would fall to the ITEMS pocket (see 0.4.9).
    "SNARE_BALL", "CATALYST_BALL", "DRIFT_BALL", "KECLEON_BALL",
    "CRADLE_BALL", "ACE_BALL", "LUXURY_BALL", "CHERISH_BALL",
    -- Story/artifact balls. They stay registered on every boot so quest
    -- mods may grant them safely, but only the [DEV] shelf exposes them.
    "CAGE_BALL", "CRYSTAL_BALL", "STRANGE_BALL", "ORIGIN_BALL",
  }
  if not GEN2 then
    BALL_IDS[#BALL_IDS + 1] = "MOON_BALL"
    BALL_IDS[#BALL_IDS + 1] = "FAST_BALL"
  end
  if CANON_BALLS then
    for _, id in ipairs({
      "QUICK_BALL", "TIMER_BALL", "NET_BALL", "DUSK_BALL",
      "REPEAT_BALL", "DREAM_BALL", "DIVE_BALL",
    }) do
      BALL_IDS[#BALL_IDS + 1] = id
    end
  end
  -- BEAST is always registered. The throwable GS record is too except on
  -- Crystal, where the cart's story key item owns the id. Only their
  -- SHELVES are gated on the dev flag. Through 0.4.8 registration was gated,
  -- which had a bug hit on device: a player who obtained
  -- one under [DEV] CHEAP BALLS and then turned the flag off still had
  -- the item in the save, but with no record registered `Bag.pocketOf`
  -- found no `pocket` and fell back to "ITEM" -- so the ball moved to
  -- the ITEMS pocket, under its raw id, and could not be thrown at all.
  --
  -- Existing and obtainable are different things.  A registration costs
  -- nothing visible on its own: no mart sells these without the flag,
  -- and nothing in the game enumerates the item catalogue at a player.
  -- So they exist, keep their pocket and their name, and stay
  -- unobtainable.
  if not NATIVE_GS_BALL then
    BALL_IDS[#BALL_IDS + 1] = "GS_BALL"
  end
  BALL_IDS[#BALL_IDS + 1] = "BEAST_BALL"

  ----------------------------------------------------------------------
  -- ROUND 2 (0.9.0): the approved balls that need no other mod
  -- (exchange/outbox/too-many-balls/drafts-2026-11-24/BALL_DRAFTS.md,
  -- sections A-D; colours from balls.json in that folder).  ONE TABLE,
  -- read by every block that needs a ball's facts -- ids, names, prices,
  -- descriptions, colours, shelves -- so a ball is one row.
  --
  -- IDS ARE PERMANENT from the first build that leaves the repo: they go
  -- into save bags and mon.caughtBall.  BOMB-BOMB's id is BOMB_BOMB_BALL.
  --
  -- GEN 2 ONLY.  Every effect here is built on Gold/Crystal seams (the
  -- catch.rate opts, Battle:tryEnemyFlee, the battle screen's queue) and
  -- every acquisition route is a Johto shelf or the BALL CASE, so on Red
  -- they are not registered at all -- the same choice as the canon set.
  --
  -- NAMES ARE AT MOST 12 COLUMNS: the PACK prints an item name at x 8 of a
  -- 20-wide screen (engine src/ui/gen2/PackMenu.lua LIST_X), so a 13th
  -- column runs into the frame.  BOOMERANG and BOMB-BOMB are squeezed to
  -- BOOMRANGBALL / BOMBOMB BALL (2026-11-24); changing a name later never touches the id.
  -- MAGMA GREAT and AQUA GREAT were removed at 0.9.2;
  --  they were only ever on the 0.9.1 test build.
  --
  -- `shelf`: "craft" = BALL CASE only; "mart" = the GREAT/ULTRA shelves
  -- every other ball here uses; "underground" = the Goldenrod Underground
  -- herb shop; "mahogany" = Mahogany Town's shop (both of its lists).
  -- [DEV] CHEAP BALLS sells every non-craft one on every shelf.
  ----------------------------------------------------------------------
  local ROUND2 = {
    -- A. Hisuian, crafted in the BALL CASE (recipes further down).
    { id = "FEATHER_BALL", name = "FEATHER BALL", price = 300, shelf = "craft",
      desc = "Good on fliers and\nfast POKeMON.",
      body = { 168, 200, 232 }, accent = { 120,  96,  72 } },
    { id = "WING_BALL", name = "WING BALL", price = 600, shelf = "craft",
      desc = "Better on fliers\nand fast POKeMON.",
      body = {  80, 104, 184 }, accent = { 248, 232, 160 } },
    { id = "JET_BALL", name = "JET BALL", price = 1000, shelf = "craft",
      desc = "Best on fliers and\nfast POKeMON.",
      body = { 240, 128,  32 }, accent = {  64,  64,  80 } },
    { id = "LEADEN_BALL", name = "LEADEN BALL", price = 300, shelf = "craft",
      desc = "Good if it hasn't\nmoved or sleeps.",
      body = { 120, 128, 140 }, accent = { 200, 176, 120 } },
    { id = "GIGATON_BALL", name = "GIGATON BALL", price = 800, shelf = "craft",
      desc = "Great if unmoved;\nbest if asleep.",
      body = {  80,  72,  64 }, accent = { 176, 120,  64 } },
    -- B/C. Movies and anime.
    { id = "SNEAK_BALL", name = "SNEAK BALL", price = 1000, shelf = "underground",
      desc = "A miss still takes\nits held item.",
      body = {  96,  64, 144 }, accent = { 248, 136,  64 } },
    { id = "FISHING_BALL", name = "FISHING BALL", price = 500, shelf = "mahogany",
      desc = "A plain ball with\na fish drawn on.",
      body = { 208,  48,  48 }, accent = { 248, 248, 248 } },
    { id = "BOOST_BALL", name = "BOOST BALL", price = 1000, shelf = "mart",
      desc = "Rocket-powered.\nA bit better odds.",
      body = { 248,  96,  48 }, accent = { 208, 216, 224 } },
    { id = "BOOMERANG_BALL", name = "BOOMRANGBALL", price = 1500, shelf = "mart",
      desc = "Comes back to you\nif it misses.",
      body = { 176, 200,  64 }, accent = {  96,  64,  40 } },
    { id = "BOMB_BOMB_BALL", name = "BOMBOMB BALL", price = 800, shelf = "mart",
      desc = "Bursts on a miss\nand hurts the foe.",
      body = { 232,  72,  40 }, accent = { 248, 224,  96 } },
    { id = "CHASE_BALL", name = "CHASE BALL", price = 1200, shelf = "mart",
      desc = "Good on runners.\nA miss pins them.",
      body = { 176,  48, 112 }, accent = { 120, 120, 128 } },
    -- DARK BALL (0.9.7): Rocket drop only -- shelf "rocket"
    -- matches no shop, so only [DEV] CHEAP BALLS sells it.  The catch comes
    -- out a Shadow Pokemon through Shadow Pokemon's markShadow (see the
    -- DARK BALL block below).  Colours from drafts-2026-11-24/balls.json.
    { id = "DARK_BALL", name = "DARK BALL", price = 1000, shelf = "rocket",
      desc = "Great odds, but\ncatches go SHADOW.",
      body = {  40,  24,  48 }, accent = { 168,  32,  64 } },
    -- SPORT BALL (0.9.28, REQUESTS 2138, developer via the Desk 2026-12-08:
    -- "a Bug-Catching Contest prize: 5 SPORT BALLS from the officer after
    -- each contest, win or lose, kept"; "x1.5 everywhere"; no shelf).
    -- shelf "contest" matches no shop; the prize is the bug_contest.scored
    -- block below.  Colours are the HGSS ball's orange and brown, TODO/CONFIRM
    -- on device.
    { id = "SPORT_BALL", name = "SPORT BALL", price = 300, shelf = "contest",
      desc = "A contest prize.\nA bit better odds.",
      body = { 232, 112,  40 }, accent = { 112,  72,  40 } },
    { id = "STONE_BALL", name = "STONE BALL", price = 1000, shelf = "mart",
      desc = "Good on ROCK types\nbut slow to start.",
      body = { 152, 144, 128 }, accent = { 216, 208, 192 } },
    -- D. Card game.
    { id = "MAGMA_BALL", name = "MAGMA BALL", price = 1000, shelf = "mart",
      desc = "Good on FIRE,\nGROUND and ROCK.",
      body = { 120,  40,  32 }, accent = { 232,  96,  32 } },
    { id = "AQUA_BALL", name = "AQUA BALL", price = 1000, shelf = "mart",
      desc = "Good on WATER and\nICE-type POKeMON.",
      body = {  24,  80, 160 }, accent = { 232, 240, 248 } },
    { id = "PLASMA_BALL", name = "PLASMA BALL", price = 1000, shelf = "mart",
      desc = "Good on ELECTRIC\nand STEEL types.",
      body = { 128, 192, 232 }, accent = {  32,  40,  72 } },
    -- Tactical loads share a shell colour. The plus is part of the Bag name.
    { id = "SLAG_BALL", name = "SLAG BALL", price = 0, shelf = "craft",
      tactical = "SLAG", desc = "Cracks the foe's\nDEF on breakout.",
      body = { 152, 144, 128 }, accent = { 216, 208, 192 } },
    { id = "SLAG_BALL_OC", name = "SLAG BALL+", price = 0, shelf = "craft",
      tactical = "SLAG", overclock = true, desc = "Cracks the foe's\nDEF on breakout.",
      body = { 152, 144, 128 }, accent = { 216, 208, 192 } },
    { id = "FLASH_BALL", name = "FLASH BALL", price = 0, shelf = "craft",
      tactical = "FLASH", desc = "Fast foes blink\nand lose accuracy.",
      body = { 232, 192, 64 }, accent = { 248, 248, 200 } },
    { id = "FLASH_BALL_OC", name = "FLASH BALL+", price = 0, shelf = "craft",
      tactical = "FLASH", overclock = true, desc = "Fast foes blink\nand lose accuracy.",
      body = { 232, 192, 64 }, accent = { 248, 248, 200 } },
    { id = "LULL_BALL", name = "LULL BALL", price = 0, shelf = "craft",
      tactical = "LULL", desc = "Mist builds after\neach breakout.",
      body = { 176, 136, 184 }, accent = { 232, 208, 224 } },
    { id = "LULL_BALL_OC", name = "LULL BALL+", price = 0, shelf = "craft",
      tactical = "LULL", overclock = true, desc = "Mist builds after\neach breakout.",
      body = { 176, 136, 184 }, accent = { 232, 208, 224 } },
    { id = "FROST_BALL", name = "FROST BALL", price = 0, shelf = "craft",
      tactical = "FROST", desc = "Chips the foe on\na failed catch.",
      body = { 112, 168, 216 }, accent = { 216, 240, 248 } },
    { id = "FROST_BALL_OC", name = "FROST BALL+", price = 0, shelf = "craft",
      tactical = "FROST", overclock = true, desc = "Chips the foe on\na failed catch.",
      body = { 112, 168, 216 }, accent = { 216, 240, 248 } },
    { id = "EMBER_BALL", name = "EMBER BALL", price = 0, shelf = "craft",
      tactical = "EMBER", desc = "Chips the foe on\na failed catch.",
      body = { 184, 80, 48 }, accent = { 248, 184, 80 } },
    { id = "EMBER_BALL_OC", name = "EMBER BALL+", price = 0, shelf = "craft",
      tactical = "EMBER", overclock = true, desc = "Chips the foe on\na failed catch.",
      body = { 184, 80, 48 }, accent = { 248, 184, 80 } },
    { id = "BOUNCE_BALL", name = "BOUNCE BALL", price = 0, shelf = "craft",
      tactical = "BOUNCE", desc = "May bounce back\nafter a breakout.",
      body = { 152, 192, 96 }, accent = { 224, 240, 192 } },
    { id = "BOUNCE_BALL_OC", name = "BOUNCE BALL+", price = 0, shelf = "craft",
      tactical = "BOUNCE", overclock = true, desc = "May bounce back\nafter a breakout.",
      body = { 152, 192, 96 }, accent = { 224, 240, 192 } },
    { id = "AURA_BALL", name = "AURA BALL", price = 0, shelf = "craft",
      tactical = "AURA", desc = "Better odds on\nwild POKeMON.",
      body = { 112, 104, 176 }, accent = { 200, 192, 232 } },
    { id = "AURA_BALL_OC", name = "AURA BALL+", price = 0, shelf = "craft",
      tactical = "AURA", overclock = true, desc = "Better odds on\nwild POKeMON.",
      body = { 112, 104, 176 }, accent = { 200, 192, 232 } },
  }
  -- 20%, down to 12% (2026-12-03).
  -- Rank zero includes no Journey.
  local MISFIRE_RISK = { base = 20, perRank = 2 }
  -- CASING SCRAP: a cracked shell, the bench's own ingredient. A wild Ball
  -- that breaks free may leave one; the chance rises with BALLMAKER rank
  -- (index = rank + 1). Owed scrap is paid from the quiet overworld.
  local SCRAP_ID = "CASING_SCRAP"
  -- OVERCLOCK CASING (0.9.26, REQUESTS 1836; developer via the Desk,
  -- overclock-casing-1836: "B: Counts as scrap, 400P"). Bought at Civic
  -- Zoning's Silph desk; one counts as one CASING SCRAP in any recipe.
  -- Recipes, "+" power, misfire odds and free scrap are unchanged. A craft
  -- spends free scrap first and bought casings only for the rest.
  local OC_CASING_ID = "OVERCLOCK_CASING"
-- 0.9.32 capsules (REQUESTS 1511). Counters live in mod.save.
local LURE_ID, CHIME_ID = "LURE_CAPSULE", "FILTER_CHIME"
local LURE_KEY, CHIME_KEY = "lureLeft", "chimeSteps"
local LURE_FULL, CHIME_FULL = 5, 250
-- Design text C1/C2 (line 231-234), with 250 per the Desk.
local CHIME_PAGES = { "The CHIME hums.\nCommon foes keep", "clear for 250\nquiet steps." }
  local SCRAP_OWED = "tacticalScrapOwed"
  local SCRAP_CHANCE = { 35, 43, 50, 58, 65 }
  -- Scrap drops only once the player can use it: they hold the BALL CASE and
  -- its scrap recipes are open (with Living with the Land on, after Kurt).
  -- Assigned below, beside lwlOn; read only at throw time.
  local scrapUsable
  local SLAG_DEF_MIN = 100 -- same answer: "base Defense 100+"
  local MISFIRE = {
    { weight = 35, effect = "confetti" },
    { weight = 25, effect = "smoke" },
    { weight = 20, effect = "static" },
    { weight = 20, effect = "brush" },
  }
  local ROUND2_BY_ID = {}
  for _, row in ipairs(ROUND2) do ROUND2_BY_ID[row.id] = row end
  if GEN2 then
    for _, row in ipairs(ROUND2) do BALL_IDS[#BALL_IDS + 1] = row.id end
  end
  -- Declared HERE, not down beside the Ball Case block that uses it most:
  -- the game.ready pocket stamp below runs earlier in the file, and a
  -- `local` declared after its use compiles that use as a GLOBAL -- nil at
  -- runtime, silently.  That is exactly what shipped in 0.4.11: the stamp
  -- read data.items[nil], found nothing, and the case sat in the ITEMS
  -- pocket.  Indexing a table with a nil KEY is legal in Lua, so there was
  -- no error to see -- which is the whole reason this trap keeps costing
  -- rounds.
  local CASE_ID = "BALL_CASE"

  -- Work that must wait for a quiet frame, drained by the single
  -- Game2.update wrap below.  Declared up here because TWO blocks feed
  -- it -- the Ball Case push and Kurt's coda -- and a `local` declared
  -- after its first use compiles that use as a nil global, silently
  -- (0.4.11 shipped exactly that bug).
  --
  -- One wrap, one queue: wrapping Game2.update twice would make load
  -- order decide which drain ran first.
  local pendingCoda = nil
  local pendingCrystal = {}
  -- 0.9.16: the early-case check's "last map" forgets on a load, so a
  -- CONTINUE counts as entering the map again (set in the Gen 2 block).
  local earlyCaseReset = function() end
  -- 0.9.9: both queues belong to the save they were made
  -- in.  A soft reset keeps the same game object and CONTINUE adopts
  -- another save (engine v0.4.8 Game2.lua:314-357), so a CRYSTAL BALL
  -- catch from the discarded run opened KEEP / RELEASE in the continued
  -- save.  Drop both whenever a save is loaded or a new one is made.
  local function dropPending()
    pendingCoda = nil
    for i = #pendingCrystal, 1, -1 do pendingCrystal[i] = nil end
    earlyCaseReset()
  end
  mod.events:on("save.loading", dropPending)
  mod.events:on("save.created", dropPending)
  mod.exports._pendingCrystalCount = function() return #pendingCrystal end  -- tests

  local OWNED = {}
  for _, id in ipairs(BALL_IDS) do OWNED[id] = true end
  mod.exports.owns = { kanto_balls = true, balls = OWNED }
  mod.exports.balls = BALL_IDS

  ----------------------------------------------------------------------
  -- BAG HEADROOM -- room for the balls we brought, and no more.
  --
  -- THE PROBLEM.  Gold's BALL pocket holds TWELVE distinct item ids
  -- (src/inventory/Bag.lua:15-20; a distinct id takes a slot whatever
  -- the quantity), and Gold's own in-bag balls already number eleven --
  -- POKE/GREAT/ULTRA/MASTER plus Kurt's seven.  Add ours and sixteen ids
  -- compete for twelve slots.  Gen 1 has no pockets at all: one flat bag
  -- of twenty, shared with every potion and TM, so eleven balls is a
  -- third of it.
  --
  -- WHAT THE CAP ACTUALLY DOES, checked rather than feared:
  -- Bag.capacity's only caller is Bag.add (:107) and the check fires
  -- only for an id NOT already held.  So a full pocket refuses a NEW
  -- ball, existing stacks still grow to 99, nothing is lost, and no UI
  -- reads capacity -- there is no "12/12" to break.  An over-cap pocket
  -- is a stable state, which is what makes this safe to change AND safe
  -- to change back: uninstall this mod holding sixteen ball ids and you
  -- simply cannot gain a seventeenth until you drop under the cap.
  --
  -- WHY +N RATHER THAN A BIG NUMBER.  We ask for exactly one slot per
  -- ball this mod registered.  A player without us is unaffected; the
  -- vanilla economy survives (choosing which of Kurt's seven to carry is
  -- a real Gold decision, and a blanket +18 would erase it); and it
  -- scales itself as the roster grows, which is the whole point.  Under
  -- [DEV] CHEAP BALLS the two dev balls are counted for free, because N
  -- is read off what was actually registered.
  --
  -- ONE WRAP SERVES BOTH GENERATIONS: src/inventory/Bag.lua is shared,
  -- and it is ADDITIVE rather than a replacement, so it can never shrink
  -- a bag another mod grew through the supported `constants.bagSize`
  -- route.  (That route exists and works on Gen 1 -- but it is a scalar
  -- registry write, so two mods setting it means last-writer-wins and we
  -- could silently shrink someone else's bag.  Adding to whatever the
  -- engine answers avoids that entirely.)
  --
  -- Which pocket gets the headroom differs: on Gold our balls live in
  -- BALL, on Gen 1 everything lives in the one ITEM bag.
  --
  -- TEMPORARY, in the same sense as the gen2Marts append: if the engine
  -- grows a per-pocket override (a `ballPocketSize` beside `bagSize`, or
  -- per-pocket keys under `constants`), this wrap should be deleted in
  -- favour of it.  Bag.capacity honours `bagSize` for the ITEM pocket
  -- only today (:43-45), which is why Gold has no supported route.
  ----------------------------------------------------------------------
  -- HEADROOM IS FOR BALLS THE PLAYER CAN ACTUALLY GET, not for every
  -- registered id.  Those are different sets, and 0.4.8 through 0.4.29
  -- used `#BALL_IDS` for both.
  --
  -- Nobody could confirm the Red bag on device -- Gen 1's bag
  -- is a scrolling list with no capacity shown -- and "nobody can see it"
  -- is the reason to check the arithmetic rather than to stop caring.
  -- On Gen 1 that was vanilla 20 + 15 = 35, a 75% larger bag, of which
  -- EIGHT slots stood for balls Red cannot obtain by any route: the six
  -- craft-tier balls (no BALL CASE outside Gold -- see the `if GEN2`
  -- around it) and the two dev balls. Kanto's bag limit is a real part of
  -- its economy and this quietly gutted it, having never shipped: public
  -- is 0.4.7 and the wrap arrived in 0.4.8.
  --
  -- Counting the obtainable set instead: 8 on Red (seven shelf balls plus
  -- PREMIER), 20 on Gen 2 with the canon set active, +6 under [DEV] CHEAP
  -- BALLS (+5 on Crystal, where its native story GS Ball is not ours).
  -- The Gold/Silver arithmetic is the old 11 + LUXURY +
  -- CHERISH + the seven canon balls = 20.  If the toggle or the
  -- custom_pokeballs defer removes those seven, Gen 2 asks for 13 instead.
  local ballSlots = 0
  do
    -- Craft-tier balls exist on Gen 1 so a traded one keeps its pocket
    -- (0.4.9), but nothing there can make one.
    local CRAFT_ONLY = {
      SNARE_BALL = true, CATALYST_BALL = true, DRIFT_BALL = true,
      KECLEON_BALL = true, CRADLE_BALL = true, ACE_BALL = true,
    }
    -- Not a recipe: registered on both generations so an imported one
    -- stays a ball, but its only acquisition is Kurt's Gold-only gift.
    local GOLD_GIFT_ONLY = { CHERISH_BALL = true }
    local DEV_ONLY = {
      GS_BALL = true, BEAST_BALL = true,
      CAGE_BALL = true, CRYSTAL_BALL = true,
      STRANGE_BALL = true, ORIGIN_BALL = true,
    }
    for _, id in ipairs(BALL_IDS) do
      local reachable = true
      if not GEN2 and CRAFT_ONLY[id] then reachable = false end
      if not GEN2 and GOLD_GIFT_ONLY[id] then reachable = false end
      if not CHEAP and DEV_ONLY[id] then reachable = false end
      if reachable then ballSlots = ballSlots + 1 end
    end
  end

  do
    local Bag_ = Bag
    Bag_._kbOriginals = Bag_._kbOriginals or { capacity = Bag_.capacity }
    local vanillaCapacity = Bag_._kbOriginals.capacity

    if mod.options:get("vanilla_bag_limits") == true then
      -- Restore rather than skip: module tables live for the whole
      -- process, so a reload with the option newly ON would otherwise
      -- leave the OLD wrapper installed and look like it did nothing.
      Bag_.capacity = vanillaCapacity
    else
      Bag_.capacity = function(data, pocket)
        local base = vanillaCapacity(data, pocket)
        if type(base) ~= "number" then return base end
        local ours
        if GEN2 then
          ours = pocket == "BALL"
        else
          -- Gen 1 passes nil or "ITEM" for its single bag
          ours = pocket == nil or pocket == "ITEM"
        end
        if not ours then return base end
        return base + ballSlots
      end
    end
  end

  -- 0.9.5 (no limit, Too Many Balls
  -- owns it): the item PC holds everything on Gold, Silver and Crystal,
  -- off with VANILLA BAG LIMITS like the PACK headroom above.  Red keeps
  -- its 50 -- see lib/pc_nolimit.lua for why.
  if GEN2 then
    local PcNoLimit = assert(load(assert(mod:read("lib/pc_nolimit.lua")),
      "@kanto_balls/lib/pc_nolimit"))()
    PcNoLimit.install(mod.options:get("vanilla_bag_limits") ~= true)
  end
  mod.exports.owns.pcItemCapacity = GEN2

  -- Other ball mods claim their own headroom here instead of installing
  -- a SECOND wrap on Bag.capacity -- same reason as registerBallPalette:
  -- two wrappers on one function means load order decides the answer,
  -- silently.  Read live, so a call at game.ready takes effect at once.
  mod.exports.requestBallSlots = function(n)
    if type(n) ~= "number" or n < 1 then return false end
    ballSlots = ballSlots + math.floor(n)
    return true
  end
  mod.exports.owns.ballPocketCapacity = true
  -- On Gold this mod also owns the ball -> palette wrap for EVERY ball,
  -- not just its own: exactly one mod may wrap BattleState:ballPalette
  -- or load order silently decides the colour.  Other ball mods call
  -- exports.registerBallPalette (defined near the colour block below)
  -- instead of installing their own.  Absent on Gen 1, where
  -- pokeball_colors owns colour.
  if GEN2 then mod.exports.owns.ballPalettesGen2 = true end

  ----------------------------------------------------------------------
  -- ITEM DESCRIPTIONS.
  --
  -- Gold shows these in three places -- the mart's buy list
  -- (src/ui/gen2/MartMenu.lua:873), the PACK
  -- (src/ui/gen2/PackMenu.lua:746) and the item PC
  -- (src/ui/gen2/ItemPcMenu.lua:531) -- and all three read a plain
  -- `description` field off the merged item record.  Ours had none, so
  -- a shelf full of our balls showed an empty box, which reads as
  -- broken rather than as terse.
  --
  -- `description` is NOT in the items schema (id, name, index, price,
  -- machine, effect, ball, tossable, needsTarget).  It rides as an
  -- extensible field: Schemas.check only rejects an unknown TOP-LEVEL
  -- key when it is a near-miss typo of a known one, and "description"
  -- is close to nothing in that list.
  --
  -- SHAPE: the drawer splits on `<NEXT>` or `\n` and prints two rows at
  -- column 1 of a 20-wide box, so it is TWO LINES of at most ~18
  -- characters.  A longer line is simply cut off, silently.
  --
  -- Gen 1 has no item-description UI at all (nothing under src/ui
  -- outside gen2/ reads the field), so these are a Gold nicety and
  -- harmless there.
  ----------------------------------------------------------------------
  local BALL_DESC = {
    PREMIER_BALL = "A gift ball.\nPlain catch odds.",
    NEST_BALL    = "Good on young,\nlow-level POKeMON.",
    HEAL_BALL    = "The catch arrives\nfully healed.",
    MIRROR_BALL  = "Best when it meets\nyour own species.",
    SILPH_BALL   = "A prototype ball.\nIt often breaks.",
    MOON_BALL    = "Good on those that\ntake a MOON STONE.",
    FAST_BALL    = "Good on very fast\nPOKeMON.",
    GS_BALL      = "A curious ball.\nIt marks a catch.",
    BEAST_BALL   = "Made for legends.\nPoor on all else.",
    SNARE_BALL   = "Holds a sleeping\nor frozen POKeMON.",
    CATALYST_BALL = "Good on those that\nevolve by stone.",
    DRIFT_BALL   = "Good on light and\nairy POKeMON.",
    -- The old description's first line was 19 columns, one over, and it
    -- promised only the trick. Now it leads
    -- with the odds, because that is what a player choosing a ball off
    -- this list needs to know first.
    KECLEON_BALL = "A good ball that\nmimics its target.",
    CRADLE_BALL  = "The catch begins\nagain at level 1.",
    ACE_BALL     = "Best on a target\nstill at full HP.",
    LUXURY_BALL  = "A finer catch with\na happier start.",
    CHERISH_BALL = "A rare keepsake.\nPlain catch odds.",
    QUICK_BALL   = "Best at the start\nof a wild battle.",
    TIMER_BALL   = "Grows stronger as\nthe battle drags.",
    NET_BALL     = "Good on WATER and\nBUG-type POKeMON.",
    DUSK_BALL    = "Good at night or\ninside dark caves.",
    REPEAT_BALL  = "Good on a species\nyou caught before.",
    DREAM_BALL   = "Best on a sleeping\nPOKeMON.",
    DIVE_BALL    = "Good while fishing\nor while surfing.",
    CAGE_BALL    = "Each failed throw\ncloses its cage.",
    -- GEN 2 ONLY promises the review.  On Gen 1 the screen that draws
    -- it cannot be loaded at all (see the Chrome require above), so the
    -- ball is a plain-odds ball there and the text says so rather than
    -- offering a keep-or-release step that never comes.  Both strings
    -- are inside the two-line, 18-column budget the drawer allows.
    CRYSTAL_BALL = GEN2 and "Inspect the catch.\nKeep it or let go."
                         or "Plain catch odds.\nIts lens is dark.",
    STRANGE_BALL = "Its catch strength\nvaries each throw.",
    ORIGIN_BALL  = "Made for a single\nfateful encounter.",
  }
  for _, row in ipairs(ROUND2) do BALL_DESC[row.id] = row.desc end

  ----------------------------------------------------------------------
  -- shared helper: every registration a ball needs, per generation.
  --
  -- Gen 1: the classic three (balls record, items record, bag toss
  -- targeting).  Gen 2: ONLY the items record -- the balls registry
  -- routes to data.gen2Balls but nothing at the Gold throw site reads
  -- a mod's record there (see the header), so registering one would
  -- just be dead weight; the behavior lives in the catch.rate wrap.
  ----------------------------------------------------------------------
  -- Full-names rule (exchange/decisions/2026-12-07-full-names-everywhere.md):
  -- a name squeezed into the PACK's 12 columns keeps its full name on the
  -- record, which TMC Extras reads for its wider PACK, and a row in
  -- exchange/item_full_names.json. Items schema top-level records keep
  -- unknown fields (engine src/mods/Schemas.lua:210-218), on Red and Crystal.
  local FULL_NAMES = { BOOMERANG_BALL = "BOOMERANG BALL", BOMB_BOMB_BALL = "BOMB-BOMB BALL",
    CATALYST_BALL = "CATALYST BALL" }

  local function registerBall(id, name, price, ballRecord)
    -- [DEV] CHEAP BALLS: every ball this mod sells costs 1, so a shelf
    -- can be cleared for testing without grinding money first.
    if CHEAP then price = 1 end
    -- items schema accepts ONLY: id, name, index, price, machine,
    -- effect, ball, tossable, needsTarget (strict validation)
    --
    -- `ball` is a REFERENCE into the balls registry (f.id("balls")), so
    -- it is Gen 1 only: on Gold nothing reads a mod's ball record at the
    -- throw site, we register none, and carrying the field anyway made
    -- the loader report "items.NEST BALL.ball: unresolved reference to
    -- balls" for every ball on the [ERRS] screen -- seven lines of noise
    -- that would bury a real error (reported from device, 0.4.2).
    -- Nothing on Gold needs it: the bag and the battle both route on
    -- `pocket`, which the game.ready block below stamps.
    local record = { id = id, name = name, price = price, tossable = true,
                     description = BALL_DESC[id], fullName = FULL_NAMES[id] }
    if not GEN2 then record.ball = id end
    mod.content.items:register(id, record)
    if GEN2 then return end
    -- poke-ball-tier stock numbers; attempt (if any) supersedes them
    ballRecord.randMax = ballRecord.randMax or 255
    ballRecord.hpFactor = ballRecord.hpFactor or 12
    ballRecord.wobbleFactor = ballRecord.wobbleFactor or 255
    ballRecord.tossAnim = ballRecord.tossAnim or "TOSS_ANIM"
    mod.content.balls:register(id, ballRecord)
    ItemEffects.BALLS[id] = true
  end

  -- every attempt() below multiplies the same way: the stock formula
  -- reads `rateOverride or targetDef.catchRate` (Catching.lua:44), so a
  -- multiplier is "rewrite ctx.rateOverride, then delegate".  Never
  -- reimplement the roll.
  local function boost(ctx, mult)
    local rate = ctx.rateOverride or ctx.targetDef.catchRate or 45
    ctx.rateOverride = math.min(255, rate * mult)
  end

  ----------------------------------------------------------------------
  -- PURCHASE DETECTION -- was the separate `shop_events` mod until 0.6.0.
  --
  -- WHY IT MOVED IN.  shop_events existed so OTHER ball authors could
  -- react to a mart purchase; nobody ever did, and this mod was its only
  -- consumer.  Meanwhile shipping two mods from one repo broke the
  -- in-launcher updater outright: the engine caches release lists per
  -- REPO and stores an asset already resolved for ONE mod id
  -- (ModUpdate.lua:352 vs :397), so updating Too Many Balls downloaded
  -- shop_events' zip and was refused -- "zip is for shop_events, expected
  -- kanto_balls".  Two mods, one release, one cache slot.  ONE MOD MEANS
  -- ONE ZIP on the release and there is nothing left to pick wrongly,
  -- whatever the engine caches.  That is the actual fix; the earlier
  -- attempt at distinct `github` fields was a workaround and did not hold.
  --
  -- THE EVENT CONTRACT SURVIVES.  This still emits `shop.purchased` with
  -- the same payload on the same bus, so the listener further down is
  -- unchanged and any future author can still listen for it.  Only the
  -- delivery vehicle changed.
  --
  -- 0.8.11 dropped the 0.6.0 deferral to a still-installed standalone
  -- shop_events: that mod was retired at 0.6.0.
  ----------------------------------------------------------------------
  do
    do
      -- Both till sounds.  "Purchase" is Gen 1's (ShopMenu.lua:75),
      -- "Sfx_Transaction" is Gold's (MartMenu.lua:670).  Sound.GEN2_ALIASES
      -- maps one onto the other for CALLERS, but a wrap sees the literal
      -- name each call site passed, so both spellings must be here.
      local PURCHASE_SOUNDS = { Purchase = true, Sfx_Transaction = true }
      local Sound = require("src.core.Sound")

      local shop = { pending = nil, game = nil, emitting = false,
                     snapshot = nil }

      local function inventoryOf()
        local g = shop.game
        return g and g.save and g.save.inventory or nil
      end

      local function snapshot()
        local inv = inventoryOf()
        if not inv then return nil end
        local copy = {}
        for id, n in pairs(inv) do copy[id] = n end
        return copy
      end

      -- what went UP since the snapshot is what was just bought
      local function diffGained(before)
        local inv = inventoryOf()
        if not inv then return nil end
        local gained = {}
        for id, n in pairs(inv) do
          local was = (before and before[id]) or 0
          if type(n) == "number" and n > was then
            gained[#gained + 1] = { id = id, qty = n - was }
          end
        end
        return gained
      end

      -- Stash-originals under OUR OWN key.  shop_events used
      -- `_seOriginals`; a separate key means that even if both somehow
      -- load, neither rebuilds from the other's stash and unwraps it.
      Bag._kbShopOriginals = Bag._kbShopOriginals or { add = Bag.add }
      local vanillaAdd = Bag._kbShopOriginals.add
      Bag.add = function(save, id, qty, data)
        local ok = vanillaAdd(save, id, qty, data)
        if ok and not shop.emitting and not suppressPurchaseTracking then
          shop.pending = { id = id, qty = qty or 1, save = save, data = data }
        end
        return ok
      end

      local function emitPurchase(id, qty, save, data)
        shop.emitting = true
        local ok, err = pcall(Runtime.emit, "shop.purchased",
          { id = id, qty = qty, game = shop.game,
            save = save or (shop.game and shop.game.save),
            data = data or (shop.game and shop.game.data) })
        shop.emitting = false
        if not ok then
          mod.log:warn("shop.purchased listener error: %s", tostring(err))
        end
      end

      Sound._kbShopOriginals = Sound._kbShopOriginals or { play = Sound.play }
      local vanillaPlay = Sound._kbShopOriginals.play
      Sound.play = function(data, name)
        if PURCHASE_SOUNDS[name] then
          local before = shop.snapshot
          local p = shop.pending
          shop.pending = nil
          if p then
            emitPurchase(p.id, p.qty, p.save, p.data)
          else
            local gained = diffGained(before)
            if gained and #gained > 0 then
              for _, g in ipairs(gained) do
                emitPurchase(g.id, g.qty, nil, nil)
              end
            end
            -- Nothing gained on Gold is a SELL, which rings the same till
            -- and is not a fault.  Silent either way: that screen is for
            -- real errors.
          end
          shop.snapshot = snapshot()
        elseif not shop.emitting then
          -- Every other sound refreshes the baseline AND clears the fast
          -- path: a real mart buy is followed by the till in the SAME
          -- callback with no sound between, so a `pending` surviving to
          -- another sound was a script gift or a pickup.  Letting it
          -- linger would report that gift as a purchase the next time the
          -- player sold something on Gold.
          shop.pending = nil
          shop.snapshot = snapshot()
        end
        return vanillaPlay(data, name)
      end

      mod.events:on("game.ready", function(p)
        shop.game = p.game
        shop.snapshot = snapshot()
      end)
    end
  end

  ----------------------------------------------------------------------
  -- PREMIER BALL -- the minimum viable ball.
  -- No attempt() at all: with only the stock numbers above it catches
  -- exactly like a Poke Ball.  All of its interest is in HOW you get
  -- one: never sold; buy 10+ balls IN ONE PURCHASE at any mart and the
  -- clerk throws in floor(qty/10) Premier Balls free (buy 20, get 2),
  -- announced in the clerk's own text box.
  --
  -- The announcement trick (GEN 1 ONLY): the shop footer is a bare
  -- table read -- game.data.text["_PokemartBoughtItemText"]
  -- (ShopMenu.lua:21) -- executed immediately AFTER the Purchase sound
  -- in the same callback.  Our shop.purchased listener runs DURING that
  -- sound (shop_events emits from its Sound.play wrap), i.e. just
  -- before the read.  So: swap the stored string for the award line,
  -- and restore it at the top of the next purchase.  Non-destructive;
  -- the original is stashed once per loaded game.
  --
  -- Gold announces it too, since 0.4.4 -- by a different route, because
  -- Gold's mart text is the ROM walker's rather than a data.text slot
  -- we can swap.  See the MartMenu wrap below the listener.
  ----------------------------------------------------------------------
  registerBall("PREMIER_BALL", "PREMIER BALL", 200, {})

  local boughtText = { original = nil, swapped = false }
  -- How many Premier Balls the listener below just awarded, read by the
  -- Gold clerk-line wrap further down.  Declared HERE, before the
  -- listener that assigns it: a `local` declared after its first use
  -- compiles that use as a GLOBAL, which is nil at runtime and silent.
  local premierAward = 0
  local premierToPc = false -- 0.8.15: the bonus went to the PC

  local function restoreBoughtText(game)
    if boughtText.swapped and game and game.data and game.data.text then
      game.data.text["_PokemartBoughtItemText"] = boughtText.original
      boughtText.swapped = false
    end
  end

  mod.events:on("game.ready", function(p)
    boughtText.original = nil
    boughtText.swapped = false
  end)

  mod.events:on("shop.purchased", function(p)
    local game = p.game
    -- always restore first, so a non-award purchase shows vanilla text
    if not GEN2 then restoreBoughtText(game) end

    -- balls only.  ItemEffects.BALLS is the Gen 1 set.
    --
    -- On Gold the test is the item's POCKET, not its `ball` field.  0.4.0
    -- used `def.ball ~= nil` and that only ever matched OUR balls: `ball`
    -- is a Gen 1 schema field this mod sets on its own items, while
    -- Gold's own records come from the ROM extractor, which writes
    -- `pocket` (RomExtractorGen2.lua:3694) and no `ball` at all.  So
    -- buying ten POKE BALLs awarded nothing while buying ten of ours
    -- worked -- reported from device, 0.4.2.  `pocket` is the field Gold
    -- itself routes on (Bag.pocketOf, and useItem's pocket == "BALL"),
    -- so it is the right question on that generation.
    local isBall
    if GEN2 then
      local data = p.data or (game and game.data)
      local def = data and data.items and data.items[p.id]
      isBall = def ~= nil and (def.pocket == "BALL" or def.ball ~= nil)
    else
      isBall = ItemEffects.BALLS[p.id]
    end
    if not isBall then return end
    if p.id == "PREMIER_BALL" then return end             -- never self-count
    local award = math.floor((p.qty or 1) / 10)           -- 10+ in ONE buy
    if award < 1 then return end

    local save = p.save or (game and game.save)
    local data = p.data or (game and game.data)
    if not (save and data) then return end
    -- 0.8.15: a full BALL pocket sends the bonus to the
    -- PC with one line, instead of skipping it.
    local where = Overflow.give(mod, "PREMIER_BALL", award)
    if not where then
      Runtime.reportError("kanto_balls",
        "PREMIER BALL bonus: PACK and PC both full, not paid")
      return
    end
    premierAward = award
    premierToPc = where == "pc"

    -- clerk line, GB text box: max 2 rows, max 18 chars per row
    if not GEN2 and game and game.data and game.data.text then
      if boughtText.original == nil then
        boughtText.original = game.data.text["_PokemartBoughtItemText"]
      end
      local line
      if award == 1 then
        line = "I'll throw in a\nPREMIER BALL, too!"
      else
        line = ("I'll throw in %d\nPREMIER BALLS too!"):format(award)
      end
      -- \f is a new page (TextBox markers), so the PC line is its own box.
      if premierToPc then line = line .. "\f" .. Overflow.LINE end
      -- 0.9.34 (REQUESTS 1220, review :848): the till sound -- and so this
      -- listener -- runs in the receipt box's preSound, AFTER TextBox.new
      -- has already paged the receipt text (ShopMenu.lua:134-142;
      -- TextBox.lua:179 pages, :488-491 preSound).  Swapping the shared
      -- text therefore showed the bonus one purchase LATE.  Re-page the
      -- live receipt instead, so THIS purchase says it and the next one
      -- reads the game's own text untouched.
      local top = game.stack and game.stack.top and game.stack:top()
      local repaged = false
      if top and top.preSound and type(top.pages) == "table" then
        local okTB, TextBox = pcall(require, "src.render.TextBox")
        if okTB and TextBox.paginate and TextBox.substitute then
          local okP, pages = pcall(TextBox.paginate,
            TextBox.substitute(game, line), top.maxCols, false)
          if okP and type(pages) == "table" and #pages > 0 then
            top.pages = pages
            repaged = true
          end
        end
      end
      if not repaged then
        game.data.text["_PokemartBoughtItemText"] = line
        boughtText.swapped = true
      end
    end
    mod.log:info("awarded %d free PREMIER BALL(s)", award)
  end)

  ----------------------------------------------------------------------
  -- The clerk's line on GOLD.
  --
  -- 0.4.0-0.4.3 paid the bonus silently here and this comment claimed
  -- Gold had no seam for the announcement.  That was wrong: Gold's mart
  -- ends a successful purchase with `self:say(self.text.thanks)`
  -- (src/ui/gen2/MartMenu.lua:704), and `say` takes a LIST OF PAGES it
  -- then holds on self.message, advancing a page per button press
  -- (:469-482).  So the clerk can be given a second page.
  --
  -- The order inside completePurchase is what makes this safe:
  -- playTransaction (:701) rings the till, shop_events emits
  -- shop.purchased from its Sound.play wrap, our listener above awards
  -- and sets premierAward -- and only THEN does say() run (:704).  So by
  -- the time we look, the message exists and the award is known.
  --
  -- A page is a list of up to two lines (`page(...)` at :150) and the
  -- box is 20 tiles wide from column 1, so the same 18-character budget
  -- as the Gen 1 line.
  --
  -- COPY the page list, never append in place: extractedText falls
  -- through to the module-level TEXTS table when the cache has no
  -- extracted string (:316), so mutating it would add our line to every
  -- mart's thanks text for the rest of the process.
  ----------------------------------------------------------------------
  if GEN2 then
    local MartMenu = require("src.ui.gen2.MartMenu")
    MartMenu._kbOriginals = MartMenu._kbOriginals
      or { completePurchase = MartMenu.completePurchase }
    local vanillaComplete = MartMenu._kbOriginals.completePurchase

    MartMenu.completePurchase = function(self, total)
      premierAward = 0
      premierToPc = false
      vanillaComplete(self, total)
      -- vanilla returns early on "not enough money" and "pack full"
      -- without ever ringing the till, so premierAward stays 0 there.
      if premierAward < 1 then return end
      local message = self.message
      if not (message and message.pages) then return end
      local line
      if premierAward == 1 then
        line = { "I'll throw in a", "PREMIER BALL, too!" }
      else
        line = { ("I'll throw in %d"):format(premierAward),
                 "PREMIER BALLS too!" }
      end
      local pages = {}
      for _, p in ipairs(message.pages) do pages[#pages + 1] = p end
      pages[#pages + 1] = line
      if premierToPc then
        local a, b = Overflow.LINE:match("^(.-)\n(.*)$")
        pages[#pages + 1] = { a, b }
      end
      message.pages = pages
      premierAward = 0
      premierToPc = false
    end
  end

  ----------------------------------------------------------------------
  -- NEST BALL -- reading battle state in attempt().
  -- attempt(ctx) supersedes the whole catch roll
  -- (src/battle/Catching.lua:94).  ctx carries: ballDef, targetMon,
  -- targetDef, rng, rateOverride, battle, vanillaAttempt().
  -- (Gen 1 path; the Gen 2 half of this ball is in the catch.rate wrap.)
  ----------------------------------------------------------------------
  registerBall("NEST_BALL", "NEST BALL", 1000, {
    attempt = function(ctx)
      local lv = ctx.targetMon.level or 100
      local mult = (lv <= 15 and 4) or (lv <= 25 and 3)
                or (lv <= 35 and 2) or 1
      if mult > 1 then boost(ctx, mult) end
      return ctx.vanillaAttempt()
    end,
  })

  ----------------------------------------------------------------------
  -- MOON BALL -- querying engine species data in attempt().  GEN 1
  -- ONLY: Gold has a native MOON_BALL (see the id note above).
  -- ctx.targetDef is the species record; its evolutions[] rows are
  -- { method = "LEVEL"|"ITEM"|"TRADE", item = ..., species = ... }
  -- (src/pokemon/Evolution.lua).  Reading the real data means this
  -- stays correct even if another mod edits who evolves by Moon Stone.
  ----------------------------------------------------------------------
  if not GEN2 then
    local function evolvesByMoonStone(def)
      for _, evo in ipairs((def and def.evolutions) or {}) do
        if evo.method == "ITEM" and evo.item == "MOON_STONE" then
          return true
        end
      end
      return false
    end

    registerBall("MOON_BALL", "MOON BALL", 1200, {
      attempt = function(ctx)
        if evolvesByMoonStone(ctx.targetDef) then boost(ctx, 4) end
        return ctx.vanillaAttempt()
      end,
    })
  end

  ----------------------------------------------------------------------
  -- HEAL BALL -- no attempt() at all; a different hook entirely.
  -- storeCaughtMon emits pokemon.caught with { battle, mon, species,
  -- isNew, ball, destination, game } (src/battle/BattleState.lua:4470),
  -- and Gold's catch tail emits the SAME name and payload
  -- (src/ui/gen2/BattleState.lua:2291), so one subscription covers both.
  -- mon is the live table, so healing it heals the caught Pokemon
  -- wherever it landed.
  --
  -- The heal itself is per-shape: Gen 1's Pokemon.heal is the engine's
  -- own full restore (HP, status, PP incl. PP Ups -- Pokemon.lua:90),
  -- but it reads the Gen 1 Data singleton for PP, which a Gold boot
  -- never fills.  A Gen 2 battle mon carries maxHp and per-move maxPp
  -- directly (src/battle/gen2/Mon.lua:234,415), so on Gold we restore
  -- from those fields instead.
  ----------------------------------------------------------------------
  registerBall("HEAL_BALL", "HEAL BALL", 300, {})

  local function healCaught(mon)
    if not GEN2 then return Pokemon.heal(mon) end
    local max = (mon.stats and mon.stats.hp) or mon.maxHp
    if max then
      mon.hp = max
      if mon.maxHp then mon.maxHp = max end
    end
    mon.status = nil
    for _, mv in ipairs(mon.moves or {}) do
      if mv.maxPp then mv.pp = mv.maxPp end
    end
  end

  mod.events:on("pokemon.caught", function(p)
    if p.ball == "HEAL_BALL" and p.mon then
      healCaught(p.mon)
      mod.log:info("HEAL BALL: %s caught fully healed", tostring(p.species))
    end
  end)

  ----------------------------------------------------------------------
  -- LUXURY + CHERISH BALLS -- shared ids, deliberately plain odds.
  -- LUXURY is sold in both generations.  Gold's engine stores friendship
  -- as mon.happiness (src/battle/gen2/Mon.lua:364; Happiness.lua:166), so
  -- a Gold catch starts at 120.  Canon's doubled future gains have no
  -- stable catch-ball seam in engine 0.2.4; this is an approximation.
  -- TODO/CONFIRM the 120 starting value and palette on a real Gold catch.
  -- CHERISH is registered on both generations so an imported one remains
  -- throwable, but Kurt's Gold-only handover below is its sole source.
  ----------------------------------------------------------------------
  registerBall("LUXURY_BALL", "LUXURY BALL", 3000, {})
  registerBall("CHERISH_BALL", "CHERISH BALL", 0, {})

  if GEN2 then
    mod.events:on("pokemon.caught", function(p)
      if p.ball == "LUXURY_BALL" and p.mon then
        p.mon.happiness = 120
      end
    end)
  end

  -- Later-generation canon balls.  These records exist only on Gold and
  -- only while CANON_BALLS owns the ids; the single catch.rate wrap below
  -- supplies their behavior.  Their mart descriptions are BALL_DESC rows
  -- above (two lines, eighteen columns or fewer).
  if CANON_BALLS then
    registerBall("QUICK_BALL",  "QUICK BALL",  1000, {})
    registerBall("TIMER_BALL",  "TIMER BALL",  1000, {})
    registerBall("NET_BALL",    "NET BALL",    1000, {})
    registerBall("DUSK_BALL",   "DUSK BALL",   1000, {})
    registerBall("REPEAT_BALL", "REPEAT BALL", 1000, {})
    registerBall("DREAM_BALL",  "DREAM BALL",  1000, {})
    registerBall("DIVE_BALL",   "DIVE BALL",   1000, {})
  end

  ----------------------------------------------------------------------
  -- THE MARK -- which ball caught this Pokemon, recorded on the Pokemon.
  --
  -- The engine does NOT do this.  `caughtBall` appears nowhere in engine
  -- 0.1.75: storeCaughtMon puts the ball in the pokemon.caught payload
  -- (BattleState.lua:4500) and then drops it, so nothing anywhere
  -- remembers what you threw.  Without this listener the GS BALL is
  -- pointless -- its whole reward is the mark.
  --
  -- Writing an extra field onto the mon table is how snag_quest already
  -- persists mon.snagged / mon.snagFrom, and kanto_ribbons already reads
  -- those, so the mechanism is proven on this engine rather than assumed.
  --
  -- BUT WE ARE NOT THE OWNER.  pokeball_colors declares
  -- `exports.owns.caughtBallField = "mon.caughtBall"` and writes it from
  -- its own pokemon.caught listener -- it needs the field for the heal
  -- machine's per-ball colours.  Its ownership note says other mods may
  -- read it freely and must NOT write it.  0.3.1-0.3.4 here wrote it
  -- unconditionally, duplicating that write: harmless in practice, since
  -- both sides guard on nil and store the same value from the same
  -- payload, but a contract breach and a divergence waiting to happen.
  --
  -- So this is a FALLBACK only, for the setup pokeball_colors cannot
  -- cover: Kanto Balls installed without it.  Otherwise the GS BALL's
  -- mark -- and the kanto_ribbons ribbon that reads it -- would silently
  -- depend on an optional cosmetic mod being installed.
  --
  -- The test is "does pokeball_colors CLAIM the field", not "is it
  -- installed": versions before 0.1.12 have no writer, and a bare
  -- presence check would leave the mark missing on those setups.
  --
  -- Checked at catch time, not load time: mod.find cannot see a mod that
  -- has not loaded yet, and load order between two independent mods is
  -- not guaranteed either way.
  --
  -- THE SAME ARRANGEMENT HOLDS ON GOLD, and it matters more there than
  -- 0.4.0-0.4.6 assumed.  Those versions claimed pokeball_colors was a
  -- Gen 1 mod that a Gold boot skips, so this fallback was "the only
  -- writer" -- wrong: Pokeball Colors runs on Gold too (0.1.22), where
  -- it colours the POKEMON CENTER HEAL MACHINE, and reading
  -- mon.caughtBall is exactly how it knows which ball to draw per party
  -- slot.  So on Gold the field is load-bearing for a mod that is
  -- present, not a fallback for one that is absent.
  --
  -- No code change was needed, which is the point of asking "does
  -- anything CLAIM the field" rather than "is that mod installed": the
  -- claim answers correctly on both generations, we stand aside when
  -- Colors is there and write it ourselves when it is not.
  --
  -- Recorded for EVERY ball, not just GS: it is one field either way, and
  -- a ribbon for "caught in a MOON BALL" then costs no new plumbing.
  -- Never overwritten -- a Pokemon is caught once, and a later trade or
  -- evolution must not relabel it.
  ----------------------------------------------------------------------
  local function markIsOwnedElsewhere()
    local pbc = mod.find("pokeball_colors")
    local owns = pbc and pbc.exports and pbc.exports.owns
    return owns ~= nil and owns.caughtBallField ~= nil
  end

  mod.events:on("pokemon.caught", function(p)
    if markIsOwnedElsewhere() then return end
    if p.mon and p.ball and p.mon.caughtBall == nil then
      p.mon.caughtBall = p.ball
    end
  end)

  ----------------------------------------------------------------------
  -- FAST BALL -- reading the target's BASE stats, not its live ones.
  -- GEN 1 ONLY: Gold has a native FAST_BALL, and the Gen 2 catch.rate
  -- opts carry no base stats anyway (probe-confirmed: FASTspd NONE).
  -- targetDef.baseStats is { hp, attack, defense, speed, special }, all
  -- 1-255 (src/mods/Schemas.lua:420).  Base speed >= 100 is exactly the
  -- "hard to keep up with" set in Gen 1 -- the birds, Electrode,
  -- Dugtrio, Alakazam, Persian, Tauros, Aerodactyl, Jolteon, Mew(two)
  -- and friends.  Reading the merged registry rather than a hardcoded
  -- species list means a mod that retunes base stats retunes this too.
  ----------------------------------------------------------------------
  local FAST_THRESHOLD = 100

  if not GEN2 then
    registerBall("FAST_BALL", "FAST BALL", 1000, {
      tossAnim = "GREATTOSS_ANIM",
      attempt = function(ctx)
        local base = ctx.targetDef and ctx.targetDef.baseStats
        if base and (base.speed or 0) >= FAST_THRESHOLD then
          boost(ctx, 4)
        end
        return ctx.vanillaAttempt()
      end,
    })
  end

  ----------------------------------------------------------------------
  -- MIRROR BALL -- reading YOUR side of the battle instead of theirs.
  -- ctx.battle is the running BattleState; battle.player is the battler
  -- table built by makeBattler (BattleState.lua:437), so
  -- battle.player.mon.species is whatever you have out right now.  4x
  -- when the wild Pokemon is the same species as your active one.
  --
  -- (Gen 1 has no genders, so this is as close as Kanto gets to a Love
  -- Ball.  It also means the ball rewards leading with the thing you
  -- are hunting -- send out your own Pidgey to catch a better Pidgey.)
  ----------------------------------------------------------------------
  registerBall("MIRROR_BALL", "MIRROR BALL", 1200, {
    attempt = function(ctx)
      local battle = ctx.battle
      local mine = battle and battle.player and battle.player.mon
                   and battle.player.mon.species
      local theirs = ctx.targetMon and ctx.targetMon.species
      if mine and theirs and mine == theirs then boost(ctx, 4) end
      return ctx.vanillaAttempt()
    end,
  })

  ----------------------------------------------------------------------
  -- SNARE BALL -- the first crafted ball, and a FINISHER.
  --
  -- Guaranteed on a sleeping or frozen target; an outright dud on
  -- anything else.  The dud is the design, not a rough edge: it is the
  -- reward for setting the status up, and softening it to 1x would make
  -- it a worse Poke Ball with extra steps.
  --
  -- STATUS IS SPELLED DIFFERENTLY ON EACH GENERATION, and this is
  -- exactly the assumption the craft brief warned not to make.  Read
  -- from source rather than assumed:
  --   Gen 1  src/battle/Status.lua ids are UPPERCASE codes -- SLP, FRZ,
  --          PSN, BRN, PAR.
  --   Gold   src/battle/gen2/Catching.lua's STATUS_BONUS keys are
  --          lowercase words -- sleep, freeze, burn, poison, toxic,
  --          paralyze.
  -- One normaliser covers both, and accepts either spelling on either
  -- generation so a mod-set status cannot silently miss.
  ----------------------------------------------------------------------
  local function isHeldStill(status)
    if type(status) ~= "string" then return false end
    local s = status:lower()
    return s == "slp" or s == "frz" or s == "sleep" or s == "freeze"
  end

  registerBall("SNARE_BALL", "SNARE BALL", 1200, {
    tossAnim = "ULTRATOSS_ANIM",
    attempt = function(ctx)
      local mon = ctx.targetMon
      if isHeldStill(mon and mon.status) then
        return true, 3            -- held still: it cannot get away
      end
      return false, 0             -- awake and moving: the snare closes on nothing
    end,
  })

  ----------------------------------------------------------------------
  -- CRADLE BALL -- a guaranteed catch that starts over at level 1.
  --
  -- Written to a specification
  -- and reviewed here.
  --
  -- Not a punishment: DVs and stat exp are read and never replaced, so a
  -- mon caught at 40 and reset to 1 gains the whole stat-exp curve from
  -- scratch and ends up STRONGER at 100 than one caught late.  Four
  -- apricorns is the price of that, and the "downside" is the joke.
  --
  -- The guarantee uses the same replacement shape as SNARE and SILPH:
  -- Gen 1's attempt contract is `caught, shakes`, where true, 3 is the
  -- clean guaranteed catch; Gold's arm lives in the one catch.rate wrap.
  --
  -- The reset runs in pokemon.caught, which BOTH generations emit with
  -- the live mon AFTER it is in the party or box, so mutating that
  -- reference is what persists.
  --
  -- THE TWO GENERATIONS DO NOT SHARE A MON SHAPE, and this is the half
  -- a specification could not paste.  Verified against ./engine at
  -- v0.1.79 on intake rather than trusted:
  --   Gen 1 (src/pokemon/Pokemon.lua:60-85)  exp · stats · hp ·
  --         moves as { id, pp } · NO maxHp field at all
  --   Gold  (src/battle/gen2/Mon.lua:243-263) experience · stats ·
  --         maxHp · statExp · moves as { id, pp, maxPp }, which
  --         Mon.movesAtLevel already builds when handed data.moves
  ----------------------------------------------------------------------
  registerBall("CRADLE_BALL", "CRADLE BALL", 2000, {
    tossAnim = "ULTRATOSS_ANIM",
    attempt = function()
      return true, 3
    end,
  })

  local function resetCradleCaught(game, mon)
    local data = assert(game and game.data, "game data missing")
    local species = mon and mon.species
    local def = assert(data.pokemon and data.pokemon[species],
      "species missing: " .. tostring(species))

    if GEN2 then
      local Mon = require("src.battle.gen2.Mon")
      local growth = Mon.growthFor(data, def.growthRate)

      -- Everything is computed BEFORE the live record is touched, so a
      -- helper that fails leaves the caught Pokemon internally
      -- consistent rather than half-reset.
      local experience = Mon.experienceForLevel(growth, 1)
      local moves = Mon.movesAtLevel(def, 1, data.moves)
      local stats = Mon.stats(def.baseStats, mon.dvs, 1, mon.statExp)

      mon.level = 1
      mon.experience = experience
      mon.moves = moves
      mon.stats = stats
      mon.maxHp = stats.hp
      mon.hp = stats.hp
      -- 0.9.34 (REQUESTS 1220, review :1235): a wild mon that landed
      -- MIMIC carries its real moves in volatile.mimicMoves
      -- (gen2/Battle.lua EFFECT_MIMIC), and completeBattle's
      -- clearAllVolatiles -> clearVolatile writes them BACK over mon.moves
      -- after this reset.  Drop the stash so the level-1 set stays.
      if type(mon.volatile) == "table" then mon.volatile.mimicMoves = nil end

      -- DO NOT "TIDY" THIS INTO Mon.refreshStats(mon, data). It is the
      -- same three lines to look at and is not the same behaviour:
      -- refreshStats CLAMPS hp (gen2/Mon.lua:109 --
      -- `if mon.hp == nil or mon.hp > stats.hp`) where this SETS it.
      -- Identical for a healthy catch; different for a weakened one -- a
      -- target caught at 5/129 would arrive at 5/11 instead of full. A
      -- level-1 rebirth is meant to arrive whole, so the outright set is
      -- the behaviour and not an oversight.
      --
      -- It also returns `mon` UNCHANGED when the species has no
      -- baseStats, where the assert above fails loudly. A silent no-op
      -- there is a CRADLE catch that quietly did not reset.
      --
      -- Suggested after engine 0.1.84 added refreshStats;
      -- declined on purpose, recorded here so it is declined once.

      -- caughtLevel deliberately keeps the ENCOUNTER level: the engine
      -- preserves it across evolution and daycare independently of the
      -- mon's current level, so resetting it would be a lie about where
      -- the Pokemon came from.
    else
      local Stats = require("src.pokemon.Stats")
      local Growth = require("src.pokemon.Growth")

      local exp = Growth.expForLevel(def.growthRate, 1, data.growth_rates)
      local moves = {}
      for _, id in ipairs(Pokemon.movesAtLevel(def, 1)) do
        local moveDef = data.moves and data.moves[id]
        moves[#moves + 1] = { id = id, pp = moveDef and moveDef.pp or 0 }
      end
      local stats = Stats.calc(def, 1, mon.dvs or {}, mon.statExp)

      mon.level = 1
      mon.exp = exp
      mon.moves = moves
      mon.stats = stats
      mon.hp = stats.hp
    end
  end

  mod.events:on("pokemon.caught", function(p)
    if not (p and p.ball == "CRADLE_BALL" and p.mon) then return end
    -- A failed reset must never cost the player the Pokemon they already
    -- caught, and must not escape the event bus into someone else's
    -- listener.  Named in [ERRS] rather than swallowed.
    local ok, err = pcall(resetCradleCaught, p.game, p.mon)
    if not ok then
      Runtime.reportError("kanto_balls", "CRADLE reset: " .. tostring(err))
      return
    end
    mod.log:info("CRADLE BALL: %s restarted at level 1", tostring(p.species))
  end)

  ----------------------------------------------------------------------
  -- ACE BALL -- rewards catching without first grinding the target down.
  --
  -- At full HP it is x4.  From there it falls in a straight line to x1
  -- at half HP, and stays at x1 below half.  Multiplying the species
  -- catch rate rather than replacing the roll leaves the ordinary HP and
  -- status parts of each generation's formula intact.
  --
  -- Gen 1 supplies targetMon.hp / targetMon.stats.hp in the ball attempt
  -- ctx (src/battle/Catching.lua:95-103).  Gold supplies the parallel
  -- o.hp / o.maxHp pair at its throw site
  -- (src/ui/gen2/BattleState.lua:2684-2700).
  ----------------------------------------------------------------------
  local function aceMultiplier(hp, maxHp)
    if type(hp) ~= "number" or type(maxHp) ~= "number" or maxHp <= 0 then
      return 1
    end
    local fraction = math.max(0, math.min(1, hp / maxHp))
    if fraction <= 0.5 then return 1 end
    return 1 + (fraction - 0.5) * 6
  end

  registerBall("ACE_BALL", "ACE BALL", 1200, {
    tossAnim = "ULTRATOSS_ANIM",
    attempt = function(ctx)
      local mon = ctx.targetMon
      local maxHp = mon and mon.stats and mon.stats.hp
      local mult = aceMultiplier(mon and mon.hp, maxHp)
      if mult > 1 then boost(ctx, mult) end
      return ctx.vanillaAttempt()
    end,
  })

  ----------------------------------------------------------------------
  -- CATALYST BALL -- the evolution-stone ball.
  --
  -- Reads `evolveItem`, which is in Gold's catch opts and is used by
  -- NOTHING -- not this mod, not Custom Poke Balls, not Kurt's seven.
  -- It was the one genuinely unclaimed field in the game.
  --
  -- Generalises our own MOON BALL from one stone to all of them, which
  -- is why MOON stays Gen 1-only and specific: they do not overlap.
  --
  -- Gold sets `evolveItem` only from an EVOLVE_ITEM row
  -- (src/ui/gen2/BattleState.lua's useItem), so its mere PRESENCE means
  -- "this species evolves by an item".  Gen 1 has no such field, so the
  -- attempt walks targetDef.evolutions for method == "ITEM" -- the MOON
  -- predicate with the specific stone check removed.
  ----------------------------------------------------------------------
  local function evolvesByItem(def)
    for _, evo in ipairs((def and def.evolutions) or {}) do
      if evo.method == "ITEM" then return true end
    end
    return false
  end

  -- 0.9.27: the Bag name is CATALYSTBALL (12 columns, the PACK's limit);
  -- CATALYST BALL is its fullName (FULL_NAMES), shown by TMC Extras.
  registerBall("CATALYST_BALL", "CATALYSTBALL", 1200, {
    attempt = function(ctx)
      if evolvesByItem(ctx.targetDef) then boost(ctx, 4) end
      return ctx.vanillaAttempt()
    end,
  })

  ----------------------------------------------------------------------
  -- DRIFT BALL -- the Heavy Ball's mirror.
  --
  -- HEAVY is taken twice over (Kurt's, and Custom Poke Balls'), but the
  -- INVERSE is claimed by nobody, and `weight` is already in the opts.
  --
  -- Units are the dex weight in TENTHS OF A POUND -- that is what
  -- Gold's own HeavyBallMultiplier reads before converting
  -- (src/battle/gen2/Catching.lua:64) -- so 200 is 20 lb and 500 is
  -- 50 lb.  TODO/CONFIRM the Gen 1 species record carries `weight` at
  -- all; if it does not, the Gen 1 arm simply never boosts rather than
  -- erroring, which is the safe way to be wrong.
  ----------------------------------------------------------------------
  local DRIFT_FEATHER = 200   -- 20 lb and under
  local DRIFT_LIGHT   = 500   -- 50 lb and under

  local function driftMultiplier(weight)
    if type(weight) ~= "number" then return 1 end
    if weight <= DRIFT_FEATHER then return 4 end
    if weight <= DRIFT_LIGHT then return 2 end
    return 1
  end

  registerBall("DRIFT_BALL", "DRIFT BALL", 1000, {
    attempt = function(ctx)
      -- 0.9.4: Gen 1's species record keeps the dex weight
      -- under dexEntry (RomExtractor extractPokemon, `dexEntry.weight`,
      -- tenths of a pound like Gold's); a top-level weight still wins.
      local td = ctx.targetDef
      local w = td and (td.weight
        or (type(td.dexEntry) == "table" and td.dexEntry.weight))
      local mult = driftMultiplier(w)
      if mult > 1 then boost(ctx, mult) end
      return ctx.vanillaAttempt()
    end,
  })

  ----------------------------------------------------------------------
  -- KECLEON BALL -- a good all-round ball that changes colour to match
  -- what you throw it at.
  --
  -- IT WAS COSMETIC-ONLY UNTIL 0.4.30, and the device report
  -- was "it feels worse".  The code was clean -- an unknown ball id gets
  -- `catchRate = opts.catchRate` at Catching.lua:283, arithmetically a
  -- Poke Ball -- so the finding was about the COMPANY it keeps, not a
  -- bug.  Every other ball in the craft tier is x4 when its condition
  -- holds (SNARE sleep/freeze, CATALYST stone-evolvers, DRIFT light
  -- targets) and CRADLE is a guaranteed catch.  A plain ball crafted
  -- from the same scarce apricorns, sitting in the same menu, reads as
  -- broken even while working correctly.
  --
  -- x1.5 UNCONDITIONAL is the answer, and 1.5 is not an invented number:
  -- it is what GREAT_BALL, SAFARI_BALL and PARK_BALL already carry in
  -- Catching.BALL_MULTIPLIER (Catching.lua:36-46), so this cannot drift
  -- out of step with the cart's own maths.  It fills the one slot four
  -- specialists leave empty -- strictly worse than any of them when
  -- their condition is met, strictly better when it is not.
  --
  -- It does NOT undercut buying Great Balls, because the currencies
  -- differ: Great Balls cost money, which is unlimited late; this costs
  -- two apricorns, capped by seven trees and their regrowth.
  --
  -- Not a fix for the report's own test case, and that was said plainly
  -- at the time: on a full-HP SNORLAX the HP term takes the species rate
  -- to a third before any ball touches it, so x1.5 moves /3 to /2 and a
  -- healthy target still shrugs it off.  The lever there is damage or
  -- status, not the ball.
  --
  -- The COLOUR trick still lives in the GOLD PALETTE WRAP further down,
  -- not here.  GEN 1 gets the ball and the multiplier but not the trick:
  -- colours there come from pokeball_colors' static table, which has no
  -- per-target hook, so on Red it throws in its own fixed green-and-red.
  --
  -- Price left at 800 deliberately -- it is craft-only, so the number is
  -- sell value rather than balance, and moving it was not asked for.
  ----------------------------------------------------------------------
  local KECLEON_MULT = 1.5

  registerBall("KECLEON_BALL", "KECLEON BALL", 800, {
    attempt = function(ctx)
      boost(ctx, KECLEON_MULT)
      return ctx.vanillaAttempt()
    end,
  })

  -- ROUND 2 balls (table near BALL_IDS): items records only, Gen 2 only.
  -- Their behaviour is the ROUND 2 arm of the catch.rate wrap and the
  -- after-throw block beside it.
  if GEN2 then
    for _, row in ipairs(ROUND2) do
      registerBall(row.id, row.name, row.price, {})
    end
  end

  ----------------------------------------------------------------------
  -- STORY / ARTIFACT BALLS -- registered everywhere, obtainable only
  -- from a quest or the [DEV] shelf.  Their ids are intentionally plain
  -- contracts so a later quest mod can grant one without depending on
  -- Too Many Balls' acquisition UI.
  ----------------------------------------------------------------------
  local cageFailures = setmetatable({}, { __mode = "k" })

  registerBall("CAGE_BALL", "CAGE BALL", 0, {
    tossAnim = "ULTRATOSS_ANIM",
    attempt = function(ctx)
      local failed = cageFailures[ctx.battle] or 0
      if failed >= 2 then return true, 3 end
      if failed == 1 then boost(ctx, 2) end
      return ctx.vanillaAttempt()
    end,
  })

  registerBall("CRYSTAL_BALL", "CRYSTAL BALL", 0, {})

  local STRANGE_MULTS = { 0.75, 1, 1.5, 2 }
  registerBall("STRANGE_BALL", "STRANGE BALL", 0, {
    attempt = function(ctx)
      -- The battle RNG is part of the catch attempt contract. Exactly
      -- one draw per real throw keeps replays deterministic.
      local index = ctx.rng(1, #STRANGE_MULTS)
      boost(ctx, STRANGE_MULTS[index] or 1)
      return ctx.vanillaAttempt()
    end,
  })

  registerBall("ORIGIN_BALL", "ORIGIN BALL", 0, {
    tossAnim = "ULTRATOSS_ANIM",
    attempt = function() return true, 3 end,
  })

  mod.events:on("battle.ball_thrown", function(p)
    if not (p and p.ball == "CAGE_BALL" and p.battle) then return end
    if p.caught then
      cageFailures[p.battle] = nil
    else
      cageFailures[p.battle] = (cageFailures[p.battle] or 0) + 1
    end
  end)

  mod.events:on("battle.ended", function(p)
    if p and p.battle then cageFailures[p.battle] = nil end
  end)

  mod.events:on("pokemon.caught", function(p)
    -- GEN2 ONLY: the review screen draws through Chrome, which cannot be
    -- required on Gen 1 at all (see the require above).  On Gen 1 the
    -- CRYSTAL BALL still catches at plain odds and the catch is kept --
    -- it just does not offer the review.  Queuing here regardless would
    -- park a record that nothing can ever draw.
    if GEN2 and p and p.ball == "CRYSTAL_BALL" and p.mon and p.game then
      pendingCrystal[#pendingCrystal + 1] = {
        game = p.game, mon = p.mon, species = p.species,
      }
    end
  end)

  ----------------------------------------------------------------------
  -- GS BALL and BEAST BALL -- [DEV] CHEAP BALLS only.
  --
  -- Both are gated on the option because they are not earned content yet:
  -- with the flag off they are never registered, so they cannot appear in
  -- a bag, a mart or the item list at all.
  ----------------------------------------------------------------------
  -- BEAST BALL tuning, shared by both generations' catch paths:
  --
  -- "Legendary" is read from live species data rather than a hardcoded
  -- list, so a mod that adds legendaries is covered for free.  This was
  -- MEASURED on device (Gen 1, with Kanto Ascendant's Johto species
  -- loaded): catchRate <= 3 returned exactly ten species, all legendary,
  -- no false positives.
  --
  -- MEW is the one documented exception.  Gen 1 gives Mew catch rate
  -- 45, so it does NOT qualify on rate, and a pure rate test would have
  -- the Beast Ball actively HURT the most famous legendary in the game.
  -- CELEBI carries the same 45 on Gold for the same mythical reason
  -- (TODO/CONFIRM against a real Gold dex read; dev-gated ball, low
  -- stakes).  Named exceptions, not a species list.
  local LEGENDARY_RATE = 3
  local BEAST_EXCEPTIONS = { MEW = true, CELEBI = true }

  -- SET, do not multiply.  0.3.0/0.3.1 used 5x and it did almost
  -- nothing, which the stock formula explains exactly
  -- (Catching.lua stockAttempt): the first gate is
  --     rng(0, randMax) > rate  ->  outright fail
  -- With randMax 255, a legendary's catchRate of 3 multiplied by 5 is
  -- 15, so that gate passes 16 times in 256 -- about 6%.  Five times
  -- almost nothing is still almost nothing.  Measured on device
  -- against Entei and Mewtwo: many balls, no catch, mostly zero
  -- shakes, which is that gate failing.
  --
  -- 255 makes the first gate certain, leaving the HP term as the only
  -- barrier: a legendary at full HP still resists and a weakened one is
  -- near-certain -- the ball ignores the catch RATE, not the fight.
  -- Gold's formula has the same shape (rate * (3max-2hp) / 3max,
  -- src/battle/gen2/Catching.lua:301), so 255 means the same thing
  -- there: certain on rate, still gated by HP.
  local LEGENDARY_SET = 255
  local BEAST_PENALTY = 0.2

  -- BEAST is registered unconditionally; GS is registered everywhere but
  -- Crystal. Only the mart shelves below are gated on the dev flag (see the
  -- BALL_IDS note above for the pocket bug that gating the registration
  -- caused). Under the flag `registerBall` also drops the price to 1, so
  -- "cheap" still means cheap.
  --
  -- GS BALL -- deliberately the most boring ball in the mod: no
  -- attempt() at all, so it catches exactly like a Poke Ball.  The
  -- point is the MARK, not the mechanics.  mon.caughtBall persists, so
  -- kanto_ribbons can award a ribbon for a GS BALL catch.  That ribbon
  -- logic belongs in kanto_ribbons; this mod's whole job is to exist
  -- and be catchable with.  (And yes, taking the GS BALL to Gold is
  -- the joke finally landing.)
  if not NATIVE_GS_BALL then
    registerBall("GS_BALL", "GS BALL", 200, {})
  end

  -- boost() above only ever multiplies up, so it can leave the rate
  -- fractional when handed a value below 1.  A penalty needs its own
  -- helper: floor it, and never below 1, because a rate of 0 is not
  -- "very hard", it is a ball that can never work.
  local function scaleRate(ctx, mult)
    local rate = ctx.rateOverride or ctx.targetDef.catchRate or 45
    ctx.rateOverride = math.max(1, math.min(255, math.floor(rate * mult)))
  end

  registerBall("BEAST_BALL", "BEAST BALL", 1000, {
    tossAnim = "ULTRATOSS_ANIM",
    attempt = function(ctx)
      local def = ctx.targetDef
      local rate = def and def.catchRate or 255
      local species = ctx.targetMon and ctx.targetMon.species
      if rate <= LEGENDARY_RATE or BEAST_EXCEPTIONS[species] then
        ctx.rateOverride = LEGENDARY_SET
      else
        scaleRate(ctx, BEAST_PENALTY)
      end
      return ctx.vanillaAttempt()
    end,
  })

  ----------------------------------------------------------------------
  -- SILPH PROTOTYPE -- an attempt() that replaces the roll outright.
  -- An abandoned first pass at the Master Ball: when it works it is a
  -- Master Ball, and one throw in two it simply does not work.
  --
  -- Returning without calling ctx.vanillaAttempt() is allowed and is
  -- what "supersedes the whole roll" means: catchAttempt's contract is
  -- `caught, shakes` (Catching.lua:88), guaranteed catch is `true, 3`,
  -- and `false, 0` is the zero-wobble miss ("You missed the POKeMON!").
  --
  -- The ball is spent either way, and that is engine behavior, not
  -- ours: BagMenu consume()s the item BEFORE calling battle:throwBall
  -- (src/ui/BagMenu.lua:162-164), and Gold's screen consumes at the
  -- same point (src/ui/gen2/BattleState.lua:2608).  A dud costs you
  -- the prototype.
  --
  -- NAMING: the id is SILPH_BALL everywhere and must never change (it
  -- is in save bags and mon.caughtBall).  On Gold the DISPLAY name is
  -- "PROTO BALL": Silph Co does not exist there (zero SILPH* strings
  -- in rom_manifest_gold.json), and it should be reflavoured
  -- for Johto -- Kurt is the natural long-term hook.  TODO/CONFIRM the
  -- name; display-only, changeable any release.
  --
  -- TEMPORARY shelf, and marked so: on Gen 1 it is on the Saffron Mart
  -- shelf at a deliberately painful price so it can be tested at all
  -- (the plan is a Silph Co. employee handing you exactly one after
  -- the takeover); on Gold it rides the ULTRA-tier shelves the same
  -- provisional way.
  ----------------------------------------------------------------------
  -- 1 throw in 2 is a dud (was 1 in 4 through 0.2.x).
  local SILPH_FAILURE_IN = 2

  -- set by the attempt below, consumed by the message wrap right after
  local silphFizzled = false

  registerBall("SILPH_BALL", GEN2 and "PROTO BALL" or "SILPH BALL", 9800, {
    tossAnim = "ULTRATOSS_ANIM",
    flicker = true,
    attempt = function(ctx)
      silphFizzled = false
      if ctx.rng(1, SILPH_FAILURE_IN) == 1 then
        silphFizzled = true
        return false, 0        -- the prototype fizzles; ball is gone
      end
      return true, 3           -- otherwise it is a Master Ball
    end,
  })

  -- A failed throw's text comes from BattleState:ballMissMessage(shakes)
  -- (BattleState.lua:4378), not from anything the ball record can set --
  -- shakes == 0 is the stock "You missed the POKeMON!", which is wrong
  -- here: you didn't miss, the ball broke.  So wrap that one method.
  -- GEN 1 ONLY: Gold picks its failure line from the wobble counter
  -- inside the animation (GetPokeBallWobble re-rolls per wobble), so
  -- there is no message seam to wrap; a Gold dud reads as a break-out.
  --
  -- throwBall calls catchAttempt and then sayNext(ballMissMessage(...))
  -- with nothing in between that could throw another ball, so the flag
  -- set in attempt() above is still ours when we read it.  We check the
  -- flag AND shakes == 0 AND lastBall, so nothing else can trip it.
  --
  -- Stash-originals, not a sentinel: engine module tables survive a hot
  -- reload for the life of the process, so `if wrapped then return end`
  -- would leave the OLD wrapper live and make the new version look
  -- inert.  Rebuilding from the stash is always correct.
  --
  -- GB text box: 2 rows, 18 chars max per row.
  if not GEN2 then
    local SILPH_BREAK_TEXT = "The PROTOTYPE\nbroke apart!"

    local BattleState = require("src.battle.BattleState")
    BattleState._kbOriginals = BattleState._kbOriginals
      or { ballMissMessage = BattleState.ballMissMessage }
    local vanillaMissMessage = BattleState._kbOriginals.ballMissMessage

    BattleState.ballMissMessage = function(self, shakes)
      if silphFizzled and shakes == 0 and self.lastBall == "SILPH_BALL" then
        silphFizzled = false
        return SILPH_BREAK_TEXT
      end
      return vanillaMissMessage(self, shakes)
    end
  end

  ----------------------------------------------------------------------
  -- GEN 2 CATCH BEHAVIOR -- one catch.rate wrap for every ball.
  --
  -- Gold's Catching.attempt calls the hook with (ball, mon, def, o)
  -- where o is the SAME flat opts table vanilla then runs on
  -- (src/battle/gen2/Catching.lua:358-360): editing o.catchRate changes
  -- the roll, returning `caught, rate` replaces it.  Our ball ids are
  -- unknown to Gold's ball table, so recordFor answers nil and the rate
  -- math uses o.catchRate untouched -- exactly the seam we need.
  -- Field inventory probe-confirmed on device during 0.4.x:
  -- catchRate, level, species, playerSpecies, evolveItem, weight,
  -- gender.
  --
  -- STALE IN ONE DIRECTION as of engine 0.2.4: it ALSO passes
  -- `battle`, `mon` and `def` now (gen2 BattleState:catchOptions,
  -- :2969), which is what QUICK/TIMER (battle.turn) and NET
  -- (def.types) read. Still no BASE STATS, so a Fast-alike stays
  -- impossible here. Every arm still guards its own field: an older
  -- engine omitting one must mean "condition not met", never an
  -- error and never a boost.
  --
  -- Native balls (incl. Gold's own MOON and FAST) never match an arm
  -- here and pass straight through to vanilla.  On Gen 1 this wrap is
  -- NOT installed at all -- the ball records' attempt() already carries
  -- the behavior, and catch.rate wraps BattleState:catchAttempt there
  -- with different opts (rng/rateOverride), so one wrap serving both
  -- would double-boost Red.
  ----------------------------------------------------------------------
  if GEN2 then
    local FieldMoves = require("src.world.gen2.FieldMoves")

    -- edit-in-place twin of boost(): Gold reads o.catchRate where
    -- Gen 1's attempt ctx reads rateOverride
    local function boostFlat(o, mult)
      local rate = o.catchRate or 45
      o.catchRate = math.max(1, math.min(255, math.floor(rate * mult)))
    end

    -- o.random is the battle's own rng, rand(random, n) -> 0..n-1
    -- (src/battle/gen2/Catching.lua:244); fall back to love.math the
    -- same way the engine's own rand() does.
    local function oneIn(o, n)
      if o.random then return o.random(n) == 0 end
      return love.math.random(n) == 1
    end

    local function hasType(def, wanted)
      -- Gold's extractor maps ROM type bytes through typeById, and the
      -- manifest ids are uppercase (including WATER and BUG).  No loaded
      -- species table is committed with the engine checkout, so one live
      -- species still needs device confirmation. TODO/CONFIRM on device.
      for _, id in pairs((def and def.types) or {}) do
        if id == wanted then return true end
      end
      return false
    end

    -- DREAM deliberately excludes FREEZE.  Gold's native status ids are
    -- lower-case (`sleep`); SLP is accepted for mod-authored compatibility.
    local function isAsleep(status)
      if type(status) ~= "string" then return false end
      local s = status:lower()
      return s == "sleep" or s == "slp"
    end

    local function inDarkPlace(battle)
      local world = mod.world
      if world and world.overworld then
        world = world:overworld() or world
      end
      local env = world and world.map and world.map.def
        and world.map.def.environment
      -- REQUESTS 2663: inside a battle, read the battle's captured period
      -- (battle.timeOfDay, set by World:startBattle -> World:timeOfDayId;
      -- MORN_F=0, DAY_F=1, NITE_F=2, DARKNESS_F=3). That carries the field
      -- period from Living with the Land when shifted, and the native period
      -- when unshifted or when Land is absent.
      local night
      local todId = type(battle) == "table" and battle.timeOfDay or nil
      if type(todId) == "number" then
        night = todId == 2
      else
        -- Fallback when no battle.timeOfDay is present: consult fieldClock
        -- ungated, then world.tod / world.daytime as before.
        local period
        if type(mod.find) == "function" then
          local ok, handle = pcall(mod.find, "living_with_the_land")
          local api = ok and handle and type(handle.exports) == "table"
            and handle.exports.living_with_the_land
          if type(api) == "table" and type(api.fieldClock) == "function" then
            local okClock, clock = pcall(api.fieldClock, mod.game)
            if okClock and type(clock) == "table" and type(clock.period) == "string"
                and clock.period ~= "" then
              period = clock.period
            end
          end
        end
        if period ~= nil then
          night = period == "NITE"
        elseif world and world.tod ~= nil then
          night = world.tod == "NITE"
        else
          night = world and world.daytime == "NITE"
        end
      end
      return night or env == "CAVE" or env == "DUNGEON"
    end

    --------------------------------------------------------------------
    -- ROUND 2 catch multipliers (0.9.0).  Each reads only fields verified
    -- against ./engine v0.4.0, and each FAILS CLOSED: a missing field means
    -- "condition not met", never a boost.
    --
    --   def.baseStats.speed  Crystal's species record carries baseStats
    --                        (checked in the imported Crystal species
    --                        table; PIDGEY speed=56, 33 species >= 100).
    --                        The opts themselves still have no base stats;
    --                        `def` is BattleState:catchOptions' enemyDef.
    --   mon.volatile.turnsTaken  Battle:useMove counts every move the mon
    --                        actually used (src/battle/gen2/Battle.lua, the
    --                        `state.turnsTaken + 1` beside usedMoves).  nil
    --                        on a mon that has not moved yet.
    --   battle.turn          completed turns: runTurn adds 1 at its head, so
    --                        a throw as your first action reads 0.
    --   Roamers lists        src/core/gen2/Roamers.lua ALWAYS_FLEE (Raikou
    --                        and Entei on Crystal, + Suicune on G/S),
    --                        OFTEN_FLEE, SOMETIMES_FLEE -- exactly the set
    --                        Battle:tryEnemyFlee lets run.  ABRA is added by
    --                        name: it leaves by TELEPORT, not by fleeing.
    --------------------------------------------------------------------
    local Roamers = nil
    do
      local ok, mod_ = pcall(require, "src.core.gen2.Roamers")
      if ok and type(mod_) == "table" then Roamers = mod_ end
    end

    local function isRunner(species)
      if type(species) ~= "string" then return false end
      if species == "ABRA" then return true end
      if not Roamers then return false end
      local ok, hit = pcall(function()
        return (Roamers.ALWAYS_FLEE and Roamers.ALWAYS_FLEE[species])
          or (Roamers.OFTEN_FLEE and Roamers.OFTEN_FLEE[species])
          or (Roamers.SOMETIMES_FLEE and Roamers.SOMETIMES_FLEE[species])
      end)
      return ok and hit and true or false
    end

    -- FLYING type, or base Speed 100+ (the same threshold as FAST BALL).
    local function isFlierOrFast(targetDef)
      if hasType(targetDef, "FLYING") then return true end
      local base = targetDef and targetDef.baseStats
      local speed = base and base.speed
      return type(speed) == "number" and speed >= FAST_THRESHOLD
    end

    -- "Has not moved yet this battle".  Needs the live mon: no mon, no boost.
    local function hasNotMoved(o)
      local m = o.mon
      if type(m) ~= "table" then return false end
      local v = type(m.volatile) == "table" and m.volatile or nil
      local taken = v and v.turnsTaken or 0
      -- 0.9.4: kbActed is set by the useMove wrap below
      -- on EVERY move call.  turnsTaken alone missed a Mirror Move with
      -- nothing to copy, which returns before the increment.
      return (tonumber(taken) or 0) == 0 and not (v and v.kbActed)
    end

    local function hasAnyType(targetDef, list)
      for _, t in ipairs(list) do
        if hasType(targetDef, t) then return true end
      end
      return false
    end

    -- Returns the multiplier for a ROUND 2 ball (1 when its condition is
    -- not met).  Pure: no state is changed here.
    local function round2Mult(ball, o, targetDef, season, lullBonus)
      local row = ROUND2_BY_ID[ball]
      local kind = row and row.tactical
      if kind == "SLAG" or kind == "FLASH" then
        local match
        if kind == "SLAG" then
          -- Rock/Steel,
          -- or base Defense 100+ (2026-12-03).
          local defense = targetDef and targetDef.baseStats and targetDef.baseStats.defense
          match = hasType(targetDef, "ROCK") or hasType(targetDef, "STEEL")
            or (type(defense) == "number" and defense >= SLAG_DEF_MIN)
        else
          local speed = targetDef and targetDef.baseStats and targetDef.baseStats.speed
          match = isRunner(o.species) or (type(speed) == "number" and speed >= FAST_THRESHOLD)
        end
        if not match then return 1 end
        return row.overclock and 3.5 or 3
      elseif kind == "LULL" then
        return math.min(row.overclock and 4.5 or 4, 1 + (lullBonus or 0))
      elseif kind == "FROST" or kind == "EMBER" then
        if kind == "FROST" and hasAnyType(targetDef, { "ICE", "WATER" }) then
          return season == "winter" and 3.5 or 3
        elseif kind == "EMBER" and hasAnyType(targetDef, { "FIRE", "GRASS" }) then
          return season == "summer" and 3.5 or 3
        end
        return 1
      elseif kind == "BOUNCE" then
        return row.overclock and 1.6 or 1.3
      elseif kind == "AURA" then
        return 1.5
      end
      if ball == "FEATHER_BALL" then
        return isFlierOrFast(targetDef) and 2 or 1
      elseif ball == "WING_BALL" then
        return isFlierOrFast(targetDef) and 3 or 1
      elseif ball == "JET_BALL" then
        return isFlierOrFast(targetDef) and 4 or 1
      elseif ball == "LEADEN_BALL" then
        return (isAsleep(o.status) or hasNotMoved(o)) and 2 or 1
      elseif ball == "GIGATON_BALL" then
        if isAsleep(o.status) then return 4 end
        return hasNotMoved(o) and 3 or 1
      elseif ball == "BOOST_BALL" or ball == "SPORT_BALL" then
        return 1.5
      elseif ball == "CHASE_BALL" then
        -- 3x on a runner -- but never on a legendary (catch rate <= 3).
        -- No written "legendary catch-rate rule" exists in the portfolio
        -- (searched briefs/ and exchange/ 2026-11-24); the draft's caution
        -- is honoured the conservative way: Raikou and Entei keep their
        -- own rate of 3, and get only the one-turn hold below.
        local rate = o.catchRate or 255
        if rate <= LEGENDARY_RATE then return 1 end
        return isRunner(o.species) and 3 or 1
      elseif ball == "STONE_BALL" then
        if not hasType(targetDef, "ROCK") then return 1 end
        local turn = o.battle and o.battle.turn
        -- Too heavy on the first turn: 1x when turn is 0, and 1x when the
        -- turn is UNKNOWN (fail closed, as QUICK BALL does).
        if type(turn) ~= "number" or turn < 1 then return 1 end
        return 3
      elseif ball == "MAGMA_BALL" then
        return hasAnyType(targetDef, { "FIRE", "GROUND", "ROCK" }) and 2.5 or 1
      elseif ball == "AQUA_BALL" then
        return hasAnyType(targetDef, { "WATER", "ICE" }) and 2.5 or 1
      elseif ball == "PLASMA_BALL" then
        return hasAnyType(targetDef, { "ELECTRIC", "STEEL" }) and 2.5 or 1
      elseif ball == "DARK_BALL" then
        -- 3x, unconditional (BALL_DRAFTS.md section B).  The Shadow side
        -- is a pokemon.caught listener, not part of the odds.
        return 3
      end
      -- SNEAK, FISHING, BOOMERANG, BOMB-BOMB: plain odds; their effect is
      -- what happens AFTER a miss.
      return 1
    end
    mod.exports._round2Mult = round2Mult  -- read by tests/hook_harness.lua

    --------------------------------------------------------------------
    -- AFTER A MISS: SNEAK, BOOMERANG, BOMB-BOMB, CHASE.
    --
    -- THE SEAM.  battle.ball_thrown fires INSIDE Catching.attempt
    -- (src/battle/gen2/Catching.lua:431), i.e. inside BattleState:useItem
    -- BEFORE it spends the ball (consumeItem), clears its queue, pushes the
    -- "ball-result" line and runs the turn (src/ui/gen2/BattleState.lua
    -- useItem, the `pocket == "BALL"` arm).  So:
    --   * the state change happens in the listener (an HP drop, an item
    --     moved, a ball given back, a flee pinned), before the enemy acts;
    --   * the LINE the player reads cannot be pushed there -- useItem's
    --     `self.queue = {}` would wipe it -- so it is parked and a useItem
    --     wrap inserts it right after the "ball-result" line, where the
    --     cart would print a follow-up.  A `damage` event re-arms the HP-bar
    --     chase (BattleState:advanceQueue's damage/heal branch), which is
    --     how BOMB-BOMB's drop shows on the bar at the moment its line does.
    -- Lines are two rows of at most 18 columns.
    --------------------------------------------------------------------
    local throwNotes = nil
    -- Set by a missed BOOMERANG BALL, paid after the throw is spent.
    local refundOwed
    local chaseHold = setmetatable({}, { __mode = "k" })
    local teleportHold = setmetatable({}, { __mode = "k" })

    -- A ticket identifies the exact throw that reached our catch hook. A guard
    -- that resolved a throw upstream still emits ball_thrown, but has no ticket.
    local hunts = setmetatable({}, { __mode = "k" })
    local function currentSeason()
      for _, id in ipairs({ "seasons", "seasonprobe" }) do
        local h = mod.find(id)
        local read = h and h.exports and h.exports.season
        if type(read) == "function" then
          local ok, value = pcall(read)
          if ok then return value end
        end
      end
    end

    -- BALLMAKER rank 0..4, read live from Trainer Journey (ungated: no
    -- Journey, or no rank yet, reads as 0). Never awards points.
    local function ballmakerRank()
      local h = mod.find("trainer_journey")
      local api = h and h.exports and h.exports.trainer_journey
      if api and type(api.getProfession) == "function" then
        local ok, row = pcall(api.getProfession, "ballmaker")
        if ok and type(row) == "table" and type(row.rank) == "number" then
          return math.max(0, math.min(4, row.rank))
        end
      end
      return 0
    end

    local function misfire(random)
      local rank = ballmakerRank()
      if random(100) >= MISFIRE_RISK.base - rank * MISFIRE_RISK.perRank then return end
      local roll = random(100)
      for _, row in ipairs(MISFIRE) do
        if roll < row.weight then return row.effect end
        roll = roll - row.weight
      end
    end

    -- Battle.turn_ended follows the enemy's response to the throw. The next
    -- completed turn expires the benefit even if the player picked a move.
    mod.hooks:wrap("battle.run", function(next_, ctx)
      local hunt = ctx and hunts[ctx.battle]
      if hunt and hunt.escape == "ready" then
        hunt.escape = nil
        return true
      end
      return next_(ctx)
    end, -1000) -- let ordinary and story refusal hooks resolve first

    local function chip(mon, percent, side, line, notes)
      local maxHp = mon.maxHp or (mon.stats and mon.stats.hp)
      if not maxHp or mon.hp <= 1 then return end
      mon.hp = math.max(1, mon.hp - math.max(1, math.floor(maxHp * percent / 100)))
      notes[#notes + 1] = { kind = "damage", side = side, hp = mon.hp, text = line }
    end

    local function tacticalMiss(row, battle, foe, hunt, effect, notes)
      local kind, oc = row.tactical, row.overclock
      if effect == "confetti" then
        notes[1] = { kind = "message", side = "player", moveAnim = "KB_CONFETTI",
          text = "The shell popped\ninto bright dust!" }
        -- Keep native Mist/cap feedback. On success replace only the stage
        -- event this call just emitted with the packet's second page.
        local before = #battle.events
        if battle:changeStageAgainstMist(battle.player, foe, "accuracy", -1)
            and #battle.events == before + 1 and battle.events[before + 1].kind == "stage" then
          local ev = table.remove(battle.events)
          ev.text = "Wild foe blinks!\nAccuracy fell!"
          notes[2] = ev
        end
      elseif effect == "smoke" then
        hunt.escape = "armed"
        notes[1] = { kind = "message", side = "player", moveAnim = "SMOKESCREEN",
          text = "Smoke pours out!\nA chance to run!" }
      elseif effect == "static" then
        notes[1] = { kind = "message", side = "enemy", moveAnim = "THUNDERSHOCK",
          text = "Static kickback!" }
        chip(battle.player, 5, "player", nil, notes)
      elseif effect == "brush" then
        notes[1] = { kind = "message", text = "The ball bounced\ninto tall grass!" }
        -- A BERRY or a CASING SCRAP, even odds; always a BERRY while the
        -- player cannot use scrap yet.
        local scrap = battle.random(100) < 50 and scrapUsable ~= nil and scrapUsable()
        notes[2] = { kind = "message", text = scrap and "A CASING SCRAP\nrolled out!"
          or "A loose BERRY\nrolled out!" }
        -- Pay from the quiet overworld, including after a later reload if
        -- both inventories were full. The throw itself never gives an item.
        local key = scrap and SCRAP_OWED or "tacticalBrushOwed"
        mod.save:set(key, (mod.save:get(key) or 0) + 1)
      elseif kind == "SLAG" then
        battle:changeStageAgainstMist(battle.player, foe, "defense", oc and -2 or -1)
        if oc then battle:changeStage(foe, "attack", 1) end
      elseif kind == "FLASH" then
        battle:changeStageAgainstMist(battle.player, foe, "accuracy", oc and -2 or -1)
        hunt.escape = "armed"
        notes[1] = { kind = "message", text = "A chance to run!" }
      elseif kind == "LULL" then
        local bonus = hunt.lull or 0
        local raised = math.min(oc and 3.5 or 3, bonus + (oc and 0.75 or 0.5))
        hunt.lull = math.max(bonus, raised)
        notes[1] = { kind = "message", text = "Mist fills\nthe air!" }
      elseif kind == "FROST" or kind == "EMBER" then
        chip(foe, oc and 15 or 10, "enemy", "The shell chipped\nthe wild foe!", notes)
      elseif kind == "BOUNCE" and battle.random(100) < (oc and 75 or 60) then
        refundOwed = row.id
      end
    end


    local function itemName(data, id)
      local d = data and data.items and data.items[id]
      local n = (d and d.name) or tostring(id):gsub("_", " ")
      return n
    end

    local function afterMiss(p)
      local ball = p.ball
      local battle = p.battle
      local foe = p.mon
      local game = mod.game
      local data = game and game.data
      local notes = {}

      local row = ROUND2_BY_ID[ball]
      if row.tactical then
        local hunt = battle and hunts[battle]
        if not (hunt and battle.wild and hunt.ball == ball and hunt.foe == foe) then return end
        local effect = hunt.effect
        hunt.ball, hunt.foe, hunt.effect = nil, nil, nil
        tacticalMiss(row, battle, foe, hunt, effect, notes)
      elseif ball == "BOOMERANG_BALL" then
        -- 0.9.3: the refund is OWED here and paid in the
        -- useItem wrap below, AFTER vanilla useItem has spent the thrown
        -- one.  battle.ball_thrown fires inside Catching.attempt, before
        -- BattleState:useItem's consumeItem, so refunding here meant a
        -- stack of 99 sent the ball to the PC -- or, with the PC full too,
        -- lost it.  Paid after the spend, the slot it left is always free.
        refundOwed = ball

      elseif ball == "SNEAK_BALL" and type(foe) == "table" then
        local held = foe.item
        if type(held) == "string" and held ~= "" and held ~= "NO_ITEM" then
          suppressPurchaseTracking = true
          local ok, where = pcall(Overflow.give, mod, held, 1)
          suppressPurchaseTracking = false
          if ok and where then
            foe.item = nil
            local name = itemName(data, held)
            notes[#notes + 1] = { kind = "message",
              text = "Snuck off with\nits " .. name .. "!" }
            if where == "pc" then
              notes[#notes + 1] = { kind = "message", text = Overflow.LINE }
            end
          end
        end

      elseif ball == "BOMB_BOMB_BALL" and type(foe) == "table" then
        local hp = tonumber(foe.hp) or 0
        local maxHp = tonumber(foe.maxHp or (foe.stats and foe.stats.hp)) or 0
        if hp > 1 and maxHp > 0 then
          local newHp = math.max(1, hp - math.max(1, math.floor(maxHp / 8)))
          foe.hp = newHp
          notes[#notes + 1] = { kind = "damage", side = "enemy", hp = newHp,
            text = "The ball burst\nand hurt it!" }
        end

      elseif ball == "CHASE_BALL" and battle and type(foe) == "table"
          and isRunner(foe.species) then
        -- Battle:tryEnemyFlee is wrapped below to answer "no" once.
        chaseHold[battle] = true
        teleportHold[battle] = true   -- 0.9.35: TELEPORT fails this turn too
        notes[#notes + 1] = { kind = "message",
          text = "It can't get away\nthis turn!" }
      end

      if #notes > 0 then throwNotes = notes end
    end

    -- Any Ball that breaks free in a wild battle may leave a CASING SCRAP.
    -- A vanilla breakout has a positive rate; a veto or a misfire (false, 0)
    -- is not a breakout and leaves nothing. Runs after afterMiss so its line
    -- follows the Ball's own.
    local function salvage(p)
      local battle = p.battle
      -- 0.9.30 (REQUESTS 2255): Pokemon Snag sets battle.wild = true for
      -- the length of a snag throw at a trainer's Pokemon, so the trainer
      -- record is the real answer.
      if not (type(battle) == "table" and battle.wild == true and battle.trainer == nil) then return end
      if not (type(p.rate) == "number" and p.rate > 0) then return end
      if type(battle.random) ~= "function" then return end
      if not (scrapUsable and scrapUsable()) then return end
      local chance = SCRAP_CHANCE[ballmakerRank() + 1] or SCRAP_CHANCE[1]
      if battle.random(100) >= chance then return end
      mod.save:set(SCRAP_OWED, (mod.save:get(SCRAP_OWED) or 0) + 1)
      throwNotes = throwNotes or {}
      throwNotes[#throwNotes + 1] = { kind = "message",
        text = "You picked up a\nCASING SCRAP!" }
    end

    mod.events:on("battle.ball_thrown", function(p)
      if not p then return end
      if ROUND2_BY_ID[p.ball] then
        if p.caught then
          local hunt = p.battle and hunts[p.battle]
          if hunt then hunt.ball, hunt.foe, hunt.effect = nil, nil, nil end
          return
        end
        local ok, err = pcall(afterMiss, p)
        if not ok then
          Runtime.reportError("kanto_balls", "THROW " .. tostring(err))
        end
      end
      if not p.caught then
        local ok, err = pcall(salvage, p)
        if not ok then
          Runtime.reportError("kanto_balls", "SCRAP " .. tostring(err))
        end
      end
    end)

    -- AURA BALL on a Shadow Pokemon: once the catch is the player's (the
    -- engine emits pokemon.caught after the Pokemon is in its party slot or
    -- box), open 25% of its heart gauge, 40% for AURA BALL+, through Shadow
    -- Pokemon's openHeart (contract shadow-open-heart). Never on a breakout.
    -- Ungated: looked up at call time, and without Shadow Pokemon, or with
    -- an older one that has no openHeart, nothing happens. Shadow Pokemon
    -- records the key on the Pokemon, so it opens once per Pokemon.
    local AURA_SHARE = { AURA_BALL = 0.25, AURA_BALL_OC = 0.40 }
    local AURA_KEY = "kanto_balls:aura_ball"
    mod.events:on("pokemon.caught", function(p)
      local share = p and AURA_SHARE[p.ball]
      local mon = p and p.mon
      if not (share and type(mon) == "table" and mon.shadow == true) then return end
      local ok, err = pcall(function()
        local h = mod.find("shadow_pokemon")
        local ex = h and h.exports
        local open = type(ex) == "table" and ex.openHeart
        if type(open) == "function" then open(mon, share, AURA_KEY) end
      end)
      if not ok then
        Runtime.reportError("kanto_balls", "AURA " .. tostring(err))
      end
    end)

    -- The hold lasts one turn: closeTurn emits battle.turn_ended after the
    -- enemy's half, where tryEnemyFlee ran (or was skipped by a faint).
    mod.events:on("battle.turn_ended", function(p)
      if p and p.battle then chaseHold[p.battle] = nil; teleportHold[p.battle] = nil end
      local hunt = p and hunts[p.battle]
      if hunt then hunt.escape = hunt.escape == "armed" and "ready" or nil end
    end)
    mod.events:on("battle.ended", function(p)
      if p and p.battle then chaseHold[p.battle] = nil; teleportHold[p.battle] = nil end
      local b = p and p.battle
      if type(b) == "table" then hunts[b.battle or b] = nil end
    end)

    -- Stash-originals under our own key on each module.
    do
      local Battle2 = require("src.battle.gen2.Battle")
      Battle2._kbRound2Originals = Battle2._kbRound2Originals
        or { tryEnemyFlee = Battle2.tryEnemyFlee }
      local vanillaFlee = Battle2._kbRound2Originals.tryEnemyFlee

      -- 0.9.4: "has moved" for LEADEN/GIGATON.  Its own stash key, so a
      -- reload over a 0.9.3 module table still captures the original.
      Battle2._kbActedOriginals = Battle2._kbActedOriginals
        or { useMove = Battle2.useMove }
      local vanillaUseMove = Battle2._kbActedOriginals.useMove
      if vanillaUseMove then
        Battle2.useMove = function(self, attacker, ...)
          if type(attacker) == "table" then
            attacker.volatile = attacker.volatile or {}
            attacker.volatile.kbActed = true
          end
          return vanillaUseMove(self, attacker, ...)
        end
      end
      Battle2.tryEnemyFlee = function(self, ...)
        if chaseHold[self] then
          chaseHold[self] = nil
          return false
        end
        return vanillaFlee(self, ...)
      end

      -- 0.9.35 (REQUESTS 1220, Desk balls-review-1220 Q1 "Block TELEPORT
      -- too"): "It can't get away this turn!" must also stop a wild
      -- TELEPORT that turn.  EFFECT_TELEPORT ends the battle without asking
      -- tryEnemyFlee (gen2/Battle.lua EFFECT_TELEPORT), and useMove finds
      -- it through Battle.moveEffectRecordFor (its own copy of the record,
      -- built at load), so the guard wraps the LOOKUP, not MOVE_EFFECTS.
      -- The failure is the engine's own: markMissed + "But it failed!",
      -- exactly what its local fail() does.  Cleared with the hold at
      -- battle.turn_ended / battle.ended.
      Battle2._kbTeleportOriginals = Battle2._kbTeleportOriginals
        or { moveEffectRecordFor = Battle2.moveEffectRecordFor }
      local vanillaRecordFor = Battle2._kbTeleportOriginals.moveEffectRecordFor
      if vanillaRecordFor then
        Battle2.moveEffectRecordFor = function(data, effect, ...)
          local rec = vanillaRecordFor(data, effect, ...)
          if effect ~= "EFFECT_TELEPORT" or type(rec) ~= "table"
              or type(rec.run) ~= "function" then
            return rec
          end
          local run = rec.run
          local guarded = {}
          for k, v in pairs(rec) do guarded[k] = v end
          guarded.run = function(self, attacker, ...)
            if teleportHold[self] and self.sideOf and self:sideOf(attacker) == "enemy" then
              teleportHold[self] = nil
              self:markMissed()
              self:emit({ kind = "message", text = self:romText("ButItFailedText") })
              return
            end
            return run(self, attacker, ...)
          end
          return guarded
        end
      end

      local Screen2 = require("src.ui.gen2.BattleState")
      -- Route only our queued dust cue to Seals' registered Gen 2 POP script.
      -- startAnim checks script availability and the player's animation option.
      Screen2._kbDustOriginals = Screen2._kbDustOriginals or { animForMove = Screen2.animForMove }
      local vanillaAnim = Screen2._kbDustOriginals.animForMove
      Screen2.animForMove = function(self, move, side, ...)
        if move == "KB_CONFETTI" then
          return self:startAnim("pokeball_seals_POP", { turn = self:turnFor(side), isMove = true })
        end
        return vanillaAnim(self, move, side, ...)
      end

      Screen2._kbRound2Originals = Screen2._kbRound2Originals
        or { useItem = Screen2.useItem }
      local vanillaUseItem = Screen2._kbRound2Originals.useItem
      Screen2.useItem = function(self, itemId, ...)
        throwNotes = nil
        refundOwed = nil
        local row = ROUND2_BY_ID[itemId]
        local inv = self.save and self.save.inventory
        local before = row and row.tactical == "BOUNCE" and inv and (inv[itemId] or 0)
        local a, b = vanillaUseItem(self, itemId, ...)
        local notes = throwNotes
        throwNotes = nil
        if refundOwed == itemId and (itemId == "BOOMERANG_BALL"
            or (before and before > 0 and (inv[itemId] or 0) == before - 1)) then
          refundOwed = nil
          suppressPurchaseTracking = true
          local ok, where = pcall(Overflow.give, mod, itemId, 1)
          suppressPurchaseTracking = false
          local line
          if ok and where == "bag" then
            line = "The ball came\nback to you!"
          elseif ok and where == "pc" then
            line = "The ball came back\nto your PC."
          end
          if line then
            notes = notes or {}
            -- First, as before: the return is the throw's own result.
            table.insert(notes, 1, { kind = "message", text = line })
          end
        end
        if notes and type(self.queue) == "table" then
          -- After "ball-result" when it is still queued; at the head when
          -- the queue already drained it (no ball animation).
          local at = 1
          for i, ev in ipairs(self.queue) do
            if type(ev) == "table" and ev.kind == "ball-result" then
              at = i + 1
              break
            end
          end
          for _, ev in ipairs(notes) do
            table.insert(self.queue, at, ev)
            at = at + 1
          end
        end
        return a, b
      end
    end

    mod.hooks:wrap("catch.rate", function(next_, ball, mon, def, o)
      if type(o) ~= "table" or not OWNED[ball] then
        return next_(ball, mon, def, o)
      end

      if ball == "NEST_BALL" then
        local lv = o.level or 100
        local mult = (lv <= 15 and 4) or (lv <= 25 and 3)
                  or (lv <= 35 and 2) or 1
        if mult > 1 then boostFlat(o, mult) end

      elseif ball == "MIRROR_BALL" then
        if o.species and o.playerSpecies
            and o.species == o.playerSpecies then
          boostFlat(o, 4)
        end

      elseif ball == "CAGE_BALL" then
        local failed = cageFailures[o.battle] or 0
        if failed >= 2 then return true, 255 end
        if failed == 1 then boostFlat(o, 2) end

      elseif ball == "STRANGE_BALL" then
        -- Gold's battle RNG answers 0..n-1. Missing RNG must fail closed
        -- to ordinary odds; never substitute love.math and desync a replay.
        local mult = 1
        if type(o.random) == "function" then
          mult = STRANGE_MULTS[o.random(#STRANGE_MULTS) + 1] or 1
        end
        boostFlat(o, mult)

      elseif ball == "ORIGIN_BALL" then
        return true, 255

      elseif ball == "CRADLE_BALL" then
        -- Replace the roll outright.  Gold returns `caught,
        -- wFinalCatchRate`, and 255 drives the clean catch animation.
        return true, 255

      elseif ball == "ACE_BALL" then
        local mult = aceMultiplier(o.hp, o.maxHp)
        if mult > 1 then boostFlat(o, mult) end

      elseif ball == "QUICK_BALL" then

        -- FAILS CLOSED, and that is the point of writing it this way.

        -- `(o.battle and o.battle.turn) or 0` reads naturally and is

        -- wrong: a missing battle defaults to 0, 0 satisfies <= 1, and

        -- QUICK silently becomes a universal x4 -- the strongest ball in

        -- the mod, by accident, on any engine that stops passing

        -- `battle`. Boost only when the turn is actually KNOWN. TIMER

        -- below degrades to x1 on its own arithmetic and needs no twin.

        local turn = o.battle and o.battle.turn

        -- 0.9.4: FIRST action
        -- only.  Battle.turn starts at 0 (Battle.lua Battle.new) and runTurn
        -- increments it AFTER the ball arm has thrown, so the first throw
        -- reads 0 and the second reads 1 -- `<= 1` boosted both.
        if turn and turn == 0 then boostFlat(o, 4) end

      elseif ball == "TIMER_BALL" then
        local turn = (o.battle and o.battle.turn) or 0
        boostFlat(o, math.min(4, 1 + math.floor(turn / 5)))

      elseif ball == "NET_BALL" then
        local targetDef = o.def or def
        if hasType(targetDef, "WATER") or hasType(targetDef, "BUG") then
          boostFlat(o, 3)
        end

      elseif ball == "DUSK_BALL" then
        if inDarkPlace(o.battle) then boostFlat(o, 3) end

      elseif ball == "REPEAT_BALL" then
        local save = mod.game and mod.game.save
        local caught = save and save.pokedex and save.pokedex.caught
        if o.species and caught and caught[o.species] then boostFlat(o, 3) end

      elseif ball == "DREAM_BALL" then
        if isAsleep(o.status) then boostFlat(o, 4) end

      elseif ball == "DIVE_BALL" then
        -- 0.9.4: the LIVE world's playerState.
        -- save.playerState is only the save-time snapshot (Game2.lua
        -- snapshotSave), so it lagged boarding and landing until the next
        -- save.  The save copy stays as the fallback when no world answers.
        local world = mod.world
        if world and world.overworld then
          world = world:overworld() or world
        end
        local state = world and world.playerState
        if state == nil then
          local save = mod.game and mod.game.save
          state = save and save.playerState
        end
        local surfing = state ~= nil and FieldMoves.isSurfing(state)
        if o.fishing or surfing then boostFlat(o, 3) end

      elseif ball == "CATALYST_BALL" then
        -- presence of evolveItem IS "evolves by an item" on Gold
        if o.evolveItem then boostFlat(o, 4) end

      elseif ball == "DRIFT_BALL" then
        local mult = driftMultiplier(o.weight)
        if mult > 1 then boostFlat(o, mult) end

      elseif ball == "SNARE_BALL" then
        -- Same contract as the Gen 1 attempt above: caught on a held
        -- target, an outright dud otherwise.  rate 1 on the dud gives
        -- the ball a token rock before it opens, matching SILPH.
        if isHeldStill(o.status) then return true, 255 end
        return false, 1

      elseif ball == "SILPH_BALL" then
        -- replace the roll outright: Master Ball or dud, ball spent
        -- either way.  rate is wFinalCatchRate, which the wobble
        -- animation runs on -- 255 plays the clean catch, 1 gives the
        -- dud a token rock before it breaks open.
        if oneIn(o, SILPH_FAILURE_IN) then return false, 1 end
        return true, 255

      elseif ball == "BEAST_BALL" then          -- sold only under CHEAP
        local rate = o.catchRate or 255
        if rate <= LEGENDARY_RATE or BEAST_EXCEPTIONS[o.species] then
          o.catchRate = LEGENDARY_SET
        else
          boostFlat(o, BEAST_PENALTY)
        end

      elseif ball == "KECLEON_BALL" then
        -- Unconditional, unlike every other arm here -- see the ball's
        -- own section for why a generalist earns the slot.  Same 1.5 the
        -- engine gives GREAT_BALL, and the same constant Gen 1's
        -- attempt() uses, so the two generations cannot disagree.
        boostFlat(o, KECLEON_MULT)

      elseif ROUND2_BY_ID[ball] then
        local row = ROUND2_BY_ID[ball]
        if row.tactical then
          local b = o.battle
          if not (type(b) == "table" and b.wild == true and type(mon) == "table" and mon == b.enemy) then
            return next_(ball, mon, def, o)
          end
          local hunt = hunts[b] or {}
          hunts[b] = hunt
          hunt.ball, hunt.foe, hunt.effect = nil, nil, nil
          if row.overclock and type(o.random) == "function" then
            local effect = misfire(o.random)
            if effect then
              hunt.ball, hunt.foe, hunt.effect = ball, mon, effect
              return false, 0
            end
          end
          local season
          if row.tactical == "FROST" or row.tactical == "EMBER" then season = currentSeason() end
          local mult = round2Mult(ball, o, o.def or def, season, hunt.lull)
          if mult ~= 1 then boostFlat(o, mult) end
          local caught, rate = next_(ball, mon, def, o)
          -- Vanilla misses have a positive rate. A downstream story veto
          -- (false, 0) must not look like a breakout of this shell.
          if caught == false and type(rate) == "number" and rate > 0 then
            hunt.ball, hunt.foe = ball, mon
          end
          return caught, rate
        end
        local mult = round2Mult(ball, o, o.def or def)
        if mult ~= 1 then boostFlat(o, mult) end
      end

      -- PREMIER, HEAL, LUXURY, CHERISH, CRYSTAL, GS: plain odds.
      return next_(ball, mon, def, o)
    end)
  end

  ----------------------------------------------------------------------
  -- DARK BALL (0.9.7) -- two halves, Gen 2 only.
  --
  -- 1. THE DROP.  Beating a Team Rocket trainer (classId GRUNTM, GRUNTF,
  --    EXECUTIVEM, EXECUTIVEF -- the constants World:startScriptedBattle
  --    puts on opts.trainer.classId) rolls DARK_DROP_IN.  The line rides the
  --    Battle's own event queue: gen2 Battle:endBattle("win") emits
  --    battle.ended right after the defeat text and prize money were
  --    queued (Battle.lua ~3962-3975), so an emit() here lands after them
  --    on the same screen.  The UI's second battle.ended (completeBattle)
  --    carries the screen, not the Battle, and is skipped by the emit and
  --    trainer checks.  Battle Tower battles never drop.
  --    1 in 10 (2026-11-30).
  --
  -- 2. THE CATCH.  Contract shadow-pokemon-markshadow (
  --    accepted by Shadow Pokemon 2026-11-30): at the catch,
  --    mod.find("shadow_pokemon").exports.markShadow(mon, { source =
  --    "kanto_balls:dark_ball" }), pcall-wrapped and UNGATED -- with
  --    Shadow Pokemon absent the catch is an ordinary Pokemon.  Shadow sets
  --    every field; this side only decides what is never sent: a legendary
  --    (catch rate <= LEGENDARY_RATE), a story Pokemon (any scripted wild
  --    battle, or a wBattleType other than normal / fish / tree), or a
  --    Pokemon carrying snagGuard.  pokemon.caught fires after the mon is
  --    in its party or box slot (ui/gen2/BattleState.lua ~3724), so the
  --    fields land on the stored record.
  ----------------------------------------------------------------------
  -- 0.9.8 ETHOS (2026-11-30):
  -- a DARK BALL catch leans Self-interested 1, the first three catches
  -- only (tags ...:catch1..3); the first DARK BALL swap (Kurt, the case
  -- row, later the shrine) leans Selfless 1, once (tag ...:swap1).
  -- Trainer Journey's ethos-axis-two API counts each tag once; the
  -- counters here only stop us from minting new tags.  Ungated, pcall'd:
  -- without Trainer Journey nothing happens.
  local CLEANSE_KEY = "kanto_balls:cleanse"
  -- 0.9.16: Kurt opens Apricorn Farm's plots in Living with the Land
  -- (save.recipeUnlocks, CONTRACTS.md "kanto-balls-orchard-unlock").
  local ORCHARD_KEY = "kanto_balls:orchard"
  local function journeyLean(fnName, tag)
    local h = type(mod.find) == "function" and mod.find("trainer_journey")
    local api = h and h.exports and h.exports.trainer_journey
    local fn = type(api) == "table" and api[fnName]
    if type(fn) ~= "function" then return false end
    -- 0.9.14: true only when Journey took the call --
    -- applied, or a duplicate it already holds.  The counters below advance
    -- only then, so actions taken while Journey is off spend no tags.
    local ok, res = pcall(fn, 1, tag)
    return ok and type(res) == "table" and res.ok == true
  end
  local function leanDarkSwap()
    if mod.save:get("darkSwapLeaned") then return end
    if journeyLean("leanSelfless", "kanto_balls:dark_ball:swap1") then
      mod.save:set("darkSwapLeaned", true)
    end
  end
  -- The one DARK BALL -> ULTRA BALL trade outside the case (Kurt; later
  -- the shrine).  Pays FIRST, then takes the DARK BALL: a failed payout
  -- costs the player nothing.  Returns where the ULTRA went, or nil.
  local function cleanseOneDarkBall(save)
    local inv = save and save.inventory
    if not inv or (inv.DARK_BALL or 0) < 1 then return nil end
    local where = Overflow.give(mod, "ULTRA_BALL", 1)
    if not where then
      Runtime.reportError("kanto_balls", "DARK BALL cleanse: no room for the ULTRA BALL")
      return nil
    end
    Bag.remove(save, "DARK_BALL", 1)
    save.recipeUnlocks = type(save.recipeUnlocks) == "table" and save.recipeUnlocks or {}
    save.recipeUnlocks[CLEANSE_KEY] = true
    leanDarkSwap()
    return where
  end
  mod.exports._cleanseOneDarkBall = cleanseOneDarkBall  -- tests/hook_harness.lua

  -- 0.9.11 THE ILEX SHRINE also cleanses and teaches (2026-11-30).  Shadow Pokemon hosts the shrine and exports
  -- addShrineAction (shadow_pokemon 0.8.24 contract
  -- "Shrine action"; the NAME is still to be confirmed).  Our pages
  -- show BEFORE its purification flow.  Registered on game.ready because
  -- Shadow may load after us; ungated and pcall'd -- without Shadow
  -- Pokemon, Kurt and the case still do it.  available() is called twice
  -- (ready, then run), so run() re-checks by doing the trade itself.
  local SHRINE_ACTION = {
    id = "kanto_balls:cleanse",
    available = function(game)
      local inv = game and game.save and game.save.inventory
      return GEN2 and type(inv) == "table" and (inv.DARK_BALL or 0) >= 1 or false
    end,
    run = function(game)
      local save = game and game.save
      local unlocks = save and save.recipeUnlocks
      local taught = type(unlocks) == "table" and unlocks[CLEANSE_KEY] == true
      local where = cleanseOneDarkBall(save)
      if not where then return {} end   -- nowhere to put the ULTRA: nothing taken
      local pages = { "The DARK BALL's\nshell turned pale.", "It became an\nULTRA BALL!" }
      if not taught then pages[#pages + 1] = "You learned how to\nCLEANSE in a CASE." end
      if where == "pc" then pages[#pages + 1] = Overflow.LINE end
      return pages
    end,
  }
  mod.exports._shrineAction = SHRINE_ACTION  -- tests/hook_harness.lua
  if GEN2 then
    mod.events:on("game.ready", function()
      local h = type(mod.find) == "function" and mod.find("shadow_pokemon")
      local add = h and h.exports and h.exports.addShrineAction
      if type(add) == "function" then pcall(add, SHRINE_ACTION) end
    end)
  end

  if GEN2 then
    local DARK_DROP_IN = 10
    local ROCKET_CLASSES = {
      GRUNTM = true, GRUNTF = true, EXECUTIVEM = true, EXECUTIVEF = true,
    }
    local DARK_LINE = "The ROCKET dropped\na DARK BALL!"
    -- wBattleType values that are ordinary wild encounters
    -- (battle/gen2/Battle.lua: NORMAL 0, FISH 4, TREE 8).
    local PLAIN_TYPES = { [0] = true, [4] = true, [8] = true }

    -- Would one DARK BALL fit?  A dry run of the real Overflow.give against
    -- a COPY of every save table the Bag and the PC touch (engine v0.4.8
    -- Bag.lua:344-469, ItemPcMenu.lua:294-302: inventory, bagOrder,
    -- bagStacks, pcItems, pcOrder, pcStacks), so it answers exactly as the
    -- give would and changes nothing.
    local ROOM_KEYS = { "inventory", "bagOrder", "bagStacks", "pcItems", "pcOrder", "pcStacks" }
    local function deepCopy(t)
      if type(t) ~= "table" then return t end
      local c = {}
      for k, v in pairs(t) do c[k] = deepCopy(v) end
      return c
    end
    local function darkDropFits()
      local game = mod.game
      local save = game and game.save
      if not (save and game.data) then return false end
      local scratch = setmetatable({}, { __index = save })
      for _, k in ipairs(ROOM_KEYS) do scratch[k] = deepCopy(save[k]) end
      local ok, where = pcall(Overflow.give, { game = { save = scratch, data = game.data } },
        "DARK_BALL", 1)
      return ok and where ~= nil
    end
    mod.exports._darkDropFits = darkDropFits  -- tests/hook_harness.lua

    mod.events:on("battle.ended", function(p)
      local b = p and p.battle
      if p == nil or p.result ~= "win" or type(b) ~= "table" then return end
      if type(b.emit) ~= "function" or type(b.trainer) ~= "table" then return end
      if b.inBattleTowerBattle then return end
      local cls = b.trainer.classId or b.trainer.class
      if not ROCKET_CLASSES[cls] then return end
      -- 0.9.15:
      --  the drop is rolled only
      -- when a DARK BALL would fit, so a full PACK + full PC (possible only
      -- with VANILLA BAG LIMITS on) shows nothing and loses nothing.
      if not darkDropFits() then return end
      if love.math.random(DARK_DROP_IN) ~= 1 then return end
      local ok, where = pcall(Overflow.give, mod, "DARK_BALL", 1)
      if not ok or not where then
        Runtime.reportError("kanto_balls",
          "DARK BALL drop: " .. tostring(ok and "no room" or where))
        return
      end
      b:emit({ kind = "message", text = DARK_LINE })
      if where == "pc" then b:emit({ kind = "message", text = Overflow.LINE }) end
    end)

    -- WHICH WILD BATTLES ARE ORDINARY -- an allow-list, 0.9.10.
    --  0.9.7 flagged only World:startScriptedBattle, so a quest
    -- that starts its own wild battle with World:startBattle (Gloom
    -- Patrol's Telling Tales PIKABLU) counted as ordinary and turned
    -- Shadow.  Now a wild battle is ordinary ONLY if it starts inside one
    -- of the engine's own encounter rolls (engine v0.4.8 World.lua: grass
    -- and water, fishing bite, Headbutt, Sweet Scent -- every startBattle
    -- call in World.lua outside the contest, the tutorial, the Battle
    -- Tower and the script VM).  Anything a script or another mod starts
    -- is a story battle, with no field for that mod to remember to set.
    -- Battle.new emits battle.started synchronously inside startBattle,
    -- so the depth counter is live when the listener runs.
    local PLAIN_ENCOUNTERS = { "tryWildEncounter", "tryFishing",
      "updateFishing", "tryHeadbutt", "sweetScentEncounter" }
    local plainDepth = 0
    -- 0.9.12 (review): two engine encounters start their
    -- battle LATER, outside the call.  A fishing bite starts it from the
    -- "Oh! A bite!" text box's callback (engine v0.4.8 World.lua:5494-5503),
    -- and Rock Smash's RockMonEncounter only rolls the mon; the script's
    -- startbattle a few rows on starts it (CallAsm.lua:577-580).  Both set
    -- plainNext, which the very next wild battle.started takes (and clears).
    local plainNext = false
    mod.events:on("save.loading", function() plainNext = false end)
    local storyBattles = setmetatable({}, { __mode = "k" })
    local okW, World2 = pcall(require, "src.world.gen2.World")
    if okW and type(World2) == "table" then
      World2._kbDarkOriginals = World2._kbDarkOriginals or {}
      local stash = World2._kbDarkOriginals
      -- 0.9.7-0.9.9 wrapped startScriptedBattle; give it back (PC reload).
      if stash.startScriptedBattle then
        World2.startScriptedBattle = stash.startScriptedBattle
        stash.startScriptedBattle = nil
      end
      -- Leaves the depth right even if the encounter errors; passes every
      -- return value through (no table.pack: LuaJIT 5.1).
      local function leave(ok, ...)
        plainDepth = plainDepth - 1
        if not ok then error((...), 0) end
        return ...
      end
      for _, name in ipairs(PLAIN_ENCOUNTERS) do
        if stash[name] == nil then stash[name] = World2[name] end
        local orig = stash[name]
        if type(orig) == "function" then
          World2[name] = function(...)
            plainDepth = plainDepth + 1
            return leave(pcall(orig, ...))
          end
        end
      end
      -- Fishing: after the call, a bite that will start a battle is
      -- st.phase == "done" with st.wild still on the live fishing state.
      local fishing = World2.updateFishing
      if type(fishing) == "function" then
        World2.updateFishing = function(self, ...)
          local st = type(self) == "table" and self.fishing or nil
          local function after(...)
            if type(st) == "table" and st.phase == "done" and st.wild ~= nil then
              plainNext = true
            end
            return ...
          end
          return after(fishing(self, ...))
        end
      end
      -- Rock Smash: a mon was rolled when the answer is a species index > 0.
      if stash.rockMonEncounter == nil then stash.rockMonEncounter = World2.rockMonEncounter end
      local rock = stash.rockMonEncounter
      if type(rock) == "function" then
        World2.rockMonEncounter = function(...)
          local index = rock(...)
          if (tonumber(index) or 0) > 0 then plainNext = true end
          return index
        end
      end
    end

    mod.events:on("battle.started", function(p)
      local b = p and p.battle
      if type(b) ~= "table" or p.kind ~= "wild" then return end
      local bt = tonumber(p.battleType) or 0
      local plain = plainDepth >= 1 or plainNext
      plainNext = false
      if not plain or not PLAIN_TYPES[bt] then storyBattles[b] = true end
    end)

    local function darkAllowed(p)
      local mon = p.mon
      if type(mon) ~= "table" or mon.snagGuard then return false end
      if p.battle and storyBattles[p.battle] then return false end
      local data = mod.game and mod.game.data
      local def = data and data.pokemon and data.pokemon[mon.species]
      local rate = def and def.catchRate or 255
      return rate > LEGENDARY_RATE
    end
    mod.exports._darkAllowed = darkAllowed  -- read by tests/hook_harness.lua

    mod.events:on("pokemon.caught", function(p)
      if not (p and p.ball == "DARK_BALL") then return end
      -- Every DARK BALL catch leans, Shadow or not ;
      --  the first three only.
      local n = tonumber(mod.save:get("darkCatchLeans")) or 0
      if n < 3 and journeyLean("leanSelfInterested", "kanto_balls:dark_ball:catch" .. (n + 1)) then
        mod.save:set("darkCatchLeans", n + 1)
      end
      if not darkAllowed(p) then return end
      local shadow = type(mod.find) == "function" and mod.find("shadow_pokemon")
      local mark = shadow and shadow.exports and shadow.exports.markShadow
      if type(mark) ~= "function" then return end
      local ok, err = pcall(mark, p.mon, { source = "kanto_balls:dark_ball" })
      if not ok then
        Runtime.reportError("kanto_balls", "DARK BALL markShadow: " .. tostring(err))
      end
    end)
  end

  ----------------------------------------------------------------------
  -- CRYSTAL BALL REVIEW -- the catch is stored by vanilla first, then a
  -- quiet-frame screen shows the exact live record. RELEASE refunds the
  -- ball before removing that exact identity; any failed check keeps the
  -- Pokemon and reports visibly instead of guessing at a party/box slot.
  ----------------------------------------------------------------------
  local CrystalReview = {}
  CrystalReview.__index = CrystalReview

  local function fit(text, width)
    text = tostring(text or "")
    if #text <= width then return text end
    return text:sub(1, width)
  end

  local function locateCaught(game, wanted)
    local save = game and game.save
    if not (save and wanted) then return nil, "save or catch missing" end
    local hits = {}
    for i, mon in ipairs(save.party or {}) do
      if mon == wanted then
        hits[#hits + 1] = { kind = "party", list = save.party, slot = i }
      end
    end

    if GEN2 then
      for boxIndex = 1, ReviewBoxes.NUM_BOXES do
        local box = (save.boxes and save.boxes[boxIndex]) or {}
        for slot, mon in ipairs(box) do
          if mon == wanted then
            hits[#hits + 1] = { kind = "box", list = box,
              box = boxIndex, slot = slot }
          end
        end
      end
    else
      for boxIndex, box in ipairs(save.boxes or {}) do
        for slot, mon in ipairs(box) do
          if mon == wanted then
            hits[#hits + 1] = { kind = "box", list = box,
              box = boxIndex, slot = slot }
          end
        end
      end
    end

    if #hits ~= 1 then
      return nil, ("catch identity found %d times"):format(#hits)
    end
    return hits[1]
  end

  local function releaseCaught(screen)
    local game, mon = screen.game, screen.mon
    local where, why = locateCaught(game, mon)
    if not where then return false, why end
    suppressPurchaseTracking = true
    local addOk, refunded = pcall(Bag.add, game.save,
      "CRYSTAL_BALL", 1, game.data)
    suppressPurchaseTracking = false
    if not addOk then return false, "refund error: " .. tostring(refunded) end
    if not refunded then
      return false, "BALL pocket full"
    end

    -- (2026-11-14):
    --  the catch's held item comes back with the ball.
    -- No room for it = the release is refused and the Pokemon is kept,
    -- with the ball refund undone, so nothing is ever lost.
    local item = mon.item
    if item ~= nil and item ~= "" and item ~= "NO_ITEM" then
      suppressPurchaseTracking = true
      local itemOk, itemBack = pcall(Bag.add, game.save, item, 1, game.data)
      suppressPurchaseTracking = false
      if not (itemOk and itemBack) then
        Bag.remove(game.save, "CRYSTAL_BALL", 1, game.data)
        return false, itemOk and "item pocket full"
          or ("item refund error: " .. tostring(itemBack))
      end
    else
      item = nil
    end
    local function undoRefunds()
      Bag.remove(game.save, "CRYSTAL_BALL", 1, game.data)
      if item then Bag.remove(game.save, item, 1, game.data) end
    end

    -- Revalidate after the refund and before the irreversible step.
    if where.list[where.slot] ~= mon then
      undoRefunds()
      return false, "catch moved during review"
    end

    if GEN2 then
      local ok, removed
      if where.kind == "party" then
        ok, removed = ReviewBoxes.releaseFromParty(game.save, where.slot)
      else
        ok, removed = ReviewBoxes.release(game.save, where.box, where.slot)
      end
      if not ok or removed ~= mon then
        undoRefunds()
        return false, "engine release refused exact catch"
      end
    else
      local removed = table.remove(where.list, where.slot)
      if removed ~= mon then
        undoRefunds()
        if removed then table.insert(where.list, where.slot, removed) end
        return false, "release removed a different catch"
      end
    end
    return true, item
  end

  local function speciesDef(screen)
    local data = screen.game and screen.game.data
    return data and data.pokemon and data.pokemon[screen.mon.species]
  end

  local function moveLine(screen, move)
    if not move then return "-" end
    if type(move) == "string" then move = { id = move } end
    local data = screen.game and screen.game.data
    local def = data and data.moves and data.moves[move.id]
    local name = (def and def.name) or move.id or "-"
    local pp = tonumber(move.pp) or 0
    local maxPp = tonumber(move.maxPp)
    if not maxPp then
      local base = tonumber(def and def.pp) or 0
      local ups = tonumber(move.ppUps) or 0
      maxPp = base + ups * math.floor(base / 5)
    end
    return fit(name, 12), tostring(pp) .. "/" .. tostring(maxPp)
  end

  -- The front, drawn by the engine's own summary-page code
  -- (SummaryMenu:drawPic -> drawPicBlock, a 7x7 block at 0,0 with the pic
  -- padded in, through the species' palette, shiny row when shiny) on a
  -- stand-in that carries only the fields those methods read.  Gen 2 only;
  -- a failed require or draw leaves the block white, never an error.
  local SummaryMenuPic
  local function drawFront(screen)
    if SummaryMenuPic == nil then
      local ok, m = pcall(require, "src.ui.gen2.SummaryMenu")
      SummaryMenuPic = (ok and type(m) == "table") and m or false
    end
    if not SummaryMenuPic then return end
    if not screen.picProxy then
      local data = screen.game and screen.game.data or {}
      screen.picProxy = setmetatable({
        mon = screen.mon, game = screen.game, pokemon = data.pokemon,
        palettes = data.gen2Palettes, picCache = {},
      }, { __index = SummaryMenuPic })
    end
    local ok, err = pcall(SummaryMenuPic.drawPic, screen.picProxy)
    if not ok and not screen.picFailed then
      screen.picFailed = true
      Runtime.reportError("kanto_balls", "CRYSTAL front: " .. tostring(err))
    end
  end

  function CrystalReview.new(game, opts)
    local record = opts and opts.record or {}
    return setmetatable({
      game = game, mon = record.mon or {}, page = 1, choice = 1,
      armed = false, confirm = false, message = nil,
    }, CrystalReview)
  end

  function CrystalReview:close()
    if self.game and self.game.stack then self.game.stack:pop() end
  end

  function CrystalReview:update()
    if not self.armed then self.armed = true return end
    local input = self.game and self.game.input
    local pressed = function(key)
      return input and input.wasPressed and input:wasPressed(key)
    end
    if self.message then
      if pressed("a") or pressed("b") then self:close() end
      return
    end
    -- RELEASE asks through the game's YES/NO (YES first,
    -- as YesNoBox has it).  Only YES + A reaches releaseCaught, which is
    -- unchanged; NO + A and B both back out with nothing touched.
    if self.confirm then
      if pressed("up") or pressed("down") then
        self.yes = not self.yes
      elseif pressed("b") then
        self.confirm = false
      elseif pressed("a") then
        self.confirm = false
        if not self.yes then return end
        local ok, why = releaseCaught(self)
        if ok and why then
          -- the held item came back too (`why` is its id).
          self.message = { "Ball and item", "returned." }
        elseif ok then
          self.message = { "Ball returned.", "POKEMON released." }
        else
          Runtime.reportError("kanto_balls",
            "CRYSTAL release: " .. tostring(why))
          self.message = { "Release failed.", "POKEMON kept." }
        end
      end
      return
    end
    -- MOVES is a second page; B (or A) comes back to the question.
    if self.page == 2 then
      if pressed("a") or pressed("b") then self.page = 1 end
      return
    end
    if pressed("up") then
      self.choice = self.choice == 1 and 3 or self.choice - 1
    elseif pressed("down") then
      self.choice = self.choice == 3 and 1 or self.choice + 1
    elseif pressed("b") then
      self:close()
    elseif pressed("a") then
      if self.choice == 1 then
        self:close()
      elseif self.choice == 2 then
        self.confirm, self.yes = true, true
      else
        self.page = 2
      end
    end
  end

  -- Crystal View as a question, from Crystal's own parts.
  -- The front top left (7x7 at 0,0, as the summary page), name, level
  -- and shiny / gender beside it, "DVs/" and the five values under the
  -- picture; KEEP / RELEASE / MOVES in a box above the text box on the
  -- right, two rows apart; the question in the text box (rows 14 / 16).
  -- MOVES is a second page; RELEASE asks with the game's YES/NO box
  -- (MartMenu:drawYesNo, 6x5 at 14,7).
  local REVIEW_CHOICES = { "KEEP", "RELEASE", "MOVES" }

  function CrystalReview:draw()
    local mon = self.mon or {}
    local def = speciesDef(self) or {}
    local name = fit(mon.nickname or def.name or mon.species, 10)
    Chrome.clear()
    drawFront(self)
    Chrome.print(name, 8, 1)
    Chrome.print("<LV>" .. tostring(mon.level or 0), 8, 2)
    if GEN2 then
      local traits = {}
      -- 0.9.34 (REQUESTS 1220, review :2392): mon.shiny is the engine's
      -- answer once a shiny.roll hook has spoken (gen2/Mon.lua Mon.new,
      -- Mon.isShiny), and every other screen draws from it.  The DV
      -- pattern is only a fallback for a record that never got the field.
      local shiny = mon.shiny
      if shiny == nil then shiny = ReviewMon.vanillaShiny(mon.dvs or {}) end
      if shiny == true then
        traits[#traits + 1] = "SHINY"
      end
      local gender = mon.gender
        or ReviewMon.vanillaGender(def, mon.dvs or {})
      if gender and gender ~= "unknown" then
        traits[#traits + 1] = tostring(gender):upper()
      end
      Chrome.print(fit(table.concat(traits, " "), 12), 8, 3)
    end

    if self.page == 2 then
      Chrome.box(0, 7, 20, 11)
      Chrome.print("MOVES", 1, 8)
      Chrome.printRight("PP", 19, 8)
      for i = 1, 4 do
        local moveName, pp = moveLine(self, mon.moves and mon.moves[i])
        local y = 8 + i * 2
        Chrome.print(moveName, 1, y)
        if pp then Chrome.printRight(pp, 19, y) end
      end
      return
    end

    local d = mon.dvs or {}
    Chrome.print("DVs/", 1, 8)
    Chrome.print(("HP%02d AT%02d"):format(d.hp or 0, d.attack or 0), 1, 9)
    Chrome.print(("DF%02d SP%02d"):format(d.defense or 0, d.speed or 0), 1, 10)
    Chrome.print(("SC%02d"):format(d.special or 0), 1, 11)

    -- While RELEASE asks, its YES/NO takes the choices' place.
    if not self.confirm then
      Chrome.box(10, 5, 10, 7)
      for i, label in ipairs(REVIEW_CHOICES) do
        Chrome.print(label, 12, 4 + i * 2)
      end
      Chrome.cursor(11, 4 + self.choice * 2)
    end

    Chrome.box(0, 12, 20, 6)
    local lines
    if self.message then
      lines = self.message
    elseif self.confirm then
      lines = { "Release", name .. "?" }
    else
      lines = { "Keep " .. name .. "?" }
    end
    for i = 1, math.min(2, #lines) do
      Chrome.print(lines[i], 1, 12 + i * 2)
    end
    if self.confirm then
      Chrome.box(14, 7, 6, 5)
      Chrome.print("YES", 16, 8)
      Chrome.print("NO", 16, 10)
      Chrome.cursor(15, self.yes and 8 or 10)
    end
  end

  -- Registered on Gen 2 only, for the same reason the queue above is:
  -- CrystalReview:draw calls Chrome, which is nil on Gen 1.
  if GEN2 then
    mod.content.screens:register("KbCrystalReview", { new = CrystalReview.new })
  end

  local crystalPushFailed = false
  local function pushPendingCrystal(game)
    local record = pendingCrystal[1]
    if not record or record.game ~= game or crystalPushFailed then return false end
    local ok, err = pcall(Screens.push, game, "KbCrystalReview",
      { record = record })
    if not ok then
      crystalPushFailed = true
      Runtime.reportError("kanto_balls", "CRYSTAL screen: " .. tostring(err))
      return false
    end
    table.remove(pendingCrystal, 1)
    return true
  end

  -- The Gen 1 quiet-frame pusher is GONE, with gen1Quiet and the
  -- Game.update wrap that drove it.  The review is Gen 2 only now, so on
  -- Gen 1 that wrap ran every single frame to service a queue nothing
  -- can ever fill.  A live wrap on an engine method is not free and not
  -- risk-free; a dead one is all cost.

  ----------------------------------------------------------------------
  -- Mart shelves.
  --
  -- GEN 1: the first-party deep-registry mechanism, exactly as Custom
  -- Poke Balls by magalvao uses it.  __append extends the shelf.
  --
  -- One patch per clerk constant, with that clerk's WHOLE addition in a
  -- single __append: registry ops fold, so building the list first and
  -- appending once is safer than two patches racing on one field.
  --
  -- Constants are ROM-extracted, never guessable.  Every one below is
  -- verified present in BOTH tools/rom_manifest.json and
  -- rom_manifest_yellow.json -- Yellow renames objects on some maps, and
  -- a wrong constant fails SILENTLY (vanilla shelf, no error).
  ----------------------------------------------------------------------
  local SHELF = {
    "NEST_BALL", "HEAL_BALL", "MIRROR_BALL", "LUXURY_BALL",
  }
  if not GEN2 then SHELF[#SHELF + 1] = "FAST_BALL" end
  if CANON_BALLS then
    for _, id in ipairs({
      "QUICK_BALL", "TIMER_BALL", "NET_BALL", "DUSK_BALL",
      "REPEAT_BALL", "DREAM_BALL", "DIVE_BALL",
    }) do
      SHELF[#SHELF + 1] = id
    end
  end

  -- ROUND 2 (0.9.0): the ordinary shop balls join the same GREAT/ULTRA
  -- shelves.  SNEAK and FISHING have shops of their own (game.ready block
  -- below); under [DEV] CHEAP BALLS they ride every shelf too.  The craft
  -- balls are never sold.  TODO/CONFIRM: the drafts
  -- put BOOST/BOOMERANG/BOMB-BOMB/CHASE with a ball-smith NPC and FISHING
  -- with a shady angler; neither person exists yet, so these shelves are
  -- the phone-first stand-in.
  if GEN2 then
    for _, row in ipairs(ROUND2) do
      if row.shelf == "mart" or (CHEAP and row.shelf ~= "craft") then
        SHELF[#SHELF + 1] = row.id
      end
    end
  end

  -- [DEV] CHEAP BALLS exposes the development and quest-artifact balls.
  -- They remain registered with the flag off, but no ordinary shelf,
  -- recipe or gift can produce them.
  if CHEAP then
    -- Crystal's GS_BALL is a native story key item, not this mod's
    -- throwable test ball. Never sell or move that record to BALLS.
    if not NATIVE_GS_BALL then SHELF[#SHELF + 1] = "GS_BALL" end
    SHELF[#SHELF + 1] = "BEAST_BALL"
    SHELF[#SHELF + 1] = "CAGE_BALL"
    SHELF[#SHELF + 1] = "CRYSTAL_BALL"
    SHELF[#SHELF + 1] = "STRANGE_BALL"
    SHELF[#SHELF + 1] = "ORIGIN_BALL"
  end

  if not GEN2 then
    local function shelfPlus(extra)
      local out = {}
      for _, id in ipairs(SHELF) do out[#out + 1] = id end
      for _, id in ipairs(extra or {}) do out[#out + 1] = id end
      return out
    end

    local BALL_MARTS = {
      { map = "CeladonMart2F", const = "TEXT_CELADONMART2F_CLERK1",
        stock = SHELF },
      { map = "LavenderMart", const = "TEXT_LAVENDERMART_CLERK",
        stock = SHELF },
      -- Saffron sits at the foot of Silph Co., so the prototype is sold
      -- here and nowhere else (see the SILPH BALL note above -- temporary)
      { map = "SaffronMart", const = "TEXT_SAFFRONMART_CLERK",
        stock = shelfPlus({ "SILPH_BALL" }) },
      { map = "FuchsiaMart", const = "TEXT_FUCHSIAMART_CLERK",
        stock = SHELF },
      { map = "CinnabarMart", const = "TEXT_CINNABARMART_CLERK",
        stock = SHELF },
      { map = "IndigoPlateauLobby", const = "TEXT_INDIGOPLATEAULOBBY_CLERK",
        stock = SHELF },
    }

    for _, row in ipairs(BALL_MARTS) do
      mod.content.text_pointers:patch(row.map, {
        [row.const] = { mart = { __append = row.stock } },
      })
    end

    -- MOON BALL is sold at PEWTER MART -- the last mart BEFORE Mt. Moon,
    -- so you can buy them on the way in rather than after.  Note this is
    -- one of the early POKE_BALL-only marts that Custom Poke Balls
    -- deliberately leaves alone; only this single ball is added there.
    mod.content.text_pointers:patch("PewterMart", {
      TEXT_PEWTERMART_CLERK = { mart = { __append = { "MOON_BALL" } } },
    })
  end

  ----------------------------------------------------------------------
  -- GEN 2 shelves + pockets, at game.ready.  What this depends on is an
  -- ORDERING, not a line number: Game2:load populates data.gen2Marts and
  -- merges mod data BEFORE it emits game.ready.  (Cited as lines 904 and
  -- 1024 through 0.4.8; game.ready moved to 1006 in engine 0.1.79 with
  -- the ordering unchanged, which is exactly why the ordering is the
  -- thing to state.)
  --
  -- gen2Marts has NO registry yet ("new API surface rather than a
  -- routing change" -- docs/mod-api-gen2-compat.md), so this is a
  -- direct, presence-checked append to the table MartMenu reads
  -- (marts.lists[martId+1], MartMenu.inventory).  Discipline for
  -- touching a table we do not own: append only, never remove or
  -- reorder, and skip anything already present -- so vanilla stock,
  -- another mod's additions and a second game.ready in one process are
  -- all safe.  Move this onto the registry the release it exists.
  --
  -- Shelf policy mirrors Gen 1's "Great/Ultra marts": we stock only
  -- lists that already carry GREAT_BALL or ULTRA_BALL (mid-game and
  -- later), and the prototype only where ULTRA_BALL is sold.  Chosen by
  -- CONTENT rather than by mart id because the numeric mart ids come
  -- from the ROM's mart_constants order, which is not in the manifest
  -- to verify -- matching on what a shelf sells cannot mis-target.
  --
  -- [DEV] CHEAP BALLS widens that to EVERY mart on Gold (Violet,
  -- Cherrygrove, all of them), prototype included -- so a fresh Gold
  -- save can test the full set at the first counter it reaches,
  -- without playing to a Great-tier mart first.  Same flag, same
  -- rules: prices are already 1, and it takes a full quit + relaunch.
  ----------------------------------------------------------------------
  if GEN2 then
    mod.events:on("game.ready", function(p)
      local game = p.game
      local data = game and game.data
      if not data then return end

      -- pocket: the items schema has no such field, but Gold's bag and
      -- battle route on it (Bag.pocketOf, useItem's pocket == "BALL"),
      -- so stamp the MERGED record post-merge.  Without this the balls
      -- land in the ITEM pocket and cannot be thrown.
      for _, id in ipairs(BALL_IDS) do
        local def = data.items and data.items[id]
        if def and def.pocket == nil then def.pocket = "BALL" end
      end
      -- The case is a KEY ITEM, not a ball: its own pocket, and it must
      -- not eat one of the twelve ball slots.
      local caseDef = data.items and data.items[CASE_ID]
      if caseDef and caseDef.pocket == nil then
        caseDef.pocket = "KEY_ITEM"
      end
      -- 0.9.3: `tossable = false` at registration is NOT
      -- what Gen 2 reads.  On API 2 the items schema stores `tossable` as
      -- written (Schemas.lua items fields); only API 3's UnifiedContent maps
      -- it to `canToss` (UnifiedContent.lua:837-839).  The PACK's TOSS row
      -- (PackMenu:submenuRows) and the mart's sell gate
      -- (MartMenu:offerToSell) both read `canToss`, so the only case could
      -- be tossed or sold.  Stamp the field the cart's attributes use.
      if caseDef then caseDef.canToss = false end
      -- 0.9.9: no battle use.  With battleMenu unset the
      -- battle PACK offered USE and handed the case to the battle screen,
      -- which closed the PACK with Oak's "not the time".  ITEMMENU_NOUSE
      -- is what PackMenu:submenuRows reads in battle (engine v0.4.8
      -- PackMenu.lua:572): the case then shows QUIT only, like a key item
      -- the cart cannot use in battle.  Pokemon Channel stamps its binder
      -- the same way (nice_cards.lua:24).
      if caseDef then caseDef.battleMenu = "ITEMMENU_NOUSE" end

      local marts = data.gen2Marts
      local lists = marts and (marts.lists or marts)
      if type(lists) ~= "table" then
        -- never fail silently: no mart table means no shelves, and the
        -- player would otherwise just see vanilla marts with no clue
        Runtime.reportError("kanto_balls", "GEN2: mart table missing")
        return
      end

      local stocked = false
      for _, list in ipairs(lists) do
        if type(list) == "table" then
          local has = {}
          for _, id in ipairs(list) do has[id] = true end
          if CHEAP or has.GREAT_BALL or has.ULTRA_BALL then
            for _, id in ipairs(SHELF) do
              if not has[id] then
                list[#list + 1] = id
                has[id] = true
              end
            end
            if (CHEAP or has.ULTRA_BALL) and not has.SILPH_BALL then
              list[#list + 1] = "SILPH_BALL"
            end
            stocked = true
          end
        end
      end
      if not stocked then
        Runtime.reportError("kanto_balls", "GEN2: no ball shelf found")
      end

      -- ROUND 2 special shops, found by CONTENT like everything above (the
      -- numeric mart ids are not in the manifest to verify).  Read off the
      -- imported Crystal mart table, 2026-11-24:
      --   Goldenrod Underground herb shop  ENERGYPOWDER, ENERGY_ROOT,
      --                                    HEAL_POWDER, REVIVAL_HERB
      --   Mahogany Town, before and after the hideout
      --                                    TINYMUSHROOM + SLOWPOKETAIL /
      --                                    RAGECANDYBAR
      -- TODO/CONFIRM the herb shop's opening days on Crystal: whatever
      -- they are, the SNEAK BALL is sold when it is open.
      local special = {
        { shelf = "underground", has = { "REVIVAL_HERB" } },
        { shelf = "mahogany", has = { "SLOWPOKETAIL", "RAGECANDYBAR" } },
      }
      for _, sp in ipairs(special) do
        local found = false
        for _, list in ipairs(lists) do
          if type(list) == "table" then
            local has = {}
            for _, id in ipairs(list) do has[id] = true end
            local match = false
            for _, want in ipairs(sp.has) do
              if has[want] then match = true end
            end
            if match then
              found = true
              for _, row in ipairs(ROUND2) do
                if row.shelf == sp.shelf and not has[row.id] then
                  list[#list + 1] = row.id
                  has[row.id] = true
                end
              end
            end
          end
        end
        if not found then
          Runtime.reportError("kanto_balls",
            "GEN2: no " .. sp.shelf .. " shop found")
        end
      end
    end)
  end

  ----------------------------------------------------------------------
  -- ###  DEV SCAFFOLDING -- APRICORNS ON EVERY GEN 2 SHELF  ###
  --
  -- RESTORED at 0.8.5.  This shipped at 0.4.10 and was stripped at
  -- 0.4.25 as release prep, correctly at the time: it also sold the BALL
  -- CASE for a token price, which undercut Kurt the moment his handover
  -- started working.  The case is NOT on this shelf now -- his handover
  -- is device-confirmed on Crystal at 0.8.4 -- and the apricorns are
  -- what makes the craft tier testable at all.
  --
  -- WHY: every recipe spends apricorns, and the honest way to get one is
  -- to give Kurt a fruit and wait a real day, per apricorn.  That is not
  -- a test loop.  This puts all seven on every Gen 2 mart at 1 each.
  --
  -- Gated on [DEV] CHEAP BALLS rather than a switch of its own.  The
  -- original reason -- Gen 2 boots did not persist option changes, so
  -- every extra toggle cost a trip to a Red save -- was fixed engine-side
  -- and confirmed on device 2026-08-29.  It stays folded in anyway: one
  -- dev switch, everything dev.  Trivially separable if crafting work
  -- ever wants apricorns without cheap balls.
  --
  -- Gen 2 only: apricorns are Gen 2 items and Gen 1 has none at all,
  -- which is also why the craft tier is Gen 2-first.
  --
  -- Same discipline as the mart shelf above: presence-checked,
  -- append-only, and it never touches a list it did not find an entry to
  -- add to.  The price write mutates vanilla item records for the
  -- session, which is exactly why this is fenced and dev-gated.
  --
  -- Ids are the cart's own abbreviations (BLU/YLW/WHT/BLK/PNK, not
  -- BLUE/YELLOW/...), verified present in the imported Crystal item
  -- table as well as Gold's.
  ----------------------------------------------------------------------
  if GEN2 and CHEAP then
    local APRICORNS = {
      "RED_APRICORN", "BLU_APRICORN", "YLW_APRICORN", "GRN_APRICORN",
      "WHT_APRICORN", "BLK_APRICORN", "PNK_APRICORN",
    }

    mod.events:on("game.ready", function(p)
      local data = p.game and p.game.data
      if not data then return end

      local priced = 0
      for _, id in ipairs(APRICORNS) do
        local def = data.items and data.items[id]
        if def then
          def.price = 1
          priced = priced + 1
        end
      end

      local marts = data.gen2Marts
      local lists = marts and (marts.lists or marts)
      if type(lists) ~= "table" then
        Runtime.reportError("kanto_balls", "DEV APRI: no marts")
        return
      end
      local shelves = 0
      for _, list in ipairs(lists) do
        if type(list) == "table" then
          local has = {}
          for _, id in ipairs(list) do has[id] = true end
          for _, id in ipairs(APRICORNS) do
            if not has[id] and data.items and data.items[id] then
              list[#list + 1] = id
              has[id] = true
            end
          end
          shelves = shelves + 1
        end
      end
      -- Names what it did: "the shelf looks the same" must be
      -- distinguishable from "the option has not taken effect yet".
      Runtime.reportError("kanto_balls",
        ("DEV APRI %d/%d %dsh"):format(priced, #APRICORNS, shelves))
    end)
  end

  ----------------------------------------------------------------------
  -- THE BALL CASE -- crafting, and the mod's own front door.
  --
  -- WHY A CASE AND NOT KURT.  The `apricorns` registry is 1:1 and
  -- ROM-bound (event ids and a checkevent chain in maps/KurtsHouse.asm),
  -- so combinations are not expressible through it and retargeting one
  -- of Kurt's seven would REMOVE a canon ball.  We use none of it:
  -- apricorns are ordinary bag items, so taking them is Bag.remove,
  -- giving a ball is Bag.add, and the recipe table below is ours with no
  -- ROM index to respect.  Kurt keeps working, untouched, and two
  -- economies coexist.  Full reasoning in briefs/BALL_CASE.md.
  --
  -- THE ENTRY POINT, verified at engine 0.1.79 rather than assumed --
  -- it was the open question that nearly made this an NPC instead:
  --   PackMenu:useSelected (src/ui/gen2/PackMenu.lua:303) hands a field
  --   use to world:useFieldItem(row.id) (:332).  A truthy result closes
  --   the PACK; nil falls through to the vanilla refusals.
  --   World:useFieldItem (src/world/gen2/World.lua:4353) is a plain
  --   if-chain on item id and RETURNS NIL for anything it does not know.
  -- So the wrap below only ever claims an id the engine already answered
  -- nil for: every vanilla item keeps its behaviour.
  --
  -- GOLD ONLY for now.  Gen 1's bag has its own use path
  -- (src/ui/BagMenu.lua) which is not read yet, and there is nothing to
  -- craft on Gen 1 regardless -- apricorns are Gen 2 items.  The case
  -- item is therefore not registered on a Gen 1 boot at all, rather than
  -- registered and inert.  TODO/CONFIRM the Gen 1 route when the Gen 1
  -- acquisition design is settled.
  ----------------------------------------------------------------------
  -- (CASE_ID is declared up beside BALL_IDS -- see the note there.)

  -- Recipes are DATA, deliberately: adding one is a row, and the whole
  -- table is what a future Kurt tutorial, a recipe-discovery gate or a
  -- second front end reads.  `inputs` is item id -> count.
  --
  -- `learned` is reserved and unused today: every recipe is available
  -- immediately.  When Kurt teaches recipes it becomes the gate, and
  -- nothing else has to change.  TODO/CONFIRM.
  -- The craft tier, in ladder order: cheap utility first, specialists
  -- after.  Every recipe is MULTI-apricorn and most are mixed colours,
  -- which is the whole advantage of owning the table -- Kurt is
  -- strictly 1:1 and ROM-bound, so a tier of single-apricorn recipes
  -- would be Kurt with extra steps.
  --
  -- COSTED AGAINST REAL SUPPLY, not the dev shelf: seven apricorn trees
  -- on a daily refill, one colour each.  A 2-apricorn recipe is about
  -- two days and a 3-apricorn mixed one is a small project, so the tier
  -- stays playable on tree supply and an apricorn farm would make it
  -- comfortable rather than mandatory.
  --
  -- CRADLE alone costs FOUR.  It is the capstone, and the recipe IS the
  -- balance for a guaranteed catch -- do not add a further penalty to
  -- the ball to compensate.
  local RECIPES = {
    {
      id = "CATALYST_BALL",
      label = "CATALYST BALL",
      inputs = { GRN_APRICORN = 1, YLW_APRICORN = 1 },
      blurb = "Good on those that",
      blurb2 = "evolve by stone.",
    },
    {
      id = "DRIFT_BALL",
      label = "DRIFT BALL",
      inputs = { WHT_APRICORN = 1, YLW_APRICORN = 1 },
      blurb = "For the light and",
      blurb2 = "hard to pin down.",
    },
    {
      id = "SNARE_BALL",
      label = "SNARE BALL",
      inputs = { BLK_APRICORN = 2 },
      blurb = "Holds a sleeping",
      blurb2 = "or frozen one.",
    },
    {
      id = "KECLEON_BALL",
      label = "KECLEON BALL",
      -- Kecleon's own green and red, and the cheapest recipe in the
      -- tier -- now the tier's generalist rather than its novelty.
      inputs = { GRN_APRICORN = 1, RED_APRICORN = 1 },
      blurb = "A good ball that",
      blurb2 = "mimics its target.",
    },
    {
      id = "CRADLE_BALL",
      label = "CRADLE BALL",
      inputs = {
        WHT_APRICORN = 1, PNK_APRICORN = 1,
        GRN_APRICORN = 1, RED_APRICORN = 1,
      },
      blurb = "A fresh start for",
      blurb2 = "what it catches.",
    },
    {
      id = "ACE_BALL",
      label = "ACE BALL",
      inputs = { WHT_APRICORN = 1, BLU_APRICORN = 1 },
      learned = "route_aces:ace_ball",
      blurb = "Best on a target",
      blurb2 = "still at full HP.",
    },
    -- ROUND 2 (0.9.0): the Hisuian balls.  A ladder: each step up takes
    -- the ball below it as an INGREDIENT, which craft() already handles
    -- (inputs are plain item ids; Bag.remove takes a ball like an
    -- apricorn).  Recipes follow the drafts' suggestions except where one
    -- would have been identical to an existing row: FEATHER was WHT+BLU
    -- (= ACE) and is BLU x2; LEADEN was BLK x2 (= SNARE) and is BLK+GRN.
    -- Order matters for nothing but the list; it is the ladder order.
    {
      id = "FEATHER_BALL",
      label = "FEATHER BALL",
      inputs = { BLU_APRICORN = 2 },
    },
    {
      id = "WING_BALL",
      label = "WING BALL",
      inputs = { FEATHER_BALL = 1, WHT_APRICORN = 1 },
    },
    {
      id = "JET_BALL",
      label = "JET BALL",
      inputs = { WING_BALL = 1, BLU_APRICORN = 1, YLW_APRICORN = 1 },
    },
    {
      id = "LEADEN_BALL",
      label = "LEADEN BALL",
      inputs = { BLK_APRICORN = 1, GRN_APRICORN = 1 },
    },
    {
      id = "GIGATON_BALL",
      label = "GIGATON BALL",
      inputs = { LEADEN_BALL = 1, BLK_APRICORN = 1, GRN_APRICORN = 1 },
    },
  }
  -- 0.9.16 LIVING WITH THE LAND early rows (recipes approved
  -- 2026-12-02).  `early` = shown
  -- ONLY while the mode is on (recipeUnlocked), so with it off the list is
  -- today's to the row.  First in the list, in the order the mode opens
  -- them.  DRIFT keeps its existing row (WHT+YLW).  No ball id changes:
  -- the outputs are the game's own balls and our HEAL/NEST.
  if GEN2 then
    local EARLY_ROWS = {
      { id = "POKE_BALL",   label = "POKe BALL",   inputs = { RED_APRICORN = 1 }, early = true },
      { id = "HEAL_BALL",   label = "HEAL BALL",   inputs = { PNK_APRICORN = 1 }, early = true },
      { id = "NEST_BALL",   label = "NEST BALL",   inputs = { YLW_APRICORN = 1 }, early = true },
      -- PREMIER plus one more:
      -- NET BALL (2026-12-02).  NET exists only while CANON BALL SET owns it
      -- (registerBall under CANON_BALLS), so the row needs the item.
      { id = "PREMIER_BALL", label = "PREMIER BALL", inputs = { WHT_APRICORN = 1 }, early = true },
      { id = "NET_BALL",    label = "NET BALL",    inputs = { BLU_APRICORN = 1, GRN_APRICORN = 1 },
        early = true, needsItem = true },
      { id = "HEAVY_BALL",  label = "HEAVY BALL",  inputs = { BLK_APRICORN = 1 }, early = true },
      { id = "LURE_BALL",   label = "LURE BALL",   inputs = { BLU_APRICORN = 1 }, early = true },
      { id = "FRIEND_BALL", label = "FRIEND BALL", inputs = { GRN_APRICORN = 1 }, early = true },
    }
    for i = #EARLY_ROWS, 1, -1 do table.insert(RECIPES, 1, EARLY_ROWS[i]) end
  end
  -- 0.9.8 CLEANSE: 1 DARK BALL -> 1 ULTRA BALL, hidden until Kurt (or,
  -- later, the ILEX shrine) teaches it -- recipeUnlocks[CLEANSE_KEY],
  -- the same gate ACE BALL uses.  craft() already pays first and only
  -- then takes the DARK BALL.  `desc` and `made` override the panel and
  -- the "Made a X!" line, which assume the output is the label.
  if GEN2 then
    RECIPES[#RECIPES + 1] = {
      id = "ULTRA_BALL",
      label = "CLEANSE",
      inputs = { DARK_BALL = 1 },
      learned = CLEANSE_KEY,
      desc = "Trade a DARK BALL\nfor an ULTRA BALL.",
      made = { "Made an", "ULTRA BALL!" },
      cleanse = true,
    }
  end

  -- The tactical Balls, each followed by its "+" (overclocked) load: the
  -- same recipe plus one more CASING SCRAP. Outside Living with the Land they
  -- are open from the start; inside it they wait for Kurt like every
  -- non-early row.
  --
  -- INGREDIENTS ARE SLOTS, so they swap as other mods' items arrive. Each slot
  -- is { count, id, id, ... }: the FIRST id that is an item in the running
  -- game is the one the recipe asks for, read live every time the case looks
  -- (resolveSlots). The design wants a herb from The Table for LULL and AURA
  -- and ore from Johto Mining for SLAG; none is an item yet, so the game's own
  -- items stand in. When one exists, put its id at the FRONT of the slot and
  -- it takes over on any save with that mod installed; without the mod the
  -- stand-in still answers. A slot with no item in the game hides the row
  -- (FRS/EMB APRICORN belong to Apricorn Farm).
  local BOUNCE_BLUEPRINT = "kanto_balls:bounce_blueprint"
  if GEN2 then
    local TACTICAL_RECIPES = {
      { id = "SLAG_BALL", label = "SLAG BALL",
        slots = { { 1, "BLK_APRICORN" }, { 1, "HARD_STONE" } } },           -- ore: stand-in
      { id = "FLASH_BALL", label = "FLASH BALL",
        slots = { { 1, "YLW_APRICORN" }, { 1, "STARDUST" } } },
      { id = "LULL_BALL", label = "LULL BALL",
        slots = { { 1, "PNK_APRICORN" }, { 1, "GRN_APRICORN" } } },         -- herb: stand-in
      { id = "FROST_BALL", label = "FROST BALL", slots = { { 1, "FRS_APRICORN" } } },
      { id = "EMBER_BALL", label = "EMBER BALL", article = "Made an",
        slots = { { 1, "EMB_APRICORN" } } },
      -- Left out until Ball Guy's blueprint exists: hidden behind a recipe
      -- unlock nothing grants yet (save.recipeUnlocks contract, learnedOk).
      { id = "BOUNCE_BALL", label = "BOUNCE BALL", learned = BOUNCE_BLUEPRINT,
        slots = { { 1, "WHT_APRICORN" } } },
      { id = "AURA_BALL", label = "AURA BALL", article = "Made an", scrap = 0,
        slots = { { 1, "WHT_APRICORN" }, { 1, "HEAL_POWDER" } } },           -- herb: stand-in
    }
    -- The TECHNOLOGY each "+" Ball needs (Trainer Journey's skill), by
    -- strength. The row stays listed below it and says why (techOk).
    local TECH_NEED = { LULL_BALL = 25, AURA_BALL = 25, FLASH_BALL = 35, FROST_BALL = 35,
      EMBER_BALL = 35, BOUNCE_BALL = 35, SLAG_BALL = 50 }
    for _, t in ipairs(TACTICAL_RECIPES) do
      for _, oc in ipairs({ false, true }) do
        local slots = {}
        for _, s in ipairs(t.slots) do slots[#slots + 1] = s end
        local n = (t.scrap or 1) + (oc and 1 or 0)
        if n > 0 then slots[#slots + 1] = { n, SCRAP_ID } end
        local outId, outLabel = oc and (t.id .. "_OC") or t.id, oc and (t.label .. " OC") or t.label
        RECIPES[#RECIPES + 1] = {
          id = outId, label = outLabel, slots = slots, inputs = {}, learned = t.learned,
          made = { t.article or "Made a", outLabel .. "!" },
          tech = oc and TECH_NEED[t.id] or nil,
        }
      end
    end
    -- 0.9.32 capsules (REQUESTS 1511, table A lines 183-184).  0.9.33: one
    -- HOLLOW APRICORN alone makes each (Desk balls-capsule-inputs-1511).
    RECIPES[#RECIPES + 1] = { id = LURE_ID, label = "LURE CAPSULE", inputs = {},
      slots = { { 1, "HLW_APRICORN" } },
      made = { "Made a", "LURE CAPSULE!" } }
    RECIPES[#RECIPES + 1] = { id = CHIME_ID, label = "FILTER CHIME", inputs = {},
      slots = { { 1, "HLW_APRICORN" } },
      made = { "Made a", "FILTER CHIME!" } }
    -- Two first-craft milestones in both modes, using the same count
    -- as BALLMAKER. The middle ranks retain Kurt's early progression.
    RECIPES[#RECIPES+1]={id="REPEAT_BALL",label="REPEAT BALL",rank=1,
      slots={{1,"POKE_BALL"},{1,"WHT_APRICORN"}},inputs={},
      desc="Best if you caught\none like it."}
    RECIPES[#RECIPES+1]={id="BOOMERANG_BALL",label="BOOMERANG BALL",rank=4,
      slots={{2,"FEATHER_BALL"},{1,"GRN_APRICORN"}},inputs={},
      desc="It comes back if\nit misses."}
  end

  -- Fill recipe.inputs from its slots against the running game's items.
  -- Returns false when a slot has no item in this game.
  local function resolveSlots(recipe)
    local items = mod.game and mod.game.data and mod.game.data.items
    if not (items and items[recipe.id]) then return false end
    local inputs = {}
    for _, slot in ipairs(recipe.slots) do
      local pick
      for i = 2, #slot do
        if items[slot[i]] then pick = slot[i] break end
      end
      if not pick then return false end
      inputs[pick] = (inputs[pick] or 0) + slot[1]
    end
    recipe.inputs = inputs
    return true
  end

  -- The non-apricorn ingredients of a recipe (the ball a ladder step
  -- upgrades), sorted so the case draws them in a stable order.
  -- Every input that is not one of the seven tree colours (those draw in the
  -- case's two-column grid): a ladder Ball, CASING SCRAP, a hybrid Apricorn,
  -- HARD STONE and the like. Used for the "You need a ..." line.
  local TREE_COLOURS = { WHT_APRICORN = true, PNK_APRICORN = true, GRN_APRICORN = true,
    RED_APRICORN = true, YLW_APRICORN = true, BLK_APRICORN = true, BLU_APRICORN = true }
  local function ballInputs(recipe)
    local out = {}
    for id, need in pairs((recipe and recipe.inputs) or {}) do
      if not TREE_COLOURS[id] then
        out[#out + 1] = { id = id, need = need }
      end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
  end

  -- How many of `id` the bag holds.  save.inventory is a flat id->count
  -- map on both generations.
  local function rawHeld(save, id)
    local inv = save and save.inventory
    local n = inv and inv[id]
    return (type(n) == "number" and n) or 0
  end
  -- CASING SCRAP counts the OVERCLOCK CASINGS too (see OC_CASING_ID).
  local function held(save, id)
    if id == SCRAP_ID then return rawHeld(save, SCRAP_ID) + rawHeld(save, OC_CASING_ID) end
    return rawHeld(save, id)
  end
  -- Spend one recipe input. Scrap comes out of CASING SCRAP first, then
  -- OVERCLOCK CASING for whatever is left.
  local function takeInput(save, id, need)
    if id ~= SCRAP_ID then return Bag.remove(save, id, need) end
    local fromScrap = math.min(rawHeld(save, SCRAP_ID), need)
    if fromScrap > 0 then Bag.remove(save, SCRAP_ID, fromScrap) end
    if need - fromScrap > 0 then Bag.remove(save, OC_CASING_ID, need - fromScrap) end
  end

  ----------------------------------------------------------------------
  -- RECIPE LEARNING -- a read-only cross-mod contract.
  --
  -- A teaching mod writes save.recipeUnlocks[recipe.learned] = true.
  -- We never check which mod is installed and never create that table:
  -- the save field is the contract, so either side may ship first and an
  -- unlock earned earlier appears as soon as the Case next builds rows.
  -- SaveSerializer walks arbitrary keys recursively with no whitelist
  -- (src/core/SaveSerializer.lua:12-42), including keys containing `:`.
  ----------------------------------------------------------------------
  local function learnedOk(save, recipe)
    if not (recipe and recipe.learned) then return true end
    local unlocks = save and save.recipeUnlocks
    return type(unlocks) == "table" and unlocks[recipe.learned] == true
  end

  ----------------------------------------------------------------------
  -- 0.9.16 LIVING WITH THE LAND.  TMC Extras owns the
  -- switch (CONTRACTS.md "Living with the Land flag"): read UNGATED and at
  -- the moment we act, never cached -- the option flips on the OPTION screen
  -- at any time.  Absent mod, missing function or an error = OFF, and OFF is
  -- today's case exactly: the early rows are hidden and every other row
  -- answers as before.
  --
  -- With it ON and before Kurt's handover (caseGiven), the case is a
  -- BALLMAKER profession (design LIVING_WITH_THE_LAND_DESIGN.md section 4:
  -- "first-craft XP per unique ball type", 2026-12-02):
  --   start            POKE, HEAL, NEST, PREMIER, NET ("non smith player
  --                    starts with ability to make poke ball heal ball nest
  --                    ball" + "premier ball and add one more" -> "NET BALL")
  --   3 kinds made     HEAVY, LURE   (rank JOURNEYMAN)
  --   5 kinds made     FRIEND, DRIFT (rank BALLWRIGHT)
  --   POKE BALL SMITH  FRIEND and DRIFT from the start (design 4B)
  -- A kind counts once, on its FIRST craft (lwlFirstCrafts, a set); repeats
  -- never count.  Trainer Journey shows the profession (registerProfession /
  -- awardProfessionOnce, as Small Ball's SCOUT); the unlocks read our own
  -- set, so they work with Journey off and Journey catches up when on.
  -- Everything else waits for Kurt, who opens the whole book as today.
  ----------------------------------------------------------------------
  local function lwlOn()
    local ok, on = pcall(function()
      local h = type(mod.find) == "function" and mod.find("tmc_extras")
      local api = h and h.exports and h.exports.tmc_extras
      local fn = type(api) == "table" and api.livingWithTheLand
      if type(fn) ~= "function" then return false end
      return fn(mod.game)
    end)
    return ok and on == true
  end
  scrapUsable = function()
    local save = mod.game and mod.game.save
    if held(save, CASE_ID) <= 0 then return false end
    if mod.save:get("caseGiven") then return true end
    return not lwlOn()
  end
  -- The kinds needed for each rank, and what each rank opens.
  local EARLY_NEED = {
    POKE_BALL = 0, HEAL_BALL = 0, NEST_BALL = 0, PREMIER_BALL = 0, NET_BALL = 0,
    HEAVY_BALL = 3, LURE_BALL = 3,
    FRIEND_BALL = 5, DRIFT_BALL = 5,
  }
  local SMITH_HEAD_START = { FRIEND_BALL = true, DRIFT_BALL = true }
  local FIRST_CRAFTS_KEY = "lwlFirstCrafts"
  -- BALLMAKER (ranks and summary as shown, 2026-12-02).
  -- 0.9.17 (2026-12-03): BALLMAKER gets a
  -- 4th rank, MASTER BALL-SMITH, at 10 points.  Journey
  -- ranks from points against these thresholds at read time, so a save that
  -- already has points just gains the new top rank.
  local PROFESSION = {
    id = "ballmaker", name = "BALLMAKER", owner = "kanto_balls",
    summary = "TURNS FRUIT INTO BALLS.",
    thresholds = { 1, 3, 5, 10 },
    rankNames = { "APPRENTICE", "JOURNEYMAN", "BALLWRIGHT", "MASTER BALL-SMITH" },
  }
  -- Trainer Journey's career, read ungated ( proposes
  -- getCareer(); until Journey ships it, nobody gets the head start).
  local function isBallSmith()
    local ok, career = pcall(function()
      local h = type(mod.find) == "function" and mod.find("trainer_journey")
      local api = h and h.exports and h.exports.trainer_journey
      local fn = type(api) == "table" and api.getCareer
      return type(fn) == "function" and fn() or nil
    end)
    return ok and career == "POKE_BALL_SMITH"
  end
  local function firstCrafts()
    local v = mod.save:get(FIRST_CRAFTS_KEY)
    return type(v) == "table" and v or {}
  end
  local function distinctFirstCrafts()
    local n = 0
    for _, made in pairs(firstCrafts()) do if made == true then n = n + 1 end end
    return n
  end

  -- Trainer Journey's profession API, read ungated (Trainer-Journey
  -- main.lua registerProfession / awardProfessionOnce).  Absent or erroring
  -- = nothing shown; the unlocks above never depend on it.
  local function journeyApi()
    local h = type(mod.find) == "function" and mod.find("trainer_journey")
    local api = h and h.exports and h.exports.trainer_journey
    return type(api) == "table" and api or nil
  end
  local professionRegistered = false
  local function registerBallmaker()
    if professionRegistered then return true end
    local api = journeyApi()
    if not (api and type(api.registerProfession) == "function") then return false end
    local ok, res = pcall(api.registerProfession, PROFESSION)
    professionRegistered = ok and res ~= nil
    return professionRegistered
  end
  -- One point per kind, tagged per kind, so a repeat or a second call can
  -- never count twice.  Called after a first craft and on game.ready, so a
  -- save made while Journey was off catches up.
  -- 0.9.17 (2026-12-03): BALLMAKER runs
  -- for every player: no longer mode-only.  0.9.16 recorded
  -- first crafts with the mode off too (recordFirstCraft is unconditional),
  -- so a mode-off save gets its points on its next load.  The UNLOCK ladder
  -- (EARLY_NEED) stays a Living with the Land rule -- recipeUnlocked below.
  local function syncBallmaker()
    if not registerBallmaker() then return end
    local api = journeyApi()
    if type(api.awardProfessionOnce) ~= "function" then return end
    for id, made in pairs(firstCrafts()) do
      if made == true then
        pcall(api.awardProfessionOnce, PROFESSION.id, 1, "kanto_balls:ballmaker:" .. id)
      end
    end
  end
  local function recordFirstCraft(id)
    if type(id) ~= "string" then return end
    local done = firstCrafts()
    if done[id] then return end
    done[id] = true
    mod.save:set(FIRST_CRAFTS_KEY, done)
    syncBallmaker()
  end
  if GEN2 then
    -- 0.9.30 (REQUESTS 2255): game.ready runs on the boot save; CONTINUE
    -- adopts the real slot later and emits save.loaded, so sync there too.
    local function syncNow()
      local ok, err = pcall(syncBallmaker)
      if not ok then Runtime.reportError("kanto_balls", "BALLMAKER " .. tostring(err)) end
    end
    mod.events:on("game.ready", syncNow)
    mod.events:on("save.loaded", syncNow)
  end

  local function recipeUnlocked(save, recipe)
    if not recipe then return false end
    if not GEN2 then return learnedOk(save, recipe) end
    local on = lwlOn()
    if recipe.early and not on then return false end
    if recipe.needsItem then
      local items = mod.game and mod.game.data and mod.game.data.items
      if not (items and items[recipe.id]) then return false end
    end
    if recipe.slots and not resolveSlots(recipe) then return false end
    if not learnedOk(save, recipe) then return false end
    if recipe.rank then return distinctFirstCrafts()>=PROFESSION.thresholds[recipe.rank] end
    if not on or mod.save:get("caseGiven") then return true end
    if recipe.cleanse then return true end
    local need = EARLY_NEED[recipe.id]
    if need == nil then return false end
    if SMITH_HEAD_START[recipe.id] and isBallSmith() then return true end
    return distinctFirstCrafts() >= need
  end

  -- A "+" Ball's TECHNOLOGY level (recipe.tech). Read ungated: with Trainer
  -- Journey absent, its journey not yet made, or the read erroring, every
  -- row is open. Only a real points number below the level refuses.
  local function techOk(recipe)
    if not (recipe and recipe.tech) then return true end
    local ok, pts = pcall(function()
      local api = journeyApi()
      local fn = api and api.getSkill
      if type(fn) ~= "function" then return nil end
      local row = fn("technology")
      return type(row) == "table" and row.points or nil
    end)
    if not ok or type(pts) ~= "number" then return true end
    return pts >= recipe.tech
  end

  local function canCraft(save, recipe)
    -- Visibility is not security: keep the same gate here so another UI
    -- or future caller cannot craft a hidden recipe by reaching craft().
    if not recipeUnlocked(save, recipe) then return false end
    if not techOk(recipe) then return false end
    for id, need in pairs(recipe.inputs) do
      if held(save, id) < need then return false end
    end
    return true
  end

  -- Craft one.  Returns ok, reason.
  --
  -- THE ORDER MATTERS AND IS THE WHOLE POINT: the output is added FIRST,
  -- and the inputs are only consumed once that succeeded.  Bag.add
  -- refuses when the pocket is full (src/inventory/Bag.lua:107), and a
  -- naive consume-then-award would eat the apricorns and hand back
  -- nothing.  Test that path specifically -- it is the one that costs a
  -- player real materials if it is wrong.
  local function craft(save, data, recipe)
    if not (save and recipe) then return false, "no save" end
    if recipeUnlocked(save, recipe) and not techOk(recipe) then return false, "tech" end
    if not canCraft(save, recipe) then return false, "need more" end
    if Bag.add(save, recipe.id, 1, data) then
      for id, need in pairs(recipe.inputs) do
        takeInput(save, id, need)
      end
      return true
    end
    -- 0.9.13 (; also review lead 2974): the add can be
    -- refused only because the pocket is full of kinds, while using up the
    -- LAST of an input ball would free the very slot it needs (CLEANSE with
    -- one DARK BALL, WING with one FEATHER).  So: take the inputs, try
    -- again, and if it is still refused put every input back exactly.  The
    -- put-back always fits -- it returns the bag to the state it was just
    -- in -- and is checked anyway; a failure there is reported, never
    -- silent.
    -- Only when it can help: some input in the output's own pocket runs out.
    local okP, outPocket = pcall(Bag.pocketOf, recipe.id, data)
    local frees = false
    for id, need in pairs(recipe.inputs) do
      local okI, inPocket = pcall(Bag.pocketOf, id, data)
      if okP and okI and inPocket == outPocket and held(save, id) == need then frees = true end
    end
    if not frees then return false, "pack full" end
    -- The put-back restores a SNAPSHOT (counts, the bag's order list and
    -- its stack table), not Bag.add, so it cannot be refused and leaves
    -- the bag exactly as it was (engine v0.4.8 Bag.lua:443-469 keeps
    -- save.inventory, save.bagOrder and save.bagStacks).
    local function copy(t)
      if type(t) ~= "table" then return t end
      local c = {}
      for k, v in pairs(t) do c[k] = copy(v) end
      return c
    end
    local snap = { inventory = copy(save.inventory), bagOrder = copy(save.bagOrder),
                   bagStacks = copy(save.bagStacks) }
    for id, need in pairs(recipe.inputs) do
      takeInput(save, id, need)
    end
    if Bag.add(save, recipe.id, 1, data) then return true end
    -- IN PLACE: screens and callers hold these very tables.
    local function restore(key)
      local live, old = save[key], snap[key]
      if type(live) ~= "table" or type(old) ~= "table" then save[key] = old return end
      for k in pairs(live) do live[k] = nil end
      for k, v in pairs(old) do live[k] = v end
    end
    restore("inventory"); restore("bagOrder"); restore("bagStacks")
    return false, "pack full"
  end

  ----------------------------------------------------------------------
  -- BALL CASE STORAGE -- only the balls this mod owns.
  --
  -- Written to a specification
  -- and reviewed here.
  --
  -- WHY IT EXISTS: with the mod disabled its item ids stay in the save
  -- but nothing registers them, so they fall into the ITEMS pocket under
  -- raw names.  No mod can fix that from outside -- a disabled mod's
  -- entry chunk never runs and Loader:setEnabled emits no event -- so
  -- the player stows deliberately before switching off instead.
  --
  -- Apricorns are NOT stowed: they are ordinary vanilla items and look
  -- perfectly normal with the mod off.  The CASE is not stowed either --
  -- it is the container, and stowing it would strand the contents.
  ----------------------------------------------------------------------
  local STOWED_KEY = "stowed"

  local function stowedBalls()
    local value = mod.save:get(STOWED_KEY)
    if type(value) ~= "table" then return {} end
    return value
  end

  -- 0.9.3 (both outside reviewers): walk what is STOWED, not
  -- this boot's BALL_IDS.  BALL_IDS shrinks when CANON BALL SET is turned
  -- off or Custom Poke Balls loads, and a ball stowed under the bigger set
  -- went invisible and could not be taken back.  An id is returned only
  -- while SOME mod registers it (else it would land in the ITEM pocket
  -- under its raw name); one nobody registers stays in the case, still
  -- saved, and comes back when its owner does.
  local BALL_SET = {}
  for _, id in ipairs(BALL_IDS) do BALL_SET[id] = true end

  local function canReturn(id)
    if BALL_SET[id] then return true end
    local data = mod.game and mod.game.data
    return type(id) == "string" and data ~= nil and data.items ~= nil
      and data.items[id] ~= nil
  end

  local function stowedIds(stowed)
    local ids = {}
    for id, n in pairs(stowed or {}) do
      if type(n) == "number" and n > 0 and canReturn(id) then
        ids[#ids + 1] = id
      end
    end
    table.sort(ids)
    return ids
  end

  local function countStored(stowed)
    local total = 0
    for _, id in ipairs(stowedIds(stowed)) do total = total + stowed[id] end
    return total
  end

  local function countOwnedInBag(save)
    local total = 0
    for _, id in ipairs(BALL_IDS) do
      total = total + held(save, id)
    end
    return total
  end

  local function stowAll(save)
    if not save then return 0 end
    local stowed = stowedBalls()
    local moved = 0
    for _, id in ipairs(BALL_IDS) do
      local n = held(save, id)
      if n > 0 then
        -- Bag.remove maintains inventory AND bagOrder; never write
        -- save.inventory directly.
        Bag.remove(save, id, n)
        local old = stowed[id]
        if type(old) ~= "number" or old < 0 then old = 0 end
        stowed[id] = old + n
        moved = moved + n
      end
    end
    if moved > 0 then mod.save:set(STOWED_KEY, stowed) end
    return moved
  end

  local function takeBack(save, data)
    local stowed = stowedBalls()
    local before = countStored(stowed)
    if before == 0 or not save then return 0, before end

    -- 0.8.14 ( #1): a type that will not fit is SKIPPED, not
    -- the end of the walk -- one full stack used to leave every later type
    -- in the case.  Each type has its own stack, so a refusal for one says
    -- nothing about the next.
    local moved = 0
    for _, id in ipairs(stowedIds(stowed)) do
      local n = stowed[id]
      -- ONE AT A TIME, deliberately.  Bag.add refuses a whole quantity
      -- when the pocket is full or the stack would pass 99, so asking
      -- for the lot would return nothing when only some fit.  This
      -- returns everything that fits and leaves the exact remainder.
      --
      -- And it ADDS BEFORE IT DECREMENTS: the stow is only reduced once
      -- Bag.add has said yes.  The reverse order would eat the player's
      -- balls against a full pocket, which is the one failure here that
      -- costs something real.
      while n > 0 do
        if not Bag.add(save, id, 1, data) then break end
        n = n - 1
        moved = moved + 1
        if n > 0 then stowed[id] = n else stowed[id] = nil end
      end
    end

    mod.save:set(STOWED_KEY, stowed)
    return moved, countStored(stowed)
  end

  -- Forward-declared for the case; assigned once by the shared colour table
  -- below before any screen can draw. Do not duplicate the ball colours.
  local COLORS
  if GEN2 then
    -- The case itself.  A KEY ITEM: its own 25-slot pocket, so it costs
    -- nothing from the twelve ball slots this mod is already stretching.
    -- `pocket` is stamped post-merge with the balls (the items schema
    -- has no such field), just like pocket = "BALL".
    mod.content.items:register(CASE_ID, {
      id = CASE_ID, name = "BALL CASE", price = 2000, tossable = false,
      description = "Mix APRICORNS into\nnew kinds of ball.",
    })
    -- CASING SCRAP: an ordinary ITEM-pocket ingredient, never on a shelf.
    mod.content.items:register(SCRAP_ID, {
      id = SCRAP_ID, name = "CASING SCRAP", price = 0, tossable = true,
      description = "A cracked shell\nfor the BALL CASE.",
    })
    -- OVERCLOCK CASING: sold by Civic Zoning (Silph, Azalea), never on our
    -- shelves. Names per the Desk: OC CASING in 12 columns, OVERCLK CASING
    -- for TMC Extras' 14 (its NAMES.SPELL), fullName for the rest
    -- (exchange/decisions/2026-12-07-full-names-everywhere.md).
    mod.content.items:register(OC_CASING_ID, {
      id = OC_CASING_ID, name = "OC CASING", price = 400, tossable = true,
      description = "A Silph casing\nfor BALL crafts.",
      fullName = "OVERCLOCK CASING",
    })
    -- 0.9.32 CAPSULES (REQUESTS 1511; design too_much_balls-v0.1.md section
    -- 4 and table A; Desk balls-capsules-1511): used from the PACK on the
    -- overworld, one at a time.  LURE CAPSULE: the next 5 wild encounters
    -- lean to the route's rarer slots (and so its seasonal ones -- a
    -- season mod's table changes ride through the same roll).  FILTER
    -- CHIME: 250 steps in which a species already caught does not appear,
    -- unless it is shiny.  Using one while it runs fills it again.
    mod.content.items:register(LURE_ID, {
      id = LURE_ID, name = "LURE CAPSULE", price = 0, tossable = true,
      description = "Rarer POKeMON for\nthe next 5 finds.",
    })
    mod.content.items:register(CHIME_ID, {
      id = CHIME_ID, name = "FILTER CHIME", price = 0, tossable = true,
      description = "Keeps caught kinds\naway for 250 steps",
    })

    ------------------------------------------------------------------
    -- The screen.  Registered through the `screens` registry, which
    -- keeps its Gen 1 target on Gold (Schemas.lua:568-570), so
    -- Screens.push resolves a mod-owned screen on both generations.
    -- A screen is { new(game, opts), update(dt), draw() } plus
    -- isOpaque -- the shape src/ui/gen2/ScriptMenu.lua uses.
    ------------------------------------------------------------------
    local Chrome = require("src.ui.gen2.Chrome")
    local Screens = require("src.ui.Screens")

    local Case = {}
    Case.__index = Case
    Case.isOpaque = true
    Case.recipeOwner = "kanto_balls"
    function Case.workshop()
      local h=type(mod.find)=="function" and mod.find("road_craft_kit")
      local e=h and h.exports
      return e and type(e.openRecipe)=="function" and e or nil
    end
    function Case:news(history)
      local api=journeyApi()
      if api and type(api.showRecipeNews)=="function" then
        local ok,shown=pcall(api.showRecipeNews,self.game,self,history)
        return ok and shown
      end
    end
    -- A signed field receipt counts once in the same book as an ordinary
    -- Ball Case craft. Native balls qualify. Equipment and TMs never do.
    function mod.exports.syncFieldCrafts(g)
      if g~=mod.game or not g or not g.save or not g.data or not g.data.items then return end
      local e=Case.workshop()
      if not (e and type(e.fieldBallCrafts)=="function") then return end
      local ok,ids=pcall(e.fieldBallCrafts,g)
      if not ok or type(ids)~="table" then return end
      for _,id in ipairs(ids) do
        local item=type(id)=="string" and g.data.items[id]
        if item and id:sub(-5)=="_BALL" and Bag.pocketOf(id,g.data)=="BALL" then recordFirstCraft(id) end
      end
    end
    -- The same tests as the craft action, without charging or hiding plans
    -- for lack of supplies. Tech-locked plus versions become news only at
    -- their real threshold. The screen never needs a copy of Kurt's rules.
    function mod.exports.getKnownRecipes(g)
      if g~=mod.game or not (g and g.save and g.data and g.data.items and g.save.inventory) then return end
      local rank,made=0,distinctFirstCrafts()
      for i,n in ipairs(PROFESSION.thresholds) do if made>=n then rank=i end end
      local out={schema=1,station="BALL CASE",rank=rank,plans={}}
      if rawHeld(g.save,CASE_ID)<=0 then return out end
      for _,r in ipairs(RECIPES)do
        if g.data.items[r.id] and recipeUnlocked(g.save,r) and techOk(r) then
          out.plans[#out.plans+1]={id=r.id,name=r.label,
            tag=r.tech and ("TECH "..r.tech) or (r.learned and "PLAN" or nil)}
        end
      end
      return out
    end
    function Case:focusRecipe(id)
      if self.game.save~=self.save then return false end
      self:enter(nil)
      self.message,self.confirm,self.pages=nil,nil,nil
      for i,r in ipairs(self:rows()) do
        if r.recipe and r.recipe.id==id then self.index=i;self:rows();return true end
      end
      return false
    end
    function mod.exports.openRecipe(g,id,parent)
      if g~=mod.game or not g or not g.stack or not g.save or not g.world or not g.world.map
        or g.world.battleActive or g.stack:top()~=parent or rawHeld(g.save,CASE_ID)<=0 then return false end
      if parent and parent.returnOwner and parent.returnOwner.recipeOwner==Case.recipeOwner then
        g.stack:pop()
        return g.stack:top()==parent.returnOwner and parent.returnOwner:focusRecipe(id)
      end
      local box=Case.new(g)
      box.returnOwner=parent
      if not box:focusRecipe(id) then return false end
      -- StateStack:push invokes Case:enter(nil), which resets the cursor.
      g.stack:push(box)
      return box:focusRecipe(id)
    end
    for _,event in ipairs({"game.ready","save.loaded"})do
      mod.events:on(event,function()mod.exports.syncFieldCrafts(mod.game)end)
    end

    -- (0.8.12): Crystal's own parts, laid out like the Mart's
    -- buy list (src/ui/gen2/MartMenu.lua drawBuyList / drawDescription /
    -- drawYesNo).  Black on white, the game's cursor alone, no highlight
    -- bar.  The ONE colour on the screen is a short apricorn count, in
    -- the red UI Theme's VANILLA check uses for "short" (ui_theme
    -- lib/look.lua CRYSTAL.fail = 216,0,0).
    Case.short = { {255,255,255}, {255,255,255}, {255,255,255}, {216,0,0} }
    Case.apricorns = { "WHT", "PNK", "GRN", "RED", "YLW", "BLK", "BLU" }
    -- charmap.asm ▲ / ▼, the scrolling menu's own arrow tiles.
    Case.UP_ARROW = "\xe2\x96\xb2"
    Case.DOWN_ARROW = "\xe2\x96\xbc"

    function Case:readiness(recipe)
      local materials = math.huge
      for id, need in pairs(recipe.inputs) do
        materials = math.min(materials, math.floor(held(self.save, id) / need))
      end
      if materials < 1 then return "NEED APRICORNS", false end
      -- Read-only mirror of Bag.add's new-slot and 99-per-stack checks.
      -- Use LIVE helpers: this mod and its consumers grow pocket capacity.
      -- Award still goes through craft() and can refuse without spending.
      local ok, room = pcall(function()
        local pocket = Bag.pocketOf(recipe.id, self.data)
        local existing = self.save.inventory[recipe.id]
        if not existing and Bag.slots(self.save, self.data, pocket)
            >= Bag.capacity(self.data, pocket) then
          -- 0.9.13: using up the last of an input in the same pocket frees
          -- its slot, and craft() can then make exactly one.
          for id, need in pairs(recipe.inputs) do
            if held(self.save, id) == need and Bag.pocketOf(id, self.data) == pocket then
              return 1
            end
          end
          return 0
        end
        return math.max(0, 99 - (existing or 0))
      end)
      if not ok or type(room) ~= "number" then
        return "MATERIALS FOR " .. tostring(math.min(materials, 999)), true
      end
      if room < 1 then return "PACK FULL", false end
      return "CAN MAKE " .. tostring(math.min(materials, room)), true
    end

    function Case.rowKey(row)
      if not row then return nil end
      if row.recipe then return row.recipe.id end
      return row.kind .. ":" .. tostring(row.id or row.slot or "")
    end

    ------------------------------------------------------------------
    -- 0.9.29 KURT'S BENCH (REQUESTS 1603; developer via the Desk
    -- 2026-12-08 -- every answer here is theirs and LOCKED; design note in
    -- exchange/inbox/gemini-work-orders-2026-12-02/too_much_balls-v0.1.md):
    --   RE-SHELL   from the case ANYWHERE; only into a Ball you HOLD; costs
    --              that Ball (used up) + 500P; the old Ball is recycled,
    --              never returned (no cloning); never an egg.  Writes
    --              mon.caughtBall, the field Seals and Pokeball Colors read.
    --   BUY BALLS  only inside KURTS_HOUSE.  Each day 3 of Kurt's seven
    --              Apricorn Balls at 1500P, 1 of each, plus 1 of KECLEON /
    --              SNARE / CATALYST 2500P or CRADLE 3500P.  Refills at the
    --              engine's daily reset (save.dailyReset.day, the stamp the
    --              fruit trees use).
    -- Both texts are the approved ones, no speaker (Kurt may be across
    -- the room, and the people check wants a speaker beside you).
    ------------------------------------------------------------------
    local RESHELL_FEE = 500
    local KURT_SEVEN = { "LEVEL_BALL", "LURE_BALL", "MOON_BALL", "FRIEND_BALL",
                         "LOVE_BALL", "HEAVY_BALL", "FAST_BALL" }
    local KURT_SEVEN_PRICE = 1500
    local KURT_RARE = { { "KECLEON_BALL", 2500 }, { "SNARE_BALL", 2500 },
                        { "CATALYST_BALL", 2500 }, { "CRADLE_BALL", 3500 } }
    local STOCK_KEY = "kurtStock"
    -- PARK BALLS are the contest's own and go back at the gate.
    local NO_RESHELL = { PARK_BALL = true }
    Case.RESHELL_DONE = { { "New shell, same", "old partner." },
                          { "Your SEALS stay", "right on the lid." } }
    Case.SHELF_OPEN = { { "KURT's shelf:", "made by hand." },
                        { "New stock", "comes each day." } }

    local function moneyOf(save)
      local p = save and save.player
      return (p and type(p.money) == "number") and p.money or 0
    end

    local function stockRand(n)
      if love and love.math and love.math.random then return love.math.random(n) end
      return math.random(n)
    end

    -- Today's stock; a new engine day draws a fresh one.  No stamp yet
    -- (a save that never crossed a reset) keeps whatever was drawn.
    local function kurtStock(save)
      local t = save and save.dailyReset
      local day = type(t) == "table" and t.day or nil
      local s = mod.save:get(STOCK_KEY)
      if type(s) == "table" and type(s.items) == "table"
          and (day == nil or s.day == day) then
        return s
      end
      local pool = {}
      for i, id in ipairs(KURT_SEVEN) do pool[i] = id end
      local items = {}
      for _ = 1, 3 do
        items[#items + 1] = { id = table.remove(pool, stockRand(#pool)),
                              price = KURT_SEVEN_PRICE }
      end
      local r = KURT_RARE[stockRand(#KURT_RARE)]
      items[#items + 1] = { id = r[1], price = r[2] }
      s = { day = day, items = items }
      mod.save:set(STOCK_KEY, s)
      return s
    end
    mod.exports._kurtStock = kurtStock  -- tests/hook_harness.lua

    local function inKurtsHouse(game)
      local w = game and game.world
      if w and w.overworld then w = w:overworld() or w end
      return w and w.map and w.map.id == "KURTS_HOUSE" or false
    end

    function Case:itemName(id)
      local def = self.data and self.data.items and self.data.items[id]
      return (def and def.name) or (tostring(id):gsub("_", " "))
    end

    function Case:say(pages)
      self.message = pages[1]
      self.pages = {}
      for i = 2, #pages do self.pages[#self.pages + 1] = pages[i] end
    end

    function Case:enter(sub)
      self.sub = sub
      self.index, self.scroll, self.lastRows = 1, 0, nil
    end

    -- The Balls this Pokemon could move into: held, in the BALL pocket,
    -- not its own Ball, never a PARK BALL.  Sorted by name.
    function Case:shellChoices(mon)
      local out = {}
      for id, n in pairs((self.save and self.save.inventory) or {}) do
        if type(n) == "number" and n > 0 and not NO_RESHELL[id]
            and id ~= (mon and mon.caughtBall) then
          local ok, pocket = pcall(Bag.pocketOf, id, self.data)
          if ok and pocket == "BALL" then out[#out + 1] = id end
        end
      end
      table.sort(out, function(a, b) return self:itemName(a) < self:itemName(b) end)
      return out
    end

    function Case:reshell(slot, ball)
      local mon = self.save and self.save.party and self.save.party[slot]
      if not mon or mon.isEgg then return self:say({ { "It can't be", "moved." } }) end
      if held(self.save, ball) < 1 then
        return self:say({ { "You need a", self:itemName(ball) .. "." } })
      end
      if moneyOf(self.save) < RESHELL_FEE then
        return self:say({ { "You don't have", "enough money." } })
      end
      Bag.remove(self.save, ball, 1, self.data)
      self.save.player.money = moneyOf(self.save) - RESHELL_FEE
      mon.caughtBall = ball
      self:enter(nil)
      self:say(Case.RESHELL_DONE)
    end

    function Case:buy(entry)
      if not entry or (entry.sold or 0) >= 1 then return end
      if moneyOf(self.save) < entry.price then
        return self:say({ { "You don't have", "enough money." } })
      end
      if not Bag.add(self.save, entry.id, 1, self.data) then
        return self:say({ { "No room for it." } })
      end
      self.save.player.money = moneyOf(self.save) - entry.price
      local s = kurtStock(self.save)
      for _, it in ipairs(s.items) do
        if it.id == entry.id then it.sold = 1 end
      end
      mod.save:set(STOCK_KEY, s)
      self:say({ { "Bought a", self:itemName(entry.id) .. "!" } })
    end

    function Case:subRows()
      local rows = {}
      local sub = self.sub
      if sub.kind == "mon" then
        for i, mon in ipairs((self.save and self.save.party) or {}) do
          if not mon.isEgg then
            rows[#rows + 1] = { kind = "mon", slot = i,
              label = tostring(mon.nickname or mon.name or mon.species or "?") }
          end
        end
      elseif sub.kind == "ball" then
        local mon = self.save.party[sub.slot]
        for _, id in ipairs(self:shellChoices(mon)) do
          rows[#rows + 1] = { kind = "shell", id = id, label = self:itemName(id) }
        end
      elseif sub.kind == "buy" then
        for _, it in ipairs(kurtStock(self.save).items) do
          if (it.sold or 0) < 1 and self.data and self.data.items
              and self.data.items[it.id] then
            rows[#rows + 1] = { kind = "stock", id = it.id, entry = it,
                                label = self:itemName(it.id) }
          end
        end
      end
      rows[#rows + 1] = { kind = "back", label = "CANCEL" }
      return rows
    end

    function Case.new(game)
      local api=journeyApi()
      if api and type(api.observeRecipes)=="function" then pcall(api.observeRecipes,game) end
      local self = setmetatable({}, Case)
      self.game = game
      self.save = game and game.save
      self.data = game and game.data
      self.index = 1
      self.scroll = 0
      self.message = nil
      return self
    end

    -- Rows are now TAGGED, not bare recipes: CANCEL used to be virtual
    -- (index == #rows + 1) and the two new actions could not be told
    -- apart that way.  Anything reading a row must switch on `kind`.
    function Case:rows()
      local selectedKey = self.lastRows and Case.rowKey(self.lastRows[self.index])
      local rows = {}
      if self.sub then
        rows = self:subRows()
        if selectedKey then
          for i, row in ipairs(rows) do
            if Case.rowKey(row) == selectedKey then self.index = i break end
          end
        end
        self.index = math.max(1, math.min(self.index, #rows))
        self.lastRows = rows
        self.scroll = math.max(0, math.min(self.scroll, #rows - 4))
        if self.index <= self.scroll then self.scroll = self.index - 1 end
        if self.index > self.scroll + 4 then self.scroll = self.index - 4 end
        return rows
      end
      if Case.workshop() then
        rows[#rows+1]={kind="field",label="WORKSHOP"}
      end
      local journey=journeyApi()
      if journey and type(journey.showRecipeNews)=="function" then
        rows[#rows+1]={kind="recent",label="NEW PLANS"}
      end
      for _, recipe in ipairs(RECIPES) do
        -- Read the LIVE screen save every build: unlocks earned in this
        -- session appear immediately.  Locked recipes are hidden rather
        -- than greyed so a missing teaching mod never looks like a bug.
        if recipeUnlocked(self.save, recipe) then
          rows[#rows + 1] = { kind = "recipe", label = recipe.label,
                              recipe = recipe }
        end
      end
      rows[#rows + 1] = { kind = "reshell", label = "RE-SHELL" }
      if inKurtsHouse(self.game) then
        rows[#rows + 1] = { kind = "buy", label = "BUY BALLS" }
      end
      rows[#rows + 1] = { kind = "stow", label = "STOW ALL" }
      rows[#rows + 1] = { kind = "take",
        label = "TAKE BACK (" .. tostring(countStored(stowedBalls())) .. ")" }
      if #rows[#rows].label > 16 then rows[#rows].label = "TAKE BACK" end
      rows[#rows + 1] = { kind = "cancel", label = "CANCEL" }
      if selectedKey then
        for i, row in ipairs(rows) do
          if Case.rowKey(row) == selectedKey then self.index = i break end
        end
      end
      self.index = math.max(1, math.min(self.index, #rows))
      self.lastRows = rows
      self.scroll = math.max(0, math.min(self.scroll, #rows - 4))
      if self.index <= self.scroll then self.scroll = self.index - 1 end
      if self.index > self.scroll + 4 then self.scroll = self.index - 4 end
      return rows
    end

    -- The one place a ball is made from the case (moved out of update
    -- unchanged in 0.8.12 so the YES/NO can reach it).
    function Case:make(recipe)
      if self.game.save~=self.save then self:close();return end
      local ok, reason = craft(self.save, self.data, recipe)
      if ok then
        -- TWO lines, always.  The message box is 20 wide with
        -- borders, so 18 columns of text, and "Made a CATALYST
        -- BALL!" is 21 -- it soft-wrapped and scrolled on device.
        -- Splitting at the label keeps the longest craft line at
        -- 14 ("CATALYST BALL!") with room for a longer name later.
        self.message = recipe.made or { "Made a", recipe.label .. "!" }
        if recipe.cleanse then leanDarkSwap() end
        -- 0.9.16: first crafts open HEAVY and LURE in Living with the Land.
        -- Recorded whatever the mode, so turning it on later counts them.
        recordFirstCraft(recipe.id)
        self.afterCraft=true
      elseif reason == "pack full" then
        self.message = { "No room for it." }
      elseif reason == "tech" then
        self.message = { "Needs more", "TECHNOLOGY." }
      else
        -- A ladder step short of its ball names the ball (0.9.0); short
        -- of apricorns it says what it always said.
        local missing
        for _, b in ipairs(ballInputs(recipe)) do
          if held(self.save, b.id) < b.need then missing = b.id break end
        end
        if missing then
          local def = self.data and self.data.items and self.data.items[missing]
          local name = (def and def.name) or (missing:gsub("_", " "))
          self.message = { "You need a", name .. "." }
        else
          self.message = { "Not enough", "APRICORNS." }
        end
      end
    end

    function Case:close()
      local stack = self.game and self.game.stack
      if stack and stack.pop then stack:pop() end
    end

    function Case:update()
      local input = self.game and self.game.input
      if not input then return end
      -- A message box swallows the next press, the way every engine
      -- screen does it: read the result, then carry on.
      if self.message then
        if input:wasPressed("a") or input:wasPressed("b") then
          -- 0.9.29: a reply can run to more than one page (the bench's).
          self.message = self.pages and table.remove(self.pages, 1) or nil
          if not self.message and self.afterCraft then
            self.afterCraft=nil
            self:news(false)
          end
        end
        return
      end
      -- "Make this ball?" -- the game's YES/NO (MartMenu:drawYesNo), YES
      -- first as YesNoBox has it.  Only YES reaches craft(); NO and B
      -- spend nothing.  craft() itself is unchanged and still refuses
      -- without spending.
      if self.confirm then
        local c = self.confirm
        if input:wasPressed("up") or input:wasPressed("down") then
          c.choice = c.choice == 1 and 2 or 1
        elseif input:wasPressed("b") then
          self.confirm = nil
        elseif input:wasPressed("a") then
          self.confirm = nil
          if c.choice == 1 then
            if c.yes then c.yes() else self:make(c.recipe) end
          end
        end
        return
      end
      local rows = self:rows()
      if input:wasPressed("down") then
        -- #rows, not #rows + 1: CANCEL is a real row now.
        self.index = math.min(#rows, self.index + 1)
      elseif input:wasPressed("up") then
        self.index = math.max(1, self.index - 1)
      elseif input:wasPressed("b") then
        if self.sub then
          -- B from the Ball list goes back to the Pokemon list.
          if self.sub.kind == "ball" then self:enter({ kind = "mon" })
          else self:enter(nil) end
        else
          self:close()
        end
      elseif input:wasPressed("a") then
        local row = rows[self.index]
        if not row then return end

        if row.kind == "cancel" then
          return self:close()

        elseif row.kind == "back" then
          if self.sub and self.sub.kind == "ball" then self:enter({ kind = "mon" })
          else self:enter(nil) end

        elseif row.kind == "field" then
          local e=Case.workshop()
          if self.returnOwner and self.returnOwner.recipeOwner=="road_craft_kit" then
            self:close()
          elseif e and self.game.save==self.save then e.openRecipe(self.game,nil,self) end
        elseif row.kind == "recent" then
          if not self:news(true) then self.message={"No new plans yet.","Try a first craft."} end
        elseif row.kind == "reshell" then
          self:enter({ kind = "mon" })

        elseif row.kind == "buy" then
          self:enter({ kind = "buy" })
          self:say(Case.SHELF_OPEN)

        elseif row.kind == "mon" then
          local mon = self.save.party[row.slot]
          if #self:shellChoices(mon) == 0 then
            self:say({ { "You have no other", "BALL to use." } })
          else
            self:enter({ kind = "ball", slot = row.slot })
          end

        elseif row.kind == "shell" then
          local slot, ball = self.sub.slot, row.id
          self.confirm = { choice = 1, prompt = "Re-shell it?",
            yes = function() self:reshell(slot, ball) end }

        elseif row.kind == "stock" then
          local entry = row.entry
          self.confirm = { choice = 1, prompt = "Buy it?",
            yes = function() self:buy(entry) end }

        elseif row.kind == "recipe" then
          -- Ask only when it can be made; otherwise craft() refuses
          -- (spending nothing) and says why, exactly as before.
          -- 0.9.30 (REQUESTS 2255): a "+" Ball short of TECHNOLOGY is not
          -- ready either; craft() says why without a YES/NO first.
          local _, ready = self:readiness(row.recipe)
          if ready and techOk(row.recipe) then
            self.confirm = { recipe = row.recipe, choice = 1 }
          else
            self:make(row.recipe)
          end

        elseif row.kind == "stow" then
          local moved = stowAll(self.save)
          if moved > 0 then
            self.message = { "Stowed balls:", tostring(moved) }
          else
            self.message = { "Nothing to stow." }
          end

        elseif row.kind == "take" then
          if countStored(stowedBalls()) == 0 then
            self.message = { "The case is", "empty." }
          else
            local moved, remaining = takeBack(self.save, self.data)
            if remaining > 0 then
              self.message = { "No room for the", "rest." }
            else
              self.message = { "Took back:", tostring(moved) }
            end
          end
        end
      end
    end

    -- Four visible rows, scrolled explicitly: the old nine-row ceiling is
    -- gone. Costs/status live above the permanent two-line effect panel.
    -- the Mart's buy-list layout.  A cleared white field
    -- (BlankScreen), "BALL CASE" and the position top row, the rows two
    -- apart from row 3 (4 visible, ▲ / ▼ the scrolling menu's own), what
    -- the lit ball needs on row 11 (rows 10-11 for a four-apricorn
    -- ball), and every word the case says in the text box (0,12,20,6),
    -- lines on rows 14 and 16 as MartMenu's TEXT_Y / TEXT_LINE.
    function Case:draw()
      local rows = self:rows()
      Chrome.clear()
      Chrome.print("BALL CASE", 1, 1)
      Chrome.printRight(tostring(self.index) .. "/" .. tostring(#rows), 19, 1)
      for visible = 1, 4 do
        local i = self.scroll + visible
        local row = rows[i]
        if row then
          local y = 1 + visible * 2
          if i == self.index then Chrome.cursor(1, y) end
          Chrome.print(row.label, 2, y)
        end
      end
      if self.scroll > 0 then Chrome.print(Case.UP_ARROW, 18, 3) end
      if self.scroll + 4 < #rows then Chrome.print(Case.DOWN_ARROW, 18, 9) end

      local row = rows[self.index]
      local detail
      if row.kind == "recipe" then
        local recipe = row.recipe
        local needs = {}
        for _, colour in ipairs(Case.apricorns) do
          local id = colour .. "_APRICORN"
          local need = recipe.inputs[id]
          if need then
            local have = held(self.save, id)
            -- Engine stacks cap at 99. LOT is an explicit nonnumeric
            -- overflow label for imported/edited saves, never a fake count.
            local amount = have > 999 and "LOT" or tostring(math.floor(have))
            needs[#needs + 1] = { colour .. " " .. amount .. "/" .. tostring(need),
              have < need }
          end
        end
        -- CASING SCRAP sits in the grid as "SCRAP n/m" (10 columns at most),
        -- so a tactical recipe still fits rows 10-11 under the list.
        local scrapNeed = recipe.inputs[SCRAP_ID]
        if scrapNeed then
          local have = held(self.save, SCRAP_ID)
          needs[#needs + 1] = { "SCRAP " .. tostring(math.min(have, 99)) .. "/"
            .. tostring(scrapNeed), have < scrapNeed }
        end
        -- Two to a row; a four-apricorn ball (CRADLE) takes rows 10-11.
        -- 0.9.0: a ladder step's ball ingredient gets a whole row of its
        -- own ABOVE the apricorns ("FEATHER BALL 0/1" is 16 columns), so
        -- the apricorns still end on row 11.  With no ball ingredient this
        -- is exactly the old layout: 12 - ceil(n/2) == 11 - floor((n-1)/2).
        local balls = {}
        for _, b in ipairs(ballInputs(recipe)) do
          if b.id ~= SCRAP_ID then balls[#balls + 1] = b end
        end
        local top = 12 - math.ceil(#needs / 2) - #balls
        for n, b in ipairs(balls) do
          local have = held(self.save, b.id)
          local def = self.data and self.data.items and self.data.items[b.id]
          local name = (def and def.name) or (b.id:gsub("_", " "))
          local text = name .. " " .. tostring(math.min(have, 99)) .. "/"
            .. tostring(b.need)
          if have < b.need then
            Chrome.printThrough(text, 1, top + n - 1, Case.short)
          else
            Chrome.print(text, 1, top + n - 1)
          end
        end
        top = top + #balls
        for n, item in ipairs(needs) do
          local x, y = 1 + ((n - 1) % 2) * 9, top + math.floor((n - 1) / 2)
          if item[2] then
            Chrome.printThrough(item[1], x, y, Case.short)
          else
            Chrome.print(item[1], x, y)
          end
        end
        detail = {}
        -- 0.9.16: the early rows that make the game's own balls show the
        -- game's own item text (POKe, FRIEND, HEAVY, LURE BALL), "<NEXT>" being
        -- its line break; é written as e, this mod's spelling (POKeMON).
        local text = recipe.desc or BALL_DESC[recipe.id]
        if recipe.tech and not techOk(recipe) then
          text="TECH "..recipe.tech.." needed.\nOverclocked shell."
        end
        if not text and recipe.early then
          local def = self.data and self.data.items and self.data.items[recipe.id]
          local d = def and def.description
          if type(d) == "string" then
            text = d:gsub("<NEXT>", "\n"):gsub("\195\169", "e")
          end
        end
        for line in (text or ""):gmatch("[^\n]+") do
          detail[#detail + 1] = line
        end
      elseif row.kind == "field" then
        detail={"Trade supplies for","balls, TMs, gear."}
      elseif row.kind == "recent" then
        local made,rank=distinctFirstCrafts(),0
        for i,n in ipairs(PROFESSION.thresholds)do if made>=n then rank=i end end
        local nextRank=PROFESSION.thresholds[rank+1]
        detail={"BALLMAKER RANK "..rank,
          (nextRank and (made.."/"..nextRank) or made).." kinds. A LOG"}
      elseif row.kind == "stow" then
        Chrome.print("IN PACK " .. tostring(countOwnedInBag(self.save)), 1, 11)
        detail = { "Puts this mod's", "balls in the case." }
      elseif row.kind == "take" then
        Chrome.print("IN CASE " .. tostring(countStored(stowedBalls())), 1, 11)
        detail = { "Returns what fits", "to the PACK." }
      elseif row.kind == "reshell" then
        detail = { "Move a POKeMON to", "another BALL." }
      elseif row.kind == "buy" then
        detail = { "KURT's own BALLS,", "new each day." }
      elseif row.kind == "mon" then
        local mon = self.save.party[row.slot]
        local now = mon and mon.caughtBall
        if now then Chrome.print("IN " .. self:itemName(now), 1, 11) end
        detail = { "Pick a POKeMON." }
      elseif row.kind == "shell" then
        Chrome.print("FEE " .. tostring(RESHELL_FEE) .. "P", 1, 10)
        Chrome.print("HAVE " .. tostring(moneyOf(self.save)) .. "P", 1, 11)
        detail = { "Uses up the BALL", "and 500P." }
      elseif row.kind == "stock" then
        Chrome.print("PRICE " .. tostring(row.entry.price) .. "P", 1, 10)
        Chrome.print("HAVE " .. tostring(moneyOf(self.save)) .. "P", 1, 11)
        detail = {}
        local text = BALL_DESC[row.id]
        if not text then
          local def = self.data and self.data.items and self.data.items[row.id]
          local d = def and def.description
          if type(d) == "string" then text = d:gsub("<NEXT>", "\n"):gsub("\195\169", "e") end
        end
        for line in (text or ""):gmatch("[^\n]+") do detail[#detail + 1] = line end
      elseif row.kind == "back" and self.sub and self.sub.kind == "buy" and #rows == 1 then
        detail = { "Sold out today." }
      else
        detail = {}
      end

      Chrome.box(0, 12, 20, 6)
      local lines = (self.confirm and { self.confirm.prompt or "Make this ball?" })
        or self.message or detail
      for i = 1, math.min(2, #lines) do
        Chrome.print(lines[i], 1, 12 + i * 2)
      end
      if self.confirm then
        -- MartMenu:drawYesNo: a 6x5 box at (14,7).
        Chrome.box(14, 7, 6, 5)
        Chrome.print("YES", 16, 8)
        Chrome.print("NO", 16, 10)
        Chrome.cursor(15, self.confirm.choice == 1 and 8 or 10)
      end
    end

    mod.content.screens:register("KbBallCase", { new = Case.new })

    ------------------------------------------------------------------
    -- The wrap.  Stash-originals, never a sentinel: engine module
    -- tables live for the process, so a reload would otherwise keep an
    -- old wrapper live and make this version look inert.
    ------------------------------------------------------------------
    -- THE PUSH MUST BE DEFERRED BY A FRAME, and 0.4.11 learned why the
    -- hard way: it pushed inline and nothing happened at all.
    --
    -- PackMenu:useSelected takes a truthy result from useFieldItem and
    -- calls self:exitToField (src/ui/gen2/PackMenu.lua:353), which is
    -- `stack:clear()` -- and StateStack:clear is `while self:top() do
    -- self:pop() end` (src/core/StateStack.lua:56).  It empties the
    -- WHOLE stack, so a screen pushed during the call is torn down a
    -- moment later along with the pack.  Not a pop we could out-order:
    -- a loop that runs until the stack is empty cannot be beaten by
    -- pushing harder.
    --
    -- So: flag it here, and push after the frame's update has finished
    -- (Game2:update at src/core/Game2.lua:1081 drives the fixed step
    -- that runs the stack).  Pushing after vanilla's update also means
    -- the A press that opened the case is already consumed, so the case
    -- cannot immediately eat it as a selection.
    local pendingCase = false

    --------------------------------------------------------------------
    -- 0.9.32 CAPSULES (REQUESTS 1511).  Seams read at engine v0.4.9:
    -- PackMenu.useFieldRow takes "repel_used" as "show the game's own
    -- <used ITEM!> text and rebuild" (src/ui/gen2/PackMenu.lua), so no new
    -- line is needed for using one.  encounter.roll / encounter.species
    -- wrap World:rollEncounter (src/world/gen2/World.lua); ctx.kind "wild"
    -- is a step's roll ("script" is randomwildmon, "contest" the Bug
    -- Contest).  The shiny roll happens later, inside Mon.new, so the
    -- CHIME's "unless shiny" is decided there: Mon.new returning nil is
    -- "no encounter" (World:tryWildEncounter, `if not wild then`).
    --------------------------------------------------------------------
    local function useCapsule(world, itemId)
      local save = world and world.game and world.game.save
      if not (save and save.inventory and (save.inventory[itemId] or 0) > 0) then return nil end
      -- Bag.remove returns nothing (src/inventory/Bag.lua): check the count.
      local before = save.inventory[itemId] or 0
      Bag.remove(save, itemId, 1, world.game.data)
      if (save.inventory[itemId] or 0) >= before then return nil end
      if itemId == LURE_ID then
        mod.save:set(LURE_KEY, LURE_FULL)
      else
        mod.save:set(CHIME_KEY, CHIME_FULL)
        -- The design's two lines, after the PACK has closed and the world is
        -- quiet (pendingCoda; it waits again while any screen is open).
        local function coda()
          local g = mod.game
          if g and g.stack and g.stack.top and g.stack:top() ~= nil then
            pendingCoda = coda
            return
          end
          mod.world:queueScript({ { "text", CHIME_PAGES[1] }, { "text", CHIME_PAGES[2] } })
        end
        pendingCoda = coda
      end
      return "repel_used"
    end

    -- LURE: two rolls, keep the rarer slot.  Counted per wild roll that
    -- found a Pokemon.
    mod.hooks:wrap("encounter.roll", function(next_, tables, ctx)
      local enc = next_(tables, ctx)
      if not (enc and type(ctx) == "table" and ctx.kind == "wild") then return enc end
      local left = tonumber(mod.save:get(LURE_KEY)) or 0
      if left <= 0 then return enc end
      local second = next_(tables, ctx)
      if second and (tonumber(second.slot) or 0) > (tonumber(enc.slot) or 0) then enc = second end
      mod.save:set(LURE_KEY, left - 1)
      return enc
    end)

    -- CHIME: a caught species is marked here and dropped in Mon.new unless
    -- the mon it makes is shiny.  The mark lives for this step only.
    local chimeMark = nil
    mod.hooks:wrap("encounter.species", function(next_, enc, ctx)
      local out = next_(enc, ctx)
      chimeMark = nil
      if not (out and type(ctx) == "table" and ctx.kind == "wild") then return out end
      if (tonumber(mod.save:get(CHIME_KEY)) or 0) <= 0 then return out end
      local dex = mod.game and mod.game.save and mod.game.save.pokedex
      if type(dex) == "table" and type(dex.caught) == "table" and dex.caught[out.species] then
        chimeMark = out.species
      end
      return out
    end)
    do
      local Mon = require("src.battle.gen2.Mon")
      Mon._kbOriginals = Mon._kbOriginals or { new = Mon.new }
      local baseNew = Mon._kbOriginals.new
      Mon.new = function(data, species, level, opts, ...)
        local mark = chimeMark
        local mon = baseNew(data, species, level, opts, ...)
        if mark ~= nil and mark == species and type(opts) == "table" and opts.wild then
          chimeMark = nil
          if mon and not mon.shiny then return nil end
        end
        return mon
      end
    end
    mod.events:on("world.stepped", function()
      chimeMark = nil
      local n = tonumber(mod.save:get(CHIME_KEY)) or 0
      if n > 0 then mod.save:set(CHIME_KEY, n - 1) end
    end)
    mod.exports._capsules = { use = function(w, id) return useCapsule(w, id) end }   -- harness

    local World = require("src.world.gen2.World")
    World._kbOriginals = World._kbOriginals
      or { useFieldItem = World.useFieldItem }
    local vanillaUseFieldItem = World._kbOriginals.useFieldItem

    World.useFieldItem = function(self, itemId)
      if itemId == LURE_ID or itemId == CHIME_ID then
        return useCapsule(self, itemId)
      end
      if itemId ~= CASE_ID then
        return vanillaUseFieldItem(self, itemId)
      end
      if not self.game then return nil end
      pendingCase = true
      -- Truthy: the PACK closes, which is what we want -- the case
      -- opens over the overworld rather than on top of the bag.
      return "kb_ball_case"
    end

    -- 0.9.16 LIVING WITH THE LAND
    -- (2026-12-02): with the
    -- mode on, the BALL CASE is in the PACK on the first map the player is
    -- on, with one narrated line; switched on mid-save, on the next map.
    -- No vanilla NPC is taken over.  Checked once per MAP (a new map id, or
    -- the first quiet frame after a load), at a quiet world like the codas.
    -- Kurt's own handover still marks caseGiven when he gets there (he sees
    -- the case already carried, as with the dev shelf) and opens the book.
    local EARLY_CASE_LINE = "A BALL CASE was\nput in your PACK."
    local lwlLastMap = nil
    local reportedEarlyCase = false
    -- The Living with the Land start kit: enough Apricorns for a first POKe
    -- BALL and HEAL BALL, given once with the early case (or, for a save that
    -- already had the early case before this kit existed, on its next map
    -- before Kurt). Recorded per item, so a refusal retries only what is left
    -- and nothing is given twice. Bag first, then the PC.
    local START_KIT = { { "RED_APRICORN", 2 }, { "PNK_APRICORN", 2 } }
    -- 0.9.30 (REQUESTS 2255): the PC line goes into the CALLER's one script
    -- (rows), because a second queueScript in the same call is refused while
    -- the first page is open and the line was lost.
    local function giveStartKit(rows)
      local got = mod.save:get("lwlKit")
      if type(got) ~= "table" then got = {} end
      local toPc = false
      for _, pair in ipairs(START_KIT) do
        local item, n = pair[1], pair[2]
        if not got[item] then
          local ok, where = pcall(Overflow.give, mod, item, n)
          if ok and where then
            got[item] = true
            toPc = toPc or where == "pc"
          end
        end
      end
      mod.save:set("lwlKit", got)
      if toPc then rows[#rows + 1] = { "text", Overflow.LINE } end
    end

    local function giveEarlyCase(game)
      local map = game.world and game.world.map
      local id = map and map.id
      if id == nil or id == lwlLastMap then return false end
      lwlLastMap = id
      if not lwlOn() then return false end
      -- 0.9.30 (REQUESTS 2255): the kit retry comes BEFORE the caseGiven
      -- return, so a kit half-refused for room still arrives after Kurt's
      -- handover.  A finished kit is a no-op here.  A save past Kurt that
      -- never STARTED a kit (lwlKit unset, from before the kit existed)
      -- still gets none, as before.
      if mod.save:get("lwlCaseGiven")
          and not (mod.save:get("caseGiven") and type(mod.save:get("lwlKit")) ~= "table") then
        local rows = {}
        giveStartKit(rows)
        if #rows > 0 then mod.world:queueScript(rows) end
        return false
      end
      if mod.save:get("caseGiven") then return false end
      local save = game.save
      if not (save and save.inventory) then return false end
      if (save.inventory[CASE_ID] or 0) > 0 then
        mod.save:set("lwlCaseGiven", true)
        return false
      end
      if not Bag.add(save, CASE_ID, 1, game.data) then
        if not reportedEarlyCase then
          reportedEarlyCase = true
          Runtime.reportError("kanto_balls", "EARLY CASE: no room")
        end
        return false
      end
      mod.save:set("lwlCaseGiven", true)
      local rows = { { "text", EARLY_CASE_LINE } }
      giveStartKit(rows)
      mod.world:queueScript(rows)
      return true
    end
    earlyCaseReset = function() lwlLastMap = nil end

    local Game2 = require("src.core.Game2")
    Game2._kbOriginals = Game2._kbOriginals or { update = Game2.update }
    local vanillaGameUpdate = Game2._kbOriginals.update

    -- Once per return to a quiet world. When both stores refuse, the saved
    -- debt survives and closing the PACK or PC opens a new opportunity.
    local brushCheckedSave
    -- Brush Ricochet BERRIES and every CASING SCRAP picked up in battle.
    local OWED_ITEMS = { { "tacticalBrushOwed", "BERRY" }, { SCRAP_OWED, SCRAP_ID } }
    local function payBrushDrops()
      local toPc = false
      for _, pair in ipairs(OWED_ITEMS) do
        local key, item = pair[1], pair[2]
        local owed = mod.save:get(key) or 0
        while owed > 0 do
          suppressPurchaseTracking = true
          local ok, where = pcall(Overflow.give, mod, item, 1)
          suppressPurchaseTracking = false
          if not ok or not where then break end
          owed = owed - 1
          mod.save:set(key, owed)
          toPc = toPc or where == "pc"
        end
      end
      if toPc then mod.world:queueScript({ { "text", Overflow.LINE } }) end
    end

    Game2.update = function(self, dt)
      vanillaGameUpdate(self, dt)

      -- Deferred dialogue (Kurt's coda) waits for a QUIET WORLD, not
      -- merely the next frame.  World:busy() is the engine's own guard
      -- (src/world/gen2/World.lua:1444): it is true while the VM is
      -- running, a text box or choice box is up, an object is moving, a
      -- map setup is fading, and so on.  Firing into a busy world is
      -- what made the coda flash past -- the box went up while the
      -- player's A press from Kurt's own dialogue was still in flight,
      -- and was dismissed by it.
      if pendingCoda then
        local world = self.world
        if world and world.busy and not world:busy() then
          local fn = pendingCoda
          pendingCoda = nil
          local ok, err = pcall(fn)
          if not ok then
            Runtime.reportError("kanto_balls", "CODA " .. tostring(err))
          end
        end
      end

      -- A caught Pokemon has already passed through nickname/party/box
      -- flow by the time the world is quiet. Gen 2 has no overworld state
      -- on the stack during ordinary play, so an empty stack plus the
      -- engine's own World:busy() guard is the safe review seam.
      local crystalWorld = self.world
      local crystalStack = self.stack
      local crystalQuiet = self.phase == "play"
        and crystalWorld and crystalWorld.map
        and crystalWorld.busy and not crystalWorld:busy()
        and crystalStack and crystalStack.top and crystalStack:top() == nil
      if crystalQuiet and pushPendingCrystal(self) then return end
      if crystalQuiet and giveEarlyCase(self) then return end
      if not crystalQuiet then
        brushCheckedSave = nil
      elseif brushCheckedSave ~= self.save then
        brushCheckedSave = self.save
        payBrushDrops()
      end

      if not pendingCase then return end
      pendingCase = false
      local ok, err = pcall(Screens.push, self, "KbBallCase")
      if not ok then
        Runtime.reportError("kanto_balls", "CASE FAIL " .. tostring(err))
      end
    end
  end

  ----------------------------------------------------------------------
  -- KURT HANDS OVER THE BALL CASE.
  --
  -- Real content, not dev scaffolding: this is how the case is EARNED.
  -- The dev shelf still sells one until this is confirmed on a device.
  --
  -- HIS OWN LINES ARE UNTOUCHED.  On Gold, Kurt is a vanilla NPC whose
  -- talk runs the cart's decoded bytecode (npc.def.scriptKey ->
  -- Vm:start), and a Lua row list merged into gen2Scripts is explicitly
  -- not something that VM can run -- so the Gen 1 map_scripts takeover
  -- has no Gold equivalent and we do not attempt one.  Instead we wait
  -- for his script to FINISH (Vm:emitScriptEnded ->  "script.ended",
  -- src/script/gen2/Vm.lua:2245) and add a coda after it.  He says his
  -- piece; then he says ours.
  --
  -- THE GATE is the moment he GIVES you something, which is the rescue
  -- conversation itself.  See the long note below for how that was
  -- established and why the earlier badge gate was wrong.
  --
  -- Gold's rom manifest carries NO event-flag names at all (checked:
  -- every EVENT_ hit in it is a false positive inside HELD_PREVENT_*),
  -- and Gen 2 flags are numeric-only, so "the well is done" is not
  -- readable by name.  Reading the conversation instead needs no flag.
  --
  -- Kurt's script pool differs between Gold/Silver and Crystal, so the
  -- identity is resolved from the running game's KURTS_HOUSE object data
  -- rather than baking in a key observed on one ROM lineage.
  ----------------------------------------------------------------------
  if GEN2 then
    -- KURT'S SCRIPT KEYS -- PLURAL, and that is the whole of the 0.8.2
    -- fix.  His house holds TWO SPRITE_KURT objects in every Gen 2 game:
    -- index 1 at his counter and index 4 across the room.  0.8.0 asked
    -- for EXACTLY ONE candidate, found two everywhere, and resolved to
    -- nil -- so the handover was dead on Gold and Silver as well as
    -- Crystal, not only on Crystal as first reported.
    --
    -- Read off the imported map data rather than guessed:
    --   Gold      both objects carry "55:45e3" -- one key, two rows
    --   Crystal   index 1 is "63:6178", index 4 is "63:63bd"
    -- so neither "pick the only one" nor "pick a lineage's key" works.
    --
    -- Match ANY of his scripts instead.  Widening the identity does not
    -- widen the gate: the bag diff below is what decides the moment
    -- counted, and only the counter Kurt's post-rescue branch gives
    -- anything (Crystal 63:6178 -> 63:61bf, verbosegiveitem LURE BALL).
    -- The other Kurt script is small talk with no item in any branch.
    local KURT_SCRIPTS = {}
    local kurtIdentityReported = false

    -- 0.8.11: the 0.8.3 [ERRS] device probe (KURT_PROBE, off since the
    -- handover was device-confirmed on Crystal in 0.8.4) is removed per
    -- . It lives in git history (0.8.3-0.8.10) if a future
    -- engine bump needs it again.
    local function isKurtScript(ctx)
      local key = ctx and ctx.scriptKey
      return type(key) == "string" and KURT_SCRIPTS[key] == true
    end

    ----------------------------------------------------------------------
    -- THE RESCUE FLAG -- READ BY NAME, not derived.
    --
    -- EVENT_CLEARED_SLOWPOKE_WELL is what gates Kurt's gift, and the
    -- engine already ships its number:
    --   engine/src/core/gen2/FlagNames.lua:561  -> 43   (to v0.4.9;
    --   FlagIds.lua since v0.4.10 -- see 0.9.36 below)
    -- generated by tools/goldwalk/gen_flags.lua from pret/pokegold's own
    -- constants/event_flags.asm and checked against the ROM.
    --
    -- 0.8.4 through 0.8.9 DERIVED this number instead, by walking Kurt's
    -- decompiled script for a `checkevent` whose branch reached a give.
    -- Sixty lines of heuristic to rediscover a constant the engine names
    -- three directories away, and it got the answer WRONG twice on the
    -- way -- first event 53 (the gift already handed over), then only
    -- landing on 43 after a tie-break on branch depth. This repo's own
    -- rule covers it: never guess a ROM constant, READ it. That rule
    -- names rom_manifest.json for TEXT_ ids; FlagNames.lua is the same
    -- thing for event flags and I did not look for it.
    --
    -- Confirmed independently: Crystal's own extracted script has
    -- 63:6178 `checkevent 43` -> 63:61bf, the branch that hands over the
    -- LURE BALL. So 43 is right on both lineages, from two sources.
    --
    -- 0.9.36 (REQUESTS 2974): engine v0.4.10 DELETED FlagNames.lua
    -- (engine commit f9639595) and replaced it with FlagIds.lua, which
    -- reads the names out of the ROM import itself:
    --   FlagIds.events(game.data.gen2Constants)  -> name -> id
    --   engine/src/core/gen2/FlagIds.lua:22 (unchanged through v0.4.16)
    -- That is exactly how the engine's own world API resolves an EVENT_*
    -- name on Gen 2 (engine/src/mods/UnifiedWorld.lua:325-328). From
    -- 0.4.10 on, the old require failed, the [ERRS] row showed on every
    -- boot and the handover ran on the bag diff alone, so a save already
    -- past the LURE BALL got no case from Kurt. Same number, 43, from
    -- the engine's own fixture (tests/fixture_data/
    -- gen2_event_flag_order.lua: [44] in both lineages, 1-based).
    --
    -- The module is required at load; the NAME is resolved on game.ready,
    -- because the constants table belongs to the loaded game. pcall'd
    -- because a future engine could move it again, and a nil flag still
    -- falls through to the bag diff below rather than breaking the
    -- handover. A genuine miss reports once, not on every game.ready.
    local KURT_FLAG = nil
    local kurtFlagReported = false
    local okFlagIds, FlagIds = pcall(require, "src.core.gen2.FlagIds")
    local function resolveKurtFlag(data)
      local ids = nil
      if okFlagIds and type(FlagIds) == "table"
          and type(FlagIds.events) == "function" then
        local ok, map = pcall(FlagIds.events, data and data.gen2Constants)
        if ok and type(map) == "table" then ids = map end
      end
      local id = ids and ids.EVENT_CLEARED_SLOWPOKE_WELL
      if type(id) == "number" then
        KURT_FLAG = id
        return
      end
      KURT_FLAG = nil
      if not kurtFlagReported then
        kurtFlagReported = true
        Runtime.reportError("kanto_balls", "KURT flag name unresolved")
      end
    end

    -- TRUE once the well is done.  A missing flag, a missing overworld or
    -- a failed read all answer "no", which falls through to the bag diff
    -- rather than handing the case out on a bad read.
    local function rescueDone()
      if not KURT_FLAG then return false end
      local world = mod.world
      if not world or not world.getFlag then return false end
      local ok, value = pcall(world.getFlag, world, KURT_FLAG)
      return ok and value == true
    end

    mod.events:on("game.ready", function(p)
      KURT_SCRIPTS = {}
      local found = 0
      local firstKey = nil
      local data = p and p.game and p.game.data
      resolveKurtFlag(data or (mod.game and mod.game.data))
      local maps = data and data.gen2Maps
      local house = maps and maps.KURTS_HOUSE
      for _, obj in pairs((house and house.objects) or {}) do
        if obj and obj.sprite == "SPRITE_KURT"
            and type(obj.scriptKey) == "string" and obj.scriptKey ~= "" then
          if not KURT_SCRIPTS[obj.scriptKey] then
            found = found + 1
            firstKey = firstKey or obj.scriptKey
          end
          KURT_SCRIPTS[obj.scriptKey] = true
        end
      end
      if found > 0 then return end
      if not kurtIdentityReported then
        kurtIdentityReported = true
        Runtime.reportError("kanto_balls", "KURT identity: no scripts found")
      end
    end)

    -- WHEN THIS FIRES: the conversation in which KURT GIVES YOU
    -- SOMETHING.  That is the rescue conversation -- he hands over a
    -- LURE BALL for saving him from Slowpoke Well -- and it is exactly
    -- the moment wanted: his parting line on the way
    -- back, not the one on the way out.
    --
    -- HOW WE KNOW, from a probe on the running game (0.4.19, read off
    -- the PC rig's log) rather than from guessing.  His house object has
    -- ONE scriptKey for every story state, so script.ended alone cannot
    -- tell the branches apart -- but the two runs are unmistakable:
    --
    --   first meeting  … applymovement, DISAPPEAR object=2, end
    --                    (he walks out; gives nothing)
    --   the return     … writetext, promptbutton, VERBOSEGIVEITEM,
    --                    then a long checkevent/iftrue chain
    --                    (he hands over an item; he stays)
    --
    -- 0.4.14 gated on the HIVE badge as a stand-in for "the well is
    -- done" and that was simply wrong: a save can hold the badge while
    -- Kurt is still in his pre-well state, which is how the coda landed
    -- on the first meeting.  The badge and the interim skip-the-first
    -- counter are both gone -- this reads the actual story moment, so it
    -- needs no proxy and no `learned`-style bookkeeping.
    --
    -- WHY A BAG DIFF AND NOT THE OPCODE: watching for `verbosegiveitem`
    -- means keeping a `script.command` wrap installed forever, and
    -- Runtime.wantsHook("script.command") being true puts EVERY command
    -- of EVERY script in the game through the hooked path
    -- (src/script/gen2/Vm.lua:1747).  A snapshot of the bag on his
    -- script.started and a compare on script.ended costs nothing outside
    -- his conversation and answers the same question: did he give me
    -- something?
    --
    -- A later conversation where he hands over a finished apricorn ball
    -- also passes this test.  That is fine and deliberate: it is still
    -- post-rescue, the case is given once, and "Kurt gave you something"
    -- is the honest condition rather than a fragile guess at which gift.
    local kurtBag = nil

    mod.events:on("script.started", function(p)
      local ctx = p and p.ctx
      -- ONLY a Kurt run clears the snapshot, deliberately.  The old code
      -- wiped it on EVERY script.started, which meant any nested run
      -- during his conversation -- a MAPCALLBACK_OBJECTS rebuild fired by
      -- his own `disappear`, say, and his house HAS one in both lineages
      -- -- silently discarded the snapshot and the compare below then
      -- found nothing to compare.  A stale snapshot is harmless: every
      -- Kurt run takes a fresh one right here.
      if not isKurtScript(ctx) then return end
      kurtBag = nil
      if mod.save:get("caseGiven") then return end
      local save = mod.game and mod.game.save
      local inv = save and save.inventory
      if not inv then return end
      local snap = {}
      for id, n in pairs(inv) do snap[id] = n end
      kurtBag = snap
    end)

    mod.events:on("script.ended", function(p)
      local ctx = p and p.ctx
      if not isKurtScript(ctx) then return end
      local snap = kurtBag
      kurtBag = nil

      if not p.completed then return end
      if mod.save:get("caseGiven") then
        -- 0.9.8: KURT TEACHES THE CLEANSE
        -- (2026-11-30).  Once only: after
        -- he has taught it, the BALL CASE row does the trade.  Only in a
        -- conversation AFTER the case handover, so his two codas never
        -- share pendingCoda.  Gen 2 scripts have no yes/no, so carrying
        -- a DARK BALL to him is the ask.
        local save = mod.game and mod.game.save
        -- 0.9.24 (REQUESTS 1934 #2): a case handed over with Living with the
        -- Land OFF never wrote the orchard key, so turning the mode on later
        -- left Apricorn Farm's plots saying "Ask KURT" forever.  Any later
        -- talk with him opens them, as his handover would have.
        if save then
          save.recipeUnlocks = type(save.recipeUnlocks) == "table" and save.recipeUnlocks or {}
          save.recipeUnlocks[ORCHARD_KEY] = true
        end
        local unlocks = save and save.recipeUnlocks
        if GEN2 and save and not (type(unlocks) == "table" and unlocks[CLEANSE_KEY]) then
          local where = cleanseOneDarkBall(save)
          if where then
            pendingCoda = function()
              local rows = {
                { "text", "Hm? That ball...\nIt's a DARK BALL." },
                { "text", "Its shell steals\na POKeMON's heart." },
                { "text", "I'll clean it out.\nWatch closely." },
                { "text", "It's an ULTRA BALL\nnow. Take it." },
                { "text", "Now you can do it\nwith your CASE." },
              }
              if where == "pc" then rows[#rows + 1] = { "text", Overflow.LINE } end
              mod.world:queueScript(rows)
            end
          end
        end
        return
      end

      local game = mod.game
      local save = game and game.save
      if not save then return end

      -- The flag answers on its own, so a missing snapshot is only fatal
      -- on the fallback path.
      local rescued = rescueDone()
      if not rescued and not snap then return end

      -- FALLBACK: did anything in the bag go UP during his conversation?
      -- Checked before we add the case ourselves, so our own gift cannot
      -- be the thing that satisfies the test.
      local gained = false
      for id, n in pairs(save.inventory or {}) do
        if type(n) == "number" and n > ((snap and snap[id]) or 0) then
          gained = true
          break
        end
      end
      -- EITHER answers "is this the return from the well". The flag is the
      -- real condition and the one that works on a save already past the
      -- gift; the bag diff stays as the fallback for a ROM whose script
      -- the flag walk could not read.
      if not (rescued or gained) then return end
      -- 0.9.16 LIVING WITH THE LAND: the mode put the case in the PACK at
      -- the start, so this visit is where Kurt opens the rest
      -- (2026-12-02): more recipes, the apricorn farm, CHERISH.
      -- caseGiven opens the whole book; ORCHARD_KEY unlocks Apricorn Farm's
      -- plots (CONTRACTS.md "kanto-balls-orchard-unlock").  Keyed on the
      -- mode's own gift, not on the mode being on now.
      local lwlCase = mod.save:get("lwlCaseGiven") == true
      -- Already carrying one (the dev shelf, or a previous save): mark
      -- it done rather than handing over a second.
      if (save.inventory and save.inventory[CASE_ID]) and not lwlCase then
        mod.save:set("caseGiven", true)
        return
      end
      if lwlCase then
        save.recipeUnlocks = type(save.recipeUnlocks) == "table" and save.recipeUnlocks or {}
        save.recipeUnlocks[ORCHARD_KEY] = true
      elseif not Bag.add(save, CASE_ID, 1, game.data) then
        return
      end
      mod.save:set("caseGiven", true)

      -- A commemorative extra, only after the CASE itself is safely in
      -- hand.  Never blocks or undoes the KEY ITEM handover, and is tried
      -- once (caseGiven is already set), so a repeat conversation cannot
      -- duplicate it.  0.8.15 (overflow decision
      -- 2026-11-19): a full BALL pocket sends it to the PC with one line
      -- after his coda, where 0.8.14 dropped it.
      local cherishWhere = Overflow.give(mod, "CHERISH_BALL", 1)
      if not cherishWhere then
        Runtime.reportError("kanto_balls",
          "CHERISH BALL: PACK and PC both full, not given")
      end

      -- His coda, DEFERRED until the world is quiet -- see the drain in
      -- the Game2.update wrap above.  Queued rather than spoken here
      -- because script.ended fires while the VM is still unwinding and
      -- the player's A press is still in flight; both boxes went up and
      -- were dismissed instantly, which read on device as the lines
      -- "firing too fast".
      --
      -- WIDTH IS TWO LINES OF EIGHTEEN COLUMNS, and the first draft
      -- broke it badly: one line ran to 46 characters.  An over-length
      -- line does not clip -- TextBox soft-wraps it and the page then
      -- SCROLLS (src/render/TextBox.lua, MAX_COLS 18), which is the
      -- other half of what "too fast" looked like.  `\n` is the second
      -- line of a box; each row below is one box the player dismisses.
      pendingCoda = function()
        local rows = {
          { "text", "APRICORNS aren't\njust for my seven." },
          { "text", "Take this CASE and\nmix your own." },
        }
        -- Living with the Land lines, APPROVED 2026-12-02.
        if lwlCase then
          rows = {
            { "text", "So you've been\nmaking BALLS?" },
            { "text", "Then take the rest\nof my recipes." },
            { "text", "And the trees out\nback are yours." },
          }
        end
        if cherishWhere == "pc" then rows[#rows + 1] = { "text", Overflow.LINE } end
        mod.world:queueScript(rows)
      end
    end)
  end

  ----------------------------------------------------------------------
  -- SPORT BALL CONTEST PRIZE (0.9.28, REQUESTS 2138).  Five after every
  -- Bug-Catching Contest, win or lose.  bug_contest.scored is raised once
  -- per contest by the judging special (engine BugContest.runJudging,
  -- src/core/gen2/BugContest.lua:493 at v0.4.9), in the middle of the
  -- officer's results script, so the gift and his line wait for a quiet
  -- world through pendingCoda, as Kurt's codas do.  The balls are added in
  -- the coda, not here: a reload before the world goes quiet drops both
  -- the line and the gift (dropPending), never one without the other.
  ----------------------------------------------------------------------
  if GEN2 then
    local SPORT_PRIZE = 5
    mod.events:on("bug_contest.scored", function()
      pendingCoda = function()
        local where = Overflow.give(mod, "SPORT_BALL", SPORT_PRIZE)
        if not where then
          Runtime.reportError("kanto_balls", "SPORT BALL: PACK and PC both full, not given")
          return
        end
        local rows = {
          { "text", "Everyone gets a\nprize for trying!" },
          { "text", "Here are 5 SPORT\nBALLS. Keep them!" },
        }
        if where == "pc" then rows[#rows + 1] = { "text", Overflow.LINE } end
        mod.world:queueScript(rows)
      end
    end)
  end

  ----------------------------------------------------------------------
  -- Colors -- registered via pokeball_colors' registerColors(colors)
  -- export (Pokeball Colors >= 0.1.13).  It owns the absent-check --
  -- "only when the key is absent, so a user override wins" -- so we
  -- can't get that part wrong by hand-writing it here, and it logs a
  -- warning for any ball that registers no color at all (previously a
  -- silent default-red at the Center with no clue why).
  --
  -- Must run by game.ready: that's the same point Pokeball Colors reads
  -- exports.colors from for the very first draw, well before a Center
  -- or battle is reachable.
  --
  -- These colours are the GEN 1 throw palette.  Gold does not need them
  -- -- it draws a thrown ball from its own palette set, which is what
  -- the battleObjects rows and the ballPalette wrap below are for -- so
  -- on a Gold boot this registers colours nothing reads, harmlessly.
  --
  -- What is NOT harmless is the claim 0.4.0-0.4.6 made here, that a Gold
  -- boot skips pokeball_colors entirely.  It does not: Colors 0.1.22
  -- runs on Gold and paints the Pokemon Center heal machine, taking each
  -- ball's colour from ballPalette + battleObjects -- i.e. from the very
  -- registrations below -- so our balls are coloured at the Center with
  -- no coordination, and so is anything registered through
  -- exports.registerBallPalette.
  --
  -- Fallback: an older Pokeball Colors (pre-0.1.13) has exports.colors
  -- but no exports.registerColors.  Without the fallback, updating this
  -- mod would silently UN-color every ball for anyone who hasn't also
  -- updated Colors -- exactly the failure this helper exists to avoid.
  -- Drop the fallback once 0.1.13+ can be assumed.
  --
  -- SILPH BALL sets flicker = true, so its two colors swap during the
  -- throw (the Master/Ultra strobe) -- deliberate: it should look like
  -- a Master Ball with something wrong with it.
  ----------------------------------------------------------------------
  COLORS = {
    PREMIER_BALL = { body = { 240, 240, 240 }, accent = { 200,  48,  48 } },
    -- bright spring green, NOT the olive it used to be: at 132,172,84 it
    -- sat 5.9 dE from the native SAFARI BALL, which every player has
    NEST_BALL    = { body = {  80, 200, 128 }, accent = { 228, 204, 100 } },
    HEAL_BALL    = { body = { 232, 160, 196 }, accent = { 248, 238, 244 } },
    MIRROR_BALL  = { body = { 168, 180, 200 }, accent = { 244, 250, 255 } },
    SILPH_BALL   = { body = { 120,  88, 168 }, accent = {  96, 216, 200 } },
    -- SNARE: dark green trap, pale bone catch.  Confirmed on device.
    SNARE_BALL   = { body = {  56, 104,  72 }, accent = { 224, 216, 176 } },
    -- The craft tier.  DEVICE-CONFIRMED 2026-08-13 except ACE.
    -- CATALYST: the evolution flash IS the ball, with a stone-grey band.
    -- It was the other way round for one round and came back reading as
    -- DARK PURPLE next to CRADLE's light purple -- two purple balls, and
    -- adjacent rows in the case at that.  Same inversion the PREMIER
    -- BALL hit in 0.4.2: a colour on `accent` only shades the body, so
    -- grey body + magenta accent dithers to purple at sprite size.  The
    -- ball a player is meant to recognise goes on `body`.
    CATALYST_BALL = { body = { 200,  72, 208 }, accent = { 216, 216, 224 } },
    -- DRIFT: pale sky and cloud-white, as light as it reads.
    DRIFT_BALL   = { body = { 152, 200, 232 }, accent = { 248, 250, 252 } },
    -- KECLEON: the lizard's green with its red stripe -- but this is the
    -- FALLBACK only; in battle the ball takes its target's own palette,
    -- confirmed on device (pink on a SLOWPOKE, yellow on a PIKACHU).
    KECLEON_BALL = { body = {  72, 168,  96 }, accent = { 216,  72,  88 } },
    -- CRADLE: soft nursery lavender with a warm cream accent. Confirmed.
    CRADLE_BALL  = { body = { 184, 168, 216 }, accent = { 248, 232, 200 } },
    -- ACE: trophy blue under a gold band. TODO/CONFIRM on a real throw.
    ACE_BALL     = { body = {  56,  88, 176 }, accent = { 240, 192,  64 } },
    -- First-pass canon colours. TODO/CONFIRM each on a real device throw.
    LUXURY_BALL  = { body = {  32,  32,  40 }, accent = { 232, 192,  64 } },
    CHERISH_BALL = { body = { 224,  48,  56 }, accent = {  88,  24,  40 } },
    CAGE_BALL    = { body = {  48,  56,  72 }, accent = {  72, 208, 224 } },
    CRYSTAL_BALL = { body = { 176, 224, 248 }, accent = { 248, 252, 255 } },
    STRANGE_BALL = { body = { 160, 224, 176 }, accent = {  48, 152, 152 } },
    ORIGIN_BALL  = { body = { 208,  48,  48 }, accent = { 240, 192,  64 } },
  }
  if not GEN2 then
    COLORS.MOON_BALL = { body = {  60,  68, 128 }, accent = { 232, 208,  96 } }
    COLORS.FAST_BALL = { body = { 232, 148,  48 }, accent = { 248, 232, 152 } }
  end
  if CANON_BALLS then
    -- First-pass body/accent pairs. TODO/CONFIRM every one on device.
    COLORS.QUICK_BALL  = { body = { 72,176,232 }, accent = { 240,208, 64 } }
    COLORS.TIMER_BALL  = { body = {232,232,240 }, accent = { 200, 64, 72 } }
    COLORS.NET_BALL    = { body = { 72,160,176 }, accent = {  32, 72, 96 } }
    COLORS.DUSK_BALL   = { body = { 64,120, 72 }, accent = {  32, 40, 48 } }
    COLORS.REPEAT_BALL = { body = {232,176, 48 }, accent = { 208, 56, 56 } }
    COLORS.DREAM_BALL  = { body = {224,144,200 }, accent = { 120, 72,152 } }
    COLORS.DIVE_BALL   = { body = { 64,136,216 }, accent = { 176,224,248 } }
  end

  -- BEAST is registered on every boot, and GS is registered everywhere
  -- except Crystal, whose native story item owns that id. Their colours
  -- follow the same ownership boundary: Pokeball Colors 0.1.13+ warns
  -- about a registered ball carrying no colour, but we must not claim a
  -- colour for an item that belongs to the cart.
  do
    -- GS: the gold-and-silver ball, so gold body against a silver band.
    -- pale gold against silver.  The old 224,188,76 was 2.2 dE from
    -- Custom Poke Balls' LEVEL BALL and 14.6 from the native ULTRA --
    -- lifting the value clears both, and reads more "gold AND silver".
    if not NATIVE_GS_BALL then
      COLORS.GS_BALL = { body = { 248, 224, 160 }, accent = { 216, 220, 228 } }
    end
    -- BEAST: Ultra Beast livery -- deep blue with the yellow flash.
    -- near-black navy under the yellow flash.  At 44,72,148 it was 10.2
    -- dE from our own MOON BALL and crowded GREAT and SILPH too; dropping
    -- the value clears all three at once, because value contrast is what
    -- survives at this sprite size.
    COLORS.BEAST_BALL = { body = {  16,  24,  56 }, accent = { 244, 216,  72 } }
  end

  ----------------------------------------------------------------------
  -- GOLD BALL COLOURS -- the THROW is ours; the Center is Colors'.
  --
  -- Gen 1's colour problem does not exist on Gold: the engine resolves a
  -- per-ball palette from the cart's own data/battle_anims/ball_colors.asm
  -- (src/ui/gen2/BattleState.lua:2101 ballPalette -> startBallAnim's
  -- opts.ballPalette -> AnimObjects ballPal -> BattleAnimView:objPalette).
  -- That table (BALL_COLORS, :2041) is module-local and covers the eleven
  -- cart balls; anything else falls to PAL_BATTLE_OB_GRAY (:2054).  So on
  -- Gold our balls would all throw GREY without this block.
  --
  -- WHO OWNS WHAT ON GOLD, corrected at 0.4.7.  Pokeball Colors withdrew
  -- from Gen 2 at its 0.1.21, which is what 0.4.2-0.4.6 were written
  -- against; it CAME BACK at 0.1.22 and is an optional integration on
  -- both generations now.  The split is clean and the two halves do not
  -- overlap:
  --   THROW  (this block)  a ball's colour in battle, ours, because the
  --                        engine's ball -> palette table is module-local
  --                        and only a wrap can extend it.
  --   CENTER (Colors)      the balls on the heal machine, which Gold
  --                        draws all in one palette.  Colors reads each
  --                        ball's colour back out of ballPalette +
  --                        battleObjects -- the registrations right here
  --                        -- so our balls, and anything registered
  --                        through registerBallPalette, are covered with
  --                        no coordination and no second colour table.
  -- It also needs mon.caughtBall to know which ball to draw per slot;
  -- see THE MARK above for why we stand aside from that field.
  --
  -- So this mod still owns the wrap.  Declared in
  -- exports.owns.ballPalettesGen2, and registerBallPalette below is the
  -- door other ball mods use instead of installing a SECOND wrap on the
  -- same method -- chained wrappers would make load order decide the
  -- colour, and silently.  Colors reading our answer, rather than either
  -- side wrapping twice, is what keeps that true now that both mods are
  -- on Gold.
  --
  -- TWO HALVES, and only one of them has a registry:
  --   values  `palettes` routes to gen2Palettes and `battleObjects` is a
  --           first-class Gen 2 key (Schemas.lua:1660), so the rows go in
  --           through the normal registry with no wrap and no internals.
  --   mapping ball id -> palette NAME has no registry at all, so the
  --           method wrap below is the only route.  Watch for the engine
  --           routing a registry at BALL_COLORS, or reading a `color`
  --           field off the ball's own record -- either deletes this wrap.
  --
  -- ROW SHAPE, verified rather than assumed (the one thing the incoming
  -- brief could not confirm): a battleObjects row is FOUR colours, not
  -- two.  RomExtractorGen2:battleObjectPals reads 8 bytes = 4 colours per
  -- row (:492), and the shader takes pal0..pal3 indexed by the sprite's
  -- own shade, lightest to darkest (GbcPalette.lua:47-65).  The
  -- "OBJ rows carry two colours" note at Schemas.lua:729 is about sprite
  -- and mon-pic rows, not these.
  --
  -- So each row below is { highlight, light, main, outline }.  These are
  -- a FIRST PASS carried over from the Gen 1 body/accent pairs and they
  -- are NOT tuned against Gold's own ball palettes -- Gold's are the
  -- cart's six fixed rows, a different set from anything the Gen 1 strip
  -- tool measured, so tuning starts over and has to happen on device.
  -- TODO/CONFIRM every value here against a real Gold throw.
  ----------------------------------------------------------------------
  -- DEVICE-CONFIRMED, 0.4.2 test round: the THIRD entry (pal2) is the
  -- tone that reads as the ball's body -- Premier came back looking like
  -- a red-and-white Poke Ball because its pal2 was the red accent, while
  -- every ball whose pal2 was its body colour (Nest green, Heal pink,
  -- Mirror silver, Silph purple, Beast navy) read correctly.  So pal2 is
  -- the colour to pick first; pal1 is the lighter shading above it.
  local BALL_PALETTE_ROWS = {
    -- ALL WHITE, after seeing it on device: the
    -- Premier Ball's whole identity is being plain white, and putting
    -- the red band on pal2 made it read as an ordinary Poke Ball.  White
    -- body, light grey shading, black outline.
    PAL_KB_PREMIER = { {255,255,255}, {248,248,248}, {216,216,216}, {24,24,24} },
    PAL_KB_NEST    = { {255,255,255}, {140,230,170}, { 80,200,128}, {24,24,24} },
    PAL_KB_HEAL    = { {255,255,255}, {248,238,244}, {232,160,196}, {24,24,24} },
    PAL_KB_MIRROR  = { {255,255,255}, {244,250,255}, {168,180,200}, {24,24,24} },
    -- the prototype: Master-ball purple over its teal flash
    PAL_KB_SILPH   = { {255,255,255}, { 96,216,200}, {120, 88,168}, {24,24,24} },
    PAL_KB_SNARE   = { {255,255,255}, {224,216,176}, { 56,104, 72}, {24,24,24} },
    -- CATALYST: pal2 was the stone grey and it read DARK PURPLE against
    -- CRADLE's light purple on device.  The magenta is the body now, and
    -- pal1 is a lighter magenta -- the same shading relationship NEST and
    -- HEAL already use, rather than a contrasting tone that muddies it.
    PAL_KB_CATALYST = { {255,255,255}, {236,168,244}, {200, 72,208}, {24,24,24} },
    PAL_KB_DRIFT   = { {255,255,255}, {248,250,252}, {152,200,232}, {24,24,24} },
    PAL_KB_KECLEON = { {255,255,255}, {216, 72, 88}, { 72,168, 96}, {24,24,24} },
    PAL_KB_CRADLE  = { {255,255,255}, {248,232,200}, {184,168,216}, {24,24,24} },
    -- Third entry is the body tone. TODO/CONFIRM on a real Gold throw --
    -- ACE is the one craft ball still unseen, because it stays hidden
    -- until Route Aces unlocks the recipe.
    PAL_KB_ACE     = { {255,255,255}, {240,192, 64}, { 56, 88,176}, {24,24,24} },
    -- First-pass canon rows. Third entry is always the body tone.
    -- TODO/CONFIRM both on a real Gold throw.
    PAL_KB_LUXURY  = { {255,255,255}, {232,192, 64}, { 32, 32, 40}, {24,24,24} },
    PAL_KB_CHERISH = { {255,255,255}, {248,128,128}, {224, 48, 56}, {24,24,24} },
    PAL_KB_CAGE    = { {255,255,255}, { 72,208,224}, { 48, 56, 72}, {24,24,24} },
    PAL_KB_CRYSTAL = { {255,255,255}, {248,252,255}, {176,224,248}, {24,24,24} },
    PAL_KB_STRANGE = { {255,255,255}, {160,224,176}, { 48,152,152}, {24,24,24} },
    PAL_KB_ORIGIN  = { {255,255,255}, {240,192, 64}, {208, 48, 48}, {24,24,24} },
  }
  if CANON_BALLS then
    -- First-pass canon rows. TODO/CONFIRM every one on a real Gold throw.
    BALL_PALETTE_ROWS.PAL_KB_QUICK =
      { {255,255,255}, {240,208, 64}, { 72,176,232}, {24,24,24} }
    BALL_PALETTE_ROWS.PAL_KB_TIMER =
      { {255,255,255}, {255,255,255}, {232,232,240}, {24,24,24} }
    BALL_PALETTE_ROWS.PAL_KB_NET =
      { {255,255,255}, {128,216,224}, { 72,160,176}, {24,24,24} }
    BALL_PALETTE_ROWS.PAL_KB_DUSK =
      { {255,255,255}, {120,176,104}, { 64,120, 72}, {24,24,24} }
    BALL_PALETTE_ROWS.PAL_KB_REPEAT =
      { {255,255,255}, {248,216, 96}, {232,176, 48}, {24,24,24} }
    BALL_PALETTE_ROWS.PAL_KB_DREAM =
      { {255,255,255}, {248,200,232}, {224,144,200}, {24,24,24} }
    BALL_PALETTE_ROWS.PAL_KB_DIVE =
      { {255,255,255}, {176,224,248}, { 64,136,216}, {24,24,24} }
  end
  -- ball id -> palette name.  MOON and FAST are deliberately ABSENT: they
  -- are the cart's own Kurt balls on Gold and already get real colours
  -- there, which is what a Gold player expects them to look like.  We do
  -- not register those ids on Gold at all, and must not paint over them.
  local BALL_PALETTES = {
    PREMIER_BALL = "PAL_KB_PREMIER",
    NEST_BALL    = "PAL_KB_NEST",
    HEAL_BALL    = "PAL_KB_HEAL",
    MIRROR_BALL  = "PAL_KB_MIRROR",
    SILPH_BALL   = "PAL_KB_SILPH",
    SNARE_BALL   = "PAL_KB_SNARE",
    CATALYST_BALL = "PAL_KB_CATALYST",
    DRIFT_BALL   = "PAL_KB_DRIFT",
    KECLEON_BALL = "PAL_KB_KECLEON",
    CRADLE_BALL  = "PAL_KB_CRADLE",
    ACE_BALL     = "PAL_KB_ACE",
    LUXURY_BALL  = "PAL_KB_LUXURY",
    CHERISH_BALL = "PAL_KB_CHERISH",
    CAGE_BALL    = "PAL_KB_CAGE",
    CRYSTAL_BALL = "PAL_KB_CRYSTAL",
    STRANGE_BALL = "PAL_KB_STRANGE",
    ORIGIN_BALL  = "PAL_KB_ORIGIN",
  }
  if CANON_BALLS then
    BALL_PALETTES.QUICK_BALL  = "PAL_KB_QUICK"
    BALL_PALETTES.TIMER_BALL  = "PAL_KB_TIMER"
    BALL_PALETTES.NET_BALL    = "PAL_KB_NET"
    BALL_PALETTES.DUSK_BALL   = "PAL_KB_DUSK"
    BALL_PALETTES.REPEAT_BALL = "PAL_KB_REPEAT"
    BALL_PALETTES.DREAM_BALL  = "PAL_KB_DREAM"
    BALL_PALETTES.DIVE_BALL   = "PAL_KB_DIVE"
  end
  do
    -- GS: the pale cream carried over from Gen 1 did not read as GOLD on
    -- device (0.4.2 report), because on Gen 1 the pale value was there to
    -- clear a collision with the native ULTRA BALL -- a constraint Gold's
    -- palette set does not have.  So: a real saturated gold on pal2, with
    -- the silver as the lighter tone above it, which is the "gold AND
    -- silver" reading the ball is named for.
    if not NATIVE_GS_BALL then
      BALL_PALETTE_ROWS.PAL_KB_GS =
        { {255,255,255}, {232,236,240}, {224,168, 32}, {24,24,24} }
    end
    BALL_PALETTE_ROWS.PAL_KB_BEAST =
      { {255,255,255}, {244,216, 72}, { 16, 24, 56}, {24,24,24} }
    if not NATIVE_GS_BALL then BALL_PALETTES.GS_BALL = "PAL_KB_GS" end
    BALL_PALETTES.BEAST_BALL = "PAL_KB_BEAST"
  end
  -- ROUND 2 (0.9.0): body and accent are the drafts' balls.json pair, as
  -- recoloured on the real sprite in drafts-sheet.png.  Row shape as every
  -- row above: pal2 (third) is the body tone, pal1 the accent.  First pass,
  -- TODO/CONFIRM each on a real Crystal throw.  Gen 2 only, with the balls.
  if GEN2 then
    for _, row in ipairs(ROUND2) do
      local pal = "PAL_KB_" .. row.id:gsub("_BALL$", "")
      COLORS[row.id] = { body = row.body, accent = row.accent }
      BALL_PALETTE_ROWS[pal] = { {255,255,255}, row.accent, row.body, {24,24,24} }
      BALL_PALETTES[row.id] = pal
    end
  end

  if GEN2 then
    -- The values half: the documented Gen 2 shape for this registry is
    -- exactly patch(<context>, { <name> = <row> }) (Schemas.lua:1666).
    mod.content.palettes:patch("battleObjects", BALL_PALETTE_ROWS)

    -- The mapping half.  Stash-originals, never a sentinel: engine module
    -- tables live for the process, so a sentinel would keep an old
    -- wrapper live across a reload and make this version look inert.
    local BattleState2 = require("src.ui.gen2.BattleState")
    BattleState2._kbOriginals = BattleState2._kbOriginals
      or { ballPalette = BattleState2.ballPalette }
    local vanillaBallPalette = BattleState2._kbOriginals.ballPalette

    -- KECLEON BALL: the ball takes the TARGET's own colours.
    --
    -- No new art and no new palette data -- the engine already has a
    -- name for exactly this.  BattleAnimView:objPalette
    -- (src/ui/gen2/BattleAnimView.lua:95-99) special-cases
    -- PAL_BATTLE_OB_ENEMY and answers it with
    -- Palettes.monColors(enemy.species, enemy.shiny), which is the wild
    -- Pokemon's own battle palette -- SHINY INCLUDED, so a shiny target
    -- gets a shiny-coloured ball for free.
    --
    -- Guarded on there actually being an enemy, because ballPalette is
    -- not only called from the throw: pokeball_colors 0.1.22+ reads it
    -- to paint the Pokemon Center heal machine, where there is no
    -- battle at all.  Returning the enemy name there would resolve to
    -- nil and draw the ball unpaletted.  With no enemy in sight it
    -- falls back to its own green-and-red, which is also what a shelf
    -- or a bag icon should show.
    local KECLEON_ID = "KECLEON_BALL"

    BattleState2.ballPalette = function(self, itemId)
      if itemId == KECLEON_ID then
        local battle = self and self.battle
        local enemy = battle and battle.enemy
        if enemy and enemy.species then return "PAL_BATTLE_OB_ENEMY" end
      end
      local name = BALL_PALETTES[itemId]
      if name then return name end
      return vanillaBallPalette(self, itemId)
    end

    -- The door for other ball mods (Custom Poke Balls, snag_quest's SNAG
    -- BALL): claim a colour without a second wrap.  Call it at
    -- game.ready.  `row` is optional -- pass one to define a new palette
    -- name, omit it to point at a name that already exists (one of the
    -- cart's six, or one of ours).  Refuses to overwrite a ball this mod
    -- owns, and refuses to redefine a row someone else already defined,
    -- so the failure mode is "your call did nothing" rather than "your
    -- call silently recoloured someone else's ball".
    mod.exports.registerBallPalette = function(ballId, paletteName, row)
      if type(ballId) ~= "string" or type(paletteName) ~= "string" then
        return false
      end
      if OWNED[ballId] then return false end
      if row then
        local game = mod.game
        local set = game and game.data and game.data.gen2Palettes
          and game.data.gen2Palettes.battleObjects
        if not set then return false end
        if set[paletteName] == nil then set[paletteName] = row end
      end
      BALL_PALETTES[ballId] = paletteName
      return true
    end
  end

  mod.events:on("game.ready", function()
    local pbc = mod.find("pokeball_colors")
    if not (pbc and pbc.exports) then return end
    if pbc.exports.registerColors then
      pbc.exports.registerColors(COLORS)
      return
    end
    -- fallback for Pokeball Colors < 0.1.13 (no helper yet)
    if not pbc.exports.colors then return end
    for id, c in pairs(COLORS) do
      if not pbc.exports.colors[id] then
        pbc.exports.colors[id] = c
      end
    end
  end)

  ----------------------------------------------------------------------
  -- Superseded-mod notice.  example_balls was renamed to kanto_balls at
  -- 0.2.0, and a rename is not something the engine can redirect: the id
  -- IS the identity.  LauncherMods.installFromRelease passes
  -- expectId = modId and installZip refuses a zip whose manifest id
  -- differs (LauncherMods.lua:689), so an example_balls listing can never
  -- serve a kanto_balls download.
  --
  -- Worse, nothing stops both being installed: different ids install to
  -- different folders ("mods/" .. manifest.id), so a player who never
  -- removed the old one is silently running two mods that register
  -- overlapping balls.  The manifest now declares example_balls in
  -- `conflicts`, which the launcher surfaces in the install confirmation
  -- -- but that only helps someone installing today.  This catches the
  -- ones who already have both, and reportError is the only channel that
  -- exists on iOS.
  ----------------------------------------------------------------------
  if mod.find("example_balls") then
    Runtime.reportError("kanto_balls",
      "OLD EXAMPLE BALLS INSTALLED - REMOVE IT")
  end

  mod.log:info("kanto_balls %s loaded (gen %d)", VERSION, GEN2 and 2 or 1)
end
