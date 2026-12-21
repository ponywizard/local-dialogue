extends RefCounted
## Match only the 0.4.0.1 movement rules. Keep personal edits and the rest of
## the game prompt, including the dynamic bond mode and each pony's available tags.
const EDITS := preload("res://world/ai/prompt_overrides.gd")
const STOCK_FOLLOW := "- [follow: TARGET] walk along with someone ([follow: player, left, 2] for side and metres). [follow: player] is an open-ended walk with no destination, never your own trip. It stands you up itself (never add [stand]) and ends on [cancel], a new movement, or when they stay far out of reach. When Anon asks you to go with him to a named place (\"walk with me to X\", \"follow me to X\", \"let's go to X\"), use [lead: player, LOCATION] so you both head there, never [follow]"
const FOLLOW := "- [follow: TARGET] walk with someone ([follow: player, left, 2] for side and metres). If Anon says \"follow me\", \"I'll lead\", \"I know the way\" or offers to walk you somewhere and you accept, use [follow: player] even with a named destination. He leads and you follow his actual movements. This stands you up (never add [stand]) and ends on [cancel], a new movement, or when he stays out of reach."

const STOCK_LEAD := "- [lead: TARGET, LOCATION] take someone to a listed place, waiting for them. You cannot lead to an unlisted place, so say you do not know where it is. When Anon agrees to come along where you are going, use [lead: player, LOCATION]"
const LEAD := "- [lead: TARGET, LOCATION] guide someone to a listed place, waiting for them. Lead Anon only when he asks you to guide him or agrees to follow you. Never lead him when he asks you to follow him. If you do not know the place, say so."

const STOCK_TRAVEL := "On an outing to a named place, each agreeing companion uses [go_to] and stops on arrival. Follow Anon only on a walk with no named destination, which ends if he stays out of walking range."
const TRAVEL := "For a named outing use [go_to] and stop on arrival unless someone leads. If Anon leads, use [follow: player] even if he names a place."

const STOCK_GROUP := "For a named outing every participant who agreed to join, proposer and invited companions alike, gets [go_to: LOCATION]; never leave someone behind because another pony answered the player. After the spoken acceptance, an agreeing invited companion may have an action-only line, companion_id: [go_to: SAME_LOCATION], which does not count toward the four. Never move uninvolved or declining ponies. [follow: player] only for an open-ended walk without a named destination; when Anon asks a pony to come with him to a named place (\"walk with me to X\", \"follow me to X\"), [lead: player, LOCATION], never [follow]; when Anon agrees to come along where she is going, [lead: player, LOCATION]; it stands her up itself (never add [stand]). "
const GROUP := "When Anon says \"follow me\", \"I'll lead\", \"I know the way\" or offers an escort, each invited pony who accepts uses [follow: player] on her own spoken line, even with a named destination. Use [lead: player, LOCATION] only when Anon asks that pony to guide him or agrees to follow her. For a shared named trip without a leader, each agreeing participant uses [go_to: LOCATION]. Only for that trip may an agreeing invited companion join with an action-only line, companion_id: [go_to: SAME_LOCATION], which does not count toward the four. Never move uninvolved or declining ponies. Travel stands you up (never add [stand]). "

static func revise(prompt: String) -> String:
	if "ACTION TAGS:" in prompt and not EDITS.is_edited("director_prompts.solo_actions"):
		if STOCK_FOLLOW in prompt and STOCK_LEAD in prompt:
			prompt = prompt.replace(STOCK_FOLLOW, FOLLOW).replace(STOCK_LEAD, LEAD)
	if STOCK_TRAVEL in prompt and not EDITS.is_edited("bond_prompt.travel") and not EDITS.is_edited("director_prompts.relationship_rules"):
		prompt = prompt.replace(STOCK_TRAVEL, TRAVEL)
	if STOCK_GROUP in prompt and not EDITS.is_edited("director_prompts.08d97bc8"):
		prompt = prompt.replace(STOCK_GROUP, GROUP)
	return prompt
