"""Build Local Dialogue with the matching game's official PCK builder."""
import argparse
import json
import os
from pathlib import Path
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
    "world/modding/scene_migrator.gd",
    "world/modding/legacy_layer.gd",
    "world/names/id_alias.gd",
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--game-source", type=Path, required=True)
    parser.add_argument("--godot", default="godot", help="0.4.0.1 Linux release engine or official Godot 4.5.2")
    parser.add_argument("--out", type=Path, default=ROOT / "dist/00_local_dialogue.pck")
    args = parser.parse_args()

    game = args.game_source.resolve()
    manifest = json.loads((MOD / "mod.json").read_text(encoding="utf-8"))
    # Upstream retains its old base application version in project.godot.
    # Pin the builder to the tested game commit when using a Git checkout.
    if (game / ".git").exists():
        result = subprocess.run(
            ["git", "-C", game, "merge-base", "--is-ancestor",
             "ae89f94f251f3879877b8b5a17b92fa6487280e7", "HEAD"], capture_output=True)
        if result.returncode:
            parser.error("Use the 0.4.0.1 game checkout (ae89f94f) or a local branch based on it")
    for relative in PACKER_FILES:
        if not (game / relative).is_file():
            parser.error(f"Missing builder source {relative}")
    godot = shutil.which(args.godot)
    if godot is None:
        parser.error(f"Godot executable not found: {args.godot}")
    godot = str(Path(godot).resolve())
    engine_version = subprocess.check_output([godot, "--version"], text=True).strip()
    export = engine_version == "4.5.stable.he1.876b29033"
    if not export and not engine_version.startswith("4.5.2.stable.official."):
        parser.error(f"Use the 0.4.0.1 Linux engine or official Godot 4.5.2 (found {engine_version})")

    output = args.out.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="local-dialogue-build-", dir=output.parent) as tmp:
        stage = Path(tmp)
        if export:
            # Keep the release engine away from its adjacent stock PCK.
            godot = shutil.copy2(godot, stage / "godot")
            (stage / ".godot").mkdir()
            (stage / ".godot/global_script_class_cache.cfg").write_text("list=Array[Dictionary]([])\n")
        (stage / "project.godot").write_text(
            'config_version=5\n[application]\nconfig/name="Local Dialogue pack builder"\n'
            f'config/version="{manifest["game_version"]}"\n', encoding="utf-8"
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
