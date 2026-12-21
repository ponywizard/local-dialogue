"""Test a built Local Dialogue pack in disposable 0.4.0.1 Linux profiles."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
NAMES = {
    "applesack": "Applejack", "blue_fast": "Rainbow Dash", "cantertown": "Canterlot",
    "celeste": "Princess Celestia", "charity": "Rarity", "flank_mark": "cutie mark",
    "flustershy": "Fluttershy", "horseville": "Ponyville", "ponka_po": "Pinkie Pie",
    "purple_smart": "Twilight Sparkle", "skataloo": "Scootaloo",
    "squeaky_belle": "Sweetie Belle", "teacherlee": "Cheerilee",
}


def check(engine, pack, mode):
    with tempfile.TemporaryDirectory(prefix="local-dialogue-") as folder:
        user = Path(folder) / "home-equestria-public"
        mods = user / "mods"
        mods.mkdir(parents=True)
        (user / ".stock-smoke").touch()
        (user / "settings.cfg").write_text(
            "[setup]\ncompleted=true\n[debug]\nunlocked=true\n[updates]\ncheck=false\n")
        (user / "ai_config.json").write_text('{"ai_usage":"off"}')
        # An in-place upgrade may otherwise import old names even in an empty profile.
        (user / "names.json").write_text(json.dumps(NAMES if mode == "on" else {}))
        shutil.copyfile(pack, mods / "00_local_dialogue.pck")
        if mode == "off":
            (mods / "mods.cfg").write_text('[mods]\ndisabled=PackedStringArray("00_local_dialogue.pck")\n')
        env = {k: v for k, v in os.environ.items() if not k.startswith(("EQ_", "EQUESTRIA_"))}
        env.update(XDG_DATA_HOME=folder, XDG_CACHE_HOME=folder + "/cache", XDG_CONFIG_HOME=folder + "/config")
        run = subprocess.run(
            [engine, "--headless", "--xr-mode", "off", "--audio-driver", "Dummy", "--path",
             engine.parent, "--script", ROOT / "tests/verify.gd", "--", "--" + mode],
            cwd=engine.parent, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=150)
        result = [line for line in run.stdout.splitlines() if "LOCAL_TEST " in line]
        if run.returncode or "ERROR:" in run.stdout or len(result) != 1 or "failures=0" not in result[0]:
            raise SystemExit(run.stdout)
        print(mode, result[0], flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", type=Path, required=True, help="Installed 0.4.0.1 Linux executable")
    parser.add_argument("--pack", type=Path, default=ROOT / "dist/00_local_dialogue.pck")
    args = parser.parse_args()
    for mode in ("default", "on", "off"):
        check(args.godot.resolve(), args.pack.resolve(), mode)
