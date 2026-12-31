# Conectar provedores

Compile (Nim 2.4.x):

```
nim c -d:release -d:ssl -d:sslVersion=3 --mm:orc --opt:size -o:9router src/main.nim
```

## Chaves (só as que tiver; nunca cole chave em chat nem no repositório)
Defina como variáveis de ambiente do usuário: `KILO_API_KEY`, `NVIDIA_API_KEY`,
`OPENROUTER_API_KEY`, `GEMINI_API_KEY`, `GROQ_API_KEY`,
`CLOUDFLARE_API_TOKEN` + `CLOUDFLARE_ACCOUNT_ID`, `SAMBANOVA_API_KEY`.

## Ligar
```
./9router --headless
```
OpenCode: `OPENAI_BASE_URL=http://127.0.0.1:20128/v1`, modelo `free`
(ou `privado`). Exemplo em `opencode-9router-exemplo.json` (sem nenhuma chave real).
