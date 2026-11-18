# Package

version       = "0.1.0"
author        = "David Krause"
description   = "An interpreted (AST-walking) template engine for Nimja."
license       = "MIT"
srcDir        = "src"

# Dependencies

requires "nim >= 2.2.0"

task demo, "Run the demo template":
  exec "nim c -o:bin/demo --path:src examples/demo.nim"
  exec "./bin/demo"

task files, "Run the file-based example (extends/include/fragments)":
  exec "nim c -o:bin/files --path:src examples/files.nim"
  exec "./bin/files"

task tests, "Run the interpreter tests":
  exec "nim c -o:bin/tests --path:src tests/test_interp.nim"
  exec "./bin/tests"

task fmt, "Format the sources":
  exec "nedfmt src examples tests"

task docs, "Generate NimDoc":
  exec "nim doc --project -o:docs/ src/nimja_interp.nim"
