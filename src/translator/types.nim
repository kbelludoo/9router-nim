# 9Router Nim Translation Types & Schemas

import std/[json, tables]

type
  TranslationState* = ref object
    messageId*: string
    model*: string
    toolCallIndex*: int
    toolCalls*: Table[int, JsonNode] # blockIndex -> toolCall json
    inThinkingBlock*: bool
    textBlockStarted*: bool
    promptTokens*: int
    completionTokens*: int

proc newTranslationState*(model: string = ""): TranslationState =
  result = TranslationState(
    messageId: "chatcmpl-" & $model,
    model: model,
    toolCallIndex: 0,
    toolCalls: initTable[int, JsonNode](),
    inThinkingBlock: false,
    textBlockStarted: false,
    promptTokens: 0,
    completionTokens: 0
  )
