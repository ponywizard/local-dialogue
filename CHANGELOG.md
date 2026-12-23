# Local Dialogue changelog

## Published releases

### [0.4.5](releases/v0.4.5.md) — 2026-12-23

First release for **Home: Equestria 0.4.0.1-maredev on Linux**. It includes the changes from local builds 0.4.0 through 0.4.4 listed below.

**Upgrading from 0.3.0** — Remove the old pack and install a single copy of `00_local_dialogue.pck`. Keep the prefix so Local Dialogue loads before Conversation Fixes.

#### Diary updates in the 0.4.5 build — 2026-12-21

- The diary writer reads up to 128 journal rows at a time and updates up to eight witnesses per request. At crowded events, those ponies can keep making progress while others wait for the next request.
- Shared progress advances past an event only when every eligible witness has a complete diary entry. Missing or unfinished entries stay pending.
- The `diary blocks` console message shows how many entries were saved, how far all witnesses have progressed and how much of the journal remains.

#### Local build 0.4.4 — 2026-12-21

- A pony already following you can accept “Want to come along?” without switching to a one-time approach. She keeps following and can still look at you. Explicit requests to come closer still work.

#### Local build 0.4.3 — 2026-12-20

- Fixed solo and group walks where naming a destination could reverse who leads. “Follow me to the library” keeps you in front. “Lead me to Hayburger” asks the pony to guide you.
- Group invitations now account for whom you addressed and who agreed. A plain “follow me” addresses the primary listener. Bystanders no longer join automatically.
- Private `NEXT` predictions no longer create `Soon:` threads. Existing predictions stay in the journal and are excluded from the open threads sent to the dialogue model.
- Changed the pack name to `00_local_dialogue.pck` so the group travel checks load before Conversation Fixes.

#### Local build 0.4.2 — 2026-12-20

- Older models can use pre-0.4 speaker IDs for ponies already in a group conversation. The game also accepts older forest rescue and letter tags when those actions are available.

#### Local build 0.4.1 — 2026-12-19

- In solo conversations, the mod can supply a missing follow action when a pony clearly agrees to walk with you. It can also keep an unrelated trip from interrupting an ongoing walk. Both fixes run locally without another model request.

#### Local build 0.4.0 — 2026-12-19

- Updated prompt matching for all 139 characters in Home: Equestria 0.4.0.1, including ten renamed character IDs. The mod respects your chosen names and leaves custom or unfamiliar prompts alone.
- Removed the extra dialect reminder when the game already asks group speakers to keep their voices distinct.
- Fixed summary requests that exceeded the paired Gemma relay’s 4,096-token limit by removing the unused reasoning allowance. The space available for the summary itself stays the same.

### [0.3.0](releases/v0.3.0.md) — 2026-12-09

Tested on Home: Equestria 0.3.2, 0.3.3.3 and 0.3.3.5 maredev for Linux.

- Shortened voice directions for 16 characters with the Lean v2 cards. The cards describe how each pony speaks without giving them stock lines to repeat.
- Added a check for followers who agree to wait but omit the stop action. The model gets one chance to correct the reply before anyone speaks. In groups, each follower can answer separately.
- Filtered HTML line breaks, private director fields and more gestures from replies while keeping spoken asides and each group speaker’s actions intact.

### [0.2.0](releases/v0.2.0.md) — 2026-12-03

- Revised the system prompt and all 139 character personas to reduce forced catchphrases, stage directions and assumptions about past meetings. Custom edits and Ponyville Overhaul’s character traits take priority.
- Added `PLAYER:` labels when you speak to a group and asked each speaker to keep their own dialect.
- Removed recognizable stage directions from captions and speech while preserving ordinary emphasis and asides.
- Added audible giggles for Breeze and MOSS. The cue stays out of captions, journals, conversation history and other speech providers.

### [0.1.1](releases/v0.1.1.md) — 2026-12-01

- Labeled your latest words with `PLAYER:` in solo prompts and retries. On-screen dialogue and journal text stay unchanged.
- Improved detection of replies that echo your statement with small edits or split your question in two. Brief quotations and clarifications still pass.

### [0.1.0](releases/v0.1.0.md) — 2026-11-30

First release for Home: Equestria 0.3.2-maredev.

- Added a retry when a pony repeats your words as her own in solo or group dialogue, before speech, actions or journal updates.
- Kept malformed private notes, stray braces and escaped line breaks out of speech.
- Revised Fluttershy’s and Twilight’s stock voice directions while preserving custom personas.
