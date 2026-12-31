# 9Router Nim Model & Combo Resolver

import std/[strutils, tables, times]
import ../config/providers
import ../db/storage

type
  ResolvedTarget* = object
    providerId*: string
    provider*: ProviderDef
    modelId*: string
    isCombo*: bool
    comboModels*: seq[string]

proc resolveModel*(db: Database, inputModel: string): ResolvedTarget =
  # 1. Check if model is a Combo in the database
  let (hasCombo, comboRec) = db.getCombo(inputModel)
  if hasCombo and comboRec.models.len > 0:
    return ResolvedTarget(
      providerId: "",
      modelId: inputModel,
      isCombo: true,
      comboModels: comboRec.models
    )

  # 2. Check "provider/model" syntax
  if inputModel.contains('/'):
    let parts = inputModel.split('/', 1)
    let provName = parts[0]
    let modelName = parts[1]
    let (found, p) = getProvider(provName)
    if found:
      return ResolvedTarget(
        providerId: p.id,
        provider: p,
        modelId: modelName,
        isCombo: false,
        comboModels: @[]
      )

  # 3. Search model in all registered providers
  for pId, pDef in PROVIDERS:
    for m in pDef.models:
      if m.id.toLowerAscii == inputModel.toLowerAscii or m.name.toLowerAscii == inputModel.toLowerAscii:
        return ResolvedTarget(
          providerId: pId,
          provider: pDef,
          modelId: m.id,
          isCombo: false,
          comboModels: @[]
        )

  # 4. Built-in default combos (free/privado) even before DB seeding
  for (name, models) in DEFAULT_COMBOS:
    if inputModel == name:
      return ResolvedTarget(providerId: "", modelId: inputModel,
        isCombo: true, comboModels: models)

  # 5. Unknown model: free chain instead of a paid default (P0).
  for (name, models) in DEFAULT_COMBOS:
    if name == "free":
      return ResolvedTarget(providerId: "", modelId: inputModel,
        isCombo: true, comboModels: models)
  ResolvedTarget(providerId: "", modelId: inputModel, isCombo: false)
