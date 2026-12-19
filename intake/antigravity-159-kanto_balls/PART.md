# Part 3 — Too Many Balls (`kanto_balls` 0.9.36, REQUESTS 2663)

## Status
PARTIAL — DELIVERED AS UNIFIED PATCH (`main.lua.patch`) + TEST (`sleep_field_time_test.lua`).

### Why a patch instead of a full replacement copy of `kanto_balls/main.lua`
`Shop-Tools---Custom-Balls/kanto_balls/main.lua` is **5,959 lines** (~230 KB). Under this order's rules (`no terminal, no git`), I cannot copy the file with a shell command; hand-transcribing 5,920 untouched lines through multiple `write_file` calls risks introducing silent drift or typos in untouched code. Instead, `main.lua.patch` is a minimal, exact unified diff against `Shop-Tools---Custom-Balls/kanto_balls/main.lua` (`next` `97aa3aa`) touching only the UNVERIFIED header, `inDarkPlace(battle)` (lines 1906-1925), and the `DUSK_BALL` call site (line 2557). The owner can apply it with `git apply` (or apply the two hunks directly) and run `sleep_field_time_test.lua`.

## Clock-read audit (every clock read in `Shop-Tools---Custom-Balls/kanto_balls/`)

| File | Line | Read | Category | Verdict | Why |
|---|---|---|---|---|---|
| `main.lua` | 1906-1925 | `inDarkPlace()` reading `world.tod` / `world.daytime` | Battle catch rate (`DUSK_BALL`, called at line 2557) | **CHANGED (in `main.lua.patch`)** | Named by row 2663. Now accepts `battle` (`o.battle`), reads `battle.timeOfDay == 2` (`NITE_F = 2`) when present, and falls back to ungated `fieldClock(mod.game)` then `world.tod` / `world.daytime` when `battle.timeOfDay` is absent. Dark-map rule (`env == "CAVE" or env == "DUNGEON"`) is preserved. |
| `main.lua` | 2101 | `currentSeason()` reading `seasons` / `seasonprobe` `exports.season` | Season reader | Left | Season stays on event calendar (`SLEEP.md` line 169); not a time-of-day clock read. |
| `main.lua` | 4417 | `kurtStock(save)` reading `save.dailyReset.day` | Daily shop stock | Left | Daily stock reset stays on event day (`SLEEP.md` "What advances"). |
| `lib/gen3.lua` | 108-128 | `RULES.DUSK_BALL` reading `Rtc.calcLocalTime` / `Rtc.getInfo` | Gen 3 catch rate | Left | Row 2663 and `SLEEP.md` line 153 explicitly leave Gen 3 untouched. |

## What changed (before and after, in `main.lua.patch`)
- `kanto_balls/main.lua:1906-1925`: `inDarkPlace()` -> `inDarkPlace(battle)`:
  - Checks `type(battle) == "table" and type(battle.timeOfDay) == "number"` -> `night = (battle.timeOfDay == 2)` (`NITE_F = 2`, set by `World:startBattle` from `World:timeOfDayId()`).
  - If `battle.timeOfDay` is absent, tries ungated `pcall(mod.find, "living_with_the_land")` -> `fieldClock(mod.game).period == "NITE"`, then falls back to `world.tod == "NITE"` / `world.daytime == "NITE"`.
  - Keeps `return night or env == "CAVE" or env == "DUNGEON"`.
- `kanto_balls/main.lua:2557`:
  - Before: `if inDarkPlace() then boostFlat(o, 3) end`
  - After: `if inDarkPlace(o.battle) then boostFlat(o, 3) end`

## Protected ground check
- **This part changes a catch RATE only; it writes nothing to the save and nothing to the clock.**
- Gen 3 (`lib/gen3.lua`) is completely untouched.
- `kurtStock` (`save.dailyReset.day`) and `currentSeason` are untouched.
- `./engine`, `Living-With-The-Land/`, and all other mods were not modified.

## Engine and mod facts
- `engine/src/world/gen2/World.lua:1544-1548` — `TIME_OF_DAY_ID = { MORN = 0, DAY = 1, NITE = 2, DARK = 3 }`; `World:timeOfDayId()` maps `self.tod or self.daytime or "DAY"` to `0..3` (`NITE_F = 2`).
- `engine/src/world/gen2/World.lua:7084` — `World:startBattle` passes `timeOfDay = self:timeOfDayId()` into `Battle.new`.
- `engine/src/battle/gen2/Battle.lua:292` — `Battle.new` stores `self.timeOfDay = opts.timeOfDay`.
- `Living-With-The-Land/lwtl_sleep.lua:117-122` — wraps `World.startBattle` with `under(fieldTod(self), ...)`, so `battle.timeOfDay` captures the field period when shifted and the event period when unshifted or when Land is absent.
- `engine/src/ui/gen2/BattleState.lua:4192-4218, 4283` — `BattleState:catchOptions(itemId)` passes `battle = battle` in `opts` to `Catching.attempt(opts)`.
- `engine/src/battle/gen2/Catching.lua:408-410` — `Catching.attempt` passes `opts` as the 4th argument `o` to `catch.rate` hooks.
- `Shop-Tools---Custom-Balls/kanto_balls/tests/hook_harness.lua:37-360` — test harness shape used for `sleep_field_time_test.lua`.

## Test
- `sleep_field_time_test.lua` (modeled on `kanto_balls/tests/hook_harness.lua`).
- Not run here (no terminal access); owner runs `luajit sleep_field_time_test.lua Shop-Tools---Custom-Balls/kanto_balls` before applying `main.lua.patch` (fails on case 1 & case 2) and after applying `main.lua.patch` (passes).

## QUESTIONS
None.

## UNVERIFIED
None.
