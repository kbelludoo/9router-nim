# Resilience engine (P0): error classification + 3-scope cooldown.
# Concepts reimplemented from OmniRoute (breaker/cooldown/lockout),
# LiteLLM (fallback groups, cooldown) and Bifrost (error classes).
# No code copied. Pure logic, injectable clock — fully unit-testable.

import std/[tables, strutils, json, times, random]

type
  ErrorClass* = enum
    ecNone,          # success
    ecRateLimit,     # 429 — rotate now, cooldown key+provider
    ecAuth,          # 401/403 — key is bad, long key cooldown
    ecNoCredit,      # 402 / quota exhausted — long key cooldown
    ecModelGone,     # 404/410 — model lockout only
    ecBadRequest,    # 400 invalid — do not retry same, no cooldown
    ecServer,        # 5xx — short provider cooldown
    ecTimeout,       # network/timeout — short provider cooldown
    ecEmptyOk        # HTTP 200 with empty body — treat as failure

  CooldownScope* = enum csProvider, csKey, csModel

  CooldownStore* = ref object
    until*: Table[string, int64]   # "scope|id" -> unix expiry
    failures*: Table[string, int]  # consecutive failures per provider

proc classifyError*(status: int, body: string = ""): ErrorClass =
  let b = body.toLowerAscii
  case status
  of 200:
    if body.strip.len == 0: ecEmptyOk else: ecNone
  of 429: ecRateLimit
  of 401, 403: ecAuth
  of 402: ecNoCredit
  of 404, 410: ecModelGone
  of 408, 504: ecTimeout
  of 400:
    if b.contains("credit") or b.contains("quota") or
       b.contains("insufficient"): ecNoCredit
    elif b.contains("model") and (b.contains("not found") or
         b.contains("does not exist")): ecModelGone
    else: ecBadRequest
  of 500, 502, 503: ecServer
  else:
    if status >= 500: ecServer
    elif status >= 400: ecBadRequest
    else: ecNone

proc classifyException*(msg: string): ErrorClass =
  let m = msg.toLowerAscii
  if m.contains("timeout") or m.contains("timed out"): ecTimeout
  else: ecServer

proc shouldFallback*(ec: ErrorClass): bool =
  ec notin {ecNone, ecBadRequest}

proc parseRetryAfter*(headerValue: string, capSeconds: int = 60): int =
  ## Seconds form only; capped. Returns 0 when absent/invalid.
  try:
    let v = parseInt(headerValue.strip)
    if v > 0: return min(v, capSeconds)
  except: discard
  0

proc backoffMs*(attempt: int, baseMs: int = 500, capMs: int = 8000,
                jitterSeed: int = -1): int =
  ## Exponential backoff with jitter, capped (NVIDIA client logic).
  let exp = baseMs * (1 shl min(attempt, 6))
  var jitter: int
  if jitterSeed >= 0:
    var rng = initRand(jitterSeed + attempt * 7919)
    jitter = rng.rand(0 .. baseMs)
  else:
    jitter = rand(0 .. baseMs)
  min(exp + jitter, capMs)

# Cooldown durations (seconds) per class and scope.
proc cooldownSeconds*(ec: ErrorClass, scope: CooldownScope,
                      retryAfter: int = 0): int =
  case ec
  of ecRateLimit:
    case scope
    of csProvider: max(60, retryAfter)
    of csKey: max(300, retryAfter)
    of csModel: 0
  of ecAuth, ecNoCredit:
    case scope
    of csKey: 3600
    of csProvider: 0
    of csModel: 0
  of ecModelGone:
    case scope
    of csModel: 1800
    else: 0
  of ecServer, ecTimeout, ecEmptyOk:
    case scope
    of csProvider: 30
    of csModel: 60
    of csKey: 0
  else: 0

proc newCooldownStore*(): CooldownStore =
  CooldownStore(until: initTable[string, int64](),
                failures: initTable[string, int]())

proc scopeKey(scope: CooldownScope, id: string): string =
  $scope & "|" & id

proc nowUnix(): int64 = getTime().toUnix

proc mark*(store: CooldownStore, scope: CooldownScope, id: string,
           seconds: int, now: int64 = -1) =
  if seconds <= 0 or id.len == 0: return
  let t = if now >= 0: now else: nowUnix()
  let k = scopeKey(scope, id)
  let expiry = t + seconds.int64
  if expiry > store.until.getOrDefault(k, 0):
    store.until[k] = expiry

proc isCooling*(store: CooldownStore, scope: CooldownScope, id: string,
                now: int64 = -1): bool =
  if id.len == 0: return false
  let t = if now >= 0: now else: nowUnix()
  let k = scopeKey(scope, id)
  if store.until.hasKey(k):
    if t < store.until[k]: return true
    store.until.del(k)
  false

proc remaining*(store: CooldownStore, scope: CooldownScope, id: string,
                now: int64 = -1): int64 =
  let t = if now >= 0: now else: nowUnix()
  max(0'i64, store.until.getOrDefault(scopeKey(scope, id), 0) - t)

proc recordFailure*(store: CooldownStore, providerId, keyId, modelId: string,
                    ec: ErrorClass, retryAfter: int = 0, now: int64 = -1) =
  ## Apply cooldowns in all 3 scopes according to the error class.
  store.mark(csProvider, providerId, cooldownSeconds(ec, csProvider, retryAfter), now)
  store.mark(csKey, keyId, cooldownSeconds(ec, csKey, retryAfter), now)
  store.mark(csModel, providerId & "/" & modelId,
             cooldownSeconds(ec, csModel, retryAfter), now)
  if ec in {ecServer, ecTimeout}:
    store.failures[providerId] = store.failures.getOrDefault(providerId, 0) + 1
    # Circuit breaker: 3 consecutive server failures -> longer provider rest.
    if store.failures[providerId] >= 3:
      store.mark(csProvider, providerId, 300, now)

proc recordSuccess*(store: CooldownStore, providerId: string) =
  store.failures[providerId] = 0

proc isAvailable*(store: CooldownStore, providerId, keyId, modelId: string,
                  now: int64 = -1): bool =
  not store.isCooling(csProvider, providerId, now) and
  not store.isCooling(csKey, keyId, now) and
  not store.isCooling(csModel, providerId & "/" & modelId, now)

proc activeCount*(store: CooldownStore, now: int64 = -1): int =
  let t = if now >= 0: now else: nowUnix()
  for _, expiry in store.until:
    if t < expiry: inc result

proc toJson*(store: CooldownStore): JsonNode =
  result = %*{}
  for k, v in store.until: result[k] = %v

proc loadJson*(store: CooldownStore, j: JsonNode) =
  if j == nil or j.kind != JObject: return
  let t = nowUnix()
  for k, v in j:
    let expiry = v.getBiggestInt(0)
    if expiry > t: store.until[k] = expiry
