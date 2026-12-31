# 9Router Nim Providers Registry — updated dez/2026 (P0).
# Free-tier facts from ~/workspace/9router-nim-atualizacao/RELATORIO.md.
# Keys come from env vars (envKey) or /api/providers connections.
# Base URL can be overridden per provider: NINEROUTER_<ID>_BASE_URL
# (used by tests with local fake providers; also covers custom endpoints).

import std/[tables, strutils, os]
import ./constants

type
  ModelDef* = object
    id*: string
    name*: string
    kind*: string
    upstreamModelId*: string
    targetFormat*: string

  ProviderDef* = object
    id*: string
    alias*: string
    name*: string
    baseUrl*: string          # full chat-completions URL (or template)
    format*: string
    category*: string         # "apikey", "oauth", "compatible", "free"
    authHeader*: string
    authScheme*: string
    defaultModel*: string
    models*: seq[ModelDef]
    forceStream*: bool
    envKey*: string           # env var holding the API key ("" = none)
    trainsOnData*: bool       # free tier may train on prompts
    freeNote*: string         # quota summary, dez/2026
    fallbackModel*: string    # internal fallback (NVIDIA resilient client)

var PROVIDERS* = initTable[string, ProviderDef]()
var ALIAS_TO_PROVIDER* = initTable[string, string]()

proc registerProvider*(p: ProviderDef) =
  PROVIDERS[p.id] = p
  ALIAS_TO_PROVIDER[p.id] = p.id
  if p.alias.len > 0: ALIAS_TO_PROVIDER[p.alias] = p.id

proc m(id: string, name: string = ""): ModelDef =
  ModelDef(id: id, name: if name.len > 0: name else: id, kind: "llm")

proc initProviders*() =
  # --- Free chain (dez/2026), in recommended order -------------------
  registerProvider(ProviderDef(
    id: "kilo", alias: "kilo", name: "Kilo Code Gateway",
    baseUrl: "https://ai-gateway.kilo.ai/api/v1/chat/completions",
    format: FORMAT_OPENAI, category: "free",
    authHeader: "Authorization", authScheme: "Bearer",
    defaultModel: "kilo-auto/free", envKey: "KILO_API_KEY",
    trainsOnData: true, freeNote: "200 req/hora por IP nos :free",
    models: @[m("kilo-auto/free", "Kilo Auto Free")]))

  registerProvider(ProviderDef(
    id: "nvidia", alias: "nvidia", name: "NVIDIA NIM",
    baseUrl: "https://integrate.api.nvidia.com/v1/chat/completions",
    format: FORMAT_OPENAI, category: "free",
    authHeader: "Authorization", authScheme: "Bearer",
    defaultModel: "openai/gpt-oss-20b", envKey: "NVIDIA_API_KEY",
    trainsOnData: true, freeNote: "ate 40 req/min, trial (treina nos dados)",
    fallbackModel: "meta/llama-3.2-11b-vision-instruct",
    models: @[
      m("openai/gpt-oss-20b", "GPT-OSS 20B (NVIDIA)"),
      m("meta/llama-3.2-11b-vision-instruct", "Llama 3.2 11B Vision"),
      m("nvidia/nemotron-3-nano-omni-30b-a3b-reasoning", "Nemotron 3 Nano Omni"),
      m("poolside/laguna-xs-2.1", "Laguna XS 2.1")]))

  registerProvider(ProviderDef(
    id: "openrouter", alias: "openrouter", name: "OpenRouter",
    baseUrl: "https://openrouter.ai/api/v1/chat/completions",
    format: FORMAT_OPENAI, category: "free",
    authHeader: "Authorization", authScheme: "Bearer",
    defaultModel: "openrouter/free", envKey: "OPENROUTER_API_KEY",
    trainsOnData: true, freeNote: ":free 20/min, 50/dia (1000/dia apos US$10)",
    models: @[m("openrouter/free", "OpenRouter Free (auto)")]))

  registerProvider(ProviderDef(
    id: "gemini", alias: "gemini", name: "Google Gemini (AI Studio)",
    # OpenAI-compatible endpoint (beta) — one format for the whole chain.
    baseUrl: "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions",
    format: FORMAT_OPENAI, category: "free",
    authHeader: "Authorization", authScheme: "Bearer",
    defaultModel: "gemini-2.5-flash-lite", envKey: "GEMINI_API_KEY",
    trainsOnData: true, freeNote: "Flash-Lite ~15/min, 500/dia no free",
    models: @[m("gemini-2.5-flash-lite"), m("gemini-2.5-flash")]))

  registerProvider(ProviderDef(
    id: "cloudflare", alias: "cloudflare", name: "Cloudflare Workers AI",
    # {account} replaced from CLOUDFLARE_ACCOUNT_ID at request time.
    baseUrl: "https://api.cloudflare.com/client/v4/accounts/{account}/ai/v1/chat/completions",
    format: FORMAT_OPENAI, category: "free",
    authHeader: "Authorization", authScheme: "Bearer",
    defaultModel: "@cf/openai/gpt-oss-120b", envKey: "CLOUDFLARE_API_TOKEN",
    trainsOnData: false, freeNote: "10.000 Neurons/dia, nao treina",
    models: @[m("@cf/openai/gpt-oss-120b"), m("@cf/openai/gpt-oss-20b")]))

  registerProvider(ProviderDef(
    id: "groq", alias: "groq", name: "Groq",
    baseUrl: "https://api.groq.com/openai/v1/chat/completions",
    format: FORMAT_OPENAI, category: "free",
    authHeader: "Authorization", authScheme: "Bearer",
    defaultModel: "openai/gpt-oss-120b", envKey: "GROQ_API_KEY",
    trainsOnData: false, freeNote: "cortado dez/2026: 10/min, 100/dia por modelo",
    models: @[m("openai/gpt-oss-120b"), m("openai/gpt-oss-20b"),
              m("llama-3.3-70b-versatile")]))

  registerProvider(ProviderDef(
    id: "sambanova", alias: "sambanova", name: "SambaNova",
    baseUrl: "https://api.sambanova.ai/v1/chat/completions",
    format: FORMAT_OPENAI, category: "free",
    authHeader: "Authorization", authScheme: "Bearer",
    defaultModel: "gpt-oss-120b", envKey: "SAMBANOVA_API_KEY",
    trainsOnData: false, freeNote: "20/dia por modelo, 2 modelos",
    models: @[m("gpt-oss-120b"), m("gemma-4-31B-it")]))

  registerProvider(ProviderDef(
    id: "custom", alias: "custom", name: "Custom (OpenAI-compatível)",
    baseUrl: "", format: FORMAT_OPENAI, category: "compatible",
    authHeader: "Authorization", authScheme: "Bearer",
    defaultModel: "", envKey: "CUSTOM_API_KEY",
    trainsOnData: false,
    freeNote: "defina NINEROUTER_CUSTOM_BASE_URL e CUSTOM_API_KEY",
    models: @[]))

  registerProvider(ProviderDef(
    id: "ollama", alias: "ollama", name: "Ollama (Local)",
    baseUrl: "http://127.0.0.1:11434/v1/chat/completions",
    format: FORMAT_OPENAI, category: "compatible",
    authHeader: "Authorization", authScheme: "Bearer",
    defaultModel: "qwen2.5-coder", envKey: "",
    trainsOnData: false, freeNote: "local, sem chave",
    models: @[m("qwen2.5-coder"), m("llama3.1")]))

  # --- Paid / subscription providers kept from the original port -----
  registerProvider(ProviderDef(
    id: "openai", alias: "openai", name: "OpenAI",
    baseUrl: "https://api.openai.com/v1/chat/completions",
    format: FORMAT_OPENAI, category: "apikey",
    authHeader: "Authorization", authScheme: "Bearer",
    defaultModel: "gpt-4o-mini", envKey: "OPENAI_API_KEY",
    models: @[m("gpt-4o-mini"), m("gpt-4o")]))

  registerProvider(ProviderDef(
    id: "anthropic", alias: "claude", name: "Anthropic",
    baseUrl: "https://api.anthropic.com/v1/messages",
    format: FORMAT_CLAUDE, category: "apikey",
    authHeader: "x-api-key", authScheme: "raw",
    defaultModel: "claude-3-5-sonnet-20241022", envKey: "ANTHROPIC_API_KEY",
    models: @[m("claude-3-5-sonnet-20241022"), m("claude-3-5-haiku-20241022")]))

  registerProvider(ProviderDef(
    id: "deepseek", alias: "deepseek", name: "DeepSeek",
    baseUrl: "https://api.deepseek.com/chat/completions",
    format: FORMAT_OPENAI, category: "apikey",
    authHeader: "Authorization", authScheme: "Bearer",
    defaultModel: "deepseek-chat", envKey: "DEEPSEEK_API_KEY",
    models: @[m("deepseek-chat"), m("deepseek-reasoner")]))

initProviders()

proc getProvider*(idOrAlias: string): (bool, ProviderDef) =
  let realId = ALIAS_TO_PROVIDER.getOrDefault(idOrAlias, idOrAlias)
  if PROVIDERS.hasKey(realId): return (true, PROVIDERS[realId])
  (false, ProviderDef())

proc resolvedBaseUrl*(p: ProviderDef): string =
  ## Env override wins (tests/custom); {account} filled for Cloudflare.
  let override = getEnv("NINEROUTER_" & p.id.toUpperAscii & "_BASE_URL")
  result = if override.len > 0: override else: p.baseUrl
  if result.contains("{account}"):
    result = result.replace("{account}", getEnv("CLOUDFLARE_ACCOUNT_ID"))

proc envApiKey*(p: ProviderDef): string =
  if p.envKey.len > 0: getEnv(p.envKey) else: ""

# Default combos (P0): free chain and no-training chain, from the report.
const DEFAULT_COMBOS*: seq[(string, seq[string])] = @[
  ("free", @["kilo/kilo-auto/free", "nvidia/openai/gpt-oss-20b",
             "openrouter/openrouter/free", "gemini/gemini-2.5-flash-lite",
             "cloudflare/@cf/openai/gpt-oss-120b",
             "groq/openai/gpt-oss-120b", "sambanova/gpt-oss-120b"]),
  ("privado", @["cloudflare/@cf/openai/gpt-oss-120b",
                "groq/openai/gpt-oss-120b", "sambanova/gpt-oss-120b",
                "ollama/qwen2.5-coder"])
]
