# 9Router Nim Constants

import std/[strutils, os]

const
  DEFAULT_PORT* = 20128
  DEFAULT_HOST* = "127.0.0.1"

  # HTTP status codes
  HTTP_OK* = 200
  HTTP_BAD_REQUEST* = 400
  HTTP_UNAUTHORIZED* = 401
  HTTP_PAYMENT_REQUIRED* = 402
  HTTP_FORBIDDEN* = 403
  HTTP_NOT_FOUND* = 404
  HTTP_NOT_ACCEPTABLE* = 406
  HTTP_REQUEST_TIMEOUT* = 408
  HTTP_RATE_LIMITED* = 429
  HTTP_SERVER_ERROR* = 500
  HTTP_BAD_GATEWAY* = 502
  HTTP_SERVICE_UNAVAILABLE* = 503
  HTTP_GATEWAY_TIMEOUT* = 504

  # Default token limits
  DEFAULT_MAX_TOKENS* = 64000
  DEFAULT_MIN_TOKENS* = 32000

  TOKEN_SAVER_HEADER* = "x-9router-token-saver"

  # Stream timeouts (ms)
  STREAM_STALL_TIMEOUT_MS* = 360_000
  STREAM_FIRST_CHUNK_TIMEOUT_MS* = 200_000
  FETCH_CONNECT_TIMEOUT_MS* = 60_000

  # Formats
  FORMAT_OPENAI* = "openai"
  FORMAT_OPENAI_RESPONSES* = "openai-responses"
  FORMAT_CLAUDE* = "claude"
  FORMAT_GEMINI* = "gemini"
  FORMAT_GEMINI_CLI* = "gemini-cli"
  FORMAT_VERTEX* = "vertex"
  FORMAT_CODEX* = "codex"
  FORMAT_ANTIGRAVITY* = "antigravity"
  FORMAT_KIRO* = "kiro"
  FORMAT_CURSOR* = "cursor"
  FORMAT_OLLAMA* = "ollama"
  FORMAT_COMMANDCODE* = "commandcode"

  # RTK Constants
  RTK_RAW_CAP* = 1_000_000 # 1MB limit for raw tool outputs
  RTK_MIN_COMPRESS_SIZE* = 256 # Minimum bytes before attempting filter
