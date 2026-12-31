# 9Router Nim Native WebView2 / App Launcher for Windows

import std/[os, osproc, strutils]

proc launchNativeWindow*(url: string) =
  # Look for Microsoft Edge on Windows to launch in standalone App mode
  let edgePaths = [
    getEnv("ProgramFiles(x86)") / "Microsoft/Edge/Application/msedge.exe",
    getEnv("ProgramFiles") / "Microsoft/Edge/Application/msedge.exe",
    getEnv("LocalAppData") / "Microsoft/Edge/Application/msedge.exe"
  ]

  var launched = false
  for p in edgePaths:
    if fileExists(p):
      try:
        discard startProcess(p, args = ["--app=" & url, "--window-size=1150,800"], options = {poUsePath})
        launched = true
        break
      except:
        discard

  if not launched:
    # Fallback to default browser
    when defined(windows):
      discard execShellCmd("start " & url)
    elif defined(macosx):
      discard execShellCmd("open " & url)
    else:
      discard execShellCmd("xdg-open " & url)
