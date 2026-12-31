#!/usr/bin/env python3
"""Usage: tools/attachments.py <exported folder> [filter]. Renames exported screenshots to their labels."""
import json, os, re, sys
folder, want = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else ""
for test in json.load(open(f"{folder}/manifest.json")):
    for item in test["attachments"]:
        name = re.sub(r"_\d+_[0-9A-F-]{36}", "", item["suggestedHumanReadableName"])
        source = f"{folder}/{item['exportedFileName']}"
        if name.endswith(".png") and want in name and os.path.exists(source):
            os.replace(source, f"{folder}/{name}"); print(name)
