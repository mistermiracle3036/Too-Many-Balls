-- engine render: the Living with the Land early BALL CASE,
-- drawn by kanto_balls itself (lab copy with the mode forced ON by
-- lab/render1445.py).  Run through lab/render1445.py.  Nothing here ships.
return function(game)
 local H=assert(loadfile(os.getenv('MOD_LAB_ROOT')..'/common.lua'))()(game)
 love.window.setMode(640,576);H.wait(10)
 -- H.seed starts a NEW game (save.created), so the case line comes up on
 -- its first quiet frame: shoot it and close it before the warp.
 H.seed('CYNDAQUIL',5)
 H.wait(40)
 H.shot('01-pack-line')
 H.tap('a');H.wait(40)
 local inv=game.save.inventory
 inv.RED_APRICORN=2;inv.PNK_APRICORN=1;inv.YLW_APRICORN=1;inv.GRN_APRICORN=1
 inv.WHT_APRICORN=1
 game.save.player=game.save.player or {}
 game.save.player.badges={}
 H.enter('NEW_BARK_TOWN',6,6)
 H.wait(30)
 local Screens=require('src.ui.Screens')
 local function open(id,opts)
  game.stack:clear();H.wait(10)
  local ok,err=pcall(Screens.push,game,id,opts)
  H.check(ok,'pushed '..id..' '..tostring(err))
  H.wait(40)
 end
 local function taps(list)for _,k in ipairs(list)do H.tap(k);H.wait(12)end end
 H.check((inv.BALL_CASE or 0)==1,'BALL CASE in the PACK')
 open('KbBallCase')
 H.shot('02-start')
 game.save.player.badges.ZEPHYR=true
 open('KbBallCase')
 H.shot('03-zephyr')
 taps({'a'});H.shot('04-ask')
 taps({'a'});H.wait(20);H.shot('05-made')
 taps({'a','down','down','down'});H.shot('06-friend')
end
