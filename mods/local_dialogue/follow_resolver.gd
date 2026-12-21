extends RefCounted
## Plan a single change. Do not dispatch here or use private notes as evidence.
const STOP := preload("res://mods/local_dialogue/follow_stop.gd")
const SCHEMA := preload("res://world/ai/pony_action_schema.gd")
const PLACES := preload("res://world/navigation/place_directory.gd")
static var on_check: Callable

static var _quoted := RegEx.create_from_string(r"(?<!\w)'[^'\n]+'(?!\w)")
static var _past := RegEx.create_from_string(r"\b(?:yesterday|earlier|remember|last (?:time|night)|(?:i|you|we|she|he|they) (?:said|asked|told|thought)|quote|the words|the phrase|pretend|imagine|what if|did you|why did|used to)\b")
static var _negative := RegEx.create_from_string(r"\b(?:never|no|not|don't|do not|stop|quit|won't|can't|cannot|shouldn't|couldn't|wouldn't|didn't|instead|unless|if|until|tomorrow|later)\b")
static var _lead_request := RegEx.create_from_string(r"\b(?:you (?:please )?(?:lead|take the lead)|lead (?:me|us)|please (?:lead|take the lead)|i(?:'ll| will| can) follow you|show me the way)\b")
static var _direct := RegEx.create_from_string(r"\b(?:follow me|(?:try|mind|keep) following me|(?:come|walk|tag)(?: along)? (?:with|beside|behind) me|come along|(?:i'll|i will|can i|me to) (?:lead the way|take the lead)|(?:i'll|i will|can i|if i) walk you (?:back )?home)\b")
static var _along := RegEx.create_from_string(r"\b(?:(?:come|walk|tag)(?: along)? (?:with|beside|behind) me|come along(?! with))\b")
static var _proximity := RegEx.create_from_string(r"\b(?:approach|closer|nearer|come (?:over |up )?here|come (?:right )?(?:up )?to me|walk up to|come over|step (?:up|over)|stand (?:by|beside|next to)|hug|kiss|cuddle|wait here|stop here)\b")
static var _shared := RegEx.create_from_string(r"\b(?:let's (?:go|walk|head out)|go (?:on|for) a walk|walk together)\b")
static var _explore := RegEx.create_from_string(r"\b(?:without a map|explor(?:e|ing)|(?:further|farther) out|(?:over|out) there|check (?:it|that|this|them) out|(?:go|walk|look) closer)\b")
static var _destination := RegEx.create_from_string(r"\b(?:(?:go|head|walk|lead|run|trot|fly|return)(?:ing)?(?: (?:over|on|back|out|down|up|along|with me|with you))* (?:to|towards?)|(?:back|follow me|follow you) to|(?:to|towards?) the|go home|head home|meet at)\b")
static var _question := RegEx.create_from_string(r"\b(?:why|where|how|what|when) (?:should|would|will|can|did|do|are|is|does|could)\b")
static var _decline := RegEx.create_from_string(r"\b(?:busy|rather|maybe|might|would|could|should|wait here|stay here|staying|follow me|lead you|i'll lead|i will lead|on my own|by myself|when|refuse|decline|i'll wait|i will wait|i'll stay|i will stay|i'll sit|i will sit)\b")
static var _promise := RegEx.create_from_string(r"\b(?:i(?:'ll| will|'m| am) (?:follow(?:ing)? (?:you|ya)|(?:walk(?:ing)?|stick|stay) (?:right |close )?(?:behind|beside|alongside|next to) (?:you|ya)|com(?:e|ing) (?:with (?:you|ya)|along))|(?:i'm|i am) right behind (?:you|ya)|walking after you)\b|(?:^|[.!;,]\s*)(?:right behind (?:you|ya)|lead (?:the way|on))\b")
static var _together := RegEx.create_from_string(r"\b(?:adventure|explor(?:e|ing)|together|closer|let's (?:walk|go|look)|check (?:it|that|this|them) out)\b")
static var _yes := RegEx.create_from_string(r"^(?:ok(?:ay)?|sure|yes|yeah|yep|alright|all right|of course|absolutely|coming|i'm coming|let's (?:go|walk|get moving)|sounds good|that sounds (?:great|wonderful|lovely|like a (?:fine|wonderful|good) idea)|a walk sounds lovely|no problem|no worries|not a problem)\b")
static var _safe_idiom := RegEx.create_from_string(r"\b(?:no (?:problem|worries)|not a problem|i can't wait|not just)\b")


# A place answers where, not who guides the trip. An offer to escort the
# pony home counts. A joint destination on its own does not.
static var _player_leads := RegEx.create_from_string(r"\b(?:follow me|(?:try|mind|keep) following me|(?:i'll|i will|i can|let me|(?:may|can|could|shall|should) i|(?:would|do) you (?:like|want) (?:for )?me to) (?:lead(?: the way)?|take the lead|(?:walk|escort|guide|take) (?:you|ya) (?:back )?(?:home|to))|i know the way)\b")
static var _independent := RegEx.create_from_string(r"\b(?:without (?:me|you)|on (?:my|your) own|by myself|go ahead|i(?:'ll| will| am|'m) (?:just )?(?:wait|stay|sit|lead|go ahead)|meet you (?:there|at)|you follow me|follow my|let me lead|i know the way)\b")
static var _escort_question := RegEx.create_from_string(r"\b(?:would|do) you mind if i (lead|walk|guide|escort|take)\b")

static func invitation(request: String) -> String:
	var cue := _quoted.sub(STOP.plain(request), "", true).strip_edges()
	return _escort_question.sub(cue, "can i $1", true)


static func player_leads(request: String) -> bool:
	var cue := invitation(request)
	if not _player_leads.search(cue) or _past.search(cue) or _negative.search(cue): return false
	if _question.search(cue) or _lead_request.search(_player_leads.sub(cue, "", true)) or STOP.requested(cue): return false
	# Stating knowledge alone outside a travel request is ambiguous.
	return not ("i know the way" in cue and not _direct.search(cue) and not _destination.search(cue) and not _shared.search(cue))


# An invitation to come along can preserve a follow in a group without
# changing the rules for a shared outing or adding a follow for another pony.
static func group_invitation(request: String) -> bool:
	return player_leads(request) or _along.search(invitation(request)) != null


static func decision(request: String, speech: String, proposed: Array, following: bool, addressed_group := false) -> String:
	var cue := invitation(request)
	var answer := _quoted.sub(STOP.plain(speech), "", true).strip_edges()
	if cue.is_empty() or answer.is_empty() or _past.search(cue) or _lead_request.search(_player_leads.sub(cue, "", true)): return ""
	if STOP.requested(cue) or (not addressed_group and STOP.addresses_group(cue)) or _question.search(cue): return ""
	var guided := player_leads(cue)
	var direct := guided or _direct.search(cue) != null
	var shared := _shared.search(cue) != null
	var explore := following and _explore.search(cue) != null
	if not (direct or shared or explore): return ""
	if _negative.search(cue) or _past.search(answer) or "?" in answer: return ""
	if _negative.search(_safe_idiom.sub(answer, "", true)) or _decline.search(answer) or _independent.search(answer) or STOP.promises(answer): return ""
	var promise := _promise.search(answer) != null
	var agreed := promise or _yes.search(answer) != null
	var movement := ""
	for action: Dictionary in proposed:
		if action.type == "look_at": continue
		if movement != "" or action.type not in ["go_to", "lead", "stand", "approach"]: return ""
		if action.type in ["lead", "approach"] and action.get("target_id") != "player": return ""
		movement = action.type
	# An approach ends as soon as the pony is close. Drop just this one
	# proposal when she already owns the walk and accepts continuing it.
	if movement == "approach":
		if not following or not agreed or not (guided or _along.search(cue)): return ""
		if _proximity.search(cue) or _proximity.search(answer): return ""
		return "keep"
	if addressed_group and not guided: return ""
	# The stock decoder can promote even a correct follow to lead when it
	# recognizes a place. Restore the role after decoding, before dispatch.
	if guided and agreed:
		return "keep" if following else "follow"
	# For a general invitation a mapped trip still wins.
	# A promise to walk beside the player can name a direction in ordinary speech.
	if movement in ["go_to", "lead"]:
		if _destination.search(cue) or _destination.search(answer): return ""
		if not ((direct and promise) or (explore and movement == "go_to" and _together.search(answer))): return ""
		return "keep" if following else "follow"
	if following and (agreed or explore): return "keep"
	if not agreed: return ""
	if not direct and not promise and "for a walk" not in cue: return ""
	if not direct and _destination.search(cue): return ""
	return "follow"


# Even a loose reference like "the market over there" is enough to leave
# an explicitly mapped trip alone. Use the live directory, including aliases.
static func mentions_goal(text: String, proposed: Array, context: Dictionary) -> bool:
	for action: Dictionary in proposed:
		if action.type not in ["lead", "go_to"]: continue
		var place: String = action.location_id
		var label: String = context.get("place_labels", {}).get(place, "")
		var words := PLACES.name_words(text)
		for word: String in PLACES.name_words(label + " " + place.get_slice(":", 1)):
			if word.length() >= 3 and word in words: return true
	return false


static func apply(plan: String, proposed: Array, turn: int, context: Dictionary) -> bool:
	var next := []
	for action: Dictionary in proposed:
		if action.type == "look_at": next.append(action)
	if plan == "follow":
		var follow := SCHEMA._tag_action("follow", "player", turn, next.size())
		if SCHEMA.validate(follow, context) != "": return false
		for other: Dictionary in next:
			if other.id == follow.id: return false
		next.append(follow)
	elif plan != "keep": return false
	# Mutate only the temporary proposal after validation succeeds. Stock still
	# revalidates at speech start, including encounter and target restrictions.
	proposed.assign(next)
	return true


## A name in the destination or objective ("find Twilight") does not invite
## that pony. Resolve the address before the invitation, or a short vocative
## immediately after "follow me". The primary is the default listener.
static func invited(request: String, members: Array, characters: Dictionary) -> Array:
	var cue := invitation(request)
	var verb := _player_leads.search(cue)
	if verb == null: verb = _along.search(cue)
	if verb == null or members.is_empty(): return []
	var address := cue.left(verb.get_start())
	var tail := cue.substr(verb.get_end()).strip_edges().trim_prefix(",").strip_edges()
	if verb.get_string() == "follow me":
		var stop := RegEx.create_from_string(r"[.!?;]|\b(?:to|and (?:go|find|look|let|we)|toward|for|over|back|into|past)\b").search(tail)
		address += " " + (tail.left(stop.get_start()) if stop != null else tail)
	if STOP.addresses_group(address): return members
	var named := STOP._named(address, members, characters)
	return named if not named.is_empty() else [members[0]]
