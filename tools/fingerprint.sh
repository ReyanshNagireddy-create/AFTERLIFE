#!/bin/zsh
# Prints a short fingerprint of everything that goes into the apps and tests, so a result can be matched to its code.
cd "$(dirname "$0")/.."
find Afterlife Shared Targets Extensions Tests Config Afterlife.xcodeproj/project.pbxproj -type f -not -name ".DS_Store" -not -name "*.local.xcconfig" -print0 | sort -z | xargs -0 shasum | shasum | cut -c1-12
