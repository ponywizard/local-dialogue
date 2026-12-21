extends SceneTree
## Run only in a new disposable profile. Includes adapted follow and escort scenarios.
var failures := 0
var count := 0
var enabled := true

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, what: String) -> void:
	count += 1
	if not ok:
		printerr("FAIL ", what)
		failures += 1

func run() -> void:
	if not FileAccess.file_exists("user://.stock-smoke"):
		quit(2)
		return
	enabled = not "--off" in OS.get_cmdline_user_args()
	var mods := root.get_node("Mods")
	check(mods.is_active("local_dialogue") == enabled, "activation")
	var d: Node = load("res://world/ai/conversation_director.gd").new()
	d.config = d.CONFIG.load_config([])
	check(d.has_method("_apply_personas") == enabled, "director chain")
	var tracker := mods.find_child("ChainTracker", true, false)
	var api: Node = tracker.get_parent().ai if tracker else null
	check(not d.INTENT.missing("Follow me.", "Sure!", []).is_empty(), "unscoped stock travel guard")
	check_budgets(d, api)
	check_routes(d)
	check_travel_prompts(d)
	check_threads()
	check_diaries()
	check_legacy(d)
	if enabled:
		check_cards(d)
		check_text(d)
		check_repair()
		check_walk()
		check_group_walk()
	d.free()
	print("LOCAL_TEST enabled=", enabled, " checks=", count, " failures=", failures)
	quit(1 if failures else 0)

func check_budgets(d: Node, api: Node) -> void:
	var memory: Script = load("res://world/ai/memory/story_memory.gd")
	var client: Node = d.LLM.new()
	for kind in ["summary", "story_summary"]:
		if kind == "story_summary" and api == null: continue
		var llm: Node = client if kind == "summary" else api._llm
		llm.configure({"provider":"openai", "base_url":"http://127.0.0.1:18791/v1/", "model":"gemma-4-26b-a4b", "max_tokens":4096})
		var room: int = memory.SUMMARY_REASONING_ROOM if kind == "summary" else api.REASONING_ROOM
		var sizes: Array = [600, 800, 1600]
		if kind == "summary":
			sizes = []
			for n in range(1, memory.SUMMARY_BATCH_PONIES+1):
				sizes.append(memory.SUMMARY_TOKENS_BASE + n * memory.SUMMARY_TOKENS_PER_PONY)
		for tokens: int in sizes:
			var limits := {"purpose":kind, "reasoning_room":room, "output_tokens":tokens}
			var messages := [{"role":"user","content":"Example."}]
			var request: Dictionary = llm.build_request("Fixture.", messages, limits)
			var body: Dictionary = JSON.parse_string(request.body)
			check(body.max_tokens == (tokens if enabled else tokens+room), kind + " output budget")
			check(limits.reasoning_room == room, "caller limits preserved")
			check(body.messages[-1].content == "Example.", "message preserved")
			var out := FileAccess.open("user://fixture-%s-%d.json" % [kind,tokens], FileAccess.WRITE)
			out.store_string(request.body)
			out.close()
	client.free()

func check_cards(d: Node) -> void:
	var names: Script = load("res://world/names/names.gd")
	var cards: Dictionary = d._prompt_manifest().personas
	var base: String = d._load_system_base()
	check("Never parrot or echo" in base and "{{NAMES_CAST}}" in base and "{{NAMES_WORLD}}" in base, "system card and world tokens")
	var paths := {}
	for dir in ["res://world/ai/characters","res://world/characters/background/ai","res://world/characters/princesses"]:
		for filename: String in DirAccess.get_files_at(dir):
			if not filename.ends_with(".json"): continue
			var path: String = dir.path_join(filename)
			var profile: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if not profile is Dictionary or not profile.has("prompt"): continue
			paths[profile.id] = path
			var original := FileAccess.get_file_as_string(profile.prompt)
			var actor := Node.new()
			d.add_child(actor)
			d.register_character(actor, path)
			var expected: String = cards.get(profile.id, {}).get(original.replace("\r","").sha256_text(), "")
			var actual: String = d.characters[profile.id].prompt
			check(not expected.is_empty() and not actual.is_empty() and actual == FileAccess.get_file_as_string(d.PROMPT_DIR + expected), "card " + str(profile.id))
	check(paths.size() == 139, "roster")
	var rendered: String = names.prompt_text(d.characters["maud_pie"].prompt)
	check(names.display_name("ponka_po") in rendered, "selected name in Maud's card")
	var custom := "An independently edited persona."
	d.characters.maud_pie.prompt = custom
	d._apply_personas()
	check(d.characters.maud_pie.prompt == custom, "unknown persona protected")
	var folder: String = d.CONFIG.MOD_PROMPTS
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	for label in ["system.md", "maud_pie.md"]:
		var handle := FileAccess.open(folder.path_join(label), FileAccess.WRITE)
		handle.store_string(custom)
		handle.close()
	d.register_character(d.characters.maud_pie.node, paths.maud_pie)
	check(d.characters.maud_pie.prompt == custom and d._load_system_base() == custom, "user edits protected")


func check_routes(d: Node) -> void:
	var client: Node = d.LLM.new()
	var tune := "gemma-4-26b-a4b"
	var tunnel := "http://localhost:18791/v1"
	for row: Array in [[tunnel,tune,"summary",true], [tunnel,tune,"story_summary",true],
			[tunnel,tune,"dialogue",false], [tunnel,tune,"group",false], [tunnel,tune,"dialogue_tag_repair",false],
			[tunnel,"different","summary",false], ["https://example.invalid/v1",tune,"summary",false],
			["http://127.0.0.1:8080/v1",tune,"story_summary",false]]:
		client.configure({"provider":"openai", "base_url":row[0], "model":row[1], "max_tokens":4096})
		var req: Dictionary = client.build_request("Test", [{"role":"user","content":"Fixture."}],
			{"purpose":row[2],"output_tokens":800,"reasoning_room":4096})
		var body: Dictionary = JSON.parse_string(req.body)
		check(body.max_tokens == (800 if enabled and row[3] else 4896), "scope " + str(row[2]))
	client.free()


func check_text(d: Node) -> void:
	d._tag_regex.compile(d.EMOTION_TAG)
	d._current = "maud_pie"
	var client: Node = d.LLM.new()
	var cue := "How do these samples compare?"
	var history := [{"role":"user", "content":"Prior note.\n" + cue}]
	var solo: Array = client._label_player_speech(history, cue)
	check(solo[0].content == "Prior note.\nPLAYER: " + cue and history[0].content == "Prior note.\n" + cue, "solo label and history")
	var group: Array = client._label_group_player_speech([{"role":"user","content":client.GROUP_CUE_PREFIX+cue}], cue)
	check(group[0].content.ends_with("\nPLAYER: " + cue), "group label")
	client.free()
	check(d.clean_reply("Hello.<br>(glancing at Cherry Berry) Goodbye.") == "Hello. Goodbye.", "markup and stage directions")
	check(d.clean_reply("I *really* like it.") == "I really like it.", "emphasis")
	var text: String = d.take_story_notes("Fine. [giggles] [stay]", false)
	check("[stay]" in text and "(giggles)" in text, "giggle and action preserved")
	check("giggle" not in d._strip_tag(text), "public line")
	var voice: Node = d.TTS.new()
	for provider in ["moss", "remote", "gradio", "openai"]:
		voice.provider = provider
		check(("(giggles)" in voice.voice_text(text)) == (provider != "openai"), "giggle " + provider)
	voice.free()
	check(d.INTENT.missing("Don't follow me.", "Sure.", []) == "", "negative follow")
	check("cancel" in d.tag_request("Please wait here.")[2], "wait accepts cancel")
	check(d.tag_request("Don't wait for me.").is_empty(), "negated wait")


func check_legacy(d: Node) -> void:
	var names: Script = load("res://world/names/names.gd")
	var restored := "--on" in OS.get_cmdline_user_args()
	check(names.display_name("purple_smart") == ("Twilight Sparkle" if restored else "Purple Smart"), "name fixture")
	var old_ids := {
		"applejack":"applesack", "twilight_sparkle":"purple_smart", "celestia":"celeste",
		"rainbow_dash":"blue_fast", "fluttershy":"flustershy", "rarity":"charity",
		"pinkie_pie":"ponka_po", "sweetie_belle":"squeaky_belle",
		"scootaloo":"skataloo", "cheerilee":"teacherlee",
	}
	var ctx := {"capabilities":["look_at","send_letter","teleport_to_horseville"],"targets":{"player":true}}
	for old: String in old_ids:
		var current: String = old_ids[old]
		d.group.members.assign([current,"maud_pie"])
		var contexts := {current:ctx, "maud_pie":ctx}
		var raw := old + ": Twilight Sparkle said hello. [look_at: player]\nmaud_pie: Hi. [to: " + old + "]"
		var visible: String = d.take_story_notes(names.reply_text(raw), true)
		var beats: Array = d.group.decode(visible, 1, contexts, true).get("beats", [])
		check(beats.size() == (2 if enabled else 1) and beats[-1].listener_id == current, old + " mixed group")
		if enabled:
			check(beats.size() == 2 and beats[0].speaker_id == current and beats[0].speech == "Twilight Sparkle said hello." and beats[0].actions[0].type == "look_at", old + " speech and action")
	var aliases := {"teleport_to_ponyville":"teleport_to_horseville", "letter_to_celestia":"send_letter", "send_letter_to_celestia":"send_letter"}
	for old: String in aliases:
		var line: String = d.take_story_notes("Ready. [" + old + "]", false)
		var parsed: Dictionary = d.ACTION_SCHEMA.decode_tags(line, "spike", 1, ctx)
		check(parsed.actions.size() == (1 if enabled else 0) and (not enabled or parsed.actions[0].type == aliases[old]), old + " action")
		check(d.ACTION_SCHEMA.decode_tags(line, "spike", 1, {}).actions.is_empty(), old + " unavailable")
	if enabled:
		d.group.members.assign(["purple_smart","charity"])
		var raw := "twilight_sparkle: Hello.<br>RARITY: Hi! [letter_to_celestia]"
		var visible: String = d.take_story_notes(raw, true)
		check(visible == "purple_smart: Hello.\ncharity: Hi! [send_letter]", "two old speakers across HTML break")
		check(d.REPLY.dialogue(d.REPLY.normalized(raw, d.group.members), d.group.members) == visible, "preview and accepted reply match")
		var cut := "twilight_sparkle: Hi.\nrarity: Hello.\nmaud_pie: Unfinished"
		check(d.GROUP_TURNS.complete_lines(d.REPLY.speaker_lines(cut, d.group.members), d.group.members) == "purple_smart: Hi.\ncharity: Hello.", "cut-off group speaker count")
		var market: String = names.reply_text("Here. [lead: player, landmark:ponyville_market]")
		check(d.take_story_notes(market, false) == "Here. [lead: player, landmark:horseville_market]", "stock destination remapping")
		check(d.take_story_notes("applejack: Hello.", true) == "applejack: Hello.", "absent speaker")
		check(d.take_story_notes("rarity: a word.", false) == "rarity: a word.", "solo label unchanged")
		check(d.take_story_notes("charity: Say rarity: hello.", true) == "charity: Say rarity: hello.", "embedded name")
		check(d.take_story_notes("Hi. [teleport_to_ponyville: here] [letter_to_celestia_extra] [thought: letter_to_celestia]", false) == "Hi. [teleport_to_ponyville: here] [letter_to_celestia_extra] [thought: letter_to_celestia]", "other tags unchanged")
		check(d.take_story_notes("Hello. <brain>rarity: [letter_to_celestia]</brain>", true) == "Hello.", "private note isolated")
		check(d.take_story_notes("Hi. [send_letter] [teleport_to_horseville]", false) == "Hi. [send_letter] [teleport_to_horseville]", "native commands")
		var doc := {"beats":[{"speaker_id":"rarity","speech":"[letter_to_celestia]"}]}
		check(JSON.parse_string(d.take_story_notes(JSON.stringify(doc), true)) == doc, "legacy JSON remains subject to stock validation")
		d.group.members.assign(["rarity","charity"])
		check(d.take_story_notes("rarity: Hello.", true) == "rarity: Hello.", "exact participant wins")
	d.group.clear()


class Actions extends Node:
	var executors := {}
	func context(_id: String, _targets: Dictionary) -> Dictionary:
		return {"capabilities":["stay","follow","cancel"], "targets":{"player":"player"}, "locations":[]}


class Executor extends Node:
	var movement := {"id":"follow1", "type":"follow", "target_id":"player", "status":"running"}
	var navigator: Node = self
	var command_owner := "follow1"


func check_repair() -> void:
	var fixture := GDScript.new()
	fixture.source_code = """
extends "res://world/ai/conversation_director.gd"
var attempts := 0
var rejected := 0
func _action_targets(_id: String) -> Dictionary: return {}
func system_prompt(_id: String) -> String: return "Fixture"
func _group_prompt() -> String: return "Fixture"
func _complete_solo(_p: String, _h: Array, _done: Callable) -> bool:
	attempts += 1
	return true
func _complete_group(_p: String, _h: Array, _done: Callable) -> bool:
	attempts += 1
	return true
func _fail(_why: String) -> void: rejected += 1
"""
	check(fixture.reload() == OK, "repair fixture")
	var d: Node = fixture.new()
	d.actions = Actions.new()
	d.add_child(d.actions)
	d._tag_regex.compile(d.EMOTION_TAG)
	d._current = "maud_pie"
	for id in ["maud_pie", "minuette"]:
		d.characters[id] = {"history":[], "spoken":[], "profile":{"name":id.capitalize()}}
	d._player_text = "I sorted these samples by colour."
	check(d._reject_draft(d._player_text, false) and d._next_purpose == "player_echo_repair" and d.attempts == 1, "solo echo")
	check(d._reject_draft(d._player_text, false) and d.attempts == 1 and d.rejected == 1, "single repair limit")
	d._turn_id += 1
	d.group.members.assign(["maud_pie","minuette"])
	check(d._reject_draft("maud_pie: " + d._player_text + "\nminuette: Good.", true) and d.attempts == 2, "group echo")
	d._turn_id += 1
	d.characters.charity = {"history":[], "spoken":[], "profile":{"name":"Charity"}}
	d.group.members.assign(["charity","minuette"])
	check(d._reject_draft("rarity: " + d._player_text + "\nminuette: Good.", true) and d.attempts == 3, "old speaker reaches echo check")
	d._turn_id += 1
	d._player_text = "Please wait here."
	var actor := Executor.new()
	d.actions.add_child(actor)
	d.actions.executors.maud_pie = actor
	check(not d._reject_draft("No, I need to go.", false), "decline allowed")
	check(not d._reject_draft("Yes, I'll wait here. [stay]", false), "stay proposed")
	check(d._reject_draft("Yes, I'll wait here.", false) and d._next_purpose == "stop_stay_repair", "missing stay")
	check(actor.movement.type == "follow" and d.characters.maud_pie.history.is_empty(), "preview has no action or history side effects")
	d.free()


class WalkActions extends Node:
	var executors := {}
	var allowed := true
	var player := true
	var said := ""
	func context(_id: String, _targets: Dictionary) -> Dictionary:
		var caps := ["lead", "go_to", "look_at", "approach", "stand", "stay", "cancel", "sit"]
		if allowed: caps.append("follow")
		return {"player_said":said, "capabilities":caps, "targets":{"player":{}} if player else {},
			"locations":["landmark:horseville_market","landmark:burger_joint_01"],
			"place_labels":{"landmark:horseville_market":"Market","landmark:burger_joint_01":"Hayburger"}}


class Hud extends Node:
	var detail := ""
	func set_state(_s: String, _d: String) -> void: pass


func check_walk() -> void:
	# The real director, decoder, travel guard and speech staging run synchronously.
	# Intercept outbound providers, stop before playback and never dispatch to a world.
	var fixture := GDScript.new()
	fixture.source_code = """
extends "res://world/ai/conversation_director.gd"
var attempts := 0
var rejected := 0
func _action_targets(_id: String) -> Dictionary: return {}
func _listener_available() -> bool: return true
func _repair_response(_draft: String, _reason: String, _exchange: bool) -> bool:
	attempts += 1
	return true
func situation_block(_id: String) -> String: return ""
func system_prompt(_id: String) -> String: return "Fixture"
func _complete_solo(_p: String, _h: Array, _done: Callable) -> bool:
	attempts += 1
	return true
func _synthesize_voice(_t: String, _p: Dictionary, _e: String, _cb: Callable) -> bool: return true
func _next_group_beat() -> void: pass
func _fail(_why: String) -> void: rejected += 1
"""
	check(fixture.reload() == OK, "walk fixture")
	var d: Node = fixture.new()
	d.actions = WalkActions.new()
	d.add_child(d.actions)
	d.hud = Hud.new()
	d.add_child(d.hud)
	d._tag_regex.compile(d.EMOTION_TAG)
	d._current = "maud_pie"
	d.characters.maud_pie = {"profile":{"name":"Maud Pie"}, "history":[], "spoken":[]}
	d.characters.maud_pie.node = Node3D.new()
	d.add_child(d.characters.maud_pie.node)
	var actor := Executor.new()
	d.actions.add_child(actor)
	d.actions.executors.maud_pie = actor
	var gaze := " [look_at: player]"
	var market := " [go_to: landmark:horseville_market]"
	var lead := " [lead: player, landmark:burger_joint_01]"
	var approach := " [approach: player]"
	var owned := actor.movement.duplicate()
	# [request, response, expected action types, already following]
	for row: Array in [
		["It looks like my friend wants to see me. Do you want to come along?", "Yes, we can look at the view while we wait." + gaze + approach, ["look_at"], true],
		["Do you want to come along?", "Yes!" + approach, [], true],
		["Keep following me.", "I'm right behind you." + approach, [], true],
		["Come closer, please.", "Of course!" + approach, ["approach"], true],
		["Do you want to come along?", "Yes!" + approach, ["approach"], false],
		["Come along.", "Yes, I'll come closer." + approach, ["approach"], true],
		["Would you like to come along?", "Maybe later." + approach, ["approach"], true],
		["Can you help with the spare in the barn?", "Yes." + market, ["go_to"], true],
		["Follow me to the market.", "Yes, I'm right behind you." + market, ["follow"], false],
		["Follow me to the market.", "Sure!" + gaze + " [lead: player, landmark:horseville_market]", ["look_at","follow"], false],
		["Follow me to the market.", "Sure!" + gaze + " [follow: player]", ["look_at","follow"], false],
		["Follow me to Hayburger.", "Yes!" + gaze + lead, ["look_at"], true],
		["Follow me to Hayburger.", "Sure, I'll follow you." + gaze, ["look_at","follow"], false],
		["Would you mind if I lead you back to the market?", "Yes, lead the way." + market, ["follow"], false],
		["I'll walk you back home.", "Sure!" + market, ["follow"], false],
		["I'll lead us to the market.", "Okay!" + market, ["follow"], false],
		["I know the way to the market.", "I'll follow you!" + market, ["follow"], false],
		["Please lead me to Hayburger.", "Sure, follow me!" + lead, ["lead"], false],
		["Follow me to Hayburger.", "No, I'll stay here. [stay]", ["stay"], false],
		["Sure, let's walk over there.", "I am walking beside you toward the ridge; we can rest once we get there." + gaze, ["look_at","follow"], false],
		["Yeah, follow me and uh let's go to those hills together.", "I'm walking right beside you; we can see the hills together." + gaze, ["look_at","follow"], false],
		["Follow me.", "Yes!" + gaze, ["look_at","follow"], false],
		["Right, follow me then", "I am walking right behind you; the path is uneven but stable enough." + gaze, ["look_at","follow"], false],
		["I flew back, follow me and we'll walk over there.", "Walking after you is better than flying." + gaze, ["look_at","follow"], false],
		["Do you want to lead the way over to Hayburger?", "Fine, follow my shadow." + gaze + lead, ["look_at","lead"], false],
		["We could adventure without a map.", "That sounds like an adventure where we find things, not just what a map shows." + gaze + market, ["look_at"], true],
		["I see a rock over there. Let's go check it out.", "That looks interesting. Let's walk closer to see the layers." + gaze + market, ["look_at"], true],
		["Let's go check it out.", "Let's walk closer." + gaze, ["look_at"], true],
		["Let's go to the market.", "Sure, let's go!" + market, ["go_to"], true],
		["Let's go check it out.", "I'm heading to the market." + market, ["go_to"], true],
		["Let's go check out the market over there.", "Let's walk closer." + market, ["go_to"], true],
		["Let's go check it out.", "The market looks closer now." + market, ["go_to"], true],
		["Let's go check it out.", "I'm off on my own." + market, ["go_to"], true],
		["Follow me.", "I'll follow you. [look_at: player] [mood: happy] [friendship: +1]", ["look_at", "follow"], false],
		["Follow me.", "I am right behind you! [look_at: player] [stand]", ["look_at","follow"], false],
		["I will walk you back home.", "That sounds like a fine idea! We can head back to the farm together.", ["follow"], false],
		["Alright, well, do you mind if I walk you home?", "That sounds wonderful!", ["follow"], false],
		["Follow me.", "Sure!" + gaze + " [follow: player]", ["look_at","follow"], false],
		["Follow me.", "Sure!" + gaze, ["look_at"], true],
		["Follow me.", "No, I'll stay here. [stay]", ["stay"], false],
		["Follow me.", "Where are we going?" + gaze, ["look_at"], false],
		["Don't follow me.", "Okay, I'll stay here. [stay]", ["stay"], true],
		["Seems like the follow didn't go through.", "I'm right beside you." + gaze, ["look_at"], false],
		["Would you like me to lead the way?", "Yes, please! Lead the way!" + gaze, ["look_at","follow"], false],
		["Want to try following me, Applejack?", "Lead the way, partner. I'm right behind ya.", ["follow"], false],
		["I know the way. Follow me.", "Ooh! I'm right behind you!" + lead, ["follow"], false],
		["Let's go for a walk.", "A walk sounds lovely! [stand]", ["follow"], false],
	]:
		actor.movement = owned.duplicate() if row[3] else {}
		actor.command_owner = "follow1" if row[3] else ("rest_after_command" if d._turn_id < 2 else "")
		var before := actor.movement.duplicate()
		d.group.clear()
		d._turn_id += 1
		d._pending_actions = []
		d._player_text = row[0]
		d.actions.said = row[0]
		d.state = "thinking"
		d.attempts = 0
		d.rejected = 0
		d._on_reply(row[1], "", d._turn_id)
		var types: Array = d._pending_actions.map(func(a): return a.type)
		check(types == row[2] and d.attempts == 0 and d.rejected == 0 and d.state == "rendering",
			"walk %s got %s attempts %d" % [row[0], types, d.attempts])
		check("[follow" not in d._pending_text and "[go_to" not in d._pending_text, "no action tag in staged voice")
		if d.group.active():
			var all_actions := []
			for beat: Dictionary in d.group.beats: all_actions.append_array(beat.actions)
			check(all_actions == d._pending_actions, "multi-sentence actions staged once")
		check(actor.movement == before and not d.WALK_RESOLVER.on_check.is_valid(), "no early dispatch or leaked callback")
		for action: Dictionary in d._pending_actions:
			check(d.ACTION_SCHEMA.validate(action, d.actions.context("maud_pie", {})) == "", "valid proposal")
	# A stale movement record does not justify dropping an approach.
	d.group.clear()
	d._turn_id += 1
	d.state = "thinking"
	d._player_text = "Want to come along?"
	d.actions.said = d._player_text
	actor.movement = owned.duplicate()
	actor.command_owner = "elsewhere"
	d._pending_actions = []
	d._on_reply("Yes!" + approach, "", d._turn_id)
	check(d._pending_actions.size() == 1 and d._pending_actions[0].type == "approach", "unowned follow cannot suppress approach")
	# Earlier playtests and negative contrasts from the archived action suite.
	var policy: Script = d.WALK_RESOLVER
	for row in [
		["Let's go back.", "May luck follow you through every door."],
		["Follow me.", "The boulder is right behind you."],
		["Why should you follow me?", "Yes."],
		["Follow me.", "Okay, I'll sit here."],
		["The story ends with the words follow me.", "Sure."],
		["Can I quote 'follow me' in my story?", "Absolutely."],
		["Remember, I said follow me.", "Yes."],
		["I am already following you.", "Sure."],
		["I won't walk you home.", "Okay."],
		["Please take the lead.", "Sure, I'll follow you."],
		["Would you lead the way?", "Yes, follow me!"],
		["Follow me.", "I will follow you if I finish work."],
		["Follow me.", "Sure, but I would rather stay."],
		["Follow me.", "I can't follow you right now."],
		["Follow me.", "Maybe later."],
		["Follow me.", "You said I'm right behind you."],
		["Everyone follow me.", "I'm right behind you!"],
		["I know the way.", "Yes."],
		["Let's sit down here.", "Yes!"],
		["I'll follow you to the library.", "Sure."],
		["Follow her.", "I'm right behind you!"],
		["Do you like cupcakes?", "Absolutely!"],
		["Follow me.", "I'd rather stay here."],
		["Don't follow me.", "I am walking beside you."],
		["Stop following me.", "Sure."],
		["You don't have to follow me.", "Sure."],
	]:
		check(policy.decision(row[0], row[1], [], false) == "", "abstain " + row[0] + row[1])
	var near := {"type":"approach","target_id":"player"}
	for request in ["Do you want to come along and give me a hug?", "Come closer, then follow me.", "Don't come along.", "I said come along.", "Come along with Twilight.", "Let's sit here."]:
		check(policy.decision(request, "Sure!", [near], true) == "", "allow approach " + request)
	for actions in [[{"type":"approach","target_id":"minuette"}], [near,{"type":"sit"}], [near, near]]:
		check(policy.decision("Come along.", "Yes!", actions, true) == "", "protect other actions")
	for verb in ["cancel","stay","approach","go_home","sit","pay_player","follow"]:
		check(policy.decision("Follow me.", "Sure!", [{"type":verb}], false) == "", "retain " + verb)
	for answer in ["Yes!", "No worries, I'll follow you.", "Lead the way!", "I'm coming!", "Right behind ya!", "No problem!"]:
		check(policy.decision("Follow me.", answer, [], false) == "follow", "recognized " + answer)
	d.group.clear()
	d.state = "thinking"
	d._player_text = "Follow me."
	d._turn_id += 1
	actor.movement = {}
	actor.command_owner = ""
	for blocked in ["unavailable", "missing player", "occupied", "stale", "proactive", "authored", "other listener", "group", "wrong turn"]:
		d.actions.allowed = blocked != "unavailable"
		d.actions.player = blocked != "missing player"
		actor.command_owner = "story" if blocked == "occupied" else ""
		actor.movement = owned.duplicate() if blocked == "stale" else {}
		d._proactive_turn = blocked == "proactive"
		d._authored_active = "story" if blocked == "authored" else ""
		d._listener_id = "minuette" if blocked == "other listener" else "player"
		if blocked == "group": d.group.members.assign(["maud_pie","minuette"])
		d._pending_actions = []
		d.state = "thinking"
		d._on_reply("I'm right behind you!", "", d._turn_id + (1 if blocked == "wrong turn" else 0))
		check(d._pending_actions.is_empty() and not policy.on_check.is_valid(), "no invention " + blocked)
		d.group.clear()
	d.free()


func check_travel_prompts(d: Node) -> void:
	var client: Node = d.LLM.new()
	var edits: Script = load("res://world/ai/prompt_overrides.gd")
	var rules: String = d._prompts.SOLO_ACTIONS + "\n" + d._prompts.RELATIONSHIP_RULES
	var exchange: String = edits.text("director_prompts.08d97bc8")
	for provider in ["openai", "gemini", "anthropic"]:
		client.configure({"provider":provider, "model":"test", "base_url":"https://example.invalid"})
		var messages := [{"role":"user","content":"Follow me to the market."}]
		var solo: String = client.build_request(rules, messages).body
		var multi: String = client.build_request(exchange, messages).body
		check(("never [follow]" in solo) != enabled and ("Follow Anon only" in solo) != enabled, "solo " + provider)
		check(("each invited pony who accepts" in multi) == enabled and ("never [follow]" in multi) != enabled, "group " + provider)
		check(("He leads and you follow" in solo) == enabled, "who leads " + provider)
		check("Follow me to the market." in multi and "Follow me to the market." in solo, "cue unchanged")
	var key := "director_prompts.08d97bc8"
	check(edits.save(key, "Personal travel rule. " + exchange) == "", "edit group prompt")
	var edited: String = client.build_request(exchange, []).body
	check("Personal travel rule." in edited and "never [follow]" in edited, "keep personal movement rules")
	check(edits.revert(key) == "", "restore stock group prompt")
	client.free()


func check_threads() -> void:
	var world: Node = load("res://world/ai/world_context.gd").new()
	root.add_child(world)
	if world.story == null: world.story = load("res://world/ai/memory/story_memory.gd").new()
	var memory: RefCounted = world.story
	check(memory.open("user://travel.db"), "test journal")
	memory.clock = func(): return {"day":5,"minute":70}
	var store: RefCounted = memory.store
	var actor := "maud_pie"
	var line: int = store.add_line(5, 60, "park", "say", "player", actor, "Soon: a spoken word.", [actor])
	store._run("INSERT INTO threads (pony,text,opened) VALUES (?,?,?);", [actor,"Soon: stale forecast",line])
	memory._store_brain("WANT maud_pie: inspect mica\nNEXT: predicted trip", actor, [actor])
	var context: String = memory.context_for(actor, [], "mica", false)
	check(("stale forecast" in context) != enabled, "existing prediction prompt")
	check(("predicted trip" in context) != enabled, "new prediction prompt")
	check("inspect mica" in context and "Soon: a spoken word." in context, "real wants and speech retained")
	check("stale forecast" in str(store.open_threads(actor,12)), "legacy row retained")
	check(("predicted trip" in str(store.open_threads(actor,12))) != enabled, "prediction promotion")
	check("NEXT: predicted trip" in str(store.witnessed(actor, 8)), "private note retained")
	store.close()
	world.free()


func check_group_walk() -> void:
	var fixture := GDScript.new()
	fixture.source_code = """
extends "res://world/ai/conversation_director.gd"
var attempts := 0
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
func _exit_tree() -> void: pass
func _action_targets(_id: String) -> Dictionary: return {}
func _listener_available() -> bool: return true
func _group_turn_valid() -> bool: return true
func _repair_response(_draft: String, _reason: String, _exchange: bool) -> bool:
	attempts += 1
	return true
func _next_group_beat() -> void: call("_remove_inferred_followers")
func _fail(_why: String) -> void: attempts += 1
"""
	if fixture.reload() != OK:
		check(false, "group fixture")
		return
	var d: Node = fixture.new()
	root.add_child(d)
	d.config = d.CONFIG.load_config([])
	d.player_head = Camera3D.new()
	d.add_child(d.player_head)
	d.actions = WalkActions.new()
	d.add_child(d.actions)
	d._tag_regex.compile(d.EMOTION_TAG)
	var ids: Array[String] = ["maud_pie", "minuette", "pokey_pierce"]
	for id in ids:
		var node := Node3D.new()
		d.add_child(node)
		node.position = Vector3(0,0,1+ids.find(id))
		d.characters[id] = {"node":node,"profile":{"name":id.capitalize()},"spoken":[],"history":[],"heard":[],"prompt":""}
		var executor := Executor.new()
		executor.movement = {}
		executor.command_owner = ""
		d.actions.add_child(executor)
		d.actions.executors[id] = executor
	if "--stack" in OS.get_cmdline_user_args():
		check(d._group_turns.get("_use_earshot_fix") == true, "Conversation Fixes still active")
		check(d._holds.get_script() == load("res://world/ai/director_holds.gd"), "holds still active")
		check(d._contacts.get_script() == load("res://world/ai/director_contacts.gd"), "contacts still active")
	var go := " [go_to: landmark:horseville_market]"
	var lead := " [lead: player, landmark:horseville_market]"
	for row: Array in [
		["Everyone, follow me to the market.", "maud_pie: Yes!" + lead + "\nminuette: I'll follow you." + go + "\npokey_pierce: No, I'll stay here. [stay]", ["maud_pie:follow","minuette:follow","pokey_pierce:stay"]],
		["Minuette, follow me to the market.", "maud_pie: Sure!\nminuette: Yes, right behind you. [look_at: player]", ["minuette:look_at","minuette:follow"]],
		["Follow me to the market.", "maud_pie: Sure! [follow: player]\nminuette: Yes!", ["maud_pie:follow"]],
		["Maud, follow me and find Minuette.", "maud_pie: Okay!" + go + "\nminuette: Yes!", ["maud_pie:follow"]],
		["Everyone, follow me.", "maud_pie: I'll follow you!" + go + "\nminuette:" + go, ["maud_pie:follow"]],
		["Maud and Minuette, follow me.", "maud_pie: Sure!\nminuette: Yes!\npokey_pierce: Absolutely!", ["maud_pie:follow","minuette:follow"]],
		["Maud, follow me.", "maud_pie: Sure!\nminuette: Let's go to the market!" + go, ["maud_pie:follow","minuette:go_to"]],
		["Maud, come along.", "maud_pie: Yes! [look_at: player] [approach: player]\nminuette: Good luck!", ["maud_pie:look_at"], true],
		["Minuette, come along.", "maud_pie: Yes! [approach: player]\nminuette: No thanks.", ["maud_pie:approach"], true],
		["Maud, keep following me to the market.", "maud_pie: Yes!" + go + "\nminuette: Okay!", [], true],
		["Lead me to the market.", "maud_pie: Yes." + lead, ["maud_pie:lead"]],
		["Let's go to the market.", "maud_pie: Okay!" + go, ["maud_pie:go_to"]],
	]:
		d.group.clear()
		d.group.members.assign(ids)
		d._turn_id += 1
		d._current = ids[0]
		var maud: Node = d.actions.executors.maud_pie
		var active := row.size() > 3
		maud.movement = {"id":"f","type":"follow","target_id":"player","status":"running"} if active else {}
		maud.command_owner = "f" if active else ""
		d._player_text = row[0]
		d.actions.said = row[0]
		d.state = "thinking"
		d.attempts = 0
		d._on_group_reply(row[1], "", d._turn_id)
		var got := []
		for beat: Dictionary in d.group.beats:
			for action: Dictionary in beat.actions:
				got.append(beat.speaker_id + ":" + action.type)
		check(got == row[2] and d.attempts == 0, "group %s got %s attempts %d" % [row[0], got, d.attempts])
		check(d._player_text == row[0], "unchanged player cue")
		if row[0] == "Maud, follow me." and d._group_turns.get("_arrivals") is Array:
			check(d._group_turns._arrivals.is_empty(), "no invented arrival")
		check(not d.group.resolve_player_walk.is_valid() and not d.WALK_RESOLVER.on_check.is_valid(), "group callbacks cleared")
	d.free()


var diary_seconds := 0.0

func diary_reply(ponies: Array) -> String:
	var reply := ""
	for pony in ponies: reply += "PONY %s\nAnon: Friend.\nFuture hooks: None.\n" % pony
	return reply


func check_diaries() -> void:
	var world: Node = load("res://world/ai/world_context.gd").new()
	root.add_child(world)
	check(world.open_world("fixture", "user://diary-tests"), "world opens diary")
	var mem: RefCounted = world.story
	var db: RefCounted = mem.store
	check(mem.has_method("_diary_session") == enabled, "active world diary extension")
	if not enabled or not mem.has_method("_diary_session"):
		world.free()
		return
	check(db.get("diary_revision") == 0, "journal rollback guard")
	mem.summary_clock = func(): return diary_seconds
	var names := ["a","b","c","d","e","f","g","h","i","j","k","player"]
	db.add_line(1,1,"","brain","a","","private",["a"])
	db.add_line(1,2,"","intention","a","","unconfirmed",["a"])
	var shared: int = db.add_line(1,3,"","say","player","a","Shared news",names)
	db.add_line(1,4,"","say","a","player","Only Alpha",["a"])
	var last: int = db.add_line(1,5,"","say","k","player","Only Kilo",["k"])
	check(not mem.needs_summary() and mem.needs_summary(1), "normal trigger")
	var first: Dictionary = mem.summary_request()
	check(first.ponies == names.slice(0,8) and first.output_tokens == 2760, "crowd split within output cap")
	check("Shared news" in first.user and "Only Alpha" in first.user and "Only Kilo" not in first.user, "only relevant events")
	check("private" not in first.user and "unconfirmed" not in first.user and "[Known to: A, B, C, D, E, F, G, H, I, J, K, Anon]" in first.user, "witness labels and filtering")
	mem.summarizing = true
	check(not mem.needs_summary(1), "one in flight")
	check(mem.finish_summary(diary_reply(first.ponies), "", first) == 8, "eight complete blocks")
	check(mem._covered() == shared - 1 and db.summary("pony:a").through == last and db.summary("pony:i").through == 0, "no skipped witness")
	check(not mem.needs_summary(1), "success cooldown")
	diary_seconds += 46
	check(mem.needs_summary(1), "pending crowd")
	var second: Dictionary = mem.summary_request()
	check(second.ponies == ["i","j","k"] and "Only Kilo" in second.user and "Only Alpha" not in second.user, "remaining audience")
	check(mem.finish_summary(diary_reply(["i","j"]), "", second) == 2, "partial success")
	check(mem._covered() == shared-1 and db.summary("pony:k").through == 0, "clean reply with missing pony")
	var third: Dictionary = mem.summary_request()
	check(third.ponies == ["k"] and "Shared news" in third.user, "remaining pony retries")
	check(mem.finish_summary("PONY k\nA short entry.", "", third) == 1, "complete last block without standard footer")
	check(mem._covered() == last and db.summary("pony:k").text == "A short entry.", "prefix caught up, no delimiter stored")
	check(mem.finish_summary("PONY k\nLate", "", third) == 0 and db.summary("pony:k").text == "A short entry.", "duplicate ignored")
	db.add_line(1,6,"","say","a","b","Later",["a","b"])
	var cut: Dictionary = mem.summary_request()
	check(mem.finish_summary(diary_reply(["a"]) + "PONY b\nUnfinished", "limit", cut) == 1, "cutoff keeps complete block")
	check(mem._covered() == last and mem._summary_shrink == 1 and db.summary("pony:b").through == last, "cutoff leaves unfinished pony")
	var retry: Dictionary = mem.summary_request()
	check(retry.ponies == ["b"], "skip completed pony")
	check(mem.finish_summary("", "failed", retry) == 0 and mem._summary_shrink == 2, "stock backoff")
	diary_seconds += 119
	check(not mem.needs_summary(1), "failure cooldown")
	diary_seconds += 2
	check(mem.needs_summary(1), "retry after backoff")
	var stale: Dictionary = mem.summary_request()
	db.rollback(last)
	db.add_line(1,7,"","say","b","player","New history",["b"])
	check(mem.finish_summary(diary_reply(["b"]), "", stale) == 0 and mem._covered() == 0 and db.summary("pony:b").through == last, "reject reply after id reuse")
	check(mem.needs_summary(1), "new branch ready")
	var fresh: Dictionary = mem.summary_request()
	check("New history" in fresh.user and "Later" not in fresh.user, "re-read replaced line")
	check(mem.open(db.path) and mem.finish_summary(diary_reply(["b"]), "", fresh) == 0, "reject callback after reopening same path")
	db.rollback(0)
	check(mem._covered() == 0 and db.summary("pony:a").through == 0, "rollback past per-pony progress")
	for i in mem.DIARY_PAGE: db.add_line(1,0,"","intention","a","","ignore",["a"])
	var next: int = db.add_line(2,0,"","say","player","a","next page",["a"])
	check(not mem.needs_summary(1) and mem.needs_summary(1), "poll resumes on next page")
	check(mem.summary_request().is_empty() and mem._covered() == next-1, "settle noise only")
	var pending: Dictionary = mem.summary_request()
	check(pending.ponies == ["a"] and "next page" in pending.user, "no skipped story")
	db._run("CREATE TEMP TRIGGER ignore_one BEFORE INSERT ON summary WHEN NEW.key = 'pony:a' BEGIN SELECT RAISE(IGNORE); END;")
	check(mem.finish_summary(diary_reply(["a"]), "", pending) == 0 and mem._covered() == next-1, "failed write rolls back global progress")
	db._run("DROP TRIGGER ignore_one;")
	db.rollback(0)
	# A full-size group can be followed by a different one. A character
	# cutoff must still leave the next event for a subsequent request.
	db.add_line(1,1,"","say","player","a","A".repeat(1250),["a"])
	db.add_line(1,2,"","say","player","b","B".repeat(1250),["b"])
	var small: Dictionary = mem.summary_request(1500)
	check(small.ponies == ["a"] and "BBBB" not in small.user, "character budget")
	check(mem.finish_summary(diary_reply(["a"]), "", small) == 1 and mem.summary_request().ponies == ["b"], "next event stays pending")
	db.close()
	world.free()
