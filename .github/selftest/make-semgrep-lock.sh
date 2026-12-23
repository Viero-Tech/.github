#!/usr/bin/env bash
# Prints the SEMGREP_LOCK block of security.yml for one Semgrep version: every package Semgrep needs at an
# exact version, with the SHA-256 of the wheel pip installs on CPython 3.12, linux x86_64 (the runner).
#
# uv resolves the versions and reads the hashes PyPI publishes; pip then downloads each wheel with
# --require-hashes, so a wheel that does not match PyPI's own record stops the script. The printed hash is
# computed from the downloaded file.
#
# Usage: .github/selftest/make-semgrep-lock.sh 1.190.0   (needs uv, python3.12 with pip, on linux x86_64)
set -euo pipefail

version="${1:?usage: make-semgrep-lock.sh <semgrep version>}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "not a version: $version" >&2; exit 1; }
[ "$(uname -sm)" = "Linux x86_64" ] || { echo "run this on linux x86_64" >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -r "$work"' EXIT
echo "semgrep==$version" > "$work/in.txt"
uv pip compile "$work/in.txt" --quiet --generate-hashes --only-binary :all: \
  --python-version 3.12 --python-platform x86_64-manylinux_2_34 -o "$work/all.txt"
python3.12 -m pip download --quiet --disable-pip-version-check --no-deps --only-binary :all: \
  --require-hashes -r "$work/all.txt" -d "$work/wheels"

grep -E '^[a-z0-9]' "$work/all.txt" | awk '{print $1}' | while IFS= read -r pin; do
  name="${pin%%==*}"
  wheel=$(find "$work/wheels" -maxdepth 1 -iname "${name//-/_}-${pin#*==}-*.whl")
  [ "$(wc -l <<< "$wheel")" -eq 1 ] && [ -n "$wheel" ] || { echo "no single wheel for $pin" >&2; exit 1; }
  echo "$pin --hash=sha256:$(sha256sum "$wheel" | cut -d' ' -f1)"
done
