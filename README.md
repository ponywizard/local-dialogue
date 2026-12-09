# Local Dialogue

A dialogue quality mod for **Home: Equestria**, tested on the 0.3.2, 0.3.3.3 and 0.3.3.5 maredev Linux exports. Originally developed while testing local models (Gemma), it works with **both cloud LLM providers** (OpenAI, OpenRouter, Claude, Gemini, etc.) **and local models**, using whatever AI and TTS setup you already have configured. No separate model, voice server, or external dependency is required.

**[Download the latest pack](https://github.com/ponywizard/local-dialogue/releases/latest/download/local_dialogue.pck)** · [Release notes](https://github.com/ponywizard/local-dialogue/releases)

## Install

Open **Settings → Mods → Open mods folder** in Home: Equestria, copy `local_dialogue.pck` into that folder, and restart the game. To remove it, switch **Local Dialogue** off in Settings → Mods and restart. When updating, replace the previous pack and restart.

The mod extends the active conversation director, dialogue client, and TTS client cleanly without overwriting game files or save data, and remains compatible with bundled mods such as **Ponyville Overhaul** and **Board Games**.

## What changes in play

- **Lean v2 character cards.** Sixteen characters now have shorter descriptions of how they speak. Big McIntosh gets a slow country drawl, Luna gets a formal cadence, and Zecora gets short rhyming couplets. The cards keep each character's relevant household and first-meeting details. [Full cast list for this update](releases/v0.3.0.md)
- **Audited system prompt and full-cast personas (139 characters).** Tightens `system.md` and cleans up all core, princess, and 129 background pony personas — removing stock catchphrase priming, meta-references, off-era canon leaks, prior-acquaintance assumptions, and stage-direction cues that encourage repetitive or theatrical replies. Custom persona edits (from the in-game prompt editor or another mod) always take precedence; when Ponyville Overhaul is enabled, Overhaul-specific character traits (Amethyst Star, Cherry Berry) are preserved.
- **Clearer speaker attribution and echo prevention.** Labels your latest words with `PLAYER:` in both solo and addressed group prompts (while leaving your on-screen text and journal unchanged) so models do not confuse who spoke. If a pony still copies or closely paraphrases your line back at you, the mod retries once before anything is spoken, logged, or executed; in a group it regenerates the whole exchange. Brief quotations, clarifications, perspective shifts, and farewells still pass.
- **Group dialect-bleed guard.** Reminds multi-pony exchanges to keep each speaker's own voice and dialect distinct so one pony's accent or dropped endings do not bleed into other ponies' lines.
- **Stop and stay while following.** If a pony is following you and agrees to wait, the mod checks for a matching action before she speaks. A missing action gets one rewrite opportunity. In a group, each pony answers for her own movement. A pony can decline or ask a question.
- **Cleaner speech and stage-direction filtering.** Removes leaked model markup, including HTML line breaks, and recognizable stage directions such as `(glancing at Cherry Berry)` before display or speech. Ordinary emphasis, spoken asides, group speaker labels, valid action tags and journal notes are preserved.
- **Synthesis-only `(giggles)` for Breeze/MOSS TTS.** Maps `[giggle]` / `[giggles]` and `*giggle*` / `*giggles*` to `(giggles)` for Breeze and MOSS TTS backends so laughs render audibly in speech, while stripping `(giggles)` from on-screen subtitles, journal entries, lip-sync text, saved conversation history (preventing giggle snowballing across turns), and non-Breeze/MOSS TTS backends (OpenAI, Ponese).

## Building and releasing

The mod uses the [Home: Equestria mod builder](https://github.com/homedevanon/home-equestria/blob/0.3.2-maredev/tools/modding/build_mod.gd). Use Python 3, [Godot 4.5.2](https://github.com/godotengine/godot-builds/releases/tag/4.5.2-stable), and a checkout of the [matching game source](https://github.com/homedevanon/home-equestria/tree/0.3.2-maredev). The build uses the game's packing scripts and the files in this repository.

```sh
python3 tools/build_pack.py --game-source ../home-equestria --godot godot
(cd dist && sha256sum -c ../releases/local_dialogue.pck.sha256)
```

For a new version, update the mod manifest, build and test the pack, record its SHA-256 and add release notes under the matching tag name. Commit these changes and push a tag such as `v0.2.0`. The release workflow rebuilds that tag, compares its bytes with the tested checksum, and attaches the pack and checksum to a GitHub Release.

Based on the dialogue system and character personas from [Home: Equestria](https://github.com/homedevanon/home-equestria). Mod maintained by [ponywizard](https://github.com/ponywizard).
