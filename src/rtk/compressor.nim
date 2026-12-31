# 9Router Nim RTK Compressor
# 100% parity with open-sse/rtk/index.js

import std/[json, strutils]
import ../config/constants
import ./autodetect

type
  RtkHit* = object
    shape*: string
    filterName*: string
    savedBytes*: int

  RtkStats* = object
    bytesBefore*: int
    bytesAfter*: int
    hits*: seq[RtkHit]

proc compressText*(text: string, stats: var RtkStats, shape: string): string =
  let bytesIn = text.len
  stats.bytesBefore += bytesIn

  if bytesIn < RTK_MIN_COMPRESS_SIZE or bytesIn > RTK_RAW_CAP:
    stats.bytesAfter += bytesIn
    return text

  let filterKind = detectFilter(text)
  if filterKind == fkNone:
    stats.bytesAfter += bytesIn
    return text

  let compressed = applyDetectedFilter(filterKind, text)

  # Safety: never return empty, never grow the input
  if compressed.len == 0 or compressed.len >= bytesIn:
    stats.bytesAfter += bytesIn
    return text

  let saved = bytesIn - compressed.len
  stats.bytesAfter += compressed.len
  stats.hits.add(RtkHit(shape: shape, filterName: $filterKind, savedBytes: saved))
  return compressed

proc compressMessages*(body: JsonNode, enabled: bool): (bool, RtkStats) =
  var stats = RtkStats(bytesBefore: 0, bytesAfter: 0, hits: @[])
  if not enabled or body == nil:
    return (false, stats)

  try:
    var items: JsonNode = nil
    if body.hasKey("messages") and body["messages"].kind == JArray:
      items = body["messages"]
    elif body.hasKey("input") and body["input"].kind == JArray:
      items = body["input"]

    if items != nil:
      for i in 0 ..< items.len:
        let msg = items[i]
        if msg.kind != JObject: continue

        # Shape 1: OpenAI tool message: { role: "tool", content: "string" }
        if msg.hasKey("role") and msg["role"].getStr == "tool":
          if msg.hasKey("content") and msg["content"].kind == JString:
            let compressed = compressText(msg["content"].getStr, stats, "openai-tool")
            msg["content"] = %compressed
            continue
          elif msg.hasKey("content") and msg["content"].kind == JArray:
            for part in msg["content"]:
              if part.kind == JObject and part.hasKey("type") and part["type"].getStr == "text" and part.hasKey("text"):
                let compressed = compressText(part["text"].getStr, stats, "openai-tool-array")
                part["text"] = %compressed
            continue

        # Shape 2: Claude tool_result block in content array
        if msg.hasKey("content") and msg["content"].kind == JArray:
          for blk in msg["content"]:
            if blk.kind == JObject and blk.hasKey("type") and blk["type"].getStr == "tool_result":
              if blk.hasKey("is_error") and blk["is_error"].getBool:
                continue

              if blk.hasKey("content"):
                if blk["content"].kind == JString:
                  let compressed = compressText(blk["content"].getStr, stats, "claude-string")
                  blk["content"] = %compressed
                elif blk["content"].kind == JArray:
                  for part in blk["content"]:
                    if part.kind == JObject and part.hasKey("type") and part["type"].getStr == "text" and part.hasKey("text"):
                      let compressed = compressText(part["text"].getStr, stats, "claude-array")
                      part["text"] = %compressed

    return (stats.hits.len > 0, stats)
  except:
    return (false, stats)

proc formatRtkLog*(stats: RtkStats): string =
  if stats.hits.len == 0: return ""
  let saved = stats.bytesBefore - stats.bytesAfter
  let pct = if stats.bytesBefore > 0: ((saved.float / stats.bytesBefore.float) * 100.0).formatFloat(ffDecimal, 1) else: "0"
  var filters: seq[string] = @[]
  for h in stats.hits:
    if h.filterName notin filters: filters.add(h.filterName)
  return "[RTK] saved " & $saved & "B / " & $stats.bytesBefore & "B (" & pct & "%) via [" & filters.join(",") & "] hits=" & $stats.hits.len
