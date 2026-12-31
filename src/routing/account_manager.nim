# 9Router Nim Account & Credential Manager with Fallback & Cooldown

import std/[tables, times, json]
import ../db/storage

type
  AccountManager* = ref object
    cooldowns*: Table[string, int64] # connectionId -> cooldownUntilUnix

proc newAccountManager*(): AccountManager =
  result = AccountManager(
    cooldowns: initTable[string, int64]()
  )

proc isAccountInCooldown*(mgr: AccountManager, connectionId: string): bool =
  let nowUnix = getTime().toUnix
  if mgr.cooldowns.hasKey(connectionId):
    if nowUnix < mgr.cooldowns[connectionId]:
      return true
    else:
      mgr.cooldowns.del(connectionId)
  return false

proc markCooldown*(mgr: AccountManager, connectionId: string, durationSeconds: int = 60) =
  let untilUnix = getTime().toUnix + durationSeconds
  mgr.cooldowns[connectionId] = untilUnix

proc getAvailableAccount*(mgr: AccountManager, db: Database, providerId: string): (bool, ProviderConnection) =
  let connections = db.listConnections(providerId)
  for conn in connections:
    if conn.isActive and not mgr.isAccountInCooldown(conn.id):
      return (true, conn)

  # If all in cooldown, return first active as fallback
  for conn in connections:
    if conn.isActive:
      return (true, conn)

  return (false, ProviderConnection())

proc extractToken*(conn: ProviderConnection): string =
  try:
    let j = parseJson(conn.data)
    if j.hasKey("apiKey"): return j["apiKey"].getStr
    if j.hasKey("accessToken"): return j["accessToken"].getStr
    if j.hasKey("token"): return j["token"].getStr
  except:
    discard
  return ""
