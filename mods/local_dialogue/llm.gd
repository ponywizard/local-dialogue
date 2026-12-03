extends "res://world/ai/llm_client.gd"

const GROUP_CUE_PREFIX := "Respond to the player's latest words: "

## The stock director sends initial replies, revisions and output-length repairs
## through this client. Label the player's words in solo and addressed group turns.
func _complete(system: String, messages: Array, on_done: Callable, limits: Dictionary) -> bool:
	var director := get_parent()
	if director != null and on_done.get_object() == director and "_player_text" in director:
		var method := on_done.get_method()
		var cue := str(director.get("_player_text"))
		if method == &"_on_reply":
			messages = _label_player_speech(messages, cue)
		elif method == &"_on_group_reply" and not bool(director.group.ambient):
			messages = _label_group_player_speech(messages, cue)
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

func _label_group_player_speech(messages: Array, cue: String) -> Array:
	if cue.is_empty() or messages.is_empty(): return messages
	var last: Dictionary = messages[-1]
	if last.get("role") != "user": return messages
	var content := str(last.get("content", ""))
	var target := GROUP_CUE_PREFIX + cue
	if content.begins_with(target) and (content.length() == target.length() or content[target.length()] == "\n"):
		var outgoing := messages.duplicate()
		last = last.duplicate()
		last.content = "Respond to the player's latest words:\nPLAYER: " + content.substr(GROUP_CUE_PREFIX.length())
		outgoing[-1] = last
		return outgoing
	return _label_player_speech(messages, cue)
