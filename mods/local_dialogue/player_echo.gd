extends RefCounted

const CONTROLS := preload("res://world/ai/speech_controls.gd")
const SENTENCES := preload("res://world/ai/speech_sentences.gd")
const VARIETY := preload("res://world/ai/dialogue_variety.gd")
const PLAYER_ECHO_REPAIR := "The draft gave the player's own words to a pony. Answer the player's latest words afresh from the pony's point of view. A pony may quote or question what she heard as part of her own response."
const PLAYER_ECHO_NOTICE := "The pony repeated your line. Please try again."
const REPEAT_REQUEST := "(?i)\\b(?:repeat (?:after me|this|that)|say (?:it |that |this )?back|say (?:it |this )?with me)\\b"
const RECIPROCAL_COURTESY := ("^(?:(?:absolutely|alright|okay|well|sure|yeah|yes) )*(?:"
	+ "(?:it(?:'s| was| is) )?(?:nice|lovely|good|great) to (?:meet|see) you(?: again)?"
	+ "|have a (?:good|great|nice|lovely) (?:day|night|evening|weekend)"
	+ "|(?:i'll )?see you (?:around|later|soon)|let's (?:go|walk) together)$")
const FIRST_PERSON_SINGULAR := ["i", "i'm", "i'd", "i'll", "i've", "me", "my", "mine", "myself"]
const EMBEDDED_ECHO_MIN_WORDS := 7

static var _repeat_request := RegEx.create_from_string(REPEAT_REQUEST)
static var _reciprocal_courtesy := RegEx.create_from_string(RECIPROCAL_COURTESY)
static var _tag_question := RegEx.create_from_string("(?i),\\s*(?:okay|ok|right)\\s*\\?[?!]*$")


## Four shared words are necessary for every echo rule. Leave unusual markup
## to the full decoder when removing it could join pieces of a word.
static func could_overlap(text: String, cue: String) -> bool:
	if "*" in text: return true
	var plain := CONTROLS.sanitize(text).to_lower().replace("’", "'")
	var count := 0
	for word: String in _echo_words(cue):
		if word in plain:
			count += 1
			if count >= 4: return true
	return false


static func copies_player(speech: String, player_text: String, before_cleanup := "") -> bool:
	if player_text.is_empty(): return false
	var plain := CONTROLS.sanitize(speech)
	var words := _echo_words(plain)
	if words.size() < 4: return false
	if _repeat_request.search(player_text) != null: return false
	var parts := SENTENCES.split(plain)
	var opening := PackedStringArray()
	var closing := PackedStringArray()
	if parts.size() > 1:
		if not "?" in parts[0]: opening = _echo_words(parts[0])
		if "?" in parts[-1]: closing = _echo_words(parts[-1])
	var sources := SENTENCES.split(player_text)
	if sources.size() > 1: sources.append(player_text)
	for source: String in sources:
		var said := _echo_words(source)
		if said == words:
			var rising_question := not "?" in source and parts.all(func(part: String) -> bool: return "?" in part)
			if rising_question and _tag_question.search(plain) == null: continue
			return _reciprocal_courtesy.search(" ".join(words)) == null
		if said.size() < EMBEDDED_ECHO_MIN_WORDS: continue
		if said == opening and FIRST_PERSON_SINGULAR.any(func(word: String) -> bool: return word in said):
			if not _quoted_copy(parts[0], said, before_cleanup): return true
		if said == closing and "?" in source and ("you" in said or "your" in said):
			if not _quoted_copy(parts[-1], said, before_cleanup): return true
	return false


static func _quoted_copy(sentence: String, words: PackedStringArray, before_cleanup: String) -> bool:
	const QUOTES := ["\"", "'", "“", "”", "‘", "’"]
	if sentence.left(1) in QUOTES or sentence.rstrip(".!?…").right(1) in QUOTES: return true
	# The voice cleaner strips double quotes. Only consult the original draft for
	# attribution; a sentence removed during cleanup cannot cause a retry.
	if not ('"' in before_cleanup or "“" in before_cleanup or "”" in before_cleanup): return false
	for original: String in SENTENCES.split(CONTROLS.sanitize(before_cleanup)):
		if original.left(1) in QUOTES or original.rstrip(".!?…").right(1) in QUOTES:
			if _echo_words(original) == words: return true
	return false


static func _echo_words(text: String) -> PackedStringArray:
	var result := PackedStringArray()
	for token: String in VARIETY.words(text):
		var word := token.strip_edges().trim_prefix("'").trim_suffix("'")
		if word.is_empty() or word in ["uh", "um"]: continue
		if result.is_empty() and word in ["well", "oh"]: continue
		result.append(word)
	return result
