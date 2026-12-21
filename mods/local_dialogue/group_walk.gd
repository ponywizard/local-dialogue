extends "res://world/ai/pony_group_conversation.gd"

## Bound only during the director's live player reply, after any draft preview.
## Keep the actor and the validated actions together before the game checks
## for missing travel and before it infers extra participants.
var resolve_player_walk: Callable

func decode(text: String, turn: int, contexts: Dictionary, bind_request := false) -> Dictionary:
	var result := super(text, turn, contexts, bind_request)
	if bind_request and not ambient and result.has("beats") and resolve_player_walk.is_valid():
		resolve_player_walk.call(result.beats, turn, contexts)
	return result
