"""Bake transparent PNG sigils into shared Studio and gameplay wall templates."""

import argparse
import json
import math
import re
from pathlib import Path

from PIL import Image


ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "Scripts/ReplicatedStorage/Scripts/Shared/WallRitualPngTemplates.luau"
SIZE = 144
COLS, ROWS = 12, 8
ALPHA_THRESHOLD = 80
MAX_RECTANGLES = 1400


def runs(alpha, left, right, y):
    """Return contiguous, half-open ink spans on this row."""
    start = None
    for x in range(left, right + 1):
        ink = x < right and alpha[x, y] >= ALPHA_THRESHOLD
        if ink and start is None:
            start = x
        elif not ink and start is not None:
            yield start, x
            start = None


def rectangles(alpha, left, top, right, bottom):
    """Merge equal spans on adjacent rows of one independently erasable cell."""
    opened = {}
    for y in range(top, bottom + 1):
        next_open = {}
        if y < bottom:
            for span in runs(alpha, left, right, y):
                next_open[span] = opened.pop(span, y)
        for (x0, x1), y0 in opened.items():
            yield x0, y0, x1, y
        opened = next_open


def bake(image_path):
    with Image.open(image_path) as image:
        alpha = image.convert("RGBA").getchannel("A")
        if alpha.getextrema()[0] == 255:
            raise ValueError(f"{image_path}: use a transparent background")
        bounds = alpha.point(lambda value: 255 if value >= ALPHA_THRESHOLD else 0).getbbox()
        if bounds is None:
            raise ValueError(f"{image_path}: no opaque ink")
        alpha = alpha.crop(bounds)
        alpha.thumbnail((round(SIZE * 0.83), round(SIZE * 0.83)), Image.Resampling.LANCZOS)
        canvas = Image.new("L", (SIZE, SIZE))
        canvas.paste(alpha, ((SIZE - alpha.width) // 2, round(SIZE * 0.56 - alpha.height / 2)))

    pixels = canvas.load()
    cells = []
    # Work clockwise from the top of the sigil.
    for row in range(ROWS):
        for col in range(COLS):
            left, right = col * SIZE // COLS, (col + 1) * SIZE // COLS
            top, bottom = row * SIZE // ROWS, (row + 1) * SIZE // ROWS
            rects = list(rectangles(pixels, left, top, right, bottom))
            if not rects:
                continue
            x0, y0, x1, y1 = max(rects, key=lambda rect: (rect[2] - rect[0]) * (rect[3] - rect[1]))
            u, v = (x0 + x1) / (2 * SIZE), (y0 + y1) / (2 * SIZE)
            angle = (math.atan2(v - 0.56, u - 0.5) + math.pi / 2) % math.tau
            cells.append((angle, u, v, rects))
    if len(cells) < 2:
        raise ValueError(f"{image_path}: the template must cover at least two erasable cells")
    if sum(len(cell[3]) for cell in cells) > MAX_RECTANGLES:
        raise ValueError(f"{image_path}: simplify the silhouette to fit {MAX_RECTANGLES} wall strokes")
    return sorted(cells)


def render_luau(templates):
    lines = ["-- 由 Tools/Gameplay/bake_wall_ritual.py 生成的透明 PNG 墙阵模板。", "--!strict", "", "return {"]
    for key, label, cells in templates:
        lines.extend(("\t{", f"\t\tid = {json.dumps(key)},", f"\t\tlabel = {json.dumps(label, ensure_ascii=False)},", "\t\tcells = {"))
        for index, (_, u, v, rects) in enumerate(cells, 1):
            lines.append(f"\t\t\t{{ id = {index}, u = {u:.8f}, v = {v:.8f}, segments = {{")
            for x0, y0, x1, y1 in rects:
                mid = (y0 + y1) / (2 * SIZE)
                lines.append(
                    f"\t\t\t\t{{ from = Vector2.new({x0 / SIZE:.8f}, {mid:.8f}), "
                    f"to = Vector2.new({x1 / SIZE:.8f}, {mid:.8f}), width = 0, rectHeight = {(y1 - y0) / SIZE:.8f} }},"
                )
            lines.append("\t\t\t} },")
        lines.extend(("\t\t},", "\t},"))
    return "\n".join([*lines, "}", ""])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--template", action="append", nargs=3, metavar=("ID", "LABEL", "PNG"), required=True,
                        help="repeat for every PNG template that should appear in the Studio list")
    parser.add_argument("--output", type=Path, default=OUTPUT)
    args = parser.parse_args()
    try:
        ids = {"wall-seal"}
        templates = []
        for key, label, image in args.template:
            if not re.fullmatch(r"[a-z][a-z0-9-]{0,39}", key) or key in ids:
                raise ValueError(f"Invalid or duplicate template ID: {key}")
            if not label.strip() or any(ord(char) < 32 for char in label):
                raise ValueError(f"Invalid label for {key}")
            ids.add(key)
            templates.append((key, label, bake(image)))
        args.output.write_text(render_luau(templates), encoding="utf-8")
    except (OSError, ValueError) as error:
        parser.error(str(error))
    print(f"Baked {len(templates)} wall template(s) to {args.output}")


if __name__ == "__main__":
    main()
