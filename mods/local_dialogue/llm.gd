extends "res://world/ai/llm_client.gd"

## The stock director sends initial replies, revisions and output-length repairs
## through this client. Only its solo reply callback represents the pony answering.
func _complete(system: String, messages: Array, on_done: Callable, limits: Dictionary) -> bool:
	var director := get_parent()
	if director != null and on_done.get_object() == director and on_done.get_method() == &"_on_reply" and "_player_text" in director:
		messages = _label_player_speech(messages, str(director.get("_player_text")))
	return super(system, messages, on_done, limits)

func _label_player_speech(messages: Array, cue: String) -> Array:
	if cue.is_empty() or messages.is_empty(): return messages
	var last: Dictionary = messages[-1]
	if last.get("role") != "user": return messages
	var content := str(last.get("content", ""))
	# Time-gap and payment notes can precede the speech, and a photo note can
	# follow it. Match the whole cue between line boundaries, including multiline speech.
	var start := ("\n" + content + "\n").find("\n" + cue + "\n")
	if start < 0: return messages
	var outgoing := messages.duplicate()
	last = last.duplicate()
	last.content = content.insert(start, "PLAYER: ")
	outgoing[-1] = last
	return outgoing
