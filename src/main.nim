# 9Router Nim Core — entry point (P0, stdlib only).
import std/[os, parseopt, strutils]
import config/constants
import db/storage
import gateway/server
import ui/launcher

proc printHelp() =
  echo "9Router Nim Core v" & VERSION
  echo "Roteador local de IAs com fallback automatico (Nim puro)"
  echo ""
  echo "Uso: 9router [opcoes]"
  echo "  -p, --port:PORT   Porta (padrao 20128)"
  echo "  --host:HOST       Bind (padrao 127.0.0.1; fora de loopback exige"
  echo "                    NINEROUTER_LOCAL_KEY)"
  echo "  --db:PATH         Arquivo de dados JSON"
  echo "  --headless        Nao abrir janela do dashboard"
  echo "  -v, --version     Versao"
  echo "  -h, --help        Ajuda"
  echo ""
  echo "OpenCode: OPENAI_BASE_URL=http://127.0.0.1:20128/v1"
  echo "Modelos combo: free (cadeia gratis) e privado (nao treina)"

proc main() =
  var port = DEFAULT_PORT
  var host = DEFAULT_HOST
  var headless = false
  var customDbPath = ""
  var p = initOptParser()
  while true:
    p.next()
    case p.kind
    of cmdEnd: break
    of cmdShortOption, cmdLongOption:
      case p.key.toLowerAscii
      of "p", "port":
        try: port = parseInt(p.val)
        except: echo "Porta invalida: ", p.val; quit(1)
      of "host": host = p.val
      of "db": customDbPath = p.val
      of "headless": headless = true
      of "v", "version":
        echo "9Router Nim Core v", VERSION
        echo "Compiler: Nim ", NimVersion, " | ORC | stdlib only"
        quit(0)
      of "h", "help": printHelp(); quit(0)
      else: discard
    of cmdArgument: discard

  let loopback = host in ["127.0.0.1", "localhost", "::1"]
  if not loopback and getEnv("NINEROUTER_LOCAL_KEY").len == 0:
    echo "ERRO: bind fora de loopback (", host, ") exige NINEROUTER_LOCAL_KEY."
    quit(1)

  let db = openDatabase(customDbPath)
  echo "Dados: ", db.path
  echo "Conexoes salvas: ", db.listConnections().len,
       " (chaves tambem via variaveis de ambiente)"
  let gw = newGatewayServer(db, port, host)
  if not headless:
    launchNativeWindow("http://127.0.0.1:" & $port & "/dashboard")
  gw.startServer()

when isMainModule:
  main()
