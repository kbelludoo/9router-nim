# 9Router Nim Storage — JSON file backend, Nim stdlib only (P0).
# Same public API as the old SQLite layer (db_connector removed so the
# binary has zero external dependencies). One JSON file, written
# atomically (tmp + rename), 0600 on POSIX. Old upstream data.sqlite is
# NOT read; keys come from env vars or /api/providers.

import std/[os, times, json, algorithm]
when defined(posix):
  import std/posix

type
  Database* = ref object
    path*: string
    data*: JsonNode
  ProviderConnection* = object
    id*, provider*, authType*, name*, email*: string
    priority*: int
    isActive*: bool
    data*, createdAt*, updatedAt*: string
  ApiKeyRecord* = object
    id*, key*, name*, machineId*: string
    isActive*: bool
    createdAt*: string
  ComboRecord* = object
    id*, name*, kind*: string
    models*: seq[string]
    createdAt*, updatedAt*: string
  UsageRecord* = object
    id*: int64
    timestamp*, provider*, model*, connectionId*, apiKey*, endpoint*: string
    promptTokens*, completionTokens*: int
    cost*: float
    status*: string

proc defaultData(): JsonNode =
  %*{"settings": {"requireApiKey": false, "rtkEnabled": true,
       "comboStrategy": "fallback", "streamStallTimeoutMs": 360000,
       "streamFirstChunkTimeoutMs": 200000, "maxChainAttempts": 5,
       "deadlineMs": 120000},
     "providerConnections": [], "apiKeys": [], "combos": [],
     "usageHistory": [], "cooldowns": {}}

proc getDefaultDbPath*(): string =
  let envPath = getEnv("NINEROUTER_DATA")
  if envPath.len > 0: return envPath
  let dir = getHomeDir() / ".9router"
  createDir(dir)
  dir / "data.json"

proc persist*(db: Database) =
  let dir = db.path.parentDir
  if dir.len > 0: createDir(dir)
  let tmp = db.path & ".tmp"
  writeFile(tmp, $db.data)
  when defined(posix): discard chmod(tmp.cstring, Mode(0o600))
  moveFile(tmp, db.path)
  when defined(posix): discard chmod(db.path.cstring, Mode(0o600))

proc openDatabase*(path: string = ""): Database =
  let dbPath = if path.len > 0: path else: getDefaultDbPath()
  result = Database(path: dbPath, data: defaultData())
  if fileExists(dbPath):
    try:
      let parsed = parseJson(readFile(dbPath))
      if parsed.kind == JObject:
        for k, v in parsed: result.data[k] = v
    except:
      result.data = defaultData() # corrupt/foreign file: start clean
  result.persist()

proc close*(db: Database) =
  if db != nil: db.persist()

proc getSettingsJson*(db: Database): JsonNode = db.data.getOrDefault("settings")
proc updateSettingsJson*(db: Database, settings: JsonNode) =
  db.data["settings"] = settings; db.persist()

proc connFromJson(j: JsonNode): ProviderConnection =
  ProviderConnection(id: j.getOrDefault("id").getStr,
    provider: j.getOrDefault("provider").getStr,
    authType: j.getOrDefault("authType").getStr("apikey"),
    name: j.getOrDefault("name").getStr,
    email: j.getOrDefault("email").getStr,
    priority: j.getOrDefault("priority").getInt(0),
    isActive: j.getOrDefault("isActive").getBool(true),
    data: j.getOrDefault("data").getStr("{}"),
    createdAt: j.getOrDefault("createdAt").getStr,
    updatedAt: j.getOrDefault("updatedAt").getStr)

proc listConnections*(db: Database, provider: string = ""): seq[ProviderConnection] =
  result = @[]
  for j in db.data["providerConnections"]:
    let c = connFromJson(j)
    if provider.len == 0 or c.provider == provider: result.add(c)
  result.sort(proc(a, b: ProviderConnection): int = cmp(a.priority, b.priority))

proc getActiveConnection*(db: Database, provider: string): (bool, ProviderConnection) =
  for c in db.listConnections(provider):
    if c.isActive: return (true, c)
  (false, ProviderConnection())

proc saveConnection*(db: Database, conn: ProviderConnection) =
  var kept = newJArray()
  for j in db.data["providerConnections"]:
    if j.getOrDefault("id").getStr != conn.id: kept.add(j)
  kept.add(%*{"id": conn.id, "provider": conn.provider,
    "authType": conn.authType, "name": conn.name, "email": conn.email,
    "priority": conn.priority, "isActive": conn.isActive, "data": conn.data,
    "createdAt": conn.createdAt, "updatedAt": $now().utc})
  db.data["providerConnections"] = kept; db.persist()

proc deleteConnection*(db: Database, id: string) =
  var kept = newJArray()
  for j in db.data["providerConnections"]:
    if j.getOrDefault("id").getStr != id: kept.add(j)
  db.data["providerConnections"] = kept; db.persist()

proc isValidApiKey*(db: Database, key: string): bool =
  if key.len == 0: return false
  for j in db.data["apiKeys"]:
    if j.getOrDefault("key").getStr == key and
       j.getOrDefault("isActive").getBool(true): return true
  false

proc listApiKeys*(db: Database): seq[ApiKeyRecord] =
  result = @[]
  for j in db.data["apiKeys"]:
    result.add(ApiKeyRecord(id: j.getOrDefault("id").getStr,
      key: j.getOrDefault("key").getStr, name: j.getOrDefault("name").getStr,
      machineId: j.getOrDefault("machineId").getStr,
      isActive: j.getOrDefault("isActive").getBool(true),
      createdAt: j.getOrDefault("createdAt").getStr))

proc createApiKey*(db: Database, keyRecord: ApiKeyRecord) =
  db.data["apiKeys"].add(%*{"id": keyRecord.id, "key": keyRecord.key,
    "name": keyRecord.name, "machineId": keyRecord.machineId,
    "isActive": keyRecord.isActive, "createdAt": keyRecord.createdAt})
  db.persist()

proc deleteApiKey*(db: Database, id: string) =
  var kept = newJArray()
  for j in db.data["apiKeys"]:
    if j.getOrDefault("id").getStr != id: kept.add(j)
  db.data["apiKeys"] = kept; db.persist()

proc comboFromJson(j: JsonNode): ComboRecord =
  var models: seq[string] = @[]
  for m in j.getOrDefault("models"): models.add(m.getStr)
  ComboRecord(id: j.getOrDefault("id").getStr,
    name: j.getOrDefault("name").getStr,
    kind: j.getOrDefault("kind").getStr("fallback"), models: models,
    createdAt: j.getOrDefault("createdAt").getStr,
    updatedAt: j.getOrDefault("updatedAt").getStr)

proc listCombos*(db: Database): seq[ComboRecord] =
  result = @[]
  for j in db.data["combos"]: result.add(comboFromJson(j))

proc getCombo*(db: Database, name: string): (bool, ComboRecord) =
  for j in db.data["combos"]:
    if j.getOrDefault("name").getStr == name: return (true, comboFromJson(j))
  (false, ComboRecord())

proc saveCombo*(db: Database, combo: ComboRecord) =
  var kept = newJArray()
  for j in db.data["combos"]:
    if j.getOrDefault("id").getStr != combo.id and
       j.getOrDefault("name").getStr != combo.name: kept.add(j)
  kept.add(%*{"id": combo.id, "name": combo.name, "kind": combo.kind,
    "models": combo.models, "createdAt": combo.createdAt,
    "updatedAt": $now().utc})
  db.data["combos"] = kept; db.persist()

proc deleteCombo*(db: Database, id: string) =
  var kept = newJArray()
  for j in db.data["combos"]:
    if j.getOrDefault("id").getStr != id: kept.add(j)
  db.data["combos"] = kept; db.persist()

proc addUsage(db: Database, usage: UsageRecord) =
  ## So mexe na memoria; quem chama decide quando gravar (persist).
  db.data["usageHistory"].add(%*{"timestamp": usage.timestamp,
    "provider": usage.provider, "model": usage.model,
    "connectionId": usage.connectionId, "endpoint": usage.endpoint,
    "promptTokens": usage.promptTokens,
    "completionTokens": usage.completionTokens, "cost": usage.cost,
    "status": usage.status})
  let hist = db.data["usageHistory"]
  if hist.len > 5000:
    var trimmed = newJArray()
    for i in (hist.len - 5000) ..< hist.len: trimmed.add(hist[i])
    db.data["usageHistory"] = trimmed

proc recordUsage*(db: Database, usage: UsageRecord) =
  db.addUsage(usage)
  db.persist()

proc getUsageSummary*(db: Database): JsonNode =
  var totalPrompt, totalCompletion = 0
  var totalCost = 0.0
  var byProvider = %*{}
  for j in db.data["usageHistory"]:
    totalPrompt += j.getOrDefault("promptTokens").getInt
    totalCompletion += j.getOrDefault("completionTokens").getInt
    totalCost += j.getOrDefault("cost").getFloat
    let p = j.getOrDefault("provider").getStr("?")
    byProvider[p] = %(byProvider.getOrDefault(p).getInt(0) + 1)
  %*{"totalRequests": db.data["usageHistory"].len,
     "totalPromptTokens": totalPrompt,
     "totalCompletionTokens": totalCompletion,
     "totalTokens": totalPrompt + totalCompletion,
     "totalCost": totalCost, "byProvider": byProvider}

proc loadCooldowns*(db: Database): JsonNode = db.data.getOrDefault("cooldowns")
proc saveCooldowns*(db: Database, cooldowns: JsonNode) =
  db.data["cooldowns"] = cooldowns; db.persist()

proc saveCooldownsAndUsage*(db: Database, cooldowns: JsonNode,
                            usage: UsageRecord) =
  ## Caminho de sucesso do pedido: cooldown + uso numa gravacao so do
  ## banco inteiro, em vez de duas (auditoria de preguica 08).
  db.data["cooldowns"] = cooldowns
  db.addUsage(usage)
  db.persist()
