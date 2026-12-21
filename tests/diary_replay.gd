extends SceneTree
## Replay an isolated fixture with synthetic replies. Never contact a provider.
var seconds := 0.0

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	if "--no-ai" not in OS.get_cmdline_user_args() or not FileAccess.file_exists("user://.stock-smoke") or not FileAccess.file_exists("user://diary-replay.db"):
		quit(2)
		return
	var world: Node = load("res://world/ai/world_context.gd").new()
	root.add_child(world)
	if world.story == null: world.story = load("res://world/ai/memory/story_memory.gd").new()
	var memory: RefCounted = world.story
	if not memory.open("user://diary-replay.db"):
		quit(3)
		return
	memory.summary_clock = func(): return seconds
	var calls := 0
	var times := []
	var writes := []
	var blocks := 0
	var chars := 0
	var idle := 0
	var store: RefCounted = memory.store
	print("DIARY loaded=", memory.has_method("_diary_session"), " covered=", memory._covered())
	for i in 7000:
		seconds += 5
		var start := Time.get_ticks_usec()
		var request: Dictionary = memory.summary_request() if memory.needs_summary() else {}
		var elapsed := Time.get_ticks_usec() - start
		if request.is_empty():
			idle += 1
			if idle > 70: break
			continue
		idle = 0
		times.append(elapsed)
		calls += 1
		chars += request.user.length()
		var reply := ""
		for pony in request.ponies:
			reply += "PONY %s\nAnon: %s\nFuture hooks: None.\n" % [pony, "Example. ".repeat(32)]
		var begin := Time.get_ticks_usec()
		var stored: int = memory.finish_summary(reply, "", request)
		writes.append(Time.get_ticks_usec() - begin)
		if stored != request.ponies.size():
			printerr("DIARY failed ", calls, " ", stored)
			quit(1)
			return
		blocks += stored
		if calls in [1,10,25,50,75,110] or calls % 50 == 0:
			print("DIARY calls=", calls, " covered=", memory._covered(), " maud=", store.summary("pony:maud_pie").through, " blocks=", blocks, " chars=", chars)
		if calls == 600: break
	if times.is_empty():
		quit(4)
		return
	print("DIARY final calls=", calls, " covered=", memory._covered(), " maud=", store.summary("pony:maud_pie").through, " blocks=", blocks, " chars=", chars)
	var first := times.slice(0, 10)
	first.sort()
	times.sort()
	writes.sort()
	print("DIARY us first10median=", first[first.size()/2], " median=", times[calls/2], " p95=", times[int(calls*0.95)], " max=", times[-1], " write95=", writes[int(calls*0.95)])
	store.close()
	world.free()
	quit()
