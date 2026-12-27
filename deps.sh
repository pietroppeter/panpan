#!/bin/sh
# Fetches nimib, Mummy and their dependencies at pinned commits into
# $PANTELEGRAFO_DEPS (default ./deps, not committed); config.nims puts them on the path.
set -e
here=$(cd "$(dirname "$0")" && pwd)
deps=${PANTELEGRAFO_DEPS:-$here/deps}
mkdir -p "$deps"
while read -r name repo commit; do
  d="$deps/$name"
  if [ "$(git -C "$d" rev-parse HEAD 2>/dev/null)" != "$commit" ]; then
    rm -rf "$d" && git init -q "$d"
    git -C "$d" fetch -q --depth 1 "https://github.com/$repo" "$commit"
    git -C "$d" checkout -q FETCH_HEAD
  fi
done <<DEPS
nimib pietroppeter/nimib 7118b3a8fa112757b7d76ffcb5251a6478cbfcfd
fusion nim-lang/fusion 0b0a0273b8df860cd54e3fcca7bb4c617244ac77
markdown soasme/nim-markdown 5a7a7bafd1da23b25332316a7b888e6586f4177a
parsetoml NimParsers/parsetoml d297f5a81be2472905d367aa675dcbbca6e7a5d2
jsony treeform/jsony bb647e1ca21af25ffdc423bcb96feeeeae963ca2
zippy treeform/zippy c625c0cee926c30126493581b237aeb861d8849c
mummy guzba/mummy 77a7563e87a1045e4e407a3a68731e299fa3507e
webby treeform/webby 325d6ade0970562bee7d7d53961a2c3287f0c4bc
crunchy guzba/crunchy 98eb6526982bb8aae8eec6e8781f4539fa19e049
nimsimd guzba/nimsimd 3f6b2668ffb0867d0bf786a658b817763e611350
DEPS
