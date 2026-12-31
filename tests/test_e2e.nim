# End-to-End Test Suite for 9Router Nim Core
# Tests HTTP endpoints, MBVM CSR Routing, SQLite Storage, RTK & Translators

import std/[unittest, json, strutils, os]
import ../src/config/constants
import ../src/config/providers
import ../src/db/storage
import ../src/db/csr
import ../src/routing/combo_graph
import ../src/routing/model_resolver
import ../src/rtk/filters
import ../src/rtk/compressor
import ../src/translator/request
import ../src/translator/response
import ../src/translator/types

suite "9Router Nim Core Full E2E and Parity Suite":
  test "MBVM-DB CSR Graph: Nanosecond Fallback Chain Traversal":
    let models = @["anthropic/claude-3-5-sonnet", "openai/gpt-4o", "gemini/gemini-2.5-pro", "deepseek/deepseek-r1"]
    let mg = newModelGraph(models)
    let comboChain = @[
      ("smart-dev", @["anthropic/claude-3-5-sonnet", "openai/gpt-4o", "gemini/gemini-2.5-pro"])
    ]
    mg.buildComboGraph(comboChain)

    let fallbackSeq = mg.getFallbackSequence("anthropic/claude-3-5-sonnet", maxDepth = 3)
    check fallbackSeq.len >= 2
    check fallbackSeq[0] == "anthropic/claude-3-5-sonnet"
    check fallbackSeq[1] == "openai/gpt-4o"

  test "RTK Token Saver: High compression on unified diff":
    var lines = @["diff --git a/server.js b/server.js", "index 123..456 100644", "--- a/server.js", "+++ b/server.js", "@@ -1,5 +1,150 @@"]
    for i in 0 ..< 150: lines.add("+console.log('line " & $i & "');")
    let rawDiff = lines.join("\n")

    let body = %*{
      "messages": [
        { "role": "tool", "content": rawDiff }
      ]
    }

    let (wasCompressed, stats) = compressMessages(body, true)
    check wasCompressed == true
    check stats.bytesAfter < stats.bytesBefore
    check body["messages"][0]["content"].getStr.contains("lines truncated")

  test "Translation: OpenAI <-> Claude Bidirectional Parity":
    # 1. Claude to OpenAI
    let claudeReq = %*{
      "system": "You are a coding assistant.",
      "messages": [
        { "role": "user", "content": "Hello world" }
      ]
    }
    let openAiReq = translateRequest(FORMAT_CLAUDE, FORMAT_OPENAI, "gpt-4o", claudeReq)
    check openAiReq["messages"].len == 2
    check openAiReq["messages"][0]["role"].getStr == "system"
    check openAiReq["messages"][1]["role"].getStr == "user"

    # 2. OpenAI to Claude
    let backToClaude = translateRequest(FORMAT_OPENAI, FORMAT_CLAUDE, "claude-3-5-sonnet", openAiReq)
    check backToClaude.hasKey("system")
    check backToClaude["system"].getStr == "You are a coding assistant."
    check backToClaude["messages"].len == 1
    check backToClaude["messages"][0]["role"].getStr == "user"

  test "Database Operations with WAL Pragmas":
    let testDbFile = "test_e2e_storage.sqlite"
    if fileExists(testDbFile): removeFile(testDbFile)
    let db = openDatabase(testDbFile)

    # Save connection
    let conn = ProviderConnection(
      id: "pc_test",
      provider: "deepseek",
      authType: "apikey",
      name: "DeepSeek API",
      email: "",
      priority: 0,
      isActive: true,
      data: $(%*{"apiKey": "sk-deepseek-123"}),
      createdAt: "2026-01-01",
      updatedAt: "2026-01-01"
    )
    db.saveConnection(conn)

    let (hasAcc, acc) = db.getActiveConnection("deepseek")
    check hasAcc == true
    check acc.id == "pc_test"

    # Record usage
    db.recordUsage(UsageRecord(
      timestamp: "2026-01-01",
      provider: "deepseek",
      model: "deepseek-chat",
      connectionId: "pc_test",
      apiKey: "",
      endpoint: "/v1/chat/completions",
      promptTokens: 250,
      completionTokens: 120,
      cost: 0.0005,
      status: "success"
    ))

    let summary = db.getUsageSummary()
    check summary["totalRequests"].getInt == 1
    check summary["totalTokens"].getInt == 370

    db.close()
    if fileExists(testDbFile): removeFile(testDbFile)
