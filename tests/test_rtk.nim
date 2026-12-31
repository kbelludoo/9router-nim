# Test RTK Parity with original 9Router tests

import std/[unittest, json, strutils]
import ../src/rtk/filters
import ../src/rtk/autodetect
import ../src/rtk/compressor

suite "RTK Filters and Compressor":
  test "gitDiff compacts large hunk":
    var lines = @["diff --git a/foo.js b/foo.js", "index abc..def 100644", "--- a/foo.js", "+++ b/foo.js", "@@ -1,3 +1,200 @@"]
    for i in 0 ..< 200:
      lines.add("+added line " & $i & " " & repeat("x", 20))
    let rawDiff = lines.join("\n")

    let compacted = gitDiff(rawDiff)
    check compacted.len < rawDiff.len
    check compacted.contains("lines truncated")
    check compacted.contains("+200 -0")

  test "gitStatus parses long-form and porcelain":
    let rawStatus = """
On branch main
Your branch is up to date with 'origin/main'.

Changes not staged for commit:
  (use "git add <file>..." to update what will be committed)
	modified:   src/a.js
	modified:   src/b.js
	new file:   src/c.js
	deleted:    src/old.js

Untracked files:
	notes.txt

no changes added to commit
"""
    let compacted = gitStatus(rawStatus)
    check compacted.contains("* main")
    check compacted.contains("~ Modified: 3 files") # a.js, b.js, old.js
    check compacted.contains("+ Staged: 1 files")   # c.js
    check compacted.contains("src/a.js")
    check compacted.len < rawStatus.len

  test "grep groups by file":
    var lines: seq[string] = @[]
    for i in 1..40:
      lines.add("src/foo.js:" & $i & ":const x" & $i & " = 'some value with padding text'")
    for i in 1..10:
      lines.add("src/bar.js:" & $i & ":const y" & $i & " = 'another value with padding text'")
    let rawGrep = lines.join("\n")

    let compacted = grep(rawGrep)
    check compacted.contains("50 matches in 2F:")
    check compacted.contains("[file] src/foo.js (40):")
    check compacted.contains("+30") # capped at 10

  test "find groups by directory":
    var lines: seq[string] = @[]
    for i in 0..<30: lines.add("./src/a/" & $i & ".js")
    for i in 0..<20: lines.add("./src/b/" & $i & ".js")
    let rawFind = lines.join("\n")

    let compacted = findFilter(rawFind)
    check compacted.contains("50 files in 2 dirs:")
    check compacted.contains("./src/a/  (30)")
    check compacted.contains("+20")

  test "compressMessages in-place tool_result":
    var lines = @["diff --git a/foo.js b/foo.js", "index abc..def 100644", "--- a/foo.js", "+++ b/foo.js", "@@ -1,3 +1,200 @@"]
    for i in 0 ..< 200: lines.add("+added line " & $i & " " & repeat("x", 20))
    let rawDiff = lines.join("\n")

    let body = %*{
      "messages": [
        {
          "role": "user",
          "content": [
            {
              "type": "tool_result",
              "tool_use_id": "call_1",
              "content": rawDiff
            }
          ]
        }
      ]
    }

    let (compressed, stats) = compressMessages(body, true)
    check compressed == true
    check (stats.bytesBefore - stats.bytesAfter) > 0
    check body["messages"][0]["content"][0]["content"].getStr.len < rawDiff.len
