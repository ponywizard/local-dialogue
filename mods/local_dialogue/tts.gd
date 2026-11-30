extends "res://world/ai/tts_client.gd"

const REPLY_TEXT := preload("res://mods/local_dialogue/reply_text.gd")

func spoken_text(text: String) -> String:
	return super(REPLY_TEXT.public_text(text))
