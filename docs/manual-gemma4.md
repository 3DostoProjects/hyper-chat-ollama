# Manual — Gemma4:e4b (`gemma4:e4b`)

## Visão geral

**Gemma 4 E4B** (Google) tem ~4 B de parâmetros "efetivos" (8 B no total, com embeddings por camada) e é multimodal: entende **texto, imagem e áudio**. É o modelo mais capaz do kit para raciocínio, código e análise de imagens.

| Item | Valor |
|---|---|
| Tag | `gemma4:e4b` |
| Tamanho no SSD | 8,9 GB (Q4_K_M + projetores de visão/áudio) |
| Contexto máximo | 128k (usamos 8k por padrão; slider até 32k) |
| Capacidades | texto, **visão**, áudio, raciocínio (thinking), ferramentas |
| Velocidade medida (M4 16 GB) | ~30 tok/s · carga do SSD ~8 s |

## Quando usar

Matemática, lógica, código, explicações técnicas, **ler prints, fotos de placas/circuitos, gráficos e documentos**. Para tarefas simples e rápidas, o LFM2.5 responde 2–3× mais rápido.

## Imagens no chat

Com o Gemma4 selecionado aparece o botão **📎**. Também dá para **colar (⌘V)** ou **arrastar** imagens na caixa de texto. O chat reduz para no máximo 1536 px antes de enviar. As imagens não ficam salvas depois de recarregar a página (só o aviso de que foram enviadas).

## Parâmetros recomendados (botão *Padrão*)

| Parâmetro | Valor |
|---|---|
| Temperatura | 1.0 |
| Top K / Top P | 64 / 0.95 |
| Repeat penalty | 1.0 |
| Max tokens | 4096 |

Para código e contas, o preset **Preciso** costuma dar respostas mais estáveis.

## Raciocínio (thinking)

No Gemma4 o toggle funciona de verdade: **desligado**, a resposta sai direto e bem mais rápida; **ligado**, o modelo pensa antes (melhor para problemas difíceis). O raciocínio conta no limite de *Max tokens*.

## Memória

Com `OLLAMA_MAX_LOADED_MODELS=1`, abrir o Gemma descarrega o LFM (e vice-versa). Isso evita swap nos 16 GB. Se o Mac ficar lento, use 🧹 Liberar memória ou reduza o *Contexto*.

## API direta

```bash
IMG=$(base64 -i foto.jpg)
curl http://127.0.0.1:11434/api/chat -d "{
  \"model\": \"gemma4:e4b\", \"stream\": false, \"think\": false,
  \"messages\": [{\"role\": \"user\", \"content\": \"O que tem nesta imagem?\", \"images\": [\"$IMG\"]}]
}"
```

---

**Dostoiewsky Carvalho** | [DostoLab Tecnologia LTDA](https://dostolab.com.br)
