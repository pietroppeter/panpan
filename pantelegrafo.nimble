version       = "0.1.0"
author        = "Pietro Peterlongo"
description   = "A page that talks back: decision blocks for nimib pages, and a small server where agents read and reply"
license       = "MIT"
srcDir        = "src"
namedBin["pantelegrafo/server"] = "pantelegrafo"
installExt    = @["nim"]

requires "nim >= 2.2.0", "mummy >= 0.4.8", "nimib"
