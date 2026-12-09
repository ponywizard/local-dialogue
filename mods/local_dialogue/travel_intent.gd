extends "res://world/ai/pony_intent_consistency.gd"

const STOP_GUARD := preload("res://mods/local_dialogue/follow_stop.gd")

## Stock tests "follow me" inside "don't follow me". Scope that invitation
## check to affirmative words and let a pony explicitly stay behind.
static func missing(request: String, speech: String, actions: Array, context: Dictionary = {}) -> String:
	if not context.is_empty():
		# The extended Overhaul API passes live state as a fourth argument.
		# Stock has only three, so a four-argument super call cannot compile there.
		var own: Script = missing.get_object()
		return own.get_base_script().call("missing", request, speech, actions, context)
	if STOP_GUARD.stops(actions, ""):
		var answer := STOP_GUARD.plain(speech)
		if STOP_GUARD.promises(answer) or (STOP_GUARD.requested(request) and STOP_GUARD.agrees(answer)): return ""
	return super(STOP_GUARD.invitation_text(request), speech, actions)
