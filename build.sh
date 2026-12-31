#!/bin/sh
# Build the server and the demo page (which compiles the page client with nim js).
# Needs: sh deps.sh, libpcre3 (for nimib's markdown).
set -e
cd "$(dirname "$0")"
mkdir -p build
nim c -d:release -d:ssl --threads:on --mm:orc -o:build/pantelegrafo src/pantelegrafo/server.nim
nim r -f -d:release demo/demo.nim   # -f: the client is compiled at compile time, and nim r would reuse a stale build
