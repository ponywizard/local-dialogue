extends "res://world/ai/memory/story_store.gd"

var diary_revision := 0

## The journal already holds the entire private note. A NEXT prediction is
## neither a WANT nor an accepted plan. Do not open a second record for it.
func add_thread(pony: String, text: String, opened: int) -> int:
	if text.begins_with("Soon:"): return 0
	return super(pony, text, opened)


## Only the time-bounded reads build prompts. Leave bookkeeping reads intact.
func open_threads(pony: String, limit := 4, now_day := -1, now_minute := 0) -> Array:
	var rows := super(pony, limit, now_day, now_minute)
	if now_day < 0: return rows
	return rows.filter(func(row: Dictionary): return not str(row.text).begins_with("Soon:"))


# Rolled-back line IDs can be reused on the same connection.
func rollback(through: int) -> void:
	diary_revision += 1
	super(through)
