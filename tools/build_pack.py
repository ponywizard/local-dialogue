"""Build Local Dialogue with the matching game's official PCK builder."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
MOD = ROOT / "mods/local_dialogue"
PACKER_FILES = (
    "tools/modding/build_mod.gd",
    "tools/build/packs.gd",
    "world/modding/mod_loader.gd",
    "world/modding/bundled_mods.gd",
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--game-source", type=Path, required=True)
    parser.add_argument("--godot", default="godot", help="Godot 4.5.2 editor executable")
    parser.add_argument("--out", type=Path, default=ROOT / "dist/local_dialogue.pck")
    args = parser.parse_args()

    game = args.game_source.resolve()
    manifest = json.loads((MOD / "mod.json").read_text(encoding="utf-8"))
    settings = (game / "project.godot").read_text(encoding="utf-8")
    version = re.search(r'^config/version="([^"]+)"$', settings, re.MULTILINE)
    if not version or version[1] != manifest["game_version"]:
        parser.error(f"Use the game source for {manifest['game_version']}")
    godot = shutil.which(args.godot)
    if godot is None:
        parser.error(f"Godot executable not found: {args.godot}")
    godot = str(Path(godot).resolve())
    engine_version = subprocess.check_output([godot, "--version"], text=True).strip()
    if not engine_version.startswith("4.5.2.stable.official."):
        parser.error(f"Use the official Godot 4.5.2 editor for reproducible packs (found {engine_version})")

    output = args.out.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="local-dialogue-build-", dir=output.parent) as tmp:
        stage = Path(tmp)
        (stage / "project.godot").write_text(
            'config_version=5\n[application]\nconfig/name="Local Dialogue pack builder"\n'
            f'config/version="{version[1]}"\n', encoding="utf-8"
        )
        for relative in PACKER_FILES:
            target = stage / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(game / relative, target)
        shutil.copytree(MOD, stage / "mods/local_dialogue")
        built = stage / "local_dialogue.pck"
        subprocess.run(
            [godot, "--headless", "--xr-mode", "off", "--path", str(stage), "--script",
             "res://tools/modding/build_mod.gd", "--", "local_dialogue", "--out", str(built)],
            env={**os.environ, "XDG_DATA_HOME": str(stage / "data")}, check=True,
        )
        built.replace(output)
    print(output)


if __name__ == "__main__":
    main()
