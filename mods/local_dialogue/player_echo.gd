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
		if (sources.size() == 1 or source != player_text) and _split_player_question(source, said, parts, before_cleanup): return true
		if (sources.size() == 1 or source == player_text) and not "?" in plain and _near_whole_copy(words, said):
			return not parts.any(func(part: String) -> bool: return _quoted_copy(part, _echo_words(part), before_cleanup))
	return false


## For long statements, punctuation and a few changed words can disguise a whole
## copied beat. Require the same opening, ending and speaker/listener perspective.
static func _near_whole_copy(words: PackedStringArray, said: PackedStringArray) -> bool:
	if mini(words.size(), said.size()) < 16: return false
	if words.slice(0, 5) != said.slice(0, 5) or words.slice(-3) != said.slice(-3): return false
	var markers := _stance_words(said)
	if markers.is_empty() or markers != _stance_words(words): return false
	# Count adjacent word pairs in order. A pair in the cue can only be used once.
	# Search a short distance past each mismatch to allow small insertions and cuts.
	var cursor := 0
	var shared := 0
	for i in words.size() - 1:
		for j in range(cursor, mini(cursor + 6, said.size() - 1)):
			if words[i] == said[j] and words[i + 1] == said[j + 1]:
				shared += 1
				cursor = j + 1
				break
	return shared >= 0.8 * (maxi(words.size(), said.size()) - 1)


## A shift from “you could” to “I could” or “you couldn't” is a meaningful reply.
static func _stance_words(words: PackedStringArray) -> PackedStringArray:
	const MARKERS := ["i", "me", "my", "mine", "myself", "we", "us", "our", "ours", "ourselves",
		"you", "your", "yours", "yourself", "yourselves", "no", "not", "never"]
	var result := PackedStringArray()
	for word in words:
		if word.get_slice("'", 0) in MARKERS or word.ends_with("n't"):
			result.append(word)
	return result


## Twilight returned one addressed question as two questions, rewording the middle.
## Require two substantial verbatim stretches in the original order and perspective.
static func _split_player_question(source: String, said: PackedStringArray, parts: Array[String], original: String) -> bool:
	if not "?" in source or parts.size() < 2 or said.size() < 2 * EMBEDDED_ECHO_MIN_WORDS: return false
	if not "?" in parts[-2] or not "?" in parts[-1]: return false
	var first := _echo_words(parts[-2])
	var last := _echo_words(parts[-1])
	var prefix := 0
	while prefix < mini(first.size(), said.size()) and first[prefix] == said[prefix]: prefix += 1
	if prefix < EMBEDDED_ECHO_MIN_WORDS: return false
	var opening := first.slice(0, prefix)
	if not ("you" in opening or "your" in opening): return false
	var suffix := 0
	while suffix < mini(last.size(), said.size() - prefix) and last[-1 - suffix] == said[-1 - suffix]: suffix += 1
	if suffix < EMBEDDED_ECHO_MIN_WORDS: return false
	if float(prefix + suffix) / maxi(said.size(), first.size() + last.size()) < 0.6: return false
	return not _quoted_copy(parts[-2], first, original) and not _quoted_copy(parts[-1], last, original)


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
