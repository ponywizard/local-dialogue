extends "res://world/ai/pony_intent_consistency.gd"
## Called on the actual decoded list before the stock travel retry. The director
## supplies a callback only during synchronous validation of a solo player turn.
const WALK := preload("res://mods/local_dialogue/follow_resolver.gd")

static func missing(request: String, speech: String, actions: Array) -> String:
	if WALK.solo.is_valid() and WALK.solo.call(request, speech, actions): return ""
	return super(request, speech, actions)
