# Fallback chain engine (P0): ordered targets, chain cap, deadline,
# cooldown-aware skipping, decision log. Transport is injected so tests
# run against fake local providers — no real quota, no real keys.

import std/[asyncdispatch, times, strutils]
import ./resilience

type
  Target* = object
    providerId*: string
    modelId*: string
    keyId*: string        # connection id or "env:<provider>" (never the key)

  AttemptResult* = object
    status*: int          # HTTP status, 0 = transport exception
    body*: string
    retryAfter*: int      # seconds, already capped
    errorMsg*: string

  Transport* = proc(t: Target): Future[AttemptResult] {.closure.}

  Decision* = object
    providerId*: string
    modelId*: string
    outcome*: string      # "ok", "skip-cooldown", error class name, ...
    status*: int

  ChainResult* = object
    ok*: bool
    target*: Target
    status*: int
    body*: string
    decisions*: seq[Decision]
    lastError*: string

proc runChain*(targets: seq[Target], transport: Transport,
               store: CooldownStore, maxAttempts: int = 5,
               deadlineMs: int = 120_000): Future[ChainResult] {.async.} =
  ## Try targets in order. Skips cooling targets, stops at the chain cap
  ## or the total deadline, never falls back on a bad request (400) —
  ## the same invalid request would fail everywhere.
  let started = epochTime()
  var attempts = 0
  result.lastError = "no provider available"
  for t in targets:
    if attempts >= maxAttempts:
      result.decisions.add(Decision(providerId: t.providerId,
        modelId: t.modelId, outcome: "skip-chain-cap", status: 0))
      continue
    if (epochTime() - started) * 1000 > deadlineMs.float:
      result.decisions.add(Decision(providerId: t.providerId,
        modelId: t.modelId, outcome: "skip-deadline", status: 0))
      continue
    if not store.isAvailable(t.providerId, t.keyId, t.modelId):
      result.decisions.add(Decision(providerId: t.providerId,
        modelId: t.modelId, outcome: "skip-cooldown", status: 0))
      result.lastError = "cooldown: " & t.providerId & "/" & t.modelId
      continue
    inc attempts
    var r: AttemptResult
    try:
      r = await transport(t)
    except Exception as e:
      r = AttemptResult(status: 0, errorMsg: e.msg)
    if r.status == 200 and r.body.strip.len > 0:
      store.recordSuccess(t.providerId)
      result.decisions.add(Decision(providerId: t.providerId,
        modelId: t.modelId, outcome: "ok", status: 200))
      result.ok = true
      result.target = t
      result.status = 200
      result.body = r.body
      return
    let ec = if r.status == 0: classifyException(r.errorMsg)
             else: classifyError(r.status, r.body)
    result.decisions.add(Decision(providerId: t.providerId,
      modelId: t.modelId, outcome: $ec, status: r.status))
    result.lastError = t.providerId & "/" & t.modelId & ": " &
      (if r.status > 0: "HTTP " & $r.status else: r.errorMsg)
    if ec == ecBadRequest:
      result.status = 400
      result.body = r.body
      return
    store.recordFailure(t.providerId, t.keyId, t.modelId, ec, r.retryAfter)
  result.status = 502
