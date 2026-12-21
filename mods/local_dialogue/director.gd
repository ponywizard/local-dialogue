extends "res://world/ai/conversation_director.gd"

const WALK_RESOLVER := preload("res://mods/local_dialogue/follow_resolver.gd")
const ECHO := preload("res://mods/local_dialogue/player_echo.gd")
const REPLY := preload("res://mods/local_dialogue/reply_text.gd")
const FOLLOW_STOP := preload("res://mods/local_dialogue/follow_stop.gd")
const JOURNAL := preload("res://world/ai/memory/story_memory.gd")
const PROMPT_DIR := "res://mods/local_dialogue/personas/"
const DIALECT_ANCHOR := "public background reveals no private thoughts or conversations."
const DIALECT_GUARD := " Keep each speaker's own voice and dialect distinct; never let one pony's accent or dropped endings bleed into another speaker's lines."
static var _journal_block := RegEx.create_from_string(JOURNAL.BRAIN_RE)
static var _manifest: Dictionary = {}

static func _native_stop_guard() -> bool:
	# A mod extension takes over the intent script path. Godot reports a
	# script's static methods on the declaring script in that chain.
	var script: Script = INTENT
	while script != null:
		if script.has_method("group_stop_repair_reason"): return true
		script = script.get_base_script()
	return false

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
	if not group.ambient and "voice and dialect" not in prompt and DIALECT_ANCHOR in prompt:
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
	var speakers: Array = group.members if group_reply else []
	var normalized := REPLY.normalized(text, speakers)
	var visible := REPLY.dialogue(normalized, speakers)
	var note := _journal_block.search(normalized)
	if note != null: visible += "\n" + note.get_string()
	return super(visible, group_reply)

func _on_reply(text: String, error: String, turn_id := -1) -> void:
	if state == "thinking" and turn_id in [-1, _turn_id] and not _player_text.is_empty() and _listener_available():
		var draft := SENTENCES.complete_part(text) if error == LLM.OUTPUT_LIMIT_ERROR else text
		if (error.is_empty() or error == LLM.OUTPUT_LIMIT_ERROR) and _reject_draft(draft, false):
			return
	# The stock static intent check has no actor argument. Bind only while
	# this turn is being decoded, never while waiting for a provider or TTS.
	var previous := WALK_RESOLVER.on_check
	WALK_RESOLVER.on_check = Callable()
	if error.is_empty() and state == "thinking" and turn_id in [-1, _turn_id] and not _player_text.is_empty() \
			and _listener_id == "player" and not group.active() and not _proactive_turn and _authored_active.is_empty():
		WALK_RESOLVER.on_check = _resolve_walk.bind(_current, _turn_id)
	super(text, error, turn_id)
	WALK_RESOLVER.on_check = previous


func _resolve_walk(request: String, speech: String, proposed: Array, actor: String, turn: int) -> bool:
	if actor != _current or turn != _turn_id or state != "thinking" or request != _player_text: return false
	WALK_RESOLVER.on_check = Callable()
	return _plan_walk(request, speech, proposed, actor, turn, actions.context(actor, _action_targets(actor)), false)


func _plan_walk(request: String, speech: String, proposed: Array, actor: String, turn: int, context: Dictionary, exchange: bool) -> bool:
	var following := not FOLLOW_STOP.follow_id(actions, actor).is_empty()
	var words := _strip_tag(FACE_TAGS.parse(speech).speech)
	var plan := WALK_RESOLVER.decision(request, words, proposed, following, exchange)
	if plan.is_empty(): return false
	if not WALK_RESOLVER.player_leads(request) and WALK_RESOLVER.mentions_goal(request + " " + words, proposed, context): return false
	if plan == "follow":
		var executor: Node = actions.executors.get(actor)
		if not is_instance_valid(executor) or not executor.movement.is_empty(): return false
		# A completed lead leaves the navigator parked here while the player
		# is nearby. This is idle, even when chatting at the last destination.
		if not is_instance_valid(executor.navigator) or executor.navigator.command_owner not in ["", "rest_after_command"]: return false
	var before := proposed.size()
	if not WALK_RESOLVER.apply(plan, proposed, turn, context): return false
	if plan == "follow" or before != proposed.size():
		print("[local_dialogue] turn ", turn, " ", actor, " ", "proposed follow player" if plan == "follow" else "preserved existing follow")
	return true


func _on_group_reply(text: String, error: String, turn: int) -> void:
	# Stock counts speaker IDs before take_story_notes when salvaging cut-off lines.
	if error == LLM.OUTPUT_LIMIT_ERROR and text.length() <= 16000 and not REPLY.is_envelope(text) \
			and CONTROLS.without_private_notes(text) == text.strip_edges():
		text = REPLY.speaker_lines(text, group.members)
	if state == "thinking" and turn == _turn_id and group.active() and not group.ambient and not _player_text.is_empty():
		var draft := text
		if error == LLM.OUTPUT_LIMIT_ERROR:
			# An addressed group's first truncated draft always gets the game's length repair.
			draft = GROUP_TURNS.complete_lines(text, group.members) if _repair_turn == turn else ""
		elif not error.is_empty() and str(llm.get("last_outcome")) in ["refusal", "transient"]:
			draft = ""
		if not draft.is_empty() and _listener_available() and _group_turn_valid() and _reject_draft(draft, true):
			return
	if not error.is_empty() or turn != _turn_id or state != "thinking" or not group.active() or group.ambient \
			or _proactive_turn or not _authored_active.is_empty() or not WALK_RESOLVER.group_invitation(_player_text):
		super(text, error, turn)
		return
	var handled := []
	var previous := WALK_RESOLVER.on_check
	var previous_group: Callable = group.resolve_player_walk
	group.resolve_player_walk = _resolve_group_walk.bind(handled)
	# The stock guard has no speaker parameter. Match only the actual decoded
	# arrays for this exchange, including an existing follow with no new tag.
	WALK_RESOLVER.on_check = func(_cue: String, _words: String, actions_for_beat: Array) -> bool:
		return handled.any(func(item: Array): return is_same(item, actions_for_beat))
	super(text, error, turn)
	WALK_RESOLVER.on_check = previous
	group.resolve_player_walk = previous_group


func _resolve_group_walk(beats: Array, turn: int, contexts: Dictionary, handled: Array) -> void:
	if turn != _turn_id or not group.active() or group.ambient: return
	var guided := WALK_RESOLVER.player_leads(_player_text)
	var invited := WALK_RESOLVER.invited(_player_text, group.members, characters)
	var counts := {}
	for beat: Dictionary in beats:
		counts[beat.speaker_id] = int(counts.get(beat.speaker_id, 0)) + 1
	for beat: Dictionary in beats:
		var actor: String = beat.speaker_id
		if beat.get("silent_travel", false): continue
		if actor not in invited or beat.listener_id != "player":
			# A bystander's "yes" isn't acceptance of another pony's invitation.
			if guided: handled.append(beat.actions)
			continue
		if counts[actor] != 1: continue
		if _plan_walk(_player_text, beat.speech, beat.actions, actor, turn, contexts[actor], true):
			handled.append(beat.actions)
	if not guided: return
	# A silent destination-only companion line is valid only while an actual
	# speaker still takes that trip. Never manufacture consent from silence.
	var destinations := []
	for beat: Dictionary in beats:
		if not beat.get("silent_travel", false):
			for action: Dictionary in beat.actions:
				if action.type == "go_to": destinations.append(action.location_id)
	for i in range(beats.size() - 1, -1, -1):
		var beat: Dictionary = beats[i]
		if beat.get("silent_travel", false) and beat.actions.size() == 1 and beat.actions[0].type == "go_to" \
				and beat.actions[0].location_id not in destinations:
			beats.remove_at(i)


func _next_group_beat() -> void:
	_remove_inferred_followers()
	super()


func _remove_inferred_followers() -> void:
	# The bundled group helper can add silent followers after decoding. Leave
	# model-authored lines intact. Suppress only its inferred joins on this walk.
	if group.active() and group.cursor == 0 and not group.ambient and group.resolve_player_walk.is_valid() and WALK_RESOLVER.player_leads(_player_text):
		for i in range(group.beats.size() - 1, -1, -1):
			var beat: Dictionary = group.beats[i]
			if not beat.get("silent_travel", false) or beat.actions.size() != 1: continue
			var action: Dictionary = beat.actions[0]
			if action.type == "follow" and action.id == "t%d-together-%s" % [_turn_id, beat.speaker_id]:
				group.beats.remove_at(i)
				# The compatibility pack also queues a chat on arrival for this pair.
				var arrivals: Variant = _group_turns.get("_arrivals")
				if arrivals is Array:
					for j in range(arrivals.size() - 1, -1, -1):
						if arrivals[j].leader == action.target_id and arrivals[j].follower == beat.speaker_id:
							arrivals.remove_at(j)

## Decode once, before the stock director can write notes or stage any actions.
func _reject_draft(text: String, exchange: bool) -> bool:
	if text.is_empty() or text.length() > (16000 if exchange else 8192): return false
	var envelope := REPLY.is_envelope(text)
	var speakers: Array = group.members if exchange else []
	var visible := REPLY.clean_envelope(text) if envelope else REPLY.dialogue(REPLY.normalized(text, speakers), speakers)
	var check_echo := envelope or ECHO.could_overlap(visible, _player_text)
	var members: Array = group.members if exchange else [_current]
	var following := {}
	# Overhaul's context-aware director already owns this check.
	if not _native_stop_guard():
		for id: String in members:
			var command := FOLLOW_STOP.follow_id(actions, id)
			if not command.is_empty(): following[id] = command
	if not check_echo and following.is_empty(): return false
	var beats := _preview_beats(visible, exchange)
	if check_echo and _beats_copy(beats):
		_retry_dialogue(exchange, ECHO.PLAYER_ECHO_REPAIR, "player_echo_repair", ECHO.PLAYER_ECHO_NOTICE)
		return true
	if following.is_empty() or beats.is_empty(): return false
	var addressed := FOLLOW_STOP.addressed(_player_text, members, characters)
	var proposed := {}
	for beat: Dictionary in beats:
		var id: String = beat.speaker_id
		if not proposed.has(id): proposed[id] = []
		proposed[id].append_array(beat.actions)
	var missing: Array[String] = []
	for beat: Dictionary in beats:
		var id: String = beat.speaker_id
		if not following.has(id) or id in missing or FOLLOW_STOP.stops(proposed[id], following[id]): continue
		var words := FOLLOW_STOP.plain(FILTERS.without_refusals(beat.speech))
		if FOLLOW_STOP.promises(words) or (id in addressed and FOLLOW_STOP.agrees(words)): missing.append(id)
	if missing.is_empty(): return false
	var reason := "The following speakers agreed to wait while still following the player: %s. For each, include one available stop action such as [stay] or [cancel], or have her clarify or decline in her own voice. Keep the other speakers' lines and actions consistent with the player's request." % ", ".join(missing)
	var public_beats := []
	for beat: Dictionary in beats:
		public_beats.append({"speaker":beat.speaker_id, "listener":beat.get("listener_id", "player"),
			"speech":beat.speech, "proposed_actions":beat.actions})
	var guidance := reason + "\nPrevious draft (proposals only): " + JSON.stringify(public_beats)
	var event := {"guard":"stop_stay", "turn":_turn_id, "speaker":_current,
		"speakers":missing, "exchange":exchange, "reason":reason}
	event.outcome = _retry_dialogue(exchange, guidance, "stop_stay_repair", "The reply did not match the pony's movement. Please try again.")
	print("[ai-repair] " + JSON.stringify(event))
	return true

func _preview_beats(visible: String, exchange: bool) -> Array:
	if exchange:
		var contexts := {}
		for id: String in group.members:
			contexts[id] = actions.context(id, _action_targets(id))
		var decoded: Dictionary = group.decode(visible, _turn_id, contexts, true)
		if not decoded.has("fallback"): return decoded.get("beats", [])
	var solo := ACTION_SCHEMA.decode(visible, _current, _turn_id, actions.context(_current, _action_targets(_current)), true)
	if solo.has("error"): return []
	return [{"speaker_id":_current, "speech":solo.speech, "actions":solo.actions}]

func _beats_copy(beats: Array) -> bool:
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

func _retry_dialogue(exchange: bool, reason: String, purpose: String, notice: String) -> String:
	if _repair_turn == _turn_id:
		_fail(notice)
		return "retry_exhausted"
	_repair_turn = _turn_id
	_next_purpose = purpose
	var prompt := _group_prompt() if exchange else system_prompt(_current)
	prompt += "\n" + reason
	if exchange:
		prompt += " Write the complete exchange again."
		if not _address_hint.is_empty(): prompt += "\n" + _address_hint
	var messages: Array = [] if exchange else characters[_current].history.duplicate(true)
	if messages.is_empty() or messages[-1].role != "user" or not str(messages[-1].content).ends_with(_player_text):
		messages.append({"role": "user", "content": _player_text})
	if exchange:
		if _complete_group(prompt, messages, _on_group_reply.bind(_turn_id)): return "requested"
	elif _complete_solo(prompt, messages, _on_reply.bind(_turn_id)): return "requested"
	_fail(notice)
	return "unavailable"
