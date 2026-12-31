# Package
version       = "0.6.0"
author        = "kbelludoo"
description   = "9Router Nim Core - roteador local de IAs com fallback automatico (Nim puro, stdlib)"
license       = "MIT"
srcDir        = "src"
bin           = @["main"]
namedBin      = {"main": "9router"}.toTable

# Dependencies: nenhuma externa (stdlib apenas)
requires "nim >= 2.0.0"

task test, "Roda a suite de testes":
  exec "nim c -r --mm:orc --hints:off tests/test_rtk.nim"
  exec "nim c -r --mm:orc --hints:off tests/test_translator.nim"
  exec "nim c -r --mm:orc --hints:off tests/test_db.nim"
  exec "nim c -r --mm:orc --hints:off tests/test_e2e.nim"
  exec "nim c -r --mm:orc --hints:off tests/test_fallback.nim"
