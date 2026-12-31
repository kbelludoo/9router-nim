# Test SQLite DB Storage Parity

import std/[unittest, json, os]
import ../src/db/storage

suite "SQLite Database Layer":
  setup:
    let tempDb = "test_9router.sqlite"
    if fileExists(tempDb): removeFile(tempDb)
    let db = openDatabase(tempDb)

  teardown:
    db.close()
    if fileExists(tempDb): removeFile(tempDb)

  test "Settings defaults and updates":
    let s = db.getSettingsJson()
    check s.hasKey("rtkEnabled")
    check s["rtkEnabled"].getBool == true

    var newSettings = s
    newSettings["requireApiKey"] = %true
    db.updateSettingsJson(newSettings)

    let updated = db.getSettingsJson()
    check updated["requireApiKey"].getBool == true

  test "Provider Connections CRUD":
    let conn = ProviderConnection(
      id: "pc_1",
      provider: "openai",
      authType: "apikey",
      name: "My OpenAI Key",
      email: "user@example.com",
      priority: 1,
      isActive: true,
      data: $(%*{"apiKey": "sk-123456"}),
      createdAt: "2026-01-01T00:00:00Z",
      updatedAt: "2026-01-01T00:00:00Z"
    )
    db.saveConnection(conn)

    let list = db.listConnections("openai")
    check list.len == 1
    check list[0].id == "pc_1"
    check list[0].name == "My OpenAI Key"

    let (found, active) = db.getActiveConnection("openai")
    check found == true
    check active.id == "pc_1"

    db.deleteConnection("pc_1")
    check db.listConnections("openai").len == 0

  test "API Keys management and validation":
    let keyRecord = ApiKeyRecord(
      id: "key_1",
      key: "9r_secret_token",
      name: "Claude Code CLI",
      machineId: "mac-1",
      isActive: true,
      createdAt: "2026-01-01T00:00:00Z"
    )
    db.createApiKey(keyRecord)

    check db.isValidApiKey("9r_secret_token") == true
    check db.isValidApiKey("invalid_key") == false
    check db.listApiKeys().len == 1

    db.deleteApiKey("key_1")
    check db.isValidApiKey("9r_secret_token") == false

  test "Combos management":
    let combo = ComboRecord(
      id: "combo_1",
      name: "smart-fallback",
      kind: "fallback",
      models: @["anthropic/claude-3-5-sonnet", "openai/gpt-4o", "gemini/gemini-2.5-pro"],
      createdAt: "2026-01-01T00:00:00Z",
      updatedAt: "2026-01-01T00:00:00Z"
    )
    db.saveCombo(combo)

    let (found, c) = db.getCombo("smart-fallback")
    check found == true
    check c.models.len == 3
    check c.models[0] == "anthropic/claude-3-5-sonnet"

    db.deleteCombo("combo_1")
    let (found2, _) = db.getCombo("smart-fallback")
    check found2 == false

  test "Usage recording and summary":
    db.recordUsage(UsageRecord(
      timestamp: "2026-01-01T00:00:00Z",
      provider: "openai",
      model: "gpt-4o",
      connectionId: "pc_1",
      apiKey: "9r_secret_token",
      endpoint: "/v1/chat/completions",
      promptTokens: 100,
      completionTokens: 50,
      cost: 0.005,
      status: "success"
    ))

    let summary = db.getUsageSummary()
    check summary["totalRequests"].getInt == 1
    check summary["totalPromptTokens"].getInt == 100
    check summary["totalCompletionTokens"].getInt == 50
    check summary["totalTokens"].getInt == 150

  test "Cooldown + uso numa gravacao so":
    db.saveCooldownsAndUsage(%*{"provider:kilo": {"until": 1893456000}},
      UsageRecord(timestamp: "2026-01-01T00:00:00Z", provider: "nvidia",
        model: "modelo-x", connectionId: "env:nvidia", apiKey: "",
        endpoint: "/v1/chat/completions", promptTokens: 0,
        completionTokens: 0, cost: 0.0, status: "success"))
    # Relendo do disco: os dois tem que estar la.
    let reopened = openDatabase(tempDb)
    check reopened.loadCooldowns()["provider:kilo"]["until"].getInt ==
      1893456000
    check reopened.getUsageSummary()["totalRequests"].getInt == 1
    check reopened.getUsageSummary()["byProvider"]["nvidia"].getInt == 1
