# 9Router Nim Request Translators
# Supports: OpenAI ↔ Claude ↔ Gemini ↔ Codex Responses

import std/[json, strutils, tables]
import ../config/constants

# 1. Claude -> OpenAI
proc claudeToOpenAIRequest*(model: string, body: JsonNode, stream: bool = true): JsonNode =
  result = %*{
    "model": model,
    "messages": [],
    "stream": stream
  }

  if body.hasKey("max_tokens"):
    result["max_tokens"] = body["max_tokens"]

  if body.hasKey("temperature"):
    result["temperature"] = body["temperature"]

  # System message
  if body.hasKey("system"):
    let sys = body["system"]
    if sys.kind == JString:
      result["messages"].add(%*{ "role": "system", "content": sys.getStr })
    elif sys.kind == JArray:
      var combined = ""
      for item in sys:
        if item.kind == JObject and item.hasKey("text"):
          combined &= item["text"].getStr & "\n"
        elif item.kind == JString:
          combined &= item.getStr & "\n"
      if combined.len > 0:
        result["messages"].add(%*{ "role": "system", "content": combined.strip() })

  # Messages
  if body.hasKey("messages") and body["messages"].kind == JArray:
    for msg in body["messages"]:
      let role = msg.getOrDefault("role").getStr
      let contentNode = msg.getOrDefault("content")

      if contentNode.kind == JString:
        result["messages"].add(%*{ "role": role, "content": contentNode.getStr })
      elif contentNode.kind == JArray:
        # Array of blocks (text, tool_use, tool_result, thinking)
        var textParts: seq[string] = @[]
        var toolCalls: seq[JsonNode] = @[]
        var toolResultMsgs: seq[JsonNode] = @[]

        for blk in contentNode:
          let blkType = blk.getOrDefault("type").getStr
          case blkType
          of "text":
            textParts.add(blk.getOrDefault("text").getStr)
          of "tool_use":
            toolCalls.add(%*{
              "id": blk.getOrDefault("id").getStr,
              "type": "function",
              "function": {
                "name": blk.getOrDefault("name").getStr,
                "arguments": $(blk.getOrDefault("input"))
              }
            })
          of "tool_result":
            var resContent = ""
            let c = blk.getOrDefault("content")
            if c.kind == JString:
              resContent = c.getStr
            elif c.kind == JArray:
              for p in c:
                if p.kind == JObject and p.hasKey("text"):
                  resContent &= p["text"].getStr
            toolResultMsgs.add(%*{
              "role": "tool",
              "tool_call_id": blk.getOrDefault("tool_use_id").getStr,
              "content": resContent
            })
          else:
            discard

        if role == "assistant":
          var asstMsg = %*{ "role": "assistant" }
          if textParts.len > 0:
            asstMsg["content"] = %textParts.join("\n")
          if toolCalls.len > 0:
            asstMsg["tool_calls"] = %toolCalls
          result["messages"].add(asstMsg)
        elif role == "user":
          if textParts.len > 0:
            result["messages"].add(%*{ "role": "user", "content": textParts.join("\n") })

        for tr in toolResultMsgs:
          result["messages"].add(tr)

  # Tools
  if body.hasKey("tools") and body["tools"].kind == JArray:
    var openAiTools = newJArray()
    for t in body["tools"]:
      openAiTools.add(%*{
        "type": "function",
        "function": {
          "name": t.getOrDefault("name").getStr,
          "description": t.getOrDefault("description").getStr,
          "parameters": t.getOrDefault("input_schema")
        }
      })
    result["tools"] = openAiTools

# 2. OpenAI -> Claude
proc openaiToClaudeRequest*(model: string, body: JsonNode, stream: bool = true): JsonNode =
  result = %*{
    "model": model,
    "max_tokens": if body.hasKey("max_tokens"): body["max_tokens"].getInt else: 4096,
    "stream": stream,
    "messages": []
  }

  if body.hasKey("temperature"):
    result["temperature"] = body["temperature"]

  var systemParts: seq[string] = @[]

  if body.hasKey("messages") and body["messages"].kind == JArray:
    for msg in body["messages"]:
      let role = msg.getOrDefault("role").getStr

      if role == "system":
        let c = msg.getOrDefault("content")
        if c.kind == JString:
          systemParts.add(c.getStr)
        continue

      if role == "tool":
        # In Claude, tool_result is sent under role: "user"
        let toolCallId = msg.getOrDefault("tool_call_id").getStr
        let contentStr = msg.getOrDefault("content").getStr
        result["messages"].add(%*{
          "role": "user",
          "content": [
            {
              "type": "tool_result",
              "tool_use_id": toolCallId,
              "content": contentStr
            }
          ]
        })
        continue

      if role == "assistant":
        var blocks = newJArray()
        if msg.hasKey("content") and msg["content"].kind == JString and msg["content"].getStr.len > 0:
          blocks.add(%*{ "type": "text", "text": msg["content"].getStr })

        if msg.hasKey("tool_calls") and msg["tool_calls"].kind == JArray:
          for tc in msg["tool_calls"]:
            var parsedArgs = %*{}
            try:
              parsedArgs = parseJson(tc["function"]["arguments"].getStr)
            except:
              parsedArgs = %*{}

            blocks.add(%*{
              "type": "tool_use",
              "id": tc.getOrDefault("id").getStr,
              "name": tc["function"]["name"].getStr,
              "input": parsedArgs
            })

        if blocks.len > 0:
          result["messages"].add(%*{ "role": "assistant", "content": blocks })
        continue

      if role == "user":
        let c = msg.getOrDefault("content")
        if c.kind == JString:
          result["messages"].add(%*{ "role": "user", "content": c.getStr })
        elif c.kind == JArray:
          result["messages"].add(%*{ "role": "user", "content": c })

  if systemParts.len > 0:
    result["system"] = %systemParts.join("\n")

  # Tools
  if body.hasKey("tools") and body["tools"].kind == JArray:
    var claudeTools = newJArray()
    for t in body["tools"]:
      if t.getOrDefault("type").getStr == "function" and t.hasKey("function"):
        let f = t["function"]
        claudeTools.add(%*{
          "name": f.getOrDefault("name").getStr,
          "description": f.getOrDefault("description").getStr,
          "input_schema": f.getOrDefault("parameters")
        })
    result["tools"] = claudeTools

# 3. OpenAI -> Gemini
proc openaiToGeminiRequest*(model: string, body: JsonNode): JsonNode =
  result = %*{
    "contents": []
  }

  var systemInstruction = ""

  if body.hasKey("messages") and body["messages"].kind == JArray:
    for msg in body["messages"]:
      let role = msg.getOrDefault("role").getStr
      let contentStr = msg.getOrDefault("content").getStr

      if role == "system":
        systemInstruction &= contentStr & "\n"
        continue

      let geminiRole = if role == "assistant": "model" else: "user"
      result["contents"].add(%*{
        "role": geminiRole,
        "parts": [{ "text": contentStr }]
      })

  if systemInstruction.len > 0:
    result["systemInstruction"] = %*{
      "parts": [{ "text": systemInstruction.strip() }]
    }

# 4. Universal translateRequest
proc translateRequest*(sourceFormat: string, targetFormat: string, model: string, body: JsonNode, stream: bool = true): JsonNode =
  if sourceFormat == targetFormat:
    return body

  # Pivot through OpenAI
  var intermediate = body
  if sourceFormat == FORMAT_CLAUDE:
    intermediate = claudeToOpenAIRequest(model, body, stream)
  elif sourceFormat == FORMAT_OPENAI_RESPONSES:
    # If Codex Responses API input[] -> OpenAI messages[]
    if body.hasKey("input") and body["input"].kind == JArray:
      intermediate = %*{ "model": model, "messages": body["input"], "stream": stream }

  if targetFormat == FORMAT_OPENAI:
    return intermediate
  elif targetFormat == FORMAT_CLAUDE:
    return openaiToClaudeRequest(model, intermediate, stream)
  elif targetFormat == FORMAT_GEMINI or targetFormat == FORMAT_GEMINI_CLI:
    return openaiToGeminiRequest(model, intermediate)

  return intermediate
