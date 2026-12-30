# HyperChat Ollama

Chat com inteligência artificial que roda inteiro no seu Mac, direto de um SSD externo, sem nuvem e sem mensalidade.

Material aberto e gratuito para consulta, estudo e download. É a minha forma de retribuir o que aprendi com a comunidade open source.

## O que faz

- Abre com duplo clique e guarda programa, modelos e registros no SSD, sem ocupar o disco do Mac.
- Conversa com os modelos do [Ollama](https://ollama.com), com raciocínio visível, fórmulas, código colorido e imagens (nos modelos com visão).
- Lembra os fatos importantes da conversa, mesmo quando você troca de modelo. A memória fica no SSD e some ao encerrar.
- Tem um painel com botões para iniciar, parar, liberar a RAM, baixar e apagar modelos, ajustar o desempenho, medir a velocidade e ejetar o SSD.
- Depois de instalado, funciona sem internet.

## Como funciona

```text
Navegador --> http://127.0.0.1:11500  painel.py  --> dlab.sh (iniciar, parar, ejetar...)
    |
    +-------> http://127.0.0.1:11434  Ollama     --> modelos no SSD
```

O painel usa só a biblioteca padrão do Python que vem com as ferramentas de linha de comando do macOS.

## O que você precisa

- Mac com Apple Silicon e 16 GB de RAM (referência do projeto)
- SSD externo em APFS com uns 20 GB livres
- Ferramentas de linha de comando da Apple: `xcode-select --install`

## Como usar

1. Conecte o SSD e, na pasta do projeto, rode com o caminho do seu disco:

   ```bash
   ./install.sh /Volumes/SEU_SSD/hyperchat --models
   ```

   O instalador baixa o Ollama, o KaTeX, o highlight.js e os dois modelos (cerca de 14 GB).

2. Dê duplo clique em `HyperChat.app`, na pasta criada no SSD.
3. Escolha o modelo e converse.
4. Antes de tirar o cabo, use **Encerrar e ejetar SSD** no painel.

> O app Ollama comum e o HyperChat usam a mesma porta. Ao abrir, o HyperChat encerra o outro Ollama que estiver rodando.

## Desempenho medido

MacBook Air M4 com 16 GB e SSD NVMe por USB:

| Modelo | Tamanho | Carga do SSD | Geração |
| --- | --- | --- | --- |
| [LFM2.5-8B](docs/manual-lfm2.5.md) | 4,9 GB | 8 a 12 s | 76 a 78 tokens/s |
| [Gemma4:e4b](docs/manual-gemma4.md) | 8,9 GB | cerca de 8 s | cerca de 30 tokens/s |

O SSD só influencia o tempo de carga. Depois disso, tudo roda na memória e na GPU do Mac.

## Atalhos

| Tecla | Ação |
| --- | --- |
| Enter | Envia |
| Shift + Enter | Nova linha |
| Esc | Interrompe a resposta |
| ⌘K | Limpa a conversa |
| ⌘E | Exporta em Markdown |
| ⌘P | Abre o painel |

Digite `/lembrar` e um texto para guardar um fato na memória da conversa.

## Pelo terminal

```bash
S=/Volumes/SEU_SSD/hyperchat/scripts/dlab.sh
$S status           # estado, modelos na RAM e espaço
$S pull qwen3:8b    # baixa outro modelo
$S unload           # libera a RAM
$S down             # encerra tudo
$S doctor           # diagnóstico
```

Os ajustes de desempenho ficam em `config.env`, com a explicação de cada um.

## Segurança

O chat e o Ollama só aceitam conexões do próprio Mac, e o Ollama só atende páginas abertas pelo painel. Os botões exigem um cabeçalho próprio, para que outro site não consiga acionar nada.

## Licença

MIT. Veja o arquivo [LICENSE](LICENSE). Ollama, KaTeX, highlight.js e os modelos são baixados dos seus sites e têm as próprias licenças. Projeto independente, sem vínculo com a Ollama.

---

**Dostoiewsky Carvalho** | [DostoLab Tecnologia LTDA](https://dostolab.com.br)
