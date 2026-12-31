#!/bin/zsh
# Merges strings found by the last AfterlifeLocal build into the string catalog, then adds plural forms.
cd "$(dirname "$0")/.."
data=(${(f)"$(find .build/verification/DerivedData/Build/Intermediates.noindex -path '*AfterlifeLocal.build*' -name '*.stringsdata')"})
xcrun xcstringstool sync Afterlife/Resources/Localizable.xcstrings --stringsdata $data
python3 tools/plurals.py Afterlife/Resources/Localizable.xcstrings
