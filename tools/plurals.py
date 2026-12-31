"""Adds English singular and plural forms to the string catalog."""
import json, sys
path = sys.argv[1]
data = json.load(open(path))
strings = data["strings"]
nouns = ["moment", "day", "week", "session", "time", "minute", "record", "photo"]
forms = {f"%lld {n}s": (f"%lld {n}", f"%lld {n}s") for n in nouns}
forms["%lld moments this week"] = ("%lld moment this week", "%lld moments this week")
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
data["strings"] = dict(sorted(strings.items()))
json.dump(data, open(path, "w"), ensure_ascii=False, indent=2, separators=(",", " : "))
