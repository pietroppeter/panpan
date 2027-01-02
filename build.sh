#!/bin/sh
# Build the server and the demo page (which compiles the page client with nim js).
# Needs: sh deps.sh, libpcre3 (for nimib's markdown).
set -e
cd "$(dirname "$0")"
mkdir -p build
nim c -d:release -d:ssl --threads:on --mm:orc -o:build/panpan src/panpan/server.nim
# The demo's program runs once, here, to write one page, so it is not optimised: gcc took longer on it than on the server.
# -f: the client is compiled at compile time, and nim r would reuse a stale build
nim r -f demo/demo.nim
