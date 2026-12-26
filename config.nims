# Page dependencies from deps.sh (SPORTELLO_DEPS, default ./deps), and this package's src.
import std/os
let deps = getEnv("SPORTELLO_DEPS", thisDir() / "deps")
for d in ["nimib", "fusion", "markdown", "parsetoml", "jsony", "zippy"]:
  switch("path", deps / d / "src")
switch("path", thisDir() / "src")
switch("hints", "off")
