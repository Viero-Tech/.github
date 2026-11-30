#!/usr/bin/env bash
# Generates the file lib/greeting.dart imports from the OpenAPI document that
# ci-flutter copied out of api-spec-repository (api-spec-path), so lint and
# test pass only when the committed document reaches the setup script.
set -euo pipefail
: "${API_SPEC_FILE:?API_SPEC_FILE must point at the copied OpenAPI document}"
word="$(jq -er '.info.title' "$API_SPEC_FILE")"
printf "const greetingWord = '%s';\n" "$word" > lib/generated.dart
