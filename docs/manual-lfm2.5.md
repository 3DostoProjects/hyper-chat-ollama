# Manual — LFM2.5-8B (`lfm2.5:8b`)

## Visão geral

**LFM2.5-8B-A1B** (Liquid AI) é um modelo *Mixture of Experts*: 8,5 B de parâmetros no total, mas só ~1 B ativo por token. Resultado: é o modelo mais rápido do kit, com qualidade de um 7–8 B em instruções, extração e uso de ferramentas.

| Item | Valor |
|---|---|
| Tag no Ollama | `lfm2.5:8b` (oficial, baixada do ollama.com) |
| Tamanho | 4,9 GB (Q4_K_M) — em `models/`, no SSD |
| Contexto máximo | 128k (usamos 8k por padrão; slider até 32k) |
| Capacidades | texto, raciocínio (thinking), ferramentas |
| Velocidade medida (M4 16 GB) | ~76–78 tok/s · carga do SSD 8–12 s |

## Quando usar

Resumos, reescrita, tradução, extração de dados, classificação, respostas curtas, prototipar prompts. Para matemática difícil, código longo ou imagens, prefira o Gemma4.

## Parâmetros recomendados (botão *Padrão*)

| Parâmetro | Valor |
|---|---|
| Temperatura | 0.2 |
| Top K / Top P | 80 / 0.9 |
| Repeat penalty | 1.05 |
| Max tokens | 4096 |

Presets: **Preciso** (t 0.3, p 0.8, k 20) · **Criativo** (t 0.95, p 0.95, k 60).

## Raciocínio (thinking)

O raciocínio aparece no bloco colapsável "💭 Pensamento interno". **Pegadinha:** mesmo com o toggle desligado (`think:false`), o LFM2.5 costuma raciocinar e emitir `<think>…</think>` dentro do texto; o chat separa isso automaticamente. Ou seja, desligar não economiza tempo neste modelo. Para respostas mais diretas, peça no prompt: "responda direto, sem explicar o raciocínio".

## API direta

```bash
curl http://127.0.0.1:11434/api/chat -d '{
  "model": "lfm2.5:8b",
  "messages": [{"role": "user", "content": "Liste 3 usos de um MOSFET."}],
  "options": {"temperature": 0.2, "top_k": 80, "repeat_penalty": 1.05, "num_ctx": 8192},
  "stream": false
}'
```

Thinking em `message.thinking` (ou inline em `<think>`); estatísticas em `eval_count` / `eval_duration` / `load_duration`.

---

**Dostoiewsky Carvalho** | [DostoLab Tecnologia LTDA](https://dostolab.com.br)
