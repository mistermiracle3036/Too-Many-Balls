"""Render the Living with the Land early BALL CASE in the real engine.

    python lab/render1445.py [--lab C:/Users/dwitt/tmc-worktrees/balls-lab] [--out <dir>]

Same lab as render740.py. Installs kanto_balls from this repo into it (whole mod
folder, tests left out), forces TMC Extras' mode ON in the LAB COPY ONLY (lwlOn
returns true; TMC Extras is not in the lab), runs lab/ui1445.lua on a hidden
desktop and writes a labelled contact sheet. Nothing here ships.
"""
from pathlib import Path
import argparse, os, shutil, sys, time
sys.path.insert(0, r"C:\Users\dwitt\gen1recomp-work\exchange")
from offscreen import popen_hidden
from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
REPO = HERE.parent
LOVE = Path.home() / 'Documents/Codex/2026-09-04/wo/work/love/lovec.exe'
SHOTS = [('01-pack-line', 'First map, mode ON'), ('02-start', 'Case: the start'),
         ('03-zephyr', 'Case: ZEPHYRBADGE'), ('04-ask', 'Make this ball?'),
         ('05-made', 'First craft'), ('06-friend', 'FRIEND BALL row')]

ap = argparse.ArgumentParser()
ap.add_argument('--lab', default=str(Path.home() / 'tmc-worktrees/balls-lab'))
ap.add_argument('--out', default=str(REPO.parent / 'exchange/outbox/too-many-balls/lwl-1445'))
args = ap.parse_args()
lab, out = Path(args.lab), Path(args.out)
out.mkdir(parents=True, exist_ok=True)
run = lab / 'runs' / time.strftime('%Y%m%d-%H%M%S')
run.mkdir(parents=True)
mod = lab / 'game/mods/kanto_balls'
if mod.exists():
    shutil.rmtree(mod)
shutil.copytree(REPO / 'kanto_balls', mod, ignore=shutil.ignore_patterns('tests', '.git*', '*.md'))
main = (mod / 'main.lua').read_text(encoding='utf-8')
needle = 'local function lwlOn()\n'
assert main.count(needle) == 1, 'lwlOn not found once'
(mod / 'main.lua').write_text(main.replace(needle, needle + '    do return true end\n'), encoding='utf-8', newline='')
env = {k: v for k, v in os.environ.items() if not k.startswith('POKEPORT_')}
env.update(POKEPORT_IDENTITY='balls-lab', POKEPORT_GAME='crystal', POKEPORT_SPEED='4',
           MOD_LAB_FILM='0', POKEPORT_DRIVER=str(HERE / 'ui1445.lua'), MOD_LAB_CASE='ui1445',
           MOD_LAB_ROOT=str(lab), MOD_LAB_RESULT=str(run / 'result.txt'), MOD_LAB_OUTPUT=str(run),
           MOD_LAB_CAPTURE='1')
with (run / 'engine.log').open('w', encoding='utf-8') as log:
    p = popen_hidden([LOVE, lab / 'game'], cwd=lab / 'game', env=env, stdout=log)
    code = p.wait(timeout=400)
res = (run / 'result.txt').read_text() if (run / 'result.txt').exists() else 'FAIL no result'
print(run, code, res.splitlines()[0] if res else '')
if not res.startswith('PASS'):
    print(res)

S, PAD, HEAD, N = 3, 16, 36, 3
font = ImageFont.truetype('arial.ttf', 22)
w, h = 160 * S, 144 * S
have = [(t, l) for t, l in SHOTS if (run / f'{t}.png').exists()]
rows = (len(have) + N - 1) // N
sheet = Image.new('RGB', (PAD + N * (w + PAD), PAD + max(rows, 1) * (h + HEAD + PAD)), (40, 40, 44))
d = ImageDraw.Draw(sheet)
for k, (tag, label) in enumerate(have):
    x, y = PAD + (k % N) * (w + PAD), PAD + (k // N) * (h + HEAD + PAD)
    d.text((x, y), label, fill=(240, 240, 240), font=font)
    im = Image.open(run / f'{tag}.png').convert('RGB')
    im = im.resize((160, 144), Image.NEAREST) if im.size != (160, 144) else im
    sheet.paste(im.resize((w, h), Image.NEAREST), (x, y + HEAD))
dest = out / 'lwl-early-case-1445.png'
sheet.save(dest)
print(dest)
