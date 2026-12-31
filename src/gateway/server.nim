# 9Router Nim HTTP Gateway — stdlib only (P0).
# asynchttpserver bound to loopback by default + async httpclient
# upstream. Fallback/cooldown via routing/fallback + routing/resilience.
# NVIDIA keeps the resilient-client behavior: retry 429/5xx with
# backoff+jitter, then internal fallback model, then chain fallback.

import std/[asynchttpserver, asyncdispatch, httpclient, json, strutils,
            times, tables, os, uri]
import ../config/constants
import ../config/providers
import ../db/storage
import ../routing/resilience
import ../routing/fallback
import ../routing/model_resolver
import ../routing/account_manager
import ../rtk/compressor
import ../translator/request
import ../translator/response
import ../translator/types
import ../ui/assets

const VERSION* = "0.6.0-nim"

type
  GatewayServer* = ref object
    db*: Database
    accountMgr*: AccountManager
    cooldowns*: CooldownStore
    port*: int
    host*: string
    http*: AsyncHttpServer

proc newGatewayServer*(db: Database, port: int = DEFAULT_PORT,
                       host: string = DEFAULT_HOST): GatewayServer =
  result = GatewayServer(db: db, accountMgr: newAccountManager(),
                         cooldowns: newCooldownStore(), port: port,
                         host: host, http: newAsyncHttpServer())
  result.cooldowns.loadJson(db.loadCooldowns())
  # Seed default combos (free/privado) when absent.
  for (name, models) in DEFAULT_COMBOS:
    let (has, _) = db.getCombo(name)
    if not has:
      db.saveCombo(ComboRecord(id: "combo_" & name, name: name,
        kind: "fallback", models: models, createdAt: $now().utc,
        updatedAt: $now().utc))

proc corsHeaders(req: Request): HttpHeaders =
  result = newHttpHeaders()
  let origin = $req.headers.getOrDefault("origin")
  # Local tool: only reflect loopback origins, never "*".
  if origin.startsWith("http://127.0.0.1") or
     origin.startsWith("http://localhost"):
    result["Access-Control-Allow-Origin"] = origin
  result["Access-Control-Allow-Methods"] = "GET, POST, PUT, DELETE, OPTIONS"
  result["Access-Control-Allow-Headers"] = "Content-Type, Authorization, x-api-key"

proc respondJson(req: Request, code: HttpCode, data: JsonNode,
                 extra: HttpHeaders = nil) {.async.} =
  var headers = req.corsHeaders
  headers["Content-Type"] = "application/json"
  if extra != nil:
    for k, v in extra: headers[k] = v
  await req.respond(code, $data, headers)

proc localKeyOk(gw: GatewayServer, req: Request): bool =
  ## Optional local key: NINEROUTER_LOCAL_KEY env or requireApiKey setting.
  let envKey = getEnv("NINEROUTER_LOCAL_KEY")
  let settings = gw.db.getSettingsJson()
  if envKey.len == 0 and not settings.getOrDefault("requireApiKey").getBool(false):
    return true
  var given = $req.headers.getOrDefault("x-api-key")
  if given.len == 0:
    let auth = $req.headers.getOrDefault("authorization")
    if auth.startsWith("Bearer "): given = auth[7..^1].strip
  if given.len == 0: return false
  (envKey.len > 0 and given == envKey) or gw.db.isValidApiKey(given)

proc tokenFor(gw: GatewayServer, p: ProviderDef): (string, string) =
  ## (token, keyId) — env first, then saved connection. Never logged.
  let envTok = p.envApiKey
  if envTok.len > 0: return (envTok, "env:" & p.id)
  let (hasAcc, acc) = gw.accountMgr.getAvailableAccount(gw.db, p.id)
  if hasAcc: return (extractToken(acc), acc.id)
  ("", "none:" & p.id)

proc upstreamOnce(gw: GatewayServer, p: ProviderDef, modelId: string,
                  sourceFmt: string, bodyJson: JsonNode,
                  isStream: bool): Future[AttemptResult] {.async.} =
  let (token, _) = gw.tokenFor(p)
  let url = p.resolvedBaseUrl
  if url.len == 0 or url.contains("{account}"):
    return AttemptResult(status: 0,
      errorMsg: "provider " & p.id & " not configured (base URL/account)")
  let translated = translateRequest(sourceFmt, p.format, modelId, bodyJson, isStream)
  var headers = newHttpHeaders({"Content-Type": "application/json"})
  if token.len > 0:
    if p.authHeader.toLowerAscii == "authorization":
      headers["Authorization"] = "Bearer " & token
    else:
      headers[p.authHeader] = token
  if isStream: headers["Accept"] = "text/event-stream"
  let timeoutMs = parseInt(getEnv("NINEROUTER_UPSTREAM_TIMEOUT_MS", "60000"))
  let client = newAsyncHttpClient()
  try:
    let fut = client.request(url, httpMethod = HttpPost,
                             body = $translated, headers = headers)
    if not await withTimeout(fut, timeoutMs):
      return AttemptResult(status: 0, errorMsg: "timeout after " & $timeoutMs & "ms")
    let resp = fut.read
    let respBody = await resp.body
    let retryAfter = parseRetryAfter($resp.headers.getOrDefault("retry-after"))
    return AttemptResult(status: resp.code.int, body: respBody,
                         retryAfter: retryAfter)
  except Exception as e:
    return AttemptResult(status: 0, errorMsg: e.msg)
  finally:
    client.close()

proc nvidiaResilient(gw: GatewayServer, p: ProviderDef, modelId: string,
                     sourceFmt: string, bodyJson: JsonNode,
                     isStream: bool): Future[AttemptResult] {.async.} =
  ## User's NVIDIA client logic inside the router: retry 429/5xx with
  ## exponential backoff + jitter, then internal fallback model.
  let baseMs = parseInt(getEnv("NINEROUTER_BACKOFF_BASE_MS", "500"))
  var last: AttemptResult
  for attempt in 0 .. 2:
    if attempt > 0:
      await sleepAsync(backoffMs(attempt - 1, baseMs))
    last = await gw.upstreamOnce(p, modelId, sourceFmt, bodyJson, isStream)
    let ec = if last.status == 0: classifyException(last.errorMsg)
             else: classifyError(last.status, last.body)
    if ec notin {ecRateLimit, ecServer, ecTimeout}:
      return last
  if p.fallbackModel.len > 0 and p.fallbackModel != modelId:
    let fb = await gw.upstreamOnce(p, p.fallbackModel, sourceFmt,
                                   bodyJson, isStream)
    if fb.status == 200: return fb
  last

proc handleChat(gw: GatewayServer, req: Request,
                sourceFmt: string) {.async.} =
  var bodyJson: JsonNode
  try: bodyJson = parseJson(req.body)
  except:
    await req.respondJson(Http400, %*{"error": {"message": "Invalid JSON body"}})
    return
  if not gw.localKeyOk(req):
    await req.respondJson(Http401,
      %*{"error": {"message": "Missing or invalid local API key"}})
    return
  let reqModel = bodyJson.getOrDefault("model").getStr
  if reqModel.len == 0:
    await req.respondJson(Http400,
      %*{"error": {"message": "Missing model parameter"}})
    return
  let settings = gw.db.getSettingsJson()
  let rtkOn = settings.getOrDefault("rtkEnabled").getBool(true) and
    $req.headers.getOrDefault(TOKEN_SAVER_HEADER).toLowerAscii != "off"
  let (wasCompressed, rtkStats) = compressMessages(bodyJson, rtkOn)
  if wasCompressed:
    let logLine = formatRtkLog(rtkStats)
    if logLine.len > 0: echo logLine
  let isStream = bodyJson.getOrDefault("stream").getBool(false)

  # Build ordered targets (combo expansion, one level of nesting).
  var modelNames: seq[string] = @[]
  let resolved = gw.db.resolveModel(reqModel)
  if resolved.isCombo:
    for m in resolved.comboModels:
      let inner = gw.db.resolveModel(m)
      if inner.isCombo: modelNames.add(inner.comboModels)
      else: modelNames.add(m)
  else:
    modelNames = @[reqModel]
  var targets: seq[Target] = @[]
  var defs = initTable[string, ProviderDef]()
  for name in modelNames:
    let r = gw.db.resolveModel(name)
    if r.providerId.len == 0: continue
    defs[r.providerId] = r.provider
    let (_, keyId) = gw.tokenFor(r.provider)
    targets.add(Target(providerId: r.providerId, modelId: r.modelId,
                       keyId: keyId))

  let maxAttempts = settings.getOrDefault("maxChainAttempts").getInt(5)
  let deadlineMs = settings.getOrDefault("deadlineMs").getInt(120000)
  let transport: Transport = proc(t: Target): Future[AttemptResult] {.closure.} =
    let p = defs[t.providerId]
    if t.providerId == "nvidia":
      gw.nvidiaResilient(p, t.modelId, sourceFmt, bodyJson, isStream)
    else:
      gw.upstreamOnce(p, t.modelId, sourceFmt, bodyJson, isStream)

  let chain = await runChain(targets, transport, gw.cooldowns,
                             maxAttempts, deadlineMs)
  # Uma gravacao so do banco por pedido: no sucesso, cooldown + uso
  # juntos; no fracasso, so o cooldown (como antes).
  if chain.ok:
    gw.db.saveCooldownsAndUsage(gw.cooldowns.toJson(),
      UsageRecord(timestamp: $now().utc,
        provider: chain.target.providerId, model: chain.target.modelId,
        connectionId: chain.target.keyId, apiKey: "",
        endpoint: req.url.path, promptTokens: 0, completionTokens: 0,
        cost: 0.0, status: "success"))
  else:
    gw.db.saveCooldowns(gw.cooldowns.toJson())
  var attemptsJson = newJArray()
  for d in chain.decisions:
    attemptsJson.add(%*{"provider": d.providerId, "model": d.modelId,
                        "outcome": d.outcome, "status": d.status})
  echo "[9router] model=", reqModel, " ok=", chain.ok,
       " provider=", chain.target.providerId,
       " attempts=", chain.decisions.len,
       (if chain.ok: "" else: " lastError=" & chain.lastError)

  if not chain.ok:
    let code = if chain.status == 400: Http400 else: Http502
    await req.respondJson(code, %*{"error": {
      "message": "All providers and fallbacks failed. Last error: " &
                 chain.lastError, "attempts": attemptsJson}})
    return

  var extra = newHttpHeaders()
  extra["X-9Router-Provider"] = chain.target.providerId
  extra["X-9Router-Model"] = chain.target.modelId
  extra["X-9Router-Attempts"] = $chain.decisions.len

  let targetFmt = defs[chain.target.providerId].format
  if isStream:
    var headers = req.corsHeaders
    headers["Content-Type"] = "text/event-stream"
    headers["Cache-Control"] = "no-cache"
    for k, v in extra: headers[k] = v
    var payload = chain.body
    if targetFmt == FORMAT_CLAUDE and sourceFmt == FORMAT_OPENAI:
      let state = newTranslationState(chain.target.modelId)
      var translatedSse = ""
      for line in chain.body.split('\n'):
        if line.startsWith("data: ") and not line.contains("[DONE]"):
          for c in claudeChunkToOpenAI(line[6..^1].strip, state):
            translatedSse &= c
      translatedSse &= "data: [DONE]\n\n"
      payload = translatedSse
    await req.respond(Http200, payload, headers)
  else:
    var headers = req.corsHeaders
    headers["Content-Type"] = "application/json"
    for k, v in extra: headers[k] = v
    await req.respond(Http200, chain.body, headers)

proc handleRequest(gw: GatewayServer, req: Request) {.async.} =
  let path = req.url.path
  if req.reqMethod == HttpOptions:
    await req.respond(Http200, "", req.corsHeaders); return
  if path == "/" or path == "/dashboard" or path.startsWith("/dashboard/"):
    var headers = req.corsHeaders
    headers["Content-Type"] = "text/html; charset=utf-8"
    await req.respond(Http200, DASHBOARD_HTML, headers); return
  if path == "/api/health":
    await req.respondJson(Http200, %*{"status": "ok", "version": VERSION,
      "engine": "nim-stdlib", "providers": PROVIDERS.len,
      "activeCooldowns": gw.cooldowns.activeCount()}); return
  if path == "/api/version":
    await req.respondJson(Http200, %*{"version": VERSION,
      "runtime": "Nim " & NimVersion}); return
  if path == "/api/usage":
    await req.respondJson(Http200, gw.db.getUsageSummary()); return
  if path == "/api/settings":
    if req.reqMethod == HttpGet:
      await req.respondJson(Http200, gw.db.getSettingsJson())
    elif req.reqMethod == HttpPost:
      try:
        gw.db.updateSettingsJson(parseJson(req.body))
        await req.respondJson(Http200, %*{"success": true})
      except:
        await req.respondJson(Http400, %*{"error": "Invalid settings JSON"})
    return
  if path == "/api/providers":
    if req.reqMethod == HttpGet:
      var arr = newJArray()
      for id, p in PROVIDERS:
        let (token, _) = gw.tokenFor(p)
        arr.add(%*{"id": id, "name": p.name, "category": p.category,
          "envKey": p.envKey, "configured": token.len > 0 or p.envKey.len == 0,
          "trainsOnData": p.trainsOnData, "freeNote": p.freeNote,
          "defaultModel": p.defaultModel,
          "coolingDown": gw.cooldowns.isCooling(csProvider, id)})
      await req.respondJson(Http200, arr)
    elif req.reqMethod == HttpPost:
      try:
        let j = parseJson(req.body)
        let conn = ProviderConnection(
          id: j.getOrDefault("id").getStr("pc_" & $getTime().toUnix),
          provider: j.getOrDefault("provider").getStr,
          authType: j.getOrDefault("authType").getStr("apikey"),
          name: j.getOrDefault("name").getStr,
          email: j.getOrDefault("email").getStr,
          priority: j.getOrDefault("priority").getInt(0),
          isActive: true, data: $j, createdAt: $now().utc,
          updatedAt: $now().utc)
        gw.db.saveConnection(conn)
        await req.respondJson(Http200, %*{"success": true, "id": conn.id})
      except:
        await req.respondJson(Http400, %*{"error": "Invalid connection payload"})
    return
  if path.startsWith("/api/providers/") and req.reqMethod == HttpDelete:
    gw.db.deleteConnection(path["/api/providers/".len .. ^1])
    await req.respondJson(Http200, %*{"success": true}); return
  if path == "/api/combos":
    if req.reqMethod == HttpGet:
      var arr = newJArray()
      for c in gw.db.listCombos():
        arr.add(%*{"id": c.id, "name": c.name, "kind": c.kind,
                   "models": c.models})
      await req.respondJson(Http200, arr)
    elif req.reqMethod == HttpPost:
      try:
        let j = parseJson(req.body)
        var modelsSeq: seq[string] = @[]
        for m in j.getOrDefault("models"): modelsSeq.add(m.getStr)
        let combo = ComboRecord(
          id: j.getOrDefault("id").getStr("combo_" & $getTime().toUnix),
          name: j.getOrDefault("name").getStr,
          kind: j.getOrDefault("kind").getStr("fallback"),
          models: modelsSeq, createdAt: $now().utc, updatedAt: $now().utc)
        gw.db.saveCombo(combo)
        await req.respondJson(Http200, %*{"success": true, "id": combo.id})
      except:
        await req.respondJson(Http400, %*{"error": "Invalid combo payload"})
    return
  if path == "/v1/models" or path == "/api/v1/models":
    var modelList = newJArray()
    for name in ["free", "privado"]:
      modelList.add(%*{"id": name, "object": "model",
                       "created": 1700000000, "owned_by": "9router-combo"})
    for pId, pDef in PROVIDERS:
      for m in pDef.models:
        modelList.add(%*{"id": pId & "/" & m.id, "object": "model",
                         "created": 1700000000, "owned_by": pId})
    await req.respondJson(Http200, %*{"object": "list", "data": modelList})
    return
  if path in ["/v1/chat/completions", "/api/v1/chat/completions"]:
    await gw.handleChat(req, FORMAT_OPENAI); return
  if path in ["/v1/messages", "/api/v1/messages"]:
    await gw.handleChat(req, FORMAT_CLAUDE); return
  if path in ["/v1/responses", "/api/v1/responses"]:
    await gw.handleChat(req, FORMAT_OPENAI_RESPONSES); return
  await req.respondJson(Http404,
    %*{"error": {"message": "Endpoint not found: " & path}})

proc serveAsync*(gw: GatewayServer): Future[void] =
  let handler = proc(req: Request) {.async, gcsafe.} =
    {.cast(gcsafe).}:
      await gw.handleRequest(req)
  gw.http.serve(Port(gw.port), handler, gw.host)

proc startServer*(gw: GatewayServer) =
  echo "9Router Nim ", VERSION, " em http://", gw.host, ":", gw.port
  echo "Dashboard: http://", gw.host, ":", gw.port, "/dashboard"
  echo "OpenCode: OPENAI_BASE_URL=http://127.0.0.1:", gw.port, "/v1"
  waitFor gw.serveAsync()
