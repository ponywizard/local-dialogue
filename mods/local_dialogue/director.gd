extends "res://world/ai/conversation_director.gd"

const ECHO := preload("res://mods/local_dialogue/player_echo.gd")
const REPLY := preload("res://mods/local_dialogue/reply_text.gd")
const JOURNAL := preload("res://world/ai/memory/story_memory.gd")
const PROMPT_DIR := "res://mods/local_dialogue/personas/"
const DIALECT_ANCHOR := "public background reveals no private thoughts or conversations."
const DIALECT_GUARD := " Keep each speaker's own voice and dialect distinct; never let one pony's accent or dropped endings bleed into another speaker's lines."
static var _journal_block := RegEx.create_from_string(JOURNAL.BRAIN_RE)
static var _manifest: Dictionary = {}

static func _prompt_manifest() -> Dictionary:
	if _manifest.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PROMPT_DIR + "manifest.json"))
		if parsed is Dictionary: _manifest = parsed
	return _manifest

func _load_system_base() -> String:
	var text := super()
	if FileAccess.file_exists(CONFIG.MOD_PROMPTS.path_join("system.md")): return text
	var prefix := ADULT_POLICY_HINT if text.begins_with(ADULT_POLICY_HINT) else ""
	var body := text.substr(prefix.length()).replace("\r", "")
	var system_map: Dictionary = _prompt_manifest().get("system", {})
	var replacement := str(system_map.get(body.sha256_text(), ""))
	if replacement.is_empty(): return text
	return prefix + FileAccess.get_file_as_string(PROMPT_DIR + replacement)

func register_character(node: Node, profile_path: String) -> void:
	super(node, profile_path)
	_apply_personas()

func reload_config() -> String:
	var result := super()
	_apply_personas()
	return result

func _apply_personas() -> void:
	var personas: Dictionary = _prompt_manifest().get("personas", {})
	for id: String in characters:
		if not personas.has(id): continue
		var entry: Dictionary = characters[id]
		var prompt_file := String(entry.get("profile", {}).get("prompt", "")).get_file()
		if prompt_file.is_empty(): prompt_file = id + ".md"
		if FileAccess.file_exists(CONFIG.MOD_PROMPTS.path_join(prompt_file)): continue
		var hashes: Dictionary = personas[id]
		var digest := str(entry.prompt).replace("\r", "").sha256_text()
		var replacement := str(hashes.get(digest, ""))
		if replacement.is_empty(): continue
		entry.prompt = FileAccess.get_file_as_string(PROMPT_DIR + replacement)

func _group_prompt() -> String:
	var prompt := super()
	if not group.ambient and not DIALECT_GUARD in prompt and DIALECT_ANCHOR in prompt:
		prompt = prompt.replace(DIALECT_ANCHOR, DIALECT_ANCHOR + DIALECT_GUARD)
	return prompt

func clean_reply(text: String) -> String:
	return super(REPLY.public_text(text))

## Display, journal, lip-sync and history copy: strips synthesis-only vocal cues
## like (giggles) while _pending_text keeps them for Breeze/MOSS TTS synthesis.
func _strip_tag(text: String) -> String:
	return REPLY.without_vocal_cues(super(text))

## The preview used by the echo check has no journal, action or playback side effects.
## Pass accepted notes to the game's journal with the public words for context.
func take_story_notes(text: String, group_reply: bool) -> String:
	if text.length() > (16000 if group_reply else 8192): return text
	if REPLY.is_envelope(text): return REPLY.clean_envelope(text)
	var normalized := REPLY.normalized(text, group.members if group_reply else [])
	var visible := REPLY.public_normalized(normalized)
	var note := _journal_block.search(normalized)
	if note != null: visible += "\n" + note.get_string()
	return super(visible, group_reply)

func _on_reply(text: String, error: String, turn_id := -1) -> void:
	if state == "thinking" and turn_id in [-1, _turn_id] and not _player_text.is_empty() and _listener_available():
		var draft := SENTENCES.complete_part(text) if error == LLM.OUTPUT_LIMIT_ERROR else text
		if (error.is_empty() or error == LLM.OUTPUT_LIMIT_ERROR) and _draft_copies(draft, false):
			_retry_echo(false)
			return
	super(text, error, turn_id)

func _on_group_reply(text: String, error: String, turn: int) -> void:
	if state == "thinking" and turn == _turn_id and group.active() and not group.ambient and not _player_text.is_empty():
		var draft := text
		if error == LLM.OUTPUT_LIMIT_ERROR:
			# An addressed group's first truncated draft always gets the game's length repair.
			draft = GROUP_TURNS.complete_lines(text, group.members) if _repair_turn == turn else ""
		elif not error.is_empty() and str(llm.get("last_outcome")) in ["refusal", "transient"]:
			draft = ""
		if not draft.is_empty() and _listener_available() and _group_turn_valid() and _draft_copies(draft, true):
			_retry_echo(true)
			return
	super(text, error, turn)

func _draft_copies(text: String, exchange: bool) -> bool:
	if text.is_empty() or text.length() > (16000 if exchange else 8192): return false
	var visible := REPLY.clean_envelope(text) if REPLY.is_envelope(text) else REPLY.public_text(text, group.members if exchange else [])
	# Most replies share few words with the cue. Avoid collecting action contexts
	# and decoding a second time unless a copy could survive speech cleanup.
	if not REPLY.is_envelope(text) and not ECHO.could_overlap(visible, _player_text): return false
	var contexts := {}
	var beats: Array = []
	if exchange:
		for id: String in group.members:
			contexts[id] = actions.context(id, _action_targets(id))
		var decoded: Dictionary = group.decode(visible, _turn_id, contexts, true)
		if not decoded.has("fallback"): beats = decoded.get("beats", [])
		else: exchange = false
	if not exchange:
		var decoded := ACTION_SCHEMA.decode(visible, _current, _turn_id, actions.context(_current, _action_targets(_current)), true)
		beats = [{"speaker_id": _current, "speech": decoded.get("speech", "")}]
	var recent := {}
	for beat: Dictionary in beats:
		var id: String = beat.speaker_id
		var original := FILTERS.without_refusals(str(beat.speech))
		var speech_line := clean_reply(FACE_TAGS.parse(original).speech)
		if not recent.has(id): recent[id] = FILTERS.recent(_said_recently, id, _now())
		speech_line = FILTERS.without_repeats(speech_line, recent[id])
		recent[id] = recent[id] + FILTERS.sentences(_strip_tag(speech_line))
		var spoken: Array = characters[id].get("spoken", [])
		for _attempt in VARIETY.PET_NAMES.size():
			var reason := VARIETY.reason(_strip_tag(speech_line), spoken, _player_text)
			var fixed := VARIETY.local_fix(speech_line, reason)
			if fixed.is_empty() or _strip_tag(fixed).is_empty(): break
			speech_line = fixed
		if ECHO.copies_player(speech_line, _player_text, original): return true
	return false

func _retry_echo(exchange: bool) -> void:
	if _repair_turn != _turn_id:
		_repair_turn = _turn_id
		_next_purpose = "player_echo_repair"
		var prompt := _group_prompt() if exchange else system_prompt(_current)
		prompt += "\n" + ECHO.PLAYER_ECHO_REPAIR
		if exchange: prompt += " Write the complete exchange again."
		var messages: Array = [] if exchange else characters[_current].history.duplicate(true)
		if messages.is_empty() or messages[-1].role != "user" or not str(messages[-1].content).ends_with(_player_text):
			messages.append({"role": "user", "content": _player_text})
		if exchange:
			if _complete_group(prompt, messages, _on_group_reply.bind(_turn_id)): return
		elif _complete_solo(prompt, messages, _on_reply.bind(_turn_id)): return
	_fail(ECHO.PLAYER_ECHO_NOTICE)
