"""Prepare transparent-background P0 permanent shop cartoon icons and a seamless 2x2 checker tile."""
from __future__ import annotations

from collections import deque
from pathlib import Path
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SRC_DIR = ROOT / "docs" / "monetization" / "p0-item-concepts"
OUT_DIR = ROOT / "Assets" / "UI" / "PermanentShopIcons"

ITEMS = [
    ("PERM-01", "PERM-01-cartoon.png", None),
    ("PERM-02", "PERM-02-cartoon.png", None),
    ("PERM-03", "PERM-03-cartoon.png", None),
    ("PERM-04", "PERM-04-cartoon.png", None),
    # PERM-05-cartoon has two small preview boxes on the right (x > ~0.605)
    ("PERM-05", "PERM-05-cartoon.png", (0.0, 0.0, 0.605, 1.0)),
]


def remove_backdrop(img: Image.Image) -> Image.Image:
    """Remove exterior and enclosed lavender backdrop while preserving bright highlights."""
    rgba = img.convert("RGBA")
    arr = np.array(rgba, dtype=np.uint8)
    h, w, _ = arr.shape
    rgb = arr[:, :, :3].astype(np.int16)

    border_pixels = np.concatenate([
        rgb[0, :, :],
        rgb[-1, :, :],
        rgb[:, 0, :],
        rgb[:, -1, :],
    ], axis=0)
    bg_color = np.median(border_pixels, axis=0)

    diff = np.linalg.norm(rgb - bg_color, axis=2)
    # The backdrop is vivid lavender (B - G is ~75-92), whereas metal clasps / white boot toes have lower B - G
    b_minus_g = rgb[:, :, 2] - rgb[:, :, 1]
    bg_b_minus_g = float(bg_color[2] - bg_color[1])
    min_chroma_diff = max(46.0, bg_b_minus_g - 24.0)

    # Candidate backdrop pixels: tight color match + lavender chroma match
    tol_ext = 22.0
    tol_hole = 12.0
    cand_ext = (diff <= tol_ext) & (b_minus_g >= min_chroma_diff)
    cand_hole = (diff <= tol_hole) & (b_minus_g >= min_chroma_diff + 6.0)

    # 1. Exterior flood-fill from borders
    is_bg = np.zeros((h, w), dtype=bool)
    q: deque[tuple[int, int]] = deque()
    for x in range(w):
        for y in (0, h - 1):
            if cand_ext[y, x] and not is_bg[y, x]:
                is_bg[y, x] = True
                q.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if cand_ext[y, x] and not is_bg[y, x]:
                is_bg[y, x] = True
                q.append((y, x))

    while q:
        cy, cx = q.popleft()
        for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
            if 0 <= ny < h and 0 <= nx < w and not is_bg[ny, nx] and cand_ext[ny, nx]:
                is_bg[ny, nx] = True
                q.append((ny, nx))

    # 2. Enclosed backdrop holes (e.g. inside PERM-04 ring, PERM-05 headband, handle loops)
    visited = is_bg.copy()
    ys, xs = np.where(cand_hole & (~visited))
    for sy, sx in zip(ys.tolist(), xs.tolist()):
        if visited[sy, sx]:
            continue
        comp: list[tuple[int, int]] = [(sy, sx)]
        visited[sy, sx] = True
        hq: deque[tuple[int, int]] = deque([(sy, sx)])
        while hq:
            cy, cx = hq.popleft()
            for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
                if 0 <= ny < h and 0 <= nx < w and not visited[ny, nx] and cand_hole[ny, nx]:
                    visited[ny, nx] = True
                    comp.append((ny, nx))
                    hq.append((ny, nx))
        if len(comp) >= 120:
            for py, px in comp:
                is_bg[py, px] = True

    # 3. Anti-aliased perimeter feathering + color de-fringing
    alpha = np.full((h, w), 255, dtype=np.uint8)
    alpha[is_bg] = 0

    bg_dilated = np.zeros((h, w), dtype=bool)
    bg_dilated[1:, :] |= is_bg[:-1, :]
    bg_dilated[:-1, :] |= is_bg[1:, :]
    bg_dilated[:, 1:] |= is_bg[:, :-1]
    bg_dilated[:, :-1] |= is_bg[:, 1:]
    edge = bg_dilated & (~is_bg)
    edge_soft = edge & (diff < 42.0) & (b_minus_g >= min_chroma_diff - 10.0)
    if np.any(edge_soft):
        t = np.clip((diff[edge_soft] - 14.0) / 28.0, 0.0, 1.0)
        alpha[edge_soft] = (t * 255.0).astype(np.uint8)
        fg_r = arr[:, :, 0].astype(np.float32)
        fg_g = arr[:, :, 1].astype(np.float32)
        fg_b = arr[:, :, 2].astype(np.float32)
        a_f = np.maximum(alpha.astype(np.float32) / 255.0, 0.2)
        for ch_arr, bg_c in ((fg_r, bg_color[0]), (fg_g, bg_color[1]), (fg_b, bg_color[2])):
            corrected = (ch_arr[edge_soft] - (1.0 - a_f[edge_soft]) * bg_c) / a_f[edge_soft]
            ch_arr[edge_soft] = np.clip(corrected, 0, 255)
        arr[:, :, 0] = fg_r.astype(np.uint8)
        arr[:, :, 1] = fg_g.astype(np.uint8)
        arr[:, :, 2] = fg_b.astype(np.uint8)

    arr[:, :, 3] = alpha
    return Image.fromarray(arr, mode="RGBA")


def trim_and_fit(rgba: Image.Image, target_size: int = 512, margin_ratio: float = 0.05) -> Image.Image:
    """Trim transparent margins and fit centered into a square canvas."""
    arr = np.array(rgba)
    mask = arr[:, :, 3] > 12
    ys, xs = np.where(mask)
    if len(xs) == 0 or len(ys) == 0:
        raise RuntimeError("No foreground pixels detected after background removal")
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    y0, y1 = int(ys.min()), int(ys.max()) + 1
    cropped = rgba.crop((x0, y0, x1, y1))

    max_dim = int(round(target_size * (1.0 - 2.0 * margin_ratio)))
    cw, ch = cropped.size
    scale = min(max_dim / cw, max_dim / ch)
    nw = max(1, int(round(cw * scale)))
    nh = max(1, int(round(ch * scale)))
    resized = cropped.resize((nw, nh), Image.Resampling.LANCZOS)

    canvas = Image.new("RGBA", (target_size, target_size), (0, 0, 0, 0))
    ox = (target_size - nw) // 2
    oy = (target_size - nh) // 2
    canvas.paste(resized, (ox, oy), resized)
    return canvas


def build_checker_tile(out_path: Path, size: int = 64) -> None:
    """Create a 2x2 white-alpha seamless checkerboard tile for UI ImageLabel tiling."""
    arr = np.zeros((size, size, 4), dtype=np.uint8)
    half = size // 2
    arr[:half, half:, :] = (255, 255, 255, 255)
    arr[half:, :half, :] = (255, 255, 255, 255)
    Image.fromarray(arr, mode="RGBA").save(out_path, format="PNG")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    for key, filename, crop_norm in ITEMS:
        src_path = SRC_DIR / filename
        img = Image.open(src_path).convert("RGBA")
        if crop_norm is not None:
            w, h = img.size
            box = (
                int(round(crop_norm[0] * w)),
                int(round(crop_norm[1] * h)),
                int(round(crop_norm[2] * w)),
                int(round(crop_norm[3] * h)),
            )
            img = img.crop(box)
        clean = remove_backdrop(img)
        final_img = trim_and_fit(clean, target_size=512, margin_ratio=0.05)
        out_path = OUT_DIR / f"{key}.png"
        final_img.save(out_path, format="PNG")
        print(f"Saved {out_path} ({final_img.size})")

    checker_path = OUT_DIR / "checker_tile.png"
    build_checker_tile(checker_path, size=64)
    print(f"Saved {checker_path}")


if __name__ == "__main__":
    main()
