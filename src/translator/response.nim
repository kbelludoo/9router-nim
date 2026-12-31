# 9Router Nim Response Translators (SSE Chunks & JSON)

import std/[json, strutils, times, tables]
import ./types

# Helper to create OpenAI chat completion chunk
proc createOpenAIChunk*(state: TranslationState, delta: JsonNode, finishReason: string = ""): string =
  let created = getTime().toUnix
  var choice = %*{
    "index": 0,
    "delta": delta
  }
  if finishReason.len > 0:
    choice["finish_reason"] = %finishReason
  else:
    choice["finish_reason"] = newJNull()

  let chunkJson = %*{
    "id": state.messageId,
    "object": "chat.completion.chunk",
    "created": created,
    "model": state.model,
    "choices": [choice]
  }

  return "data: " & $chunkJson & "\n\n"

# 1. Claude Stream Event -> OpenAI SSE Chunk
proc claudeChunkToOpenAI*(eventData: string, state: TranslationState): seq[string] =
  result = @[]
  var parsed: JsonNode
  try:
    parsed = parseJson(eventData)
  except:
    return @[]

  let eventType = parsed.getOrDefault("type").getStr

  case eventType
  of "message_start":
    if parsed.hasKey("message"):
      let m = parsed["message"]
      state.messageId = m.getOrDefault("id").getStr("msg_" & $getTime().toUnix)
      state.model = m.getOrDefault("model").getStr(state.model)
    result.add(createOpenAIChunk(state, %*{ "role": "assistant" }))

  of "content_block_start":
    if parsed.hasKey("content_block"):
      let blk = parsed["content_block"]
      let blkType = blk.getOrDefault("type").getStr
      let idx = parsed.getOrDefault("index").getInt(0)

      if blkType == "thinking":
        state.inThinkingBlock = true
        result.add(createOpenAIChunk(state, %*{ "reasoning_content": "" }))
      elif blkType == "tool_use":
        let tcIndex = state.toolCallIndex
        state.toolCallIndex += 1
        let toolCall = %*{
          "index": tcIndex,
          "id": blk.getOrDefault("id").getStr,
          "type": "function",
          "function": {
            "name": blk.getOrDefault("name").getStr,
            "arguments": ""
          }
        }
        state.toolCalls[idx] = toolCall
        result.add(createOpenAIChunk(state, %*{ "tool_calls": [toolCall] }))

  of "content_block_delta":
    if parsed.hasKey("delta"):
      let delta = parsed["delta"]
      let deltaType = delta.getOrDefault("type").getStr
      let idx = parsed.getOrDefault("index").getInt(0)

      if deltaType == "text_delta":
        let txt = delta.getOrDefault("text").getStr
        result.add(createOpenAIChunk(state, %*{ "content": txt }))
      elif deltaType == "thinking_delta":
        let think = delta.getOrDefault("thinking").getStr
        result.add(createOpenAIChunk(state, %*{ "reasoning_content": think }))
      elif deltaType == "input_json_delta":
        let partialJson = delta.getOrDefault("partial_json").getStr
        var tcIdx = 0
        if state.toolCalls.hasKey(idx):
          tcIdx = state.toolCalls[idx]["index"].getInt
        let tcDelta = %*{
          "index": tcIdx,
          "function": {
            "arguments": partialJson
          }
        }
        result.add(createOpenAIChunk(state, %*{ "tool_calls": [tcDelta] }))

  of "content_block_stop":
    state.inThinkingBlock = false

  of "message_delta":
    var finishReason = "stop"
    if parsed.hasKey("delta") and parsed["delta"].hasKey("stop_reason"):
      let sr = parsed["delta"]["stop_reason"].getStr
      if sr == "tool_use": finishReason = "tool_calls"
      elif sr == "max_tokens": finishReason = "length"
    result.add(createOpenAIChunk(state, %*{}, finishReason))

  of "message_stop":
    result.add("data: [DONE]\n\n")

  else:
    discard

# 2. Gemini Stream Chunk -> OpenAI SSE Chunk
proc geminiChunkToOpenAI*(eventData: string, state: TranslationState): seq[string] =
  result = @[]
  var parsed: JsonNode
  try:
    parsed = parseJson(eventData)
  except:
    return @[]

  if parsed.hasKey("candidates") and parsed["candidates"].kind == JArray and parsed["candidates"].len > 0:
    let cand = parsed["candidates"][0]
    if cand.hasKey("content") and cand["content"].hasKey("parts"):
      for part in cand["content"]["parts"]:
        if part.hasKey("text"):
          let txt = part["text"].getStr
          result.add(createOpenAIChunk(state, %*{ "content": txt }))

    if cand.hasKey("finishReason") and cand["finishReason"].getStr.len > 0:
      let fr = cand["finishReason"].getStr
      let openAiFr = if fr == "STOP": "stop" elif fr == "MAX_TOKENS": "length" else: fr.toLowerAscii
      result.add(createOpenAIChunk(state, %*{}, openAiFr))
      result.add("data: [DONE]\n\n")
