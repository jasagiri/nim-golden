# Package
version       = "0.1.0"
author        = "jasagiri"
description   = "Golden files: an output compared byte for byte with a reviewed file, never rewritten without being told to"
license       = "Apache-2.0"
srcDir        = "src"

# Dependencies
requires "nim >= 2.0.0"

task test, "Run the test suite":
  exec "nim test"
