"""Caption App Store screenshots: headline on top, the app screen below.

Usage: python3 compose.py RAW_DIR OUT_DIR
Output is 1320x2868 (6.9-inch iPhone), the size App Store Connect asks for.
"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

W, H = 1320, 2868
BG = (10, 10, 10)
TEXT = (242, 242, 242)
SOFT = (142, 142, 142)
FONTS = Path("/home/claude/rep-app/REP/Resources/Fonts")

SHOTS = [
    ("home", "Make your training look as good as it feels.", "Your sets, as clean videos."),
    ("studio", "We count.\nYou confirm.", "Reps and working time, found on your phone."),
    ("preview", "Your number,\non your set.", "Seconds, reps, kg or lb. Drag it anywhere."),
    ("ready", "Save it.\nShare it.", "A 1080p video, made on the device."),
    ("challenges", "Challenges\nworth filming.", "Dead hang, push-ups, plank and more."),
    ("received", "Challenge\na friend.", "No feed. No followers. Just your turn."),
]


def wrap(draw, text, font, width):
    lines = []
    for para in text.split("\n"):
        line = ""
        for word in para.split():
            test = (line + " " + word).strip()
            if draw.textlength(test, font=font) <= width:
                line = test
            else:
                lines.append(line)
                line = word
        lines.append(line)
    return lines


def compose(raw: Path, out: Path, title: str, sub: str):
    canvas = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(canvas)
    head = ImageFont.truetype(str(FONTS / "InterTight-Light.ttf"), 104)
    small = ImageFont.truetype(str(FONTS / "InterTight-Regular.ttf"), 46)

    margin = 96
    y = 190
    for line in wrap(d, title, head, W - 2 * margin):
        d.text((margin, y), line, font=head, fill=TEXT)
        y += 118
    y += 22
    d.text((margin, y), sub, font=small, fill=SOFT)
    top = y + 110

    shot = Image.open(raw).convert("RGB")
    sw = int(W * 0.80)
    sh = int(shot.height * sw / shot.width)
    shot = shot.resize((sw, sh), Image.LANCZOS)
    radius = 64
    mask = Image.new("L", (sw, sh), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, sw - 1, sh - 1), radius, fill=255)
    x = (W - sw) // 2
    # Thin outline so the dark screen separates from the dark page.
    d.rounded_rectangle((x - 3, top - 3, x + sw + 2, top + sh + 2), radius + 3, outline=(54, 54, 54), width=3)
    canvas.paste(shot, (x, top), mask)
    canvas.save(out, "PNG")


def main():
    raw_dir, out_dir = Path(sys.argv[1]), Path(sys.argv[2])
    out_dir.mkdir(parents=True, exist_ok=True)
    for i, (name, title, sub) in enumerate(SHOTS, 1):
        src = raw_dir / f"{name}.png"
        if not src.exists():
            print("missing", src)
            continue
        compose(src, out_dir / f"{i:02d}_{name}.png", title, sub)
        print("made", i, name)


if __name__ == "__main__":
    main()
