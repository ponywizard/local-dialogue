extends SceneTree
## Verify that a split event survives the game's actual save/restore path.
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func run() -> void:
	if not FileAccess.file_exists("user://.stock-smoke") or "--no-ai" not in OS.get_cmdline_user_args():
		quit(2)
		return
	var saves: Script = load("res://world/game_saves.gd")
	var resume := "--resume" in OS.get_cmdline_user_args()
	var enabled := not "--disabled" in OS.get_cmdline_user_args()
	if resume:
		var slots: Array = saves.catalogue()
		if slots.is_empty() or not saves.stage(slots[0]):
			quit(3)
			return
	else:
		saves.stage_new_game()
	var game: Node = load("res://world/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	while not is_instance_valid(game.saves) or not game.saves.ready_to_save: await physics_frame
	var mem: RefCounted = game.world_context.story
	var store: RefCounted = mem.store
	check(mem.has_method("_diary_session") == enabled, "world diary extension")
	if not resume:
		store.set_summary("through", "", store.last_line_id())
		var group := ["applesack","berry_punch","charity","cloudchaser","flitter","lemon_hearts","maud_pie","minuette","purple_smart"]
		var shared: int = store.add_line(1,1,"","say","player","maud_pie","Shared fixture",group)
		var request: Dictionary = mem.summary_request()
		var text := ""
		for pony in request.ponies:
			text += "PONY %s\nAnon: Test entry.\nFuture hooks: None.\n" % pony
		check(mem.finish_summary(text, "", request) == 8 and mem._covered() < shared, "split before save")
		check(game.saves.save_slot(0), "save queued")
		while game.saves.busy: await physics_frame
		check(not saves.catalogue().is_empty(), "saved")
	else:
		var pending: Dictionary = mem.summary_request()
		check("Test entry." in store.summary("pony:maud_pie").text, "saved diary")
		check("purple_smart" in pending.ponies and "Shared fixture" in pending.user, "remaining witness survives")
		check("maud_pie" not in pending.ponies, "covered witness stays covered")
	print("DIARY_WORLD resume=", resume, " enabled=", enabled, " failures=", failures)
	quit(int(failures > 0))
