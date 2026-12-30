#!/bin/bash
# HyperChat Ollama: instalador para macOS
# Dostoiewsky Carvalho | DostoLab Tecnologia LTDA | https://dostolab.com.br
# Licença: veja o arquivo LICENSE
# ─────────────────────────────────────────────────────────────
# install.sh — instala / atualiza o HyperChat no SSD externo
#
# Esta pasta é a FONTE (código + docs).
# O SSD é onde tudo RODA (binário, modelos, logs).
#
# Uso:
#   ./install.sh /Volumes/SEU_SSD/hyperchat                   # instala ou atualiza
#   ./install.sh /Volumes/SEU_SSD/hyperchat --update-ollama   # também baixa a última versão do Ollama
#   ./install.sh /Volumes/SEU_SSD/hyperchat --models          # também baixa os modelos do config.env
#
# Seguro rodar de novo: preserva config.env, modelos e logs do SSD.
# ─────────────────────────────────────────────────────────────
set -e
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin:$PATH"

SRC="$(cd "$(dirname "$0")" && pwd)"
DEST=""
UPDATE_OLLAMA=0; PULL_MODELS=0
for a in "$@"; do
  case "$a" in
    --update-ollama) UPDATE_OLLAMA=1 ;;
    --models)        PULL_MODELS=1 ;;
    /*)              DEST="$a" ;;
  esac
done

[ -n "$DEST" ] || { echo "Uso: ./install.sh /Volumes/SEU_SSD/hyperchat [--models] [--update-ollama]"; exit 1; }

VOL="/$(echo "$DEST" | cut -d/ -f2)/$(echo "$DEST" | cut -d/ -f3)"
[ -d "$VOL" ] || { echo "✗ Volume $VOL não encontrado. O SSD está conectado?"; exit 1; }

echo "▸ Instalando em $DEST"
mkdir -p "$DEST"/{bin,models,logs,run,painel/vendor,scripts,docs}

# Spotlight não indexa os modelos (economiza CPU e disco)
touch "$DEST/.metadata_never_index" "$DEST/models/.metadata_never_index"

# ── arquivos do kit ──────────────────────────────────────────
cp -f "$SRC/scripts/dlab.sh" "$SRC/scripts/painel.py" "$DEST/scripts/"
chmod +x "$DEST/scripts/dlab.sh"
cp -f "$SRC/painel/index.html" "$DEST/painel/"
cp -f "$SRC"/docs/*.md "$DEST/docs/" 2>/dev/null || true
cp -f "$SRC/README.md" "$SRC/LICENSE" "$DEST/" 2>/dev/null || true
if [ -f "$DEST/config.env" ]; then
  rm -f "$DEST/config.env.padrao"
  if ! cmp -s "$SRC/config.env" "$DEST/config.env"; then
    echo "  config.env do SSD preservado (seus ajustes). Padrão da fonte em config.env.padrao para comparar."
    cp -f "$SRC/config.env" "$DEST/config.env.padrao"
  fi
else
  cp "$SRC/config.env" "$DEST/config.env"
fi

# ── Ollama (binário standalone para macOS) ───────────────────
if [ ! -x "$DEST/bin/ollama" ] || [ "$UPDATE_OLLAMA" = 1 ]; then
  echo "▸ Baixando Ollama (última versão)..."
  running=0; curl -s -m 2 http://127.0.0.1:11434/api/version >/dev/null && running=1
  [ $running = 1 ] && bash "$DEST/scripts/dlab.sh" stop
  tmp="$DEST/logs/ollama-darwin.tgz"
  curl -fL --progress-bar -o "$tmp" https://github.com/ollama/ollama/releases/latest/download/ollama-darwin.tgz
  rm -rf "$DEST/bin.old"; [ -d "$DEST/bin" ] && mv "$DEST/bin" "$DEST/bin.old"
  mkdir -p "$DEST/bin" && tar -xzf "$tmp" -C "$DEST/bin" && rm -f "$tmp" && rm -rf "$DEST/bin.old"
  xattr -dr com.apple.quarantine "$DEST/bin" 2>/dev/null || true
  [ $running = 1 ] && bash "$DEST/scripts/dlab.sh" start
fi
echo "  $("$DEST/bin/ollama" --version 2>/dev/null | tail -1)"

# ── bibliotecas do chat (offline) ────────────────────────────
V="$DEST/painel/vendor"
if [ ! -f "$V/katex/katex.min.js" ]; then
  echo "▸ Baixando KaTeX (fórmulas)..."
  t="$DEST/logs/katex.tgz"
  curl -fsSL -o "$t" https://registry.npmjs.org/katex/-/katex-0.16.11.tgz
  rm -rf "$V/katex" "$V/_k" && mkdir -p "$V/_k" && tar -xzf "$t" -C "$V/_k"
  mkdir -p "$V/katex" && cp "$V/_k/package/dist/katex.min.js" "$V/_k/package/dist/katex.min.css" "$V/katex/"
  cp -R "$V/_k/package/dist/fonts" "$V/katex/"; rm -rf "$V/_k" "$t"
fi
if [ ! -f "$V/hljs/highlight.min.js" ]; then
  echo "▸ Baixando highlight.js (código)..."
  mkdir -p "$V/hljs"
  curl -fsSL -o "$V/hljs/highlight.min.js" https://cdnjs.cloudflare.com/ajax/libs/highlight.js/11.9.0/highlight.min.js
  curl -fsSL -o "$V/hljs/github-dark-dimmed.min.css" https://cdnjs.cloudflare.com/ajax/libs/highlight.js/11.9.0/styles/github-dark-dimmed.min.css
fi

# ── apps de duplo clique ─────────────────────────────────────
echo "▸ Criando apps 'HyperChat' e 'Encerrar HyperChat'..."
mkapp() {  # $1 nome  $2 comando dlab
  local app="$DEST/$1.app"
  rm -rf "$app"
  osacompile -o "$app" <<APPLESCRIPT
on run
  set appPath to POSIX path of (path to me)
  set rootDir to do shell script "dirname " & quoted form of appPath
  try
    do shell script "/bin/bash " & quoted form of (rootDir & "/scripts/dlab.sh") & " $2"
  on error errMsg
    display dialog "HyperChat:" & return & return & errMsg buttons {"OK"} default button 1 with icon caution
  end try
end run
APPLESCRIPT
}
mkapp "HyperChat" "abrir"
mkapp "Encerrar HyperChat" "down"

# ícones (PNG → icns com sips, nativo do macOS)
seticon() {  # $1 png  $2 app
  [ -f "$1" ] || return 0
  sips -s format icns "$1" --out "$2/Contents/Resources/applet.icns" >/dev/null 2>&1 || true
  touch "$2"
}
seticon "$SRC/assets/icon.png"      "$DEST/HyperChat.app"
seticon "$SRC/assets/icon-stop.png" "$DEST/Encerrar HyperChat.app"
cp -f "$SRC/assets/icon.png" "$DEST/painel/icon.png" 2>/dev/null || true

# ── modelos ──────────────────────────────────────────────────
if [ "$PULL_MODELS" = 1 ]; then
  MODELOS=$(grep '^MODELOS=' "$DEST/config.env" | cut -d= -f2-)
  bash "$DEST/scripts/dlab.sh" start
  for m in $MODELOS; do echo "▸ Modelo $m"; bash "$DEST/scripts/dlab.sh" pull "$m"; done
fi

echo "✓ Pronto. Abra '$DEST/HyperChat.app' (arraste para o Dock) ou rode: $DEST/scripts/dlab.sh abrir"
