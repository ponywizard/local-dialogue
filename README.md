# Local Dialogue

The **0.4.2 local candidate** targets Home Equestria **0.4.0.1-maredev** on Linux. It works with the configured cloud or local dialogue model and speech providers. Version 0.3.0 was built for earlier game releases.

**[Latest published release](https://github.com/ponywizard/local-dialogue/releases/latest/download/local_dialogue.pck)** · [Release notes](https://github.com/ponywizard/local-dialogue/releases)

## Install

Open **Settings → Mods → Open mods folder** in Home: Equestria, copy `local_dialogue.pck` into that folder, and restart the game. To remove it, switch **Local Dialogue** off in Settings → Mods and restart. When updating, replace the previous pack and restart.

The mod extends the active conversation director, travel consistency check, dialogue client, and TTS client cleanly without overwriting game files or save data, and remains compatible with bundled mods such as **Ponyville Overhaul** and **Board Games**.

## 0.4.0.1 compatibility

The pack recognizes the current 139 character prompts, including ten changed IDs. The system prompt keeps the game’s world and cast substitutions. Your chosen names pass through the game’s name table. A custom prompt or an unfamiliar prompt revision stays in place. The game now handles negated follow requests, wait-action alternatives and group dialect separation. The mod keeps its checks for promises by active followers and skips the extra dialect reminder when the director already supplies one.

For the private paired llama.cpp relay, the OpenAI-compatible connection must use model `gemma-4-26b-a4b` and base URL `http://127.0.0.1:18791/v1` or `http://localhost:18791/v1`. That relay disables thinking and rejects requests above 4,096 output tokens. Only `summary` and `story_summary` omit their extra reasoning allowance on this connection. Their original visible output budgets remain intact. Other endpoints, models and request purposes keep their own limits.

## What changes in play

- **Older dialogue models.** Group replies can use pre-0.4 speaker IDs for ponies already in the conversation. The old forest rescue and letter tags also work when the game makes those actions available. The mod leaves spoken names, travel destinations and your name settings alone.
- **Following on solo walks.** When you ask a pony to follow and she agrees, the mod can supply a missing follow action locally. An invitation like “Let's walk over there” also works if she says she'll walk beside or behind you. If she's already following, talking about exploring together can keep an unrelated trip to the market from taking over. These cases need no extra model request.
- **Who leads matters.** Try asking her to lead you to Hayburger, waiting for arrival and then asking her to follow you. A named trip should still work. The check looks for English cues and skips refusals, questions in the reply, group turns and conflicting actions. It won't start a new follow while another movement owns the pony. The game still checks the target when speech begins and handles navigation. A console entry for a proposed follow records the decision only. If a walk fails, check acceptance and movement separately.
- **Lean v2 character cards.** Sixteen characters have shorter descriptions of how they speak. Big McIntosh gets a slow country drawl, Luna gets a formal cadence, and Zecora gets short rhyming couplets. The cards keep each character's relevant household and first-meeting details. [Full cast list for this update](releases/v0.3.0.md)
- **Audited system prompt and full-cast personas (139 characters).** Tightens the system prompt and cleans up all core, princess, and 129 background pony personas — removing stock catchphrase priming, meta-references, off-era canon leaks, prior-acquaintance assumptions, and stage-direction cues that encourage repetitive or theatrical replies. Custom persona edits (from the in-game prompt editor or another mod) always take precedence; when Ponyville Overhaul is enabled, Overhaul-specific character traits (Amethyst Star, Cherry Berry) are preserved.
- **Clearer speaker attribution and echo prevention.** Labels your latest words with `PLAYER:` in both solo and addressed group prompts (while leaving your on-screen text and journal unchanged) so models do not confuse who spoke. If a pony still copies or closely paraphrases your line back at you, the mod retries once before anything is spoken, logged, or executed; in a group it regenerates the whole exchange. Brief quotations, clarifications, perspective shifts, and farewells still pass.
- **Group dialect-bleed guard.** Reminds multi-pony exchanges to keep each speaker's own voice and dialect distinct so one pony's accent or dropped endings do not bleed into other ponies' lines.
- **Stop and stay while following.** If a pony is following you and agrees to wait, the mod checks for a matching action before she speaks. A missing action gets one rewrite opportunity. In a group, each pony answers for her own movement. A pony can decline or ask a question.
- **Cleaner speech and stage-direction filtering.** Removes leaked model markup, including HTML line breaks, and recognizable stage directions such as `(glancing at Cherry Berry)` before display or speech. Ordinary emphasis, spoken asides, group speaker labels, valid action tags and journal notes are preserved.
- **Synthesis-only `(giggles)` for Breeze/MOSS TTS.** Maps `[giggle]` / `[giggles]` and `*giggle*` / `*giggles*` to `(giggles)` for Breeze and MOSS TTS backends so laughs render audibly in speech, while stripping `(giggles)` from on-screen subtitles, journal entries, lip-sync text, saved conversation history (preventing giggle snowballing across turns), and non-Breeze/MOSS TTS backends (OpenAI, Ponese).

## Local build and checks

Use Python 3, the [matching Home Equestria source](https://github.com/homedevanon/home-equestria/tree/ae89f94f251f3879877b8b5a17b92fa6487280e7) and the installed 0.4.0.1 Linux release executable. From the repository root, set `GAME_SOURCE` and `ENGINE` to the respective absolute paths.

```sh
python3 tools/build_pack.py --game-source "$GAME_SOURCE" --godot "$ENGINE"
python3 tools/check_pack.py --godot "$ENGINE"
```

The checks run in disposable profiles with synthetic messages and adapted playtest cases, default and restored names, and the pack disabled. After installing, use Continue and verify a successful summary, then check solo and group replies, action repairs, captions and Breeze in the headset. Disabling Local Dialogue and restarting returns to the bundled behavior.

The published release workflow and checksum still refer to 0.3.0. Update the builder revision, inputs, checksum and release notes together before publishing the next version.

Based on the dialogue system and character personas from [Home: Equestria](https://github.com/homedevanon/home-equestria). Mod maintained by [ponywizard](https://github.com/ponywizard).
