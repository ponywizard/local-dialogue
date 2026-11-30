extends RefCounted

const STOCK := preload("res://world/ai/speech_controls.gd")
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
static var _inline := RegEx.create_from_string(r"\[[^\]\r\n]*\](*SKIP)(*F)|(?<=[.!?])[ \t]*(?=" + TAGS + FIELD + r")|(?<=\S)[ \t]*(?=" + PIPE_FIELD + ")")
static var _line := RegEx.create_from_string("(?m)^[ \t]*" + SPEAKER + TAGS + "(?:" + FIELD + "|" + PIPE_FIELD + r")[^\n]*(?:\n|$)")
static var _bare_feeling := RegEx.create_from_string(r"(?mi)^[ \t]*(?:friendship|romance)[ \t]*[:=]?[ \t]*[+-][0-9]+(?:\.[0-9]+)?[ \t]*(?=\[|\r?$)")
static var _angle_control := RegEx.create_from_string(r"(?i)<[a-z][a-z0-9_ -]{0,40}\s*[:=][^<>\r\n]*(?:>|(?=\r?\n)|$)")

## A reply string can contain escaped line breaks, stray closers or a nested
## metadata object. Braces and escapes in a serialized game envelope belong to JSON.
static func normalized(text: String) -> String:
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
	text = _inline.sub(text, "\n", true)
	# Drop private field values before truncating at an unknown role boundary.
	text = _pipe_field.sub(text, "NEXT:", true)
	return text.get_slice("<|", 0).strip_edges()

static func public_text(text: String) -> String:
	return public_normalized(normalized(text))

static func public_normalized(text: String) -> String:
	# Strip blocks first so their orphan closer still delimits the end of private text.
	text = STOCK.without_private_notes(text)
	text = _line.sub(text, "", true)
	text = _bare_feeling.sub(text, "", true)
	return _angle_control.sub(text, "", true).strip_edges()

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
