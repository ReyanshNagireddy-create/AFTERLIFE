"""Adds English singular and plural forms to the string catalog."""
import json, sys
path = sys.argv[1]
data = json.load(open(path))
strings = data["strings"]
nouns = ["moment", "day", "week", "session", "time", "minute", "record", "photo"]
forms = {f"%lld {n}s": (f"%lld {n}", f"%lld {n}s") for n in nouns}
forms["%lld moments this week"] = ("%lld moment this week", "%lld moments this week")
for one, other in [
    ("%lld is already here and will be skipped.", "%lld are already here and will be skipped."),
    ("%lld assignment not turned in", "%lld assignments not turned in"),
    ("%lld assignment ready to add", "%lld assignments ready to add"),
    ("Added %lld assignment.", "Added %lld assignments."),
    ("%lld day with nothing recorded", "%lld days with nothing recorded"),
    ("Chart of %lld day", "Chart of %lld days"),
    ("%lld more has no known end, so it isn’t counted.", "%lld more have no known end, so they aren’t counted."),
    ("%lld pair of similar days compared", "%lld pairs of similar days compared"),
    ("%lld plan so far", "%lld plans so far"),
    ("%lld plan with no known end", "%lld plans with no known end"),
    ("%lld point", "%lld points"),
    ("%lld signal with no partner", "%lld signals with no partner"),
    ("A silent video, about %lld second long.", "A silent video, about %lld seconds long."),
    ("From %lld answer you gave. Silence, early finishes and time spent teach it nothing.", "From %lld answers you gave. Silence, early finishes and time spent teach it nothing."),
]:
    if other not in strings: sys.exit(f"Not in the catalog any more: {other}")
    forms[other] = (one, other)
for key, (one, other) in forms.items():
    entry = strings.setdefault(key, {})
    entry["extractionState"] = "manual"
    entry["localizations"] = {"en": {"variations": {"plural": {
        "one": {"stringUnit": {"state": "translated", "value": one}},
        "other": {"stringUnit": {"state": "translated", "value": other}}}}}}
# Sentences with more than one number, or a verb that changes with the count.
def sub(key, pattern, variables):
    strings.setdefault(key, {})["localizations"] = {"en": {"stringUnit": {"state": "translated", "value": pattern}, "substitutions": {
        name: {"argNum": arg, "formatSpecifier": "lld", "variations": {"plural": {
            "one": {"stringUnit": {"state": "translated", "value": one}}, "other": {"stringUnit": {"state": "translated", "value": other}}}}}
        for name, (arg, one, other) in variables.items()}}}
sub("This removes %lld planned items, %lld milestones and %lld saved plans. You can keep or delete its %lld logged activities. Its %lld memories stay either way.",
    "This removes %#@plans@, %#@milestones@ and %#@scenarios@. You can keep or delete its %#@sessions@. Its %#@memories@ either way.",
    {"plans": (1, "%arg planned item", "%arg planned items"), "milestones": (2, "%arg milestone", "%arg milestones"), "scenarios": (3, "%arg saved plan", "%arg saved plans"),
     "sessions": (4, "%arg logged activity", "%arg logged activities"), "memories": (5, "%arg memory stays", "%arg memories stay")})
sub("This removes %@ and %lld answers. Activities you logged stay.", "This removes %1$@ and %#@answers@. Activities you logged stay.", {"answers": (2, "%arg answer", "%arg answers")})
sub("Worth it %lld of %lld times", "Worth it %1$lld of %#@total@", {"total": (2, "%arg time", "%arg times")})
sub("%lld of %lld recorded days", "%1$lld of %#@total@", {"total": (2, "%arg recorded day", "%arg recorded days")})
sub("%lld of the %lld moments you rated felt worth your time.", "%1$lld of the %#@total@ you rated felt worth your time.", {"total": (2, "%arg moment", "%arg moments")})
sub("You marked this worth your time %lld of %lld times since %@.", "You marked this worth your time %1$lld of %#@total@ since %3$@.", {"total": (2, "%arg time", "%arg times")})
sub("Similar activities at this time of day were worth it %lld of %lld times since %@.", "Similar activities at this time of day were worth it %1$lld of %#@total@ since %3$@.", {"total": (2, "%arg time", "%arg times")})
sub("%lld of %lld saved memories", "%1$lld of %#@total@", {"total": (2, "%arg saved memory", "%arg saved memories")})
pairs = "%lld pairs so far. A comparison needs %lld, spread over %lld different weeks. Each pair is a day with more phone time before a planned start, and a similar day with almost none."
sub(pairs, pairs.replace("%lld pairs", "%#@pairs@", 1).replace("needs %lld", "needs %2$lld").replace("over %lld", "over %3$lld"), {"pairs": (1, "%arg pair", "%arg pairs")})
sub("%lld of %lld assignments due this week are turned in", "%1$lld of %#@total@ due this week turned in", {"total": (2, "%arg assignment", "%arg assignments")})
sub("%lld of %lld plans finished without extra time", "%1$lld of %#@total@ finished without extra time", {"total": (2, "%arg plan", "%arg plans")})
sub("You rated it %lld times since %@: %lld worth it, %lld not.", "You rated it %#@times@ since %2$@: %3$lld worth it, %4$lld not.", {"times": (1, "%arg time", "%arg times")})
data["strings"] = dict(sorted(strings.items()))
json.dump(data, open(path, "w"), ensure_ascii=False, indent=2, separators=(",", " : "))
