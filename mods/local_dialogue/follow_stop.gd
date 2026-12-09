extends RefCounted
## Only the executor that owns the navigator can confirm an active player follow.
const STOP_ACTIONS := ["stay", "resume_routine", "go_home", "go_to_bed", "sit", "lie_down"]
static var _quotes := RegEx.create_from_string(r'["“][^"”]*["”]')
static var _clauses := RegEx.create_from_string(r"[^.!?;—\n]+")
static var _negative_follow := RegEx.create_from_string(r"\b(?:don't|do not|stop|quit|no need to|don't need to|do not need to|don't have to|do not have to)\s+(?:keep\s+)?follow(?:ing)?\s+(?:me|us)\b")
static var _conjunction := RegEx.create_from_string(r"\b(?:while|whereas|but)\b")
static var _movement_verb := RegEx.create_from_string(r"\b(?:keep|follow|walk|come|stay|wait|remain|stop|quit|go|head|hold|hang|return)\b")
static var _comma := RegEx.create_from_string(",")

static func follow_id(coordinator: Node, id: String) -> String:
	if not is_instance_valid(coordinator): return ""
	var executors: Variant = coordinator.get("executors")
	if not executors is Dictionary: return ""
	var executor: Variant = executors.get(id)
	if not is_instance_valid(executor): return ""
	var movement: Variant = executor.get("movement")
	if not movement is Dictionary: return ""
	if movement.get("type") != "follow" or movement.get("target_id") != "player": return ""
	if movement.get("status", "accepted") not in ["accepted", "running", "blocked"]: return ""
	var navigator: Variant = executor.get("navigator")
	var command := str(movement.get("id", ""))
	return command if is_instance_valid(navigator) and navigator.get("command_owner") == command else ""

static func plain(text: String) -> String:
	return _quotes.sub(text.to_lower().replace("’", "'"), "", true)

static func invitation_text(request: String) -> String:
	var cue := plain(request)
	# Preserve affirmative instructions elsewhere in a mixed group request.
	return _negative_follow.sub(cue, "", true)

static func stops(actions: Array, follow: String) -> bool:
	for i in range(actions.size() - 1, -1, -1):
		var action: Dictionary = actions[i]
		if action.get("type") in STOP_ACTIONS: return true
		if action.get("type") == "cancel" and action.get("action_id", "current") in ["current", follow]: return true
		if action.get("type") in ["follow", "lead", "go_to", "approach"]: return false
	return false

## A named instruction can go to a secondary speaker. Only an unqualified
## stop defaults to the primary. Each speaker's own promise is checked separately.
static func addressed(cue: String, members: Array, characters: Dictionary) -> Array:
	var result := []
	var clauses := []
	for part: RegExMatch in _clauses.search_all(_conjunction.sub(plain(cue), ";", true)):
		var clause := part.get_string()
		# "Pinkie, wait here, Cherry Berry, follow me". Split only at a new
		# named command. The comma after an initial addressee belongs to her.
		var start := 0
		for comma: RegExMatch in _comma.search_all(clause):
			var before := clause.substr(start, comma.get_start() - start)
			if _movement_verb.search(before) == null: continue
			var after := clause.substr(comma.get_end())
			var verb := _movement_verb.search(after)
			if verb != null and not _named(after.left(verb.get_start()), members, characters).is_empty():
				clauses.append(before)
				start = comma.get_end()
		clauses.append(clause.substr(start))
	for clause: String in clauses:
		if not _stop_requested(clause.strip_edges()): continue
		if addresses_group(clause): return members
		var named := _named(clause, members, characters)
		if named.is_empty(): named.append(members[0])
		for id: String in named:
			if id not in result: result.append(id)
	return result

static func _named(clause: String, members: Array, characters: Dictionary) -> Array:
	var named := []
	for id: String in members:
		var profile: Dictionary = characters.get(id, {}).get("profile", {})
		if addresses_participant(clause, id, str(profile.get("name", ""))): named.append(id)
	return named

static func addresses_group(request: String) -> bool:
	return RegEx.create_from_string("(?i)\\b(?:both of you|the (?:two|three|four) of you|you (?:two|three|four|all|guys|girls|folks|ponies)|all of (?:you|y'all)|y'all|everypony|everyone)\\b").search(request) != null

static func addresses_participant(request: String, id: String, display_name: String = "") -> bool:
	var lowered := request.to_lower().replace("’", "'")
	var candidates: Array[String] = []
	var id_spaced := id.to_lower().replace("_", " ").strip_edges()
	if not id_spaced.is_empty(): candidates.append(id_spaced)
	var clean_name := display_name.to_lower().replace("’", "'").strip_edges()
	if not clean_name.is_empty() and clean_name not in candidates: candidates.append(clean_name)
	var generic_first := ["miss", "mrs", "mr", "princess", "prince", "mayor", "doctor", "dr", "the", "big", "little", "sweet", "golden", "silver", "white", "royal", "apple", "berry", "cherry", "diamond", "star", "sun", "moon", "dj"]
	for full: String in [clean_name, id_spaced]:
		var parts := full.split(" ", false)
		if parts.size() >= 2:
			if parts[0].length() >= 4 and parts[0] not in generic_first and parts[0] not in candidates:
				candidates.append(parts[0])
	if id == "big_mcintosh": candidates.append("big mac")
	if id == "starlight_glimmer": candidates.append("glimmer")
	for cand: String in candidates:
		if cand.length() < 3: continue
		var escaped := "\\Q" + cand.replace("\\E", "\\E\\\\E\\Q") + "\\E"
		if RegEx.create_from_string("\\b" + escaped + "\\b").search(lowered) != null:
			return true
	return false

static func _self_stay_prefix(prefix: String) -> bool:
	var tail := prefix.strip_edges()
	var sep := maxi(maxi(tail.rfind("."), tail.rfind("!")), maxi(tail.rfind("?"), maxi(tail.rfind(","), tail.rfind(";"))))
	if sep >= 0: tail = tail.substr(sep + 1).strip_edges()
	if tail.is_empty(): return false
	# "I'll let you stay here" / "I want you to stay here" directs the pony, not the player.
	if RegEx.create_from_string("\\b(?:let|leave|have|want|need|ask(?:ed|ing)?)\\s+(?:you|ya|y'all|them)\\b").search(tail) != null:
		return false
	if RegEx.create_from_string("\\b(?:can|could|may|should|shall|will|would|do)\\s+(?:i|we)\\b").search(tail) != null:
		return true
	return RegEx.create_from_string("\\b(?:i|we)(?:'ll|'m|'re|'d|\\s+(?:will|am|are|can|could|should|shall|would|might|want|wanna|need|have|plan|going|gonna|rather|prefer))\\b").search(tail) != null

static func _stop_requested(input: String) -> bool:
	# Current instructions only; do not turn quoted recollections, the player's own
	# whereabouts, or "don't stop following me" into a stop request.
	if RegEx.create_from_string("\\b(?:don't|do not|never)\\s+(?:stop|quit|stay|wait|remain)\\b").search(input) != null: return false
	if RegEx.create_from_string("^(?:yesterday|last night|remember|did i|did you|why did)\\b").search(input.strip_edges()) != null: return false
	if RegEx.create_from_string("\\b(?:don't|do not|stop|quit|no need to|don't need to|do not need to|don't have to|do not have to)\\s+(?:keep\\s+)?(?:follow(?:ing)?\\s+(?:me|us)|tag(?:ging)?\\s+along)\\b").search(input) != null: return true
	if RegEx.create_from_string("\\b(?:go|head|get|return)\\s+(?:on\\s+)?back\\s+to\\s+(?:your|what you were|the\\s+(?:bakery|library|boutique|orchard|farm|shop|stall|cottage|market|square))\\b|\\b(?:resume|return to|get back to|back to)\\s+(?:your |the )?(?:normal|usual|regular)\\s+routine\\b|\\bdo your own thing\\b|\\bgo\\s+enjoy\\s+(?:the rest of )?your\\b").search(input) != null:
		return true
	var stay_re := RegEx.create_from_string("\\b(?:(?:stay|wait|remain)\\s+(?:right\\s+)?(?:(?:at|by|near|in|on)\\s+(?:the\\s+)?[a-z]+(?:\\s+[a-z]+){0,3}\\s+)?(?:here|put|there|home|at home|in (?:your|the) house)|wait for me|wait there|hang\\s+(?:out|tight)\\s+(?:right\\s+)?here|hold\\s+(?:position|tight|up right here|right here))\\b")
	for m: RegExMatch in stay_re.search_all(input):
		var before := input.left(m.get_start())
		if not _self_stay_prefix(before):
			return true
	return false

static func requested(request: String) -> bool:
	return _stop_requested(plain(request))

static func agrees(answer: String) -> bool:
	# A clear refusal, clarification, or selective keep-following reply is still valid.
	# A denial that she is following, paired with a goodbye, is not proof that the executor stopped.
	if "?" in answer or RegEx.create_from_string(r"^\s*(?:no|nope|nah)\b(?! (?:problem|worries)\b)").search(answer) != null: return false
	# Accepting the player's permission ("if you're giving me permission to
	# stay put") answers the request. A hypothetical stay is still an offer.
	if RegEx.create_from_string(r"\b(?:if|unless|might|would)\b").search(answer) != null:
		if RegEx.create_from_string(r"\b(?:take you up on (?:it|that)|if you (?:say so|insist))\b").search(answer) == null: return false
	if RegEx.create_from_string(r"\b(?:i|we)(?:'ll| will|'m| am|'re| are)\s+(?:follow(?:ing)?|com(?:e|ing) with) (?:you|ya)\b").search(answer) != null: return false
	if RegEx.create_from_string("\\b(?:can't|cannot|won't|will not|don't want to|do not want to|refuse to)\\s+(?:stay|wait|stop|remain)|\\bnot (?:staying|waiting|stopping)(?!\\s+(?:still\\s+)?forever\\b)|\\b(?:keep|continue) (?:on )?following|\\brather (?:come|follow|go with)|\\b(?:lead (?:on|the way)|right behind (?:you|ya)|stick(?:ing)? with (?:you|ya))\\b").search(answer) != null: return false
	return RegEx.create_from_string("\\b(?:ok|okay|okey-dokey|sure|yes|yeah|yep|alright|all right|fine|you bet|of course|no problem|no worries|works for me|gotcha|got it|understood|sounds good|sounds like a plan|goodnight|good night|goodbye|bye|see (?:you|ya)|catch (?:up|ya|you)|later|head(?:ing)? (?:on )?(?:home|back)|get(?:ting)? back to|back to (?:my|our|the)|sleep (?:well|tight)|don't be too long|take your time|keep an eye on|hold(?:ing)? (?:tight|the fort)|not going anywhere|ain't goin' nowhere|(?:stay(?:ing)?|wait(?:ing)?|remain(?:ing)?) (?:right )?(?:here|put|there|where (?:i am|you left me)|home|at home)|i'll stop|won't follow)\\b").search(answer) != null

static func promises(answer: String) -> bool:
	var conditional := RegEx.create_from_string("\\b(?:if|when|once|unless|would|could|might)\\b|^(?:yesterday|last night|remember|you said|she said|he said)\\b")
	var refuses := RegEx.create_from_string("\\b(?:can't|cannot|won't|will not|don't want to|do not want to|refuse to)\\s+(?:stay|wait|stop|remain)|\\bnot (?:staying|waiting|stopping)|\\b(?:keep|continue) (?:on )?following|\\brather (?:come|follow|go with)")
	var stay_promise := RegEx.create_from_string("\\b(?:i|we)(?:'ll| will| shall|'m| am|'re| are)\\s+(?:just\\s+)?(?:(?:stay(?:ing)?|wait(?:ing)?|remain(?:ing)?)\\s+(?:right\\s+)?(?:here|put|there|where\\s+(?:i am|you left me)|home|at home)|stop\\s+following|keep(?:ing)?\\s+an\\s+eye\\s+on\\s+(?:things|this\\s+spot))\\b")
	for part: RegExMatch in RegEx.create_from_string("[^.!?\\n]+[.!?]?").search_all(answer):
		var sentence := part.get_string().strip_edges()
		if sentence.ends_with("?") or conditional.search(sentence) != null or refuses.search(sentence) != null: continue
		if stay_promise.search(sentence) == null: continue
		return true
	return false
