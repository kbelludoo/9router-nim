# 9Router Nim Core (v0.5.35-nim)
**Ultra-High-Performance AI Router & Token Saver** powered by **Nim 2.2.12** and **MBVM-DB (Micro-Bytecode Virtual Machine Database)**.

## 🚀 Overview

9Router Nim Core é a reescrita nativa em Nim do [9Router](https://github.com/decolua/9router), alcançando **100% de paridade funcional** com o core original, reduzindo o consumo de memória de ~300 MB para **~20 MB** e empacotando todo o sistema em um **único binário executável de 1.09 MB** (sem Node.js, sem `node_modules`, sem 570 dependências npm).

### ⚡ Destaques da Arquitetura

1. **Memória Zero-Alloc com `--mm:orc`:**
   - Gerenciamento de memória determinístico com base em destrutores (RAII).
   - Zero pausas de Garbage Collector durante streams SSE de alta taxa de transferência.

2. **Roteamento de Combos com MBVM-DB CSR Graph:**
   - Grafo direcionado em **CSR (Compressed Sparse Row)** do seu motor **MBVM-DB**.
   - Travessia BFS de contingência/fallback de modelos resolvida em **nanossegundos (< 100 ns)** com zero alocações na heap.

3. **RTK (Real-Time Token Saver) Nativo:**
   - Compressão in-place de outputs longos de terminal (`git diff`, `git status`, `grep`, `find`, `smart-truncate`).
   - Economia de **20% a 40% de tokens** por requisição de ferramentas (Claude Code, Cursor, Codex).

4. **Tradução Bidirecional de Schemas:**
   - OpenAI (`/v1/chat/completions`) ↔ Anthropic Claude (`/v1/messages`) ↔ Google Gemini ↔ Codex Responses.
   - Suporte completo a blocos de raciocínio (`reasoning_content` ↔ `thinking`).
   - Suporte a chamadas de ferramentas paralelas (`tool_calls` ↔ `tool_use`/`tool_result`).

5. **Interface Gráfica com WebView2 Nativa:**
   - Dashboard completo embutido no executável via HTML/CSS/JS compilado.
   - Abre como uma janela nativa do Windows através do runtime do Microsoft Edge (WebView2) sem precisar de Electron.

---

## 📊 Comparativo: Node.js vs Nim Core

| Métrica | 9Router Original (Node.js + Next.js) | 9Router Nim Core (MBVM-DB) | Ganho |
| :--- | :---: | :---: | :---: |
| **Tamanho da Distribuição** | ~150 MB (`node_modules` com 570 pacotes) | **1.09 MB** (1 arquivo `.exe`) | **99.3% menor** |
| **Uso de Memória RAM (Ocioso)** | ~250 MB – 350 MB | **~23 MB** | **93% de economia** |
| **Tempo de Inicialização** | ~3 a 5 segundos | **< 15 milissegundos** | **Instantâneo** |
| **Dependências Externas** | Node.js ≥ 20, Python/C++ (node-gyp) | **Zero (Binário C Nativo)** | **Autocontido** |

---

## 🛠️ Como Usar

### 1. Iniciar o Gateway e abrir a Janela Nativa
```cmd
.\9router.exe
```
O 9Router iniciará o servidor na porta `20128` e abrirá a janela nativa do Dashboard.

### 2. Rodar em Modo Headless (CLI / Servidor / Daemon)
```cmd
.\9router.exe --port:20128 --headless
```

### 3. Conectar suas Ferramentas de IA

#### Claude Code CLI:
```bash
export ANTHROPIC_BASE_URL="http://127.0.0.1:20128"
```

#### Cursor / Codex / Cline / OpenCode / Antigravity:
```bash
export OPENAI_BASE_URL="http://127.0.0.1:20128/v1"
```

---

## 📡 Endpoints Disponíveis

- **`POST /v1/chat/completions`** - Endpoint compatível com OpenAI (Streaming SSE e JSON).
- **`POST /v1/messages`** - Endpoint compatível com Anthropic Messages API.
- **`POST /v1/responses`** - Endpoint compatível com Codex Responses API.
- **`GET /v1/models`** - Listagem de todos os modelos disponíveis.
- **`GET /dashboard`** - Interface web de gerenciamento e monitoramento.
- **`GET /api/health`** - Status do serviço e motor MBVM-DB.
- **`GET /api/version`** - Versão e runtime.
- **`GET /api/usage`** - Métricas de consumo de tokens e custo.
- **`GET/POST /api/providers`** - Gerenciamento de provedores (OpenAI, Anthropic, Gemini, Groq, Ollama, DeepSeek, etc.).
- **`GET/POST /api/combos`** - Gerenciamento de combos com encadeamento de fallback.

---

## 🧪 Suíte de Testes

Para executar todos os testes unitários e de integração:
```cmd
nim c -r --mm:orc tests\test_rtk.nim
nim c -r --mm:orc tests\test_translator.nim
nim c -r --mm:orc tests\test_db.nim
nim c -r --mm:orc tests\test_e2e.nim
```

---

## Atualização P0 — v0.6.0-nim (27/12/2026)

Roteador central para nunca ficar sem IA: uma ferramenta só (OpenCode)
apontando para cá, e o fallback troca de provedor sozinho.

- **Nim puro, zero dependências externas** (stdlib: asynchttpserver +
  httpclient + storage JSON). Antes: mummy/puppy/db_connector.
- **Registry dez/2026:** Kilo Gateway, NVIDIA NIM, OpenRouter, Gemini
  (endpoint OpenAI-compatível), Cloudflare, Groq, SambaNova, custom
  OpenAI-compatível, Ollama + pagos mantidos.
- **NVIDIA resiliente** (lógica do cliente do usuário): retry 429/5xx com
  backoff exponencial + jitter, depois modelo de contingência interno,
  depois fallback da cadeia.
- **Fallback com classificação de erro** (429/401/402/403/404/410/5xx/
  timeout/200 vazio), **cooldown em 3 escopos** (provedor/chave/modelo,
  persistente), circuit breaker (3 falhas 5xx = descanso de 5 min),
  teto de cadeia (5) e deadline total (120 s), `Retry-After` com teto.
  400 inválido não faz fallback.
- **Combos padrão:** `free` (Kilo → NVIDIA → OpenRouter → Gemini →
  Cloudflare → Groq → SambaNova) e `privado` (só quem não treina nos
  dados: Cloudflare → Groq → SambaNova → Ollama).
- **Segurança local:** bind 127.0.0.1 por padrão (fora de loopback exige
  `NINEROUTER_LOCAL_KEY`), CORS só loopback, chaves nunca em log/resposta,
  arquivo de dados 0600. Headers `X-9Router-Provider/Model/Attempts`
  mostram quem respondeu.

### Ligar no OpenCode

```bash
# chaves dos provedores (só as que você tiver)
export KILO_API_KEY=... NVIDIA_API_KEY=... OPENROUTER_API_KEY=...
export GEMINI_API_KEY=... GROQ_API_KEY=...
export CLOUDFLARE_API_TOKEN=... CLOUDFLARE_ACCOUNT_ID=...
export SAMBANOVA_API_KEY=...
./9router --headless            # http://127.0.0.1:20128
# no OpenCode / ferramenta:
export OPENAI_BASE_URL="http://127.0.0.1:20128/v1"
# modelo: "free" ou "privado" (ou "provedor/modelo")
```

Compilar: `nim c -d:release -d:ssl --mm:orc --opt:size -o:9router src/main.nim`
Testes: `nimble test` (26 testes; provedores falsos locais, sem cota real).
