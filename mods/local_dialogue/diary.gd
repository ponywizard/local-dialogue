extends "res://world/ai/memory/story_memory.gd"
## Keep the game's prompt, witness filtering, timers, token limits and parser.
## A crowded event can take several calls. The global cursor is the contiguous
## prefix completed for EVERY witness. Individual diaries may run ahead of it.
const DIARY_PAGE := 128
var _polling := false
var _read_page := false
var _slots := 0
var _first_pending := {}
var _serial := 0
var _session := ""


func _diary_session() -> String:
	return "%s:%s" % [store.db.get_instance_id(), store.get("diary_revision")]


func needs_summary(trigger_chars := SUMMARY_TRIGGER_CHARS) -> bool:
	if not is_open(): return false
	var session := _diary_session()
	if session != _session:
		_session = session
		_pending_key = ""
		summarizing = false
		_summary_next_at = 0.0
		_summary_shrink = 0
		_summary_failures = 0
	_polling = true
	_read_page = false
	var ready := super(trigger_chars)
	_polling = false
	return ready


func _story_rows(after: int, limit := 4000) -> Array:
	if _polling:
		# Stock keeps the pending character count and scan cursor between
		# polls. Yield after one page instead of reading to EOF in one frame.
		if _read_page: return []
		_read_page = true
		return super(after, mini(limit, DIARY_PAGE))
	if _slots == 0: return super(after, limit)
	var rows := super(after, mini(limit, DIARY_PAGE))
	var selected := {}
	for row: Dictionary in rows:
		if row.story == "": continue
		var fresh := []
		for pony: String in row.fresh:
			if not _first_pending.has(pony): _first_pending[pony] = int(row.id)
			if selected.size() < _slots: selected[pony] = true
			if selected.has(pony): fresh.append(pony)
		# Keep original witness labels, including Golden Feather's edits.
		# Only request blocks from this cohort. Later cohorts get their own
		# pass starting at the first event still missing a witness.
		row.fresh = fresh
		if fresh.is_empty(): row.story = ""
	return rows


func _story_batch(max_ponies: int, max_chars: int) -> Dictionary:
	_first_pending = {}
	_slots = max_ponies
	var batch := super(max_ponies, max_chars)
	_slots = 0
	return batch


func summary_request(max_chars := SUMMARY_BATCH_CHARS) -> Dictionary:
	var request := super(max_chars)
	if not request.is_empty():
		_serial += 1
		request.diary_serial = _serial
		request.diary_session = _diary_session()
		request.diary_start = _covered()
		request.diary_first = _first_pending
	return request


func finish_summary(text: String, error: String, request: Dictionary) -> int:
	if request.has("diary_serial"):
		if not is_open() or request.diary_session != _diary_session() or request.diary_serial != _serial: return 0
		_serial += 1
		if request.diary_start != _covered() or int(request.through) > store.last_line_id():
			summarizing = false
			return 0
	return super(text, error, request)


func apply_summary(text: String, through: int, request: Dictionary = {}, complete := true) -> int:
	if not request.has("diary_first"): return super(text, through, request, complete)
	# The stock complete-response path credits omitted ponies. Use the
	# partial-response parser instead. On a clean end, an empty local header
	# delimits the last real block. It never goes to the provider or journal.
	if not store._run("SAVEPOINT local_diary;"): return 0
	var stored := super(text + ("\nPONY:" if complete else ""), through, request, false)
	var safe := through
	var written := 0
	for pony: String in request.diary_first:
		var first := int(request.diary_first[pony])
		if first > through: continue
		if int(store.summary("pony:" + pony).through) >= through:
			written += 1
		else:
			safe = mini(safe, first - 1)
	# Commit diary blocks and their common prefix together. A failed write
	# must never skip a witness or leave the optimistic stock cursor behind.
	if stored > 0 and written == stored and store.set_summary("through", "", safe):
		if store._run("RELEASE local_diary;"):
			# The director prints the end of the requested range. Report the
			# shared cursor too so a partial pass is visible without logging text.
			print("[local_dialogue] diary blocks=", stored, "/", request.ponies.size(),
				" covered=", safe, " batch_end=", through, " journal_end=", store.last_line_id())
			return stored
	store._run("ROLLBACK TO local_diary;")
	store._run("RELEASE local_diary;")
	return 0
