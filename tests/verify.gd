extends SceneTree
## Run only in a new disposable profile. All dialogue is synthetic.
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
	var api: Node = mods.find_child("ChainTracker", true, false).get_parent().ai
	check_budgets(d, api)
	check_routes(d)
	if enabled:
		check_cards(d)
		check_text(d)
		check_repair()
	d.free()
	print("LOCAL_TEST enabled=", enabled, " checks=", count, " failures=", failures)
	quit(1 if failures else 0)

func check_budgets(d: Node, api: Node) -> void:
	var memory: Script = load("res://world/ai/memory/story_memory.gd")
	var client: Node = d.LLM.new()
	for kind in ["summary", "story_summary"]:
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
	d._player_text = "Please wait here."
	var actor := Executor.new()
	d.actions.add_child(actor)
	d.actions.executors.maud_pie = actor
	check(not d._reject_draft("No, I need to go.", false), "decline allowed")
	check(not d._reject_draft("Yes, I'll wait here. [stay]", false), "stay proposed")
	check(d._reject_draft("Yes, I'll wait here.", false) and d._next_purpose == "stop_stay_repair", "missing stay")
	check(actor.movement.type == "follow" and d.characters.maud_pie.history.is_empty(), "preview has no action or history side effects")
	d.free()
