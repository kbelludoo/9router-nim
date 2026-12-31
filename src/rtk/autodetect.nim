# 9Router Nim RTK Filter Autodetection
# 100% parity with open-sse/rtk/autodetect.js

import std/[strutils, sequtils, nre]
import ./filters

type
  FilterKind* = enum
    fkNone,
    fkGitDiff,
    fkGitStatus,
    fkGitLog,
    fkGrep,
    fkFind,
    fkDedupLog,
    fkSmartTruncate

proc isGrepLine(line: string): bool =
  let first = line.find(':')
  if first == -1: return false
  let second = line.find(':', first + 1)
  if second == -1: return false
  let lineno = line[first + 1 ..< second]
  if lineno.len == 0: return false
  for c in lineno:
    if c notin {'0'..'9'}: return false
  return true

proc isPathLike(line: string): bool =
  let t = line.strip()
  if t.len == 0: return false
  # Windows absolute path C:\
  if t.len >= 3 and t[0] in {'A'..'Z', 'a'..'z'} and t[1] == ':' and (t[2] == '\\' or t[2] == '/'):
    return true
  if t.contains(':'): return false
  return t.startsWith(".") or t.startsWith("/") or t.contains("/") or t.contains("\\")

proc detectFilter*(text: string): FilterKind =
  let detectWindow = 1024
  let head = if text.len > detectWindow: text[0 ..< detectWindow] else: text

  if head.contains("commit ") and (head.contains("* commit") or head.contains("commit [0-9a-f]")):
    return fkGitLog

  if head.contains("diff --git ") or head.contains("@@ "):
    return fkGitDiff

  if head.contains("On branch ") or head.contains("nothing to commit") or head.contains("Changes not staged") or head.contains("Untracked files:"):
    return fkGitStatus

  let lines = head.split('\n')
  let nonEmpty = lines.filterIt(it.strip().len > 0)

  # Grep check: first 5 non-empty lines
  let checkGrepCount = min(nonEmpty.len, 5)
  for i in 0 ..< checkGrepCount:
    if isGrepLine(nonEmpty[i]):
      return fkGrep

  # Find check: >=3 non-empty lines and all path-like
  if nonEmpty.len >= 3:
    var allPath = true
    for l in nonEmpty:
      if not isPathLike(l):
        allPath = false
        break
    if allPath:
      return fkFind

  # Dedup check
  if nonEmpty.len >= 5:
    return fkDedupLog

  if text.split('\n').len >= SMART_TRUNCATE_MIN_LINES:
    return fkSmartTruncate

  return fkNone

proc applyDetectedFilter*(kind: FilterKind, text: string): string =
  case kind
  of fkGitDiff: gitDiff(text)
  of fkGitStatus: gitStatus(text)
  of fkGitLog: gitLogFilter(text)
  of fkGrep: grep(text)
  of fkFind: findFilter(text)
  of fkDedupLog: dedupLogFilter(text)
  of fkSmartTruncate: smartTruncateFilter(text)
  of fkNone: text
