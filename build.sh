#!/bin/sh
# Build the server and the demo page (which compiles the page client with nim js).
# Needs: sh deps.sh, nimble install mummy, libpcre3 (for nimib's markdown).
set -e
cd "$(dirname "$0")"
mkdir -p build
nim c -d:release --threads:on --mm:orc -o:build/sportello src/sportello/server.nim
nim r -d:release demo/demo.nim
