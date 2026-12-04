"""Bundle Tools/Plugins/RuneStudio/ into a single Roblox Studio .plugin.lua file."""

from __future__ import annotations

import argparse
from pathlib import Path
import re


ROOT = Path(__file__).resolve().parents[2]
SRC_DIR = ROOT / "Tools/Plugins/RuneStudio"
DEFAULT_OUT = Path(r"C:\Users\herong\Desktop\work\Plugins\DemonShop\RuneStudio.plugin.lua")

MODULE_ORDER = [
    ("Core/Base64", SRC_DIR / "Core/Base64.luau"),
    ("Core/TotemBaker", SRC_DIR / "Core/TotemBaker.luau"),
    ("Core/RitualBaker", SRC_DIR / "Core/RitualBaker.luau"),
    ("Core/DataBridge", SRC_DIR / "Core/DataBridge.luau"),
    ("Preview/Stage3D", SRC_DIR / "Preview/Stage3D.luau"),
    ("UI/ThemeHelper", SRC_DIR / "UI/ThemeHelper.luau"),
    ("UI/TotemPanel", SRC_DIR / "UI/TotemPanel.luau"),
    ("UI/RitualPanel", SRC_DIR / "UI/RitualPanel.luau"),
]
MAIN_PATH = SRC_DIR / "Main.server.luau"

REQUIRE_RE = re.compile(r"require\(\s*script\.Parent((?:\.[A-Za-z0-9_]+)+)\s*\)")


def rewrite_requires(text: str, dir_parts: list[str]) -> str:
    def _replace(match: re.Match[str]) -> str:
        segments = [seg for seg in match.group(1).split(".") if seg]
        cur = list(dir_parts)
        idx = 0
        while idx < len(segments) and segments[idx] == "Parent":
            if cur:
                cur.pop()
            idx += 1
        target = "/".join(cur + segments[idx:])
        return f'__require("{target}")'

    return REQUIRE_RE.sub(_replace, text)


def prepare_module_body(file_path: Path, dir_parts: list[str]) -> str:
    text = file_path.read_text(encoding="utf-8")
    lines = text.splitlines()
    if lines and lines[0].startswith("--"):
        lines = lines[1:]
    if lines and lines[0].strip() == "--!strict":
        lines = lines[1:]
    body = "\n".join(lines).strip()
    # Inside loader closures, `export type` is invalid in Luau; convert to local `type`.
    body = re.sub(r"(?m)^([ \t]*)export[ \t]+type\b", r"\1type", body)
    body = rewrite_requires(body, dir_parts)
    indented = "\n".join(("\t" + ln if ln else "") for ln in body.splitlines())
    return indented


def build(out_path: Path) -> None:
    if not MAIN_PATH.exists():
        raise FileNotFoundError(f"Missing plugin entry: {MAIN_PATH}")

    chunks: list[str] = [
        "-- DemonShop 符文与阵法可视化调试插件（由 Tools/Plugins/build_rune_studio_plugin.py 自动打包生成，勿直接手改）",
        "--!nocheck",
        "",
        "local __modules: { [string]: () -> any } = {}",
        "local __cache: { [string]: any } = {}",
        "local function __require(name: string): any",
        "\tif __cache[name] ~= nil then",
        "\t\treturn __cache[name]",
        "\tend",
        '\tlocal loader = assert(__modules[name], "RuneStudio missing module: " .. name)',
        "\tlocal mod = loader()",
        "\t__cache[name] = mod",
        "\treturn mod",
        "end",
        "",
    ]

    for mod_name, mod_path in MODULE_ORDER:
        dir_parts = mod_name.split("/")[:-1]
        body = prepare_module_body(mod_path, dir_parts)
        chunks.append(f'__modules["{mod_name}"] = function(): any')
        chunks.append(body)
        chunks.append("end")
        chunks.append("")

    main_text = MAIN_PATH.read_text(encoding="utf-8")
    main_lines = main_text.splitlines()
    while main_lines and (main_lines[0].startswith("--") or main_lines[0].strip() == ""):
        main_lines.pop(0)
    main_body = rewrite_requires("\n".join(main_lines), [])
    chunks.append("-- === Main Entry ===")
    chunks.append(main_body)
    chunks.append("")

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text("\n".join(chunks), encoding="utf-8")
    print(f"Built single-file plugin -> {out_path} ({out_path.stat().st_size} bytes, {len(MODULE_ORDER)} modules)")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUT)
    args = parser.parse_args()
    build(args.output)


if __name__ == "__main__":
    main()
