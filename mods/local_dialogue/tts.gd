extends "res://world/ai/tts_client.gd"

const REPLY_TEXT := preload("res://mods/local_dialogue/reply_text.gd")

func spoken_text(text: String) -> String:
	return super(REPLY_TEXT.public_text(text))

## Keep reviewed vocal cues like (giggles) only for Breeze/MOSS backends;
## strip them for OpenAI and other providers that would read them aloud literally.
func voice_text(text: String) -> String:
	var out := super(text)
	if provider in ["moss", "remote", "gradio"]:
		return out
	var emotion := _line_emotion(out, "")
	var spoken := REPLY_TEXT.without_vocal_cues(spoken_text(out))
	if spoken.is_empty(): return ""
	return ("[%s] " % emotion if EMOTION_IDS.has(emotion) else "") + spoken

func _start_chatter(text: String, profile: Dictionary, emotion: String, on_done: Callable) -> bool:
	return super(REPLY_TEXT.without_vocal_cues(text), profile, emotion, on_done)
