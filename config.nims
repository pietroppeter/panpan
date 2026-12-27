# Dependencies from deps.sh (no nimble needed) (PANTELEGRAFO_DEPS, default ./deps), and this package's src.
import std/os
let deps = getEnv("PANTELEGRAFO_DEPS", thisDir() / "deps")
for d in ["nimib", "fusion", "markdown", "parsetoml", "jsony", "zippy", "mummy", "webby", "crunchy", "nimsimd"]:
  switch("path", deps / d / "src")
  switch("path", deps / d)   # (mummy and crunchy keep their modules at the top)
switch("path", thisDir() / "src")
switch("hints", "off")
