# Local Dialogue

A dialogue mod for **Home: Equestria 0.3.2-maredev**, developed from local Gemma playtests. It works with the game's ordinary solo and group dialogue and uses your existing AI and voice settings.

**[Download the latest pack](https://github.com/ponywizard/local-dialogue/releases/latest/download/local_dialogue.pck)** · [Release notes](https://github.com/ponywizard/local-dialogue/releases)

## Install

Open **Settings → Mods → Open mods folder** in Home: Equestria, copy `local_dialogue.pck` into that folder, and restart the game. To remove it, switch **Local Dialogue** off in Settings → Mods and restart. When updating, replace the previous pack and restart.

## What changes in play

- **Ponies answer in their own words.** In solo conversation, the mod labels your latest words with `PLAYER:` so the model can tell who spoke. You still see your original words in the game and journal. If a pony copies your line anyway, the game asks for one fresh reply. In a group it retries the whole exchange before anyone speaks or acts. A second copy ends the turn. A pony can still quote you, ask for clarification, or return a farewell.
- **Private notes stay out of the voice.** The mod catches model output such as an unfinished `<|brain|>` block after a spoken line, an extra closing brace after a thought, and literal newline escapes before a feeling tag. The game still handles valid actions and journal notes.
- **Twilight and Fluttershy have fewer canned lines.** Their stock voice directions describe how they speak and react. Custom persona text from the player or another mod takes precedence.

Version 0.1.1 also catches long player statements repeated with a few word changes and player questions split into two questions. The dialogue checks replay recorded Gemma replies in the stock Linux export, including a group conversation with Lyra and Bon Bon. Save and reload checks cover switching the mod off and back on.

## Building and releasing

The mod uses the [Home: Equestria mod builder](https://github.com/homedevanon/home-equestria/blob/0.3.2-maredev/tools/modding/build_mod.gd). Use Python 3, [Godot 4.5.2](https://github.com/godotengine/godot-builds/releases/tag/4.5.2-stable), and a checkout of the [matching game source](https://github.com/homedevanon/home-equestria/tree/0.3.2-maredev). The build uses the game's packing scripts and the files in this repository.

```sh
python3 tools/build_pack.py --game-source ../home-equestria --godot godot
(cd dist && sha256sum -c ../releases/local_dialogue.pck.sha256)
```

For a new version, update the mod manifest, build and playtest the pack, record its SHA-256 and add release notes under the matching tag name. Commit these changes and push a tag such as `v0.1.1`. The release workflow rebuilds that tag, compares its bytes with the tested checksum, and attaches the pack and checksum to a GitHub Release.

Based on the dialogue system and character personas from [Home: Equestria](https://github.com/homedevanon/home-equestria). Mod maintained by [ponywizard](https://github.com/ponywizard).
