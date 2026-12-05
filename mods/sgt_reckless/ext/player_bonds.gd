extends "res://world/relationships/player_bonds.gd"
## Sgt. Reckless knows what a human is. The game tells every pony at a first meeting with human
## Anon that no pony has ever seen a creature like him and that she must not know the word "human"
## until he says it (knowledge_line). Those live facts outrank a persona, so Reckless, who served
## with the U.S. Marines on Earth, met him as an unknown creature. For her alone: she recognises him
## as a human like her Marines. What she knows of HIM is unchanged (a stranger at first, his name
## only once he gives it); every other pony keeps the game's lines.

const RECKLESS := "sgt_reckless"


func knowledge_line(id: String) -> String:
	var line := super(id)
	if id != RECKLESS: return line
	if PLAYER_FORM.is_pony(PLAYER_FORM.active(get_tree()) if is_inside_tree() else PLAYER_FORM.human()): return line
	var known := knowledge(id)
	if bool(known.get("unknown", false)): return line
	var w := _player_words()
	var name_line := _reckless_name_line(known, w)
	if not bool(known.get("met", false)):
		return ("- Anon and you: this is your first meeting. No pony in Equestria has seen a creature like %s, but you have: %s is a human, like the U.S. Marines you served with on Earth, and you knew it the moment you saw %s. You don't know who %s is, where %s came from, or how and why %s came to Equestria. %s is still a stranger who knows nothing of you, so don't claim to know %s or any history together." % [
			w.object, w.subject, w.object, w.subject, w.subject, w.subject, w.subject.capitalize(), w.object]) + name_line
	if str(known.get("evidence", "")) == "arrival receipts" and not bool(known.get("spoken", false)):
		return ("- Anon and you: you ran into each other in the Everfree and are still in the middle of your first conversation. %s is a human, like your Marines; you knew it at once, but you still know almost nothing about %s." % [
			w.subject.capitalize(), w.object]) + name_line
	# Later talks: the game's line, without "the strangest creature you have ever seen" and with
	# the kind she has known all along in place of "you have no idea what his kind is called".
	line = line.replace(", and still the strangest creature you have ever seen", "")
	var kind := " %s is a human, like the Marines you served with on Earth." % w.subject.capitalize()
	var unknown_kind := " You have no idea what %s kind is called. The word \"human\" is just for these notes, so don't say or think it until %s tells you." % [w.possessive, w.subject]
	var told_kind := " %s told you %s kind is called human, and that word is all you know about it." % [w.subject.capitalize(), w.possessive]
	return line.replace(unknown_kind, kind).replace(told_kind, kind)


## The game's name sentence (knowledge_line): his name only once he has given it.
func _reckless_name_line(known: Dictionary, w: Dictionary) -> String:
	if bool(known.get("knows_name", false)):
		var told := str(known.get("told_name", ""))
		return " %s told you %s name is %s; call %s that." % [w.subject.capitalize(), w.possessive, told, w.object] if not told.is_empty() and told.to_lower() != "anon" else ""
	return " You don't know %s name yet. \"Anon\" is just what these notes call %s, so never call %s Anon or any other name until %s gives you one." % [w.possessive, w.object, w.object, w.subject]
