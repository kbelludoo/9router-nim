# Test Translator Parity with original 9Router tests/translator/format-roundtrip.test.js

import std/[unittest, json, strutils]
import ../src/config/constants
import ../src/translator/request
import ../src/translator/response
import ../src/translator/types

suite "Translator Roundtrip Parity":
  test "Claude source preserves core fields -> OpenAI":
    let claudeBody = %*{
      "system": "sys",
      "max_tokens": 100,
      "messages": [
        { "role": "user", "content": "question" },
        {
          "role": "assistant",
          "content": [
            {
              "type": "tool_use",
              "id": "call_1",
              "name": "search",
              "input": { "q": "x" }
            }
          ]
        },
        {
          "role": "user",
          "content": [
            {
              "type": "tool_result",
              "tool_use_id": "call_1",
              "content": "result"
            }
          ]
        }
      ]
    }

    let outOpenAI = translateRequest(FORMAT_CLAUDE, FORMAT_OPENAI, "gpt-4o", claudeBody)

    # 1. system -> system role
    var hasSystem = false
    for m in outOpenAI["messages"]:
      if m["role"].getStr == "system" and m["content"].getStr == "sys":
        hasSystem = true
    check hasSystem == true

    # 2. tool_use -> assistant.tool_calls with matching id
    var hasToolUse = false
    for m in outOpenAI["messages"]:
      if m["role"].getStr == "assistant" and m.hasKey("tool_calls"):
        let tc = m["tool_calls"]
        if tc.len > 0 and tc[0]["id"].getStr == "call_1":
          hasToolUse = true
          # 3. tool arguments are valid json
          let args = tc[0]["function"]["arguments"].getStr
          check parseJson(args)["q"].getStr == "x"
    check hasToolUse == true

    # 4. tool_result -> tool message with matching id
    var hasToolResult = false
    for m in outOpenAI["messages"]:
      if m["role"].getStr == "tool":
        if m["tool_call_id"].getStr == "call_1" and m["content"].getStr.contains("result"):
          hasToolResult = true
    check hasToolResult == true

  test "OpenAI tools -> Claude -> keeps tool name":
    let openAiBody = %*{
      "messages": [{ "role": "user", "content": "hi" }],
      "tools": [
        {
          "type": "function",
          "function": {
            "name": "my_tool",
            "description": "d",
            "parameters": { "type": "object", "properties": {} }
          }
        }
      ]
    }

    let outClaude = translateRequest(FORMAT_OPENAI, FORMAT_CLAUDE, "claude-3-5-sonnet", openAiBody)
    check ($outClaude).contains("my_tool")
    check outClaude.hasKey("tools")
    check outClaude["tools"][0]["name"].getStr == "my_tool"

  test "Claude streaming response -> OpenAI SSE Chunks":
    let state = newTranslationState("claude-3-5-sonnet")
    let chunk1 = %*{
      "type": "message_start",
      "message": { "id": "msg_123", "model": "claude-3-5-sonnet" }
    }
    let sse1 = claudeChunkToOpenAI($chunk1, state)
    check sse1.len == 1
    check sse1[0].contains("chat.completion.chunk")
    check sse1[0].contains("assistant")

    let chunk2 = %*{
      "type": "content_block_delta",
      "index": 0,
      "delta": { "type": "text_delta", "text": "Hello world!" }
    }
    let sse2 = claudeChunkToOpenAI($chunk2, state)
    check sse2.len == 1
    check sse2[0].contains("Hello world!")
