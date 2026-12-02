"""Download the open-source (OFL) fonts REP uses and make static instances.
Run from the repo root: python3 ci/fetch_fonts.py  (needs: pip install fonttools)"""
import os, urllib.request
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

BASE = "https://raw.githubusercontent.com/google/fonts/main/ofl/"
OUT = "REP/Resources/Fonts"
os.makedirs(OUT, exist_ok=True)

def get(path):
    local = os.path.join("/tmp", os.path.basename(path))
    if not os.path.exists(local):
        urllib.request.urlretrieve(BASE + urllib.request.quote(path), local)
    return local

def static(src, out, axes):
    font = instancer.instantiateVariableFont(TTFont(get(src)), axes, updateFontNames=True)
    family, style = out[:-4].split("-")
    family = {"SpaceGrotesk": "Space Grotesk"}.get(family, family)
    names = {1: family if style == "Regular" else f"{family} {style}", 2: "Regular",
             4: f"{family} {style}", 6: out[:-4], 16: family, 17: style}
    for nid, value in names.items():
        font["name"].setName(value, nid, 3, 1, 0x409)
    font.save(os.path.join(OUT, out))

for name, w in [("Light", 300), ("Regular", 400), ("Medium", 500)]:
    static("manrope/Manrope[wght].ttf", f"Manrope-{name}.ttf", {"wght": w})
static("spacegrotesk/SpaceGrotesk[wght].ttf", "SpaceGrotesk-Bold.ttf", {"wght": 700})
static("archivo/Archivo[wdth,wght].ttf", "Archivo-SemiBold.ttf", {"wdth": 100, "wght": 600})
static("archivo/Archivo[wdth,wght].ttf", "Archivo-ExtraBold.ttf", {"wdth": 100, "wght": 800})
for f in ["bebasneue/BebasNeue-Regular.ttf", "barlowcondensed/BarlowCondensed-ExtraBoldItalic.ttf"]:
    TTFont(get(f)).save(os.path.join(OUT, os.path.basename(f)))

for f in sorted(os.listdir(OUT)):
    if f.endswith(".ttf"):
        print(f, TTFont(os.path.join(OUT, f))["name"].getDebugName(6))
