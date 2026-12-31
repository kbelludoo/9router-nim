# P0 tests: error classification, 3-scope cooldown, chain engine and
# full gateway integration against FAKE local providers (no real keys,
# no real quota). Fake upstreams are Nim stdlib HTTP servers on loopback.

import std/[unittest, asyncdispatch, asynchttpserver, httpclient, json,
            os, strutils, tables]
import ../src/routing/resilience
import ../src/routing/fallback
import ../src/config/providers
import ../src/db/storage
import ../src/gateway/server

suite "Classificacao de erro":
  test "classes principais":
    check classifyError(200, "{}") == ecNone
    check classifyError(200, "  ") == ecEmptyOk
    check classifyError(429) == ecRateLimit
    check classifyError(401) == ecAuth
    check classifyError(403) == ecAuth
    check classifyError(402) == ecNoCredit
    check classifyError(404) == ecModelGone
    check classifyError(410) == ecModelGone
    check classifyError(400, "invalid request") == ecBadRequest
    check classifyError(400, "insufficient credit") == ecNoCredit
    check classifyError(503) == ecServer
    check classifyError(504) == ecTimeout
    check classifyException("timeout after 1000ms") == ecTimeout
    check shouldFallback(ecRateLimit)
    check not shouldFallback(ecBadRequest)

  test "Retry-After com teto e backoff com teto":
    check parseRetryAfter("30") == 30
    check parseRetryAfter("9999") == 60
    check parseRetryAfter("") == 0
    check parseRetryAfter("lixo") == 0
    check backoffMs(0, 500, 8000, jitterSeed = 42) <= 1000
    check backoffMs(10, 500, 8000, jitterSeed = 42) <= 8000

suite "Cooldown 3 escopos":
  test "429 esfria provedor e chave, nao o modelo":
    let store = newCooldownStore()
    let now = 1_000_000'i64
    store.recordFailure("kilo", "env:kilo", "kilo-auto/free",
                        ecRateLimit, retryAfter = 0, now = now)
    check store.isCooling(csProvider, "kilo", now)
    check store.isCooling(csKey, "env:kilo", now)
    check not store.isCooling(csModel, "kilo/kilo-auto/free", now)
    check not store.isAvailable("kilo", "env:kilo", "kilo-auto/free", now)
    # expira sozinho
    check store.isAvailable("kilo", "env:kilo", "kilo-auto/free", now + 301)

  test "401 esfria so a chave; 404 esfria so o modelo":
    let store = newCooldownStore()
    let now = 2_000_000'i64
    store.recordFailure("groq", "env:groq", "m1", ecAuth, now = now)
    check store.isCooling(csKey, "env:groq", now)
    check not store.isCooling(csProvider, "groq", now)
    store.recordFailure("nvidia", "env:nvidia", "gone-model",
                        ecModelGone, now = now)
    check store.isCooling(csModel, "nvidia/gone-model", now)
    check store.isAvailable("nvidia", "env:nvidia", "other-model", now)

  test "breaker: 3 falhas 5xx seguidas = descanso longo do provedor":
    let store = newCooldownStore()
    let now = 3_000_000'i64
    for i in 1 .. 3:
      store.recordFailure("x", "k", "m", ecServer, now = now)
    check store.remaining(csProvider, "x", now) >= 299
    store.recordSuccess("x")
    check store.failures["x"] == 0

suite "Motor de cadeia (transporte falso)":
  test "429 pula pro proximo e registra decisao":
    let store = newCooldownStore()
    let transport: Transport = proc(t: Target): Future[AttemptResult] {.closure.} =
      var fut = newFuture[AttemptResult]("fake")
      if t.providerId == "a":
        fut.complete(AttemptResult(status: 429, body: "slow down"))
      else:
        fut.complete(AttemptResult(status: 200, body: "{\"ok\":true}"))
      fut
    let targets = @[Target(providerId: "a", modelId: "m", keyId: "ka"),
                    Target(providerId: "b", modelId: "m", keyId: "kb")]
    let res = waitFor runChain(targets, transport, store)
    check res.ok
    check res.target.providerId == "b"
    check res.decisions.len == 2
    check res.decisions[0].outcome == "ecRateLimit"
    # segunda chamada: "a" em cooldown, nem tenta
    let res2 = waitFor runChain(targets, transport, store)
    check res2.ok and res2.decisions[0].outcome == "skip-cooldown"

  test "400 nao faz fallback; teto de cadeia respeitado":
    let store = newCooldownStore()
    var calls = 0
    let badReq: Transport = proc(t: Target): Future[AttemptResult] {.closure.} =
      inc calls
      var fut = newFuture[AttemptResult]("fake")
      fut.complete(AttemptResult(status: 400, body: "invalid"))
      fut
    let targets = @[Target(providerId: "a", modelId: "m", keyId: "ka"),
                    Target(providerId: "b", modelId: "m", keyId: "kb")]
    let res = waitFor runChain(targets, badReq, store)
    check not res.ok and res.status == 400 and calls == 1

    let alwaysDown: Transport = proc(t: Target): Future[AttemptResult] {.closure.} =
      inc calls
      var fut = newFuture[AttemptResult]("fake")
      fut.complete(AttemptResult(status: 503, body: "down"))
      fut
    calls = 0
    var many: seq[Target] = @[]
    for i in 1 .. 8:
      many.add(Target(providerId: "p" & $i, modelId: "m", keyId: "k" & $i))
    let res2 = waitFor runChain(many, alwaysDown, newCooldownStore(),
                                maxAttempts = 5)
    check not res2.ok and calls == 5

suite "Registry e combos padrao":
  test "provedores gratis dez/2026 presentes":
    for id in ["kilo", "nvidia", "openrouter", "gemini", "cloudflare",
               "groq", "sambanova", "custom", "ollama"]:
      check PROVIDERS.hasKey(id)
    check PROVIDERS["nvidia"].fallbackModel.len > 0
    check PROVIDERS["cloudflare"].trainsOnData == false
    var names: seq[string] = @[]
    for (name, models) in DEFAULT_COMBOS:
      names.add(name)
      check models.len >= 4
    check "free" in names and "privado" in names
    # privado nao pode conter provedor que treina nos dados
    for (name, models) in DEFAULT_COMBOS:
      if name == "privado":
        for m in models:
          let pid = m.split('/')[0]
          check PROVIDERS[pid].trainsOnData == false

# --- Integracao: gateway real + provedores falsos locais --------------
var fakeHits = initTable[string, int]()

proc fakeUpstream(port: int, name: string, status: HttpCode,
                  body: string) {.async.} =
  let srv = newAsyncHttpServer()
  let handler = proc(req: Request) {.async.} =
    {.cast(gcsafe).}:
      fakeHits[name] = fakeHits.getOrDefault(name, 0) + 1
    var headers = newHttpHeaders({"Content-Type": "application/json"})
    if status == Http429: headers["Retry-After"] = "30"
    await req.respond(status, body, headers)
  asyncCheck srv.serve(Port(port), handler, "127.0.0.1")

suite "Gateway com provedores falsos (integracao)":
  test "free: kilo 429 -> nvidia responde; headers e health ok":
    putEnv("NINEROUTER_KILO_BASE_URL", "http://127.0.0.1:24101/v1/chat/completions")
    putEnv("NINEROUTER_NVIDIA_BASE_URL", "http://127.0.0.1:24102/v1/chat/completions")
    putEnv("KILO_API_KEY", "fake-kilo-key")
    putEnv("NVIDIA_API_KEY", "fake-nvidia-key")
    putEnv("NINEROUTER_BACKOFF_BASE_MS", "1")
    waitFor fakeUpstream(24101, "kilo", Http429, "{\"error\":\"rate\"}")
    waitFor fakeUpstream(24102, "nvidia", Http200,
      "{\"id\":\"x\",\"choices\":[{\"message\":{\"role\":\"assistant\",\"content\":\"ola\"}}]}")
    let dbFile = getTempDir() / "9router_test_fallback.json"
    if fileExists(dbFile): removeFile(dbFile)
    let db = openDatabase(dbFile)
    let gw = newGatewayServer(db, 24128, "127.0.0.1")
    asyncCheck gw.serveAsync()
    waitFor sleepAsync(200)
    let client = newAsyncHttpClient()
    let health = waitFor client.getContent("http://127.0.0.1:24128/api/health")
    check parseJson(health)["status"].getStr == "ok"
    let combos = waitFor client.getContent("http://127.0.0.1:24128/api/combos")
    check combos.contains("\"free\"") and combos.contains("\"privado\"")
    let models = waitFor client.getContent("http://127.0.0.1:24128/v1/models")
    check models.contains("kilo/kilo-auto/free")
    let resp = waitFor client.request(
      "http://127.0.0.1:24128/v1/chat/completions", httpMethod = HttpPost,
      body = $(%*{"model": "free", "messages": [
        {"role": "user", "content": "oi"}]}),
      headers = newHttpHeaders({"Content-Type": "application/json"}))
    check resp.code == Http200
    check resp.headers.getOrDefault("x-9router-provider") == "nvidia"
    let respBody = waitFor resp.body
    check respBody.contains("ola")
    check fakeHits.getOrDefault("kilo", 0) >= 1
    check fakeHits.getOrDefault("nvidia", 0) >= 1
    # chave falsa nunca aparece em resposta/log de providers
    let provs = waitFor client.getContent("http://127.0.0.1:24128/api/providers")
    check not provs.contains("fake-nvidia-key")
    check provs.contains("\"kilo\"")
    client.close()
    db.close()
    if fileExists(dbFile): removeFile(dbFile)

suite "Deadline da cadeia":
  test "deadline total corta tentativas seguintes":
    var calls = 0
    let slow: Transport = proc(t: Target): Future[AttemptResult] {.closure.} =
      inc calls
      proc go(): Future[AttemptResult] {.async.} =
        await sleepAsync(60)
        AttemptResult(status: 503, body: "down")
      go()
    let targets = @[Target(providerId: "a", modelId: "m", keyId: "ka"),
                    Target(providerId: "b", modelId: "m", keyId: "kb"),
                    Target(providerId: "c", modelId: "m", keyId: "kc")]
    let res = waitFor runChain(targets, slow, newCooldownStore(),
                               maxAttempts = 5, deadlineMs = 50)
    check not res.ok
    check calls == 1
    check res.decisions[1].outcome == "skip-deadline"
