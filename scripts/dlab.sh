#!/bin/bash
# HyperChat Ollama: controle pelo terminal
# Dostoiewsky Carvalho | DostoLab Tecnologia LTDA | https://dostolab.com.br
# Licença: veja o arquivo LICENSE
# ─────────────────────────────────────────────────────────────
# dlab.sh — controle do Ollama rodando 100% no SSD externo
#
# Tudo (binário, modelos, logs) fica na pasta do SSD. Nada é gravado
# no disco interno do Mac além de ~/.ollama (chave de identidade, poucos KB).
#
# Uso:  scripts/dlab.sh <comando> [argumento]
#
#   abrir            Sobe painel + Ollama e abre o navegador   (= duplo clique no app)
#   start            Inicia o Ollama em segundo plano
#   stop             Para o Ollama (descarrega tudo da memória)
#   restart          Para e inicia de novo (aplica config.env)
#   status           Mostra estado, modelos carregados e memória
#   unload [modelo]  Tira modelo(s) da RAM sem parar o Ollama
#   warm <modelo>    Pré-carrega um modelo na RAM (1ª resposta fica instantânea)
#   pull <modelo>    Baixa um modelo para o SSD
#   rm <modelo>      Apaga um modelo do SSD
#   list | ps        Modelos instalados | carregados
#   purge            Libera a memória inativa do macOS (pede senha)
#   painel           Sobe só o servidor do painel
#   down             Para Ollama + painel e apaga a memória da sessão
#   mem-clear        Apaga só a memória da sessão (memoria/sessao.*)
#   eject            Para tudo e ejeta o SSD com segurança
#   logs [n]         Últimas n linhas do log do Ollama
#   doctor           Diagnóstico rápido
# ─────────────────────────────────────────────────────────────

# PATH mínimo garantido (o "do shell script" do macOS vem sem PATH)
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BIN="$ROOT/bin/ollama"
CONF="$ROOT/config.env"
LOGS="$ROOT/logs"
RUN="$ROOT/run"
PY="/usr/bin/python3"
VOL="/$(echo "$ROOT" | cut -d/ -f2)/$(echo "$ROOT" | cut -d/ -f3)"   # /Volumes/<ssd>

mkdir -p "$LOGS" "$RUN" "$ROOT/models" 2>/dev/null

# ── config.env ───────────────────────────────────────────────
load_config() {
  # defaults (caso o config.env esteja faltando alguma chave)
  OLLAMA_HOST=127.0.0.1:11434; PAINEL_PORT=11500; OLLAMA_KEEP_ALIVE=15m
  OLLAMA_CONTEXT_LENGTH=8192; OLLAMA_FLASH_ATTENTION=1; OLLAMA_KV_CACHE_TYPE=q8_0
  OLLAMA_MAX_LOADED_MODELS=1; OLLAMA_NUM_PARALLEL=1; OLLAMA_MAX_QUEUE=64
  MODELOS="lfm2.5:8b gemma4:e4b"
  if [ -f "$CONF" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
      case "$line" in ''|\#*) continue ;; esac
      key="${line%%=*}"; val="${line#*=}"
      case "$key" in *[!A-Za-z0-9_]*|'') continue ;; esac
      eval "$key=\"\$val\""
    done < "$CONF"
  fi
  export OLLAMA_HOST OLLAMA_KEEP_ALIVE OLLAMA_CONTEXT_LENGTH OLLAMA_FLASH_ATTENTION \
         OLLAMA_KV_CACHE_TYPE OLLAMA_MAX_LOADED_MODELS OLLAMA_NUM_PARALLEL OLLAMA_MAX_QUEUE
  export OLLAMA_MODELS="$ROOT/models"
  # CORS: só o painel local pode chamar a API pelo navegador
  export OLLAMA_ORIGINS="http://127.0.0.1:$PAINEL_PORT,http://localhost:$PAINEL_PORT"
  API="http://$OLLAMA_HOST"
  PAINEL_URL="http://127.0.0.1:$PAINEL_PORT"
}
load_config

say()  { echo "[dlab] $*"; }
fail() { echo "[dlab] ERRO: $*" >&2; exit 1; }

ssd_ok()     { [ -x "$BIN" ] || fail "SSD não encontrado ou Ollama ausente em $BIN. O SSD está conectado?"; }
api_up()     { curl -s -m 2 "$API/api/version" >/dev/null 2>&1; }
painel_up()  { curl -s -m 2 "$PAINEL_URL/api/ctl/ping" >/dev/null 2>&1; }
our_pid()    { [ -f "$RUN/ollama.pid" ] && cat "$RUN/ollama.pid"; }
port_of()    { echo "${OLLAMA_HOST##*:}"; }

rotate_log() {
  f="$LOGS/ollama.log"
  if [ -f "$f" ] && [ "$(stat -f%z "$f" 2>/dev/null || echo 0)" -gt 20971520 ]; then
    mv -f "$f" "$f.1"
  fi
}

# Encerra outras instâncias do Ollama (app do /Applications, versões antigas)
kill_foreign() {
  if pgrep -x "Ollama" >/dev/null 2>&1; then
    say "Encerrando o app Ollama do macOS (conflita com a porta)..."
    pkill -x "Ollama" 2>/dev/null; sleep 1
  fi
  pids=$(lsof -ti tcp:"$(port_of)" -sTCP:LISTEN 2>/dev/null)
  for p in $pids; do
    cmd=$(ps -o command= -p "$p" 2>/dev/null)
    case "$cmd" in
      *ollama*) say "Encerrando Ollama antigo (pid $p)"; kill "$p" 2>/dev/null ;;
      *) fail "porta $(port_of) ocupada por outro programa: $cmd" ;;
    esac
  done
  sleep 1
}

# ── comandos ─────────────────────────────────────────────────
cmd_start() {
  ssd_ok
  if api_up; then say "Ollama já está rodando em $API"; return 0; fi
  kill_foreign
  rotate_log
  say "Iniciando Ollama do SSD ($ROOT)..."
  ( cd "$ROOT" || exit 1; nohup "$BIN" serve </dev/null >> "$LOGS/ollama.log" 2>&1 & echo $! > "$RUN/ollama.pid" )
  date +%s > "$RUN/ollama.started"
  for i in $(seq 1 40); do
    if api_up; then say "Ollama ativo em $API (pid $(our_pid))"; return 0; fi
    sleep 0.5
  done
  fail "Ollama não respondeu em 20s. Veja: $LOGS/ollama.log"
}

cmd_stop() {
  pid=$(our_pid)
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    say "Parando Ollama (pid $pid)..."
    kill -TERM "$pid" 2>/dev/null
    for i in $(seq 1 16); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
    kill -0 "$pid" 2>/dev/null && kill -KILL "$pid" 2>/dev/null
  fi
  # garante que runners/pulls órfãos deste SSD também saiam
  pkill -f "$BIN" 2>/dev/null
  rm -f "$RUN/ollama.pid" "$RUN/ollama.started"
  sleep 0.5
  if api_up; then say "Aviso: ainda há um Ollama respondendo (outro processo)."; else say "Ollama parado. Memória liberada."; fi
}

cmd_restart() { cmd_stop; cmd_start; }

loaded_models() {
  curl -s -m 3 "$API/api/ps" 2>/dev/null | "$PY" -c 'import sys,json
try:
  for m in json.load(sys.stdin).get("models",[]): print(m["name"])
except Exception: pass'
}

cmd_unload() {
  api_up || { say "Ollama não está rodando — nada na memória."; return 0; }
  targets="$1"; [ -z "$targets" ] && targets=$(loaded_models)
  [ -z "$targets" ] && { say "Nenhum modelo carregado."; return 0; }
  for m in $targets; do
    curl -s -m 30 "$API/api/generate" -d "{\"model\":\"$m\",\"keep_alive\":0}" >/dev/null
    say "Descarregado: $m"
  done
}

cmd_warm() {
  [ -z "$1" ] && fail "informe o modelo. Ex.: dlab.sh warm lfm2.5:8b"
  api_up || cmd_start
  say "Carregando $1 na memória (lendo do SSD)..."
  t0=$(date +%s)
  curl -s -m 300 "$API/api/generate" -d "{\"model\":\"$1\",\"keep_alive\":\"$OLLAMA_KEEP_ALIVE\"}" >/dev/null \
    && say "Pronto: $1 carregado em $(( $(date +%s) - t0 ))s"
}

cmd_status() {
  echo "── HyperChat ─────────────────────────────"
  echo "Pasta:    $ROOT"
  if api_up; then
    v=$(curl -s -m 2 "$API/api/version" | sed 's/.*"version":"\([^"]*\)".*/\1/')
    echo "Ollama:   ATIVO v$v  ($API, pid $(our_pid))"
    echo "Na RAM:   $(loaded_models | tr '\n' ' ')"
  else
    echo "Ollama:   PARADO"
  fi
  painel_up && echo "Painel:   ATIVO  $PAINEL_URL" || echo "Painel:   parado"
  echo "SSD:      $(df -h "$ROOT" | tail -1 | awk '{print $4" livres de "$2}')"
  echo "Modelos:  $(du -sh "$ROOT/models" 2>/dev/null | cut -f1) em $ROOT/models"
  memory_pressure 2>/dev/null | grep -i "free percentage" | sed 's/System-wide memory free percentage/RAM livre/'
}

cmd_purge() {
  if [ -t 0 ]; then sudo /usr/sbin/purge
  else osascript -e 'do shell script "/usr/sbin/purge" with administrator privileges' >/dev/null
  fi && say "Memória inativa do macOS liberada."
}

cmd_painel() {
  ssd_ok
  if painel_up; then say "Painel já ativo em $PAINEL_URL"; return 0; fi
  ( cd "$ROOT" || exit 1; nohup "$PY" "$SCRIPT_DIR/painel.py" </dev/null >> "$LOGS/painel.log" 2>&1 & echo $! > "$RUN/painel.pid" )
  for i in $(seq 1 20); do painel_up && { say "Painel ativo em $PAINEL_URL"; return 0; }; sleep 0.3; done
  fail "painel não subiu. Veja $LOGS/painel.log"
}

cmd_painel_stop() {
  pid=$([ -f "$RUN/painel.pid" ] && cat "$RUN/painel.pid")
  [ -n "$pid" ] && kill "$pid" 2>/dev/null
  pkill -f "$SCRIPT_DIR/painel.py" 2>/dev/null
  rm -f "$RUN/painel.pid"
  say "Painel parado."
}

cmd_abrir() {
  cmd_painel
  cmd_start
  open "$PAINEL_URL"
}

mem_clear() { rm -f "$ROOT/memoria/sessao.json" "$ROOT/memoria/sessao.md" 2>/dev/null && say "Memória da sessão apagada."; }

cmd_down() { cmd_stop; cmd_painel_stop; mem_clear; }

cmd_eject() {
  cmd_down
  say "Ejetando $VOL em 2s..."
  ( cd / || exit 0; nohup sh -c "sleep 2; /usr/sbin/diskutil eject '$VOL' >/tmp/dlab-eject.log 2>&1" </dev/null >/dev/null 2>&1 & )
}

cmd_doctor() {
  cmd_status
  echo "── Diagnóstico ─────────────────────────────"
  [ -x "$BIN" ] && echo "✓ binário: $("$BIN" --version 2>/dev/null | tail -1)" || echo "✗ binário ausente"
  [ -f "$ROOT/.metadata_never_index" ] && echo "✓ Spotlight desativado na pasta" || echo "• Spotlight pode indexar os modelos (crie .metadata_never_index)"
  diskutil info "$VOL" 2>/dev/null | egrep 'File System Personality|Protocol' | sed 's/^ */• /'
  pgrep -x Ollama >/dev/null && echo "✗ app Ollama do /Applications rodando (conflito)" || echo "✓ sem app Ollama conflitante"
  [ -d "$HOME/.ollama/models" ] && echo "• existe ~/.ollama/models no disco interno ($(du -sh "$HOME/.ollama/models" | cut -f1)) — pode apagar" || echo "✓ nenhum modelo no disco interno"
}

case "$1" in
  abrir|open)      cmd_abrir ;;
  start)           cmd_start ;;
  stop)            cmd_stop ;;
  restart)         cmd_restart ;;
  status|"")       cmd_status ;;
  unload)          cmd_unload "$2" ;;
  warm)            cmd_warm "$2" ;;
  pull)            ssd_ok; api_up || cmd_start; "$BIN" pull "$2" ;;
  rm)              ssd_ok; "$BIN" rm "$2" ;;
  list)            ssd_ok; "$BIN" list ;;
  ps)              ssd_ok; "$BIN" ps ;;
  purge)           cmd_purge ;;
  painel)          cmd_painel ;;
  painel-stop)     cmd_painel_stop ;;
  down)            cmd_down ;;
  mem-clear)       mem_clear ;;
  eject)           cmd_eject ;;
  logs)            tail -n "${2:-80}" "$LOGS/ollama.log" ;;
  doctor)          cmd_doctor ;;
  *) sed -n '6,31p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
