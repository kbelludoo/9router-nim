# 9Router Nim RTK (Real-Time Token Saver) Filters
# 100% parity with Rust rtk & 9Router open-sse/rtk/filters

import std/[strutils, sequtils, tables, algorithm]

const
  GIT_DIFF_HUNK_MAX_LINES* = 100
  STATUS_MAX_FILES* = 10
  STATUS_MAX_UNTRACKED* = 10
  GREP_PER_FILE_MAX* = 10
  FIND_PER_DIR_MAX* = 10
  FIND_TOTAL_DIR_MAX* = 20
  SMART_TRUNCATE_HEAD* = 120
  SMART_TRUNCATE_TAIL* = 60
  SMART_TRUNCATE_MIN_LINES* = 250
  TREE_MAX_LINES* = 200

# 1. gitDiff
proc gitDiff*(diff: string, maxLines: int = 500): string =
  var resultSeq: seq[string] = @[]
  var currentFile = ""
  var added = 0
  var removed = 0
  var inHunk = false
  var hunkShown = 0
  var hunkSkipped = 0
  var wasTruncated = false

  let lines = diff.split('\n')

  for line in lines:
    if line.startsWith("diff --git"):
      if hunkSkipped > 0:
        resultSeq.add("  ... (" & $hunkSkipped & " lines truncated)")
        wasTruncated = true
        hunkSkipped = 0
      if currentFile.len > 0 and (added > 0 or removed > 0):
        resultSeq.add("  +" & $added & " -" & $removed)
      let parts = line.split(" b/")
      currentFile = if parts.len > 1: parts[1..^1].join(" b/") else: "unknown"
      resultSeq.add("\n" & currentFile)
      added = 0
      removed = 0
      inHunk = false
      hunkShown = 0
    elif line.startsWith("@@"):
      if hunkSkipped > 0:
        resultSeq.add("  ... (" & $hunkSkipped & " lines truncated)")
        wasTruncated = true
        hunkSkipped = 0
      inHunk = true
      hunkShown = 0
      resultSeq.add("  " & line)
    elif inHunk:
      if line.startsWith("+") and not line.startsWith("+++"):
        added += 1
        if hunkShown < GIT_DIFF_HUNK_MAX_LINES:
          resultSeq.add("  " & line)
          hunkShown += 1
        else:
          hunkSkipped += 1
      elif line.startsWith("-") and not line.startsWith("---"):
        removed += 1
        if hunkShown < GIT_DIFF_HUNK_MAX_LINES:
          resultSeq.add("  " & line)
          hunkShown += 1
        else:
          hunkSkipped += 1
      elif hunkShown < GIT_DIFF_HUNK_MAX_LINES and not line.startsWith("\\"):
        if hunkShown > 0:
          resultSeq.add("  " & line)
          hunkShown += 1

    if resultSeq.len >= maxLines:
      resultSeq.add("\n... (more changes truncated)")
      wasTruncated = true
      break

  if hunkSkipped > 0:
    resultSeq.add("  ... (" & $hunkSkipped & " lines truncated)")
    wasTruncated = true

  if currentFile.len > 0 and (added > 0 or removed > 0):
    resultSeq.add("  +" & $added & " -" & $removed)

  if wasTruncated:
    resultSeq.add("[full diff: rtk git diff --no-compact]")

  return resultSeq.join("\n")

# 2. gitStatus
proc gitStatus*(input: string): string =
  let lines = input.split('\n')
  if lines.len == 0 or (lines.len == 1 and lines[0].strip().len == 0):
    return "Clean working tree"

  var branch = ""
  var stagedFiles: seq[string] = @[]
  var modifiedFiles: seq[string] = @[]
  var untrackedFiles: seq[string] = @[]
  var staged = 0
  var modified = 0
  var untracked = 0
  var conflicts = 0

  for raw in lines:
    let trimmed = raw.strip()
    if trimmed.len == 0: continue

    if raw.startsWith("On branch "):
      branch = raw["On branch ".len .. ^1].strip()
      continue
    if raw.startsWith("##"):
      branch = raw[2..^1].strip()
      continue

    # Porcelain format: 2 chars + space + path
    if raw.len >= 3 and raw[0..1] == "??":
      untracked += 1
      untrackedFiles.add(raw[3..^1])
      continue

    if raw.len >= 3 and (raw[2] == ' ' or raw[2] == '\t'):
      let x = raw[0]
      let y = raw[1]
      let file = raw[3..^1]
      if "MADRC".contains(x):
        staged += 1
        stagedFiles.add(file)
      elif x == 'U':
        conflicts += 1
      if y == 'M' or y == 'D':
        modified += 1
        modifiedFiles.add(file)
      continue

    # Long form
    if raw.contains("modified:") or raw.contains("deleted:"):
      let parts = raw.split(":", 1)
      if parts.len == 2:
        modified += 1
        modifiedFiles.add(parts[1].strip())
        continue
    elif raw.contains("new file:") or raw.contains("renamed:"):
      let parts = raw.split(":", 1)
      if parts.len == 2:
        staged += 1
        stagedFiles.add(parts[1].strip())
        continue

  var outStr = ""
  if branch.len > 0:
    outStr &= "* " & branch & "\n"

  if staged > 0:
    outStr &= "+ Staged: " & $staged & " files\n"
    for f in stagedFiles[0 ..< min(stagedFiles.len, STATUS_MAX_FILES)]:
      outStr &= "   " & f & "\n"
    if stagedFiles.len > STATUS_MAX_FILES:
      outStr &= "   ... +" & $(stagedFiles.len - STATUS_MAX_FILES) & " more\n"

  if modified > 0:
    outStr &= "~ Modified: " & $modified & " files\n"
    for f in modifiedFiles[0 ..< min(modifiedFiles.len, STATUS_MAX_FILES)]:
      outStr &= "   " & f & "\n"
    if modifiedFiles.len > STATUS_MAX_FILES:
      outStr &= "   ... +" & $(modifiedFiles.len - STATUS_MAX_FILES) & " more\n"

  if untracked > 0:
    outStr &= "? Untracked: " & $untracked & " files\n"
    for f in untrackedFiles[0 ..< min(untrackedFiles.len, STATUS_MAX_UNTRACKED)]:
      outStr &= "   " & f & "\n"
    if untrackedFiles.len > STATUS_MAX_UNTRACKED:
      outStr &= "   ... +" & $(untrackedFiles.len - STATUS_MAX_UNTRACKED) & " more\n"

  if staged == 0 and modified == 0 and untracked == 0 and conflicts == 0:
    outStr &= "Clean working tree\n"

  return outStr.strip()

# 3. grep
proc grep*(input: string): string =
  var byFile = initOrderedTable[string, seq[(string, string)]]()
  var total = 0

  for line in input.split('\n'):
    let first = line.find(':')
    if first == -1: continue
    let second = line.find(':', first + 1)
    if second == -1: continue
    let file = line[0 ..< first]
    let lineNumStr = line[first + 1 ..< second]
    let content = line[second + 1 .. ^1]

    var isDigits = lineNumStr.len > 0
    for c in lineNumStr:
      if c notin {'0'..'9'}:
        isDigits = false
        break
    if not isDigits: continue

    total += 1
    if not byFile.hasKey(file):
      byFile[file] = @[]
    byFile[file].add((lineNumStr, content))

  if total == 0: return input

  var files: seq[string] = @[]
  for k in byFile.keys: files.add(k)
  files.sort()

  var outStr = $total & " matches in " & $files.len & "F:\n\n"
  for f in files:
    let matches = byFile[f]
    outStr &= "[file] " & f & " (" & $matches.len & "):\n"
    let showCount = min(matches.len, GREP_PER_FILE_MAX)
    for i in 0 ..< showCount:
      let (lineNum, content) = matches[i]
      outStr &= "  " & align(lineNum, 4) & ": " & content.strip() & "\n"
    if matches.len > GREP_PER_FILE_MAX:
      outStr &= "  +" & $(matches.len - GREP_PER_FILE_MAX) & "\n"
    outStr &= "\n"

  return outStr

# 4. find
proc findFilter*(input: string): string =
  let lines = input.split('\n').filterIt(it.strip().len > 0)
  if lines.len == 0: return input

  var byDir = initOrderedTable[string, seq[string]]()

  for path in lines:
    let lastSlash = path.rfind('/')
    let lastBackslash = path.rfind('\\')
    let lastSep = max(lastSlash, lastBackslash)
    var dir = ""
    var basename = ""
    if lastSep == -1:
      dir = "."
      basename = path
    else:
      dir = if lastSep == 0: "/" else: path[0 ..< lastSep]
      basename = path[lastSep + 1 .. ^1]

    if not byDir.hasKey(dir):
      byDir[dir] = @[]
    byDir[dir].add(basename)

  var dirs: seq[string] = @[]
  for k in byDir.keys: dirs.add(k)
  dirs.sort()

  var outStr = $lines.len & " files in " & $dirs.len & " dirs:\n\n"
  let showDirsCount = min(dirs.len, FIND_TOTAL_DIR_MAX)
  for i in 0 ..< showDirsCount:
    let dir = dirs[i]
    let files = byDir[dir]
    let dirLabel = dir.replace('\\', '/')
    outStr &= dirLabel & "/  (" & $files.len & ")\n"
    let showFilesCount = min(files.len, FIND_PER_DIR_MAX)
    for j in 0 ..< showFilesCount:
      outStr &= "  " & files[j] & "\n"
    if files.len > FIND_PER_DIR_MAX:
      outStr &= "  +" & $(files.len - FIND_PER_DIR_MAX) & "\n"

  if dirs.len > FIND_TOTAL_DIR_MAX:
    outStr &= "\n+" & $(dirs.len - FIND_TOTAL_DIR_MAX) & " more dirs\n"

  return outStr

# 5. gitLog
proc gitLogFilter*(input: string, maxLines: int = 200): string =
  let lines = input.split('\n')
  if lines.len <= maxLines: return input
  let kept = lines[0 ..< maxLines]
  let cut = lines.len - maxLines
  return kept.join("\n") & "\n... +" & $cut & " commits truncated"

# 6. smartTruncate
proc smartTruncateFilter*(input: string): string =
  let lines = input.split('\n')
  if lines.len < SMART_TRUNCATE_MIN_LINES: return input
  let head = lines[0 ..< SMART_TRUNCATE_HEAD]
  let tail = lines[^SMART_TRUNCATE_TAIL .. ^1]
  let cut = lines.len - head.len - tail.len
  return head.join("\n") & "\n... +" & $cut & " lines truncated\n" & tail.join("\n")

# 7. dedupLog
proc dedupLogFilter*(input: string): string =
  let lines = input.split('\n')
  if lines.len < 5: return input

  var resultSeq: seq[string] = @[]
  var lastLine = ""
  var repeatCount = 0

  for line in lines:
    if line == lastLine and line.strip().len > 0:
      repeatCount += 1
    else:
      if repeatCount > 1:
        resultSeq.add("  ... (previous line repeated " & $repeatCount & " times)")
      elif repeatCount == 1:
        resultSeq.add(lastLine)
      lastLine = line
      repeatCount = 0
      resultSeq.add(line)

  if repeatCount > 1:
    resultSeq.add("  ... (previous line repeated " & $repeatCount & " times)")
  elif repeatCount == 1:
    resultSeq.add(lastLine)

  return resultSeq.join("\n")
