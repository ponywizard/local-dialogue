extends RefCounted

const STOCK := preload("res://world/ai/speech_controls.gd")
const IDS := preload("res://world/names/id_alias.gd")
# Build these at runtime. The game modernizes literal old IDs in mod source on load.
static var _old_speakers := IDS.pony_ids()
static var _old_commands := {
	IDS.legacy_id("teleport_to_horseville"): "teleport_to_horseville",
	IDS.legacy_id("letter_to_celeste"): "send_letter",
	IDS.legacy_id("send_letter_to_celeste"): "send_letter",
}
const FENCE := "```"
const FIELD := r"(?:(?:WANT|DONE)(?:[ \t]+[A-Za-z0-9_]+){0,2}|ELSEWHERE|NEXT)[ \t]*:"
const TAGS := r"(?:\[[^\[\]\r\n]*\][ \t]*)*"
const SPEAKER := r"(?:[A-Za-z][A-Za-z0-9_']*(?:[ \t]+[A-Za-z][A-Za-z0-9_']*){0,2}[ \t]*:[ \t]*)?"
const PIPE_FIELD := r"(?i:<\|(?:want|elsewhere|next|done)\|>)[ \t]*:?"
static var _newline := RegEx.create_from_string(r"\\+(?:r\\+n|[rn])")
static var _pipe_note := RegEx.create_from_string(r"(?i)<(/?)\|[ \t]*(/?)(brain|story|think|thinking|analysis|reasoning)[ \t]*\|?(?:>|$)")
static var _journal_tag := RegEx.create_from_string(r"(?i)<(/?)(brain|story)>")
static var _pipe_field := RegEx.create_from_string(PIPE_FIELD)
static var _reasoning := RegEx.create_from_string(r"(?i)[<\[](/?)(?:analysis|reasoning|thinking|think)[>\]]")
static var _pipe_pair := RegEx.create_from_string(r"(?is)<\|(want|elsewhere|next|done)\|>.*?(?:<\|/|</\|)\1\|>")
static var _wrapper := RegEx.create_from_string(r"(?i)</?text>|</?\|/?text\|>")
static var _html_break := RegEx.create_from_string(r"(?i)[ \t]*(?:<\s*/?\s*br(?:\s+[^<>\r\n]*)?\s*/?\s*>[ \t]*)+")
# Speaker labels and private fields have meaning at the beginning of a line.
static var _private_start := RegEx.create_from_string("^" + SPEAKER + TAGS + "(?:" + FIELD + "|" + PIPE_FIELD + r"|(?i:friendship|romance)[ \t]*[:=]?[ \t]*[+-]\d)")
static var _speaker_start := RegEx.create_from_string(r"^[ \t]*(?:- *)?" + TAGS + r"\*{0,2}([A-Za-z][A-Za-z0-9_' -]*)\*{0,2}[ \t]*:")
static var _inline := RegEx.create_from_string(r"\[[^\]\r\n]*\](*SKIP)(*F)|(?<=[.!?])[ \t]*(?=" + TAGS + FIELD + r")|(?<=\S)[ \t]*(?=" + PIPE_FIELD + ")")
static var _line := RegEx.create_from_string("(?m)^[ \t]*" + SPEAKER + TAGS + "(?:" + FIELD + "|" + PIPE_FIELD + r")[^\n]*(?:\n|$)")
static var _bare_feeling := RegEx.create_from_string(r"(?mi)^[ \t]*(?:friendship|romance)[ \t]*[:=]?[ \t]*[+-][0-9]+(?:\.[0-9]+)?[ \t]*(?=\[|\r?$)")
static var _angle_control := RegEx.create_from_string(r"(?i)<[a-z][a-z0-9_ -]{0,40}\s*[:=][^<>\r\n]*(?:>|(?=\r?\n)|$)")
const STAGE_CUE_RE := r"^(?:(?:[Ss]he|[Hh]e|[Tt]hey|[A-Z][a-z]+(?:[ -][A-Z][a-z]+){0,2})\s+)?(?i:smiles|smiled|grins|grinned|giggle|giggles|giggled|laughs|laughed|chuckles|nods|nodded|shakes|tilts|turns|steps|trots|walks|hops|bounces|flaps|waves|winks|blinks|sighs|sigh|gasps|snorts|blushes|leans|nuzzles|shrugs|stares|glances|looks|whispers|murmurs|clears|hums|hummed)\b"
static var _giggle_tag := RegEx.create_from_string(r"(?i)\[\s*giggles?\s*\]")
static var _star_spans := RegEx.create_from_string(r"(?s)(\*{1,3})([^*]+)\1")
static var _paren_spans := RegEx.create_from_string(r"\(([^()\r\n]{1,120})\)")
static var _stage_cue := RegEx.create_from_string(STAGE_CUE_RE)
static var _parenthetical_gesture := RegEx.create_from_string(
	r"(?i)^(?:glancing|grinning|smirking|winking|shrugging|leaning\s+in"
	+ r"|rolling\s+(?:(?:her|his|their)\s+)?eyes|tilting\s+(?:(?:her|his|their)\s+)?head"
	+ r"|waving\s+(?:(?:a|her|his|their)\s+)?hoof|raising\s+(?:(?:an|her|his|their)\s+)?eyebrow)\b")
static var _vocal_punct := RegEx.create_from_string(r"[ \t]*\(giggles\)(?=[.!?,;:])")
static var _multi_space := RegEx.create_from_string(r"[ \t]{2,}")

## A reply string can contain escaped line breaks, stray closers or a nested
## metadata object. Braces and escapes in a serialized game envelope belong to JSON.
static func normalized(text: String, speakers: Array = []) -> String:
	if "\\" in text: text = _newline.sub(text, "\n", true)
	if "{" in text or "}" in text:
		var out := ""
		var depth := 0
		var quoted := false
		var escaped := false
		for character: String in text:
			if quoted:
				if escaped: escaped = false
				elif character == "\\": escaped = true
				elif character == "\"": quoted = false
			elif character == "{":
				if depth == 0: out += " "
				depth += 1
			elif character == "}": depth = maxi(0, depth - 1)
			elif depth == 0: out += character
			elif character == "\"": quoted = true
		text = out
	text = _pipe_note.sub(text, "<$1$2$3>", true)
	text = STOCK.angle_notes(_reasoning.sub(text, "<$1think>", true))
	for match_value: RegExMatch in _journal_tag.search_all(text):
		text = text.replace(match_value.get_string(), match_value.get_string().to_lower())
	text = _wrapper.sub(_pipe_pair.sub(text, " ", true), " ", true)
	text = _strip_html_breaks(text, speakers)
	text = _inline.sub(text, "\n", true)
	# Drop private field values before truncating at an unknown role boundary.
	text = _pipe_field.sub(text, "NEXT:", true)
	return text.get_slice("<|", 0).strip_edges()

static func _strip_html_breaks(text: String, speakers: Array) -> String:
	if not "<" in text: return text
	var out := ""
	var cursor := 0
	for span: RegExMatch in _html_break.search_all(text):
		out += text.substr(cursor, span.get_start() - cursor)
		var tail := text.substr(span.get_end())
		var at_break := out.is_empty() or out.ends_with("\n") or out.ends_with("\r") or tail.is_empty() or tail[0] in ["\n", "\r", ".", "!", "?", ",", ";", ":"]
		if not at_break:
			var label := _speaker_start.search(tail) if not speakers.is_empty() else null
			var new_beat := label != null and not _speaker_label(label, speakers).is_empty()
			out += "\n" if new_beat or _private_start.search(tail) != null else " "
		cursor = span.get_end()
	return out + text.substr(cursor) if cursor > 0 else text

# Only accept a previous ID for a participant in this exchange. A current
# speaker always wins, even when a mod reuses an older character's ID.
static func _speaker_label(label: RegExMatch, speakers: Array) -> String:
	var id := label.get_string(1).strip_edges().to_lower().replace(" ", "_")
	if id in speakers: return label.get_string(1)
	var current := str(_old_speakers.get(id, ""))
	return current if current in speakers else ""

static func speaker_lines(text: String, speakers: Array) -> String:
	if speakers.is_empty() or not ":" in text: return text
	var lines := text.split("\n")
	for i in lines.size():
		var label := _speaker_start.search(lines[i])
		if label == null: continue
		var id := _speaker_label(label, speakers)
		if id.is_empty() or id == label.get_string(1): continue
		lines[i] = lines[i].left(label.get_start(1)) + id + lines[i].substr(label.get_end(1))
	return "\n".join(lines)

## Only plain-text dialogue passes here, after private notes are removed.
## Leave targets, malformed tags and capability checks to the game.
static func dialogue(text: String, speakers: Array) -> String:
	text = speaker_lines(public_normalized(text), speakers)
	var out := ""
	var cursor := 0
	for span: Dictionary in STOCK.spans(text):
		if not span.complete: continue
		var key := str(span.tag).trim_prefix("[").trim_suffix("]").strip_edges().to_lower()
		if not _old_commands.has(key): continue
		out += text.substr(cursor, span.start - cursor) + "[" + str(_old_commands[key]) + "]"
		cursor = span.end
	return out + text.substr(cursor) if cursor > 0 else text

static func public_text(text: String, speakers: Array = []) -> String:
	return public_normalized(normalized(text, speakers))

static func public_normalized(text: String) -> String:
	# Strip blocks first so their orphan closer still delimits the end of private text.
	text = STOCK.without_private_notes(text)
	text = _line.sub(text, "", true)
	text = _bare_feeling.sub(text, "", true)
	text = _angle_control.sub(text, "", true)
	return clean_stage_directions(text).strip_edges()

static func clean_stage_directions(text: String) -> String:
	if "[" in text:
		var out := ""
		var cursor := 0
		for span: RegExMatch in _giggle_tag.search_all(text):
			out += text.substr(cursor, span.get_start() - cursor)
			var tail := text.substr(span.get_end())
			var next_punct := not tail.is_empty() and tail[0] in [".", "!", "?", ",", ";", ":"]
			out += " (giggles)" if next_punct else " (giggles) "
			cursor = span.get_end()
		if cursor > 0:
			text = out + text.substr(cursor)
	if "*" in text:
		var out := ""
		var cursor := 0
		for span: RegExMatch in _star_spans.search_all(text):
			out += text.substr(cursor, span.get_start() - cursor)
			var words := span.get_string(2)
			var before := text.left(span.get_start()).strip_edges()
			var separator := text[span.get_start() - 1] if span.get_start() > 0 else ""
			var last := before[-1] if not before.is_empty() else ""
			var inline_word := separator in [" ", "\t"] and not last.is_empty() and (last.is_valid_int() or last.to_lower() != last.to_upper())
			if span.get_string(1).length() == 1 and not inline_word and _stage_cue.search(words.strip_edges()) != null:
				if words.strip_edges().to_lower() in ["giggle", "giggles"]:
					var tail := text.substr(span.get_end())
					var next_punct := not tail.is_empty() and tail[0] in [".", "!", "?", ",", ";", ":"]
					out += " (giggles)" if next_punct else " (giggles) "
				else:
					out = _drop_cue_space(out, text.substr(span.get_end()))
			else:
				out += words
			cursor = span.get_end()
		if cursor > 0:
			text = out + text.substr(cursor)
	if "(" in text and ")" in text:
		var out := ""
		var cursor := 0
		for span: RegExMatch in _paren_spans.search_all(text):
			out += text.substr(cursor, span.get_start() - cursor)
			var words := span.get_string(1).strip_edges()
			if _stage_cue.search(words) != null or _parenthetical_gesture.search(words) != null:
				if words.to_lower() in ["giggle", "giggles"]:
					var tail := text.substr(span.get_end())
					var next_punct := not tail.is_empty() and tail[0] in [".", "!", "?", ",", ";", ":"]
					out += " (giggles)" if next_punct else " (giggles) "
				else:
					out = _drop_cue_space(out, text.substr(span.get_end()))
			else:
				out += span.get_string(0)
			cursor = span.get_end()
		if cursor > 0:
			text = out + text.substr(cursor)
	return _multi_space.sub(text, " ", true)

static func _drop_cue_space(out: String, tail: String) -> String:
	var trimmed_tail := tail.lstrip(" \t")
	if not trimmed_tail.is_empty() and trimmed_tail[0] in [".", "!", "?", ",", ";", ":"]:
		return out.rstrip(" \t")
	if out.is_empty() or out.ends_with("\n") or out.ends_with(" ") or out.ends_with("\t"):
		return out
	return out + " "

## Remove synthesis-only vocal cues like (giggles) for subtitles, journal, history,
## lip-sync, and TTS backends that would read them aloud literally.
static func without_vocal_cues(text: String) -> String:
	if not "(giggles)" in text: return text
	var out := _vocal_punct.sub(text, "", true).replace("(giggles)", " ")
	out = _multi_space.sub(out, " ", true)
	return out.strip_edges()

static func is_envelope(text: String) -> bool:
	var start := text.strip_edges()
	if start.begins_with(FENCE):
		start = start.substr(3).strip_edges().trim_prefix("json").strip_edges()
	return start.begins_with("{")

## Modify speech fields only. The stock decoder retains responsibility for malformed
## JSON, unauthorized actors, unknown fields, limits and action validation.
static func clean_envelope(text: String) -> String:
	var body := text.strip_edges()
	if body.begins_with(FENCE):
		body = body.substr(3).strip_edges().trim_prefix("json").strip_edges().trim_suffix(FENCE).strip_edges()
	var parser := JSON.new()
	if parser.parse(body) != OK or not parser.data is Dictionary: return text
	var doc: Dictionary = parser.data
	if doc.get("speech") is String: doc.speech = public_text(doc.speech)
	if doc.get("beats") is Array:
		for beat: Variant in doc.beats:
			if beat is Dictionary and beat.get("speech") is String: beat.speech = public_text(beat.speech)
	return text.replace(body, JSON.stringify(doc))
