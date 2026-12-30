#!/usr/bin/env python3
# HyperChat Ollama: servidor local do painel
# Dostoiewsky Carvalho | DostoLab Tecnologia LTDA | https://dostolab.com.br
# Licença: veja o arquivo LICENSE
# ─────────────────────────────────────────────────────────────
# painel.py — servidor local do HyperChat (só biblioteca padrão)
#
#  • Serve o chat/painel em http://127.0.0.1:11500
#  • Expõe /api/ctl/* para os botões: iniciar, parar, reiniciar,
#    descarregar/pré-carregar modelo, liberar memória, baixar/apagar
#    modelo, ajustes (config.env), logs, encerrar e ejetar o SSD.
#  • O chat conversa direto com o Ollama (127.0.0.1:11434).
#
# Compatível com o Python 3.9 que vem no macOS (/usr/bin/python3).
# Só aceita conexões locais e exige o cabeçalho X-DLab em POST.
# ─────────────────────────────────────────────────────────────
import json
import os
import re
import shutil
import subprocess
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

SCRIPTS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(SCRIPTS)
PAINEL_DIR = os.path.join(ROOT, "painel")
CONF = os.path.join(ROOT, "config.env")
DLAB = os.path.join(SCRIPTS, "dlab.sh")
LOGS = os.path.join(ROOT, "logs")
RUN = os.path.join(ROOT, "run")
MEM_DIR = os.path.join(ROOT, "memoria")
MEM_JSON = os.path.join(MEM_DIR, "sessao.json")
MEM_MD = os.path.join(MEM_DIR, "sessao.md")
MEM_MAX = 60          # fatos guardados (os mais antigos saem primeiro)
MEM_LOCK = threading.Lock()


# ── Memória de sessão ────────────────────────────────────────
# Fatos importantes da conversa atual, gravados no SSD (memoria/sessao.json)
# e injetados no system prompt. Apagada ao limpar a conversa ou encerrar tudo.
def _norm(t):
    return re.sub(r"[^a-z0-9à-ú ]", "", t.lower()).strip()


def mem_load():
    try:
        with open(MEM_JSON, encoding="utf-8") as f:
            return json.load(f)
    except (FileNotFoundError, ValueError):
        return {"criada": None, "atualizada": None, "fatos": []}


def mem_save(m):
    os.makedirs(MEM_DIR, exist_ok=True)
    now = time.strftime("%Y-%m-%d %H:%M:%S")
    m["criada"] = m.get("criada") or now
    m["atualizada"] = now
    m["fatos"] = m["fatos"][-MEM_MAX:]
    tmp = MEM_JSON + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(m, f, ensure_ascii=False, indent=1)
    os.replace(tmp, MEM_JSON)
    # versão legível para abrir no Finder
    with open(MEM_MD, "w", encoding="utf-8") as f:
        f.write("# Memória da sessão — HyperChat\n\n")
        f.write("Criada: %s · atualizada: %s\n" % (m["criada"], m["atualizada"]))
        f.write("Apagada automaticamente ao limpar a conversa ou encerrar tudo.\n\n")
        for x in m["fatos"]:
            f.write("- %s  _(%s, %s)_\n" % (x["texto"], x.get("origem", "auto"), x.get("modelo", "")))


def mem_clear():
    for fn in (MEM_JSON, MEM_MD):
        try:
            os.remove(fn)
        except FileNotFoundError:
            pass
BIN = os.path.join(ROOT, "bin", "ollama")

# Chaves que o painel pode editar e a validação de cada uma
EDITABLE = {
    "OLLAMA_KEEP_ALIVE": r"^(-1|0|\d+[smh]?)$",
    "OLLAMA_CONTEXT_LENGTH": r"^(2048|4096|8192|12288|16384|24576|32768|65536|131072)$",
    "OLLAMA_FLASH_ATTENTION": r"^[01]$",
    "OLLAMA_KV_CACHE_TYPE": r"^(f16|q8_0|q4_0)$",
    "OLLAMA_MAX_LOADED_MODELS": r"^[1-3]$",
    "OLLAMA_NUM_PARALLEL": r"^[1-4]$",
}


def read_config():
    cfg = {}
    try:
        with open(CONF, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                cfg[k.strip()] = v.strip()
    except FileNotFoundError:
        pass
    return cfg


CFG = read_config()
PORT = int(CFG.get("PAINEL_PORT", "11500"))
OLLAMA = "http://" + CFG.get("OLLAMA_HOST", "127.0.0.1:11434")
ALLOWED_HOSTS = {"127.0.0.1:%d" % PORT, "localhost:%d" % PORT}


def write_config(updates):
    """Atualiza chaves no config.env preservando comentários e ordem."""
    with open(CONF, encoding="utf-8") as f:
        lines = f.readlines()
    seen = set()
    for i, line in enumerate(lines):
        s = line.strip()
        if s and not s.startswith("#") and "=" in s:
            k = s.split("=", 1)[0].strip()
            if k in updates:
                lines[i] = "%s=%s\n" % (k, updates[k])
                seen.add(k)
    for k, v in updates.items():
        if k not in seen:
            lines.append("%s=%s\n" % (k, v))
    tmp = CONF + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.writelines(lines)
    os.replace(tmp, CONF)


# ── Ollama HTTP ──────────────────────────────────────────────
def ollama_get(path, timeout=2.5):
    try:
        with urllib.request.urlopen(OLLAMA + path, timeout=timeout) as r:
            return json.loads(r.read().decode())
    except Exception:
        return None


def ollama_req(path, payload, method="POST", timeout=30):
    req = urllib.request.Request(
        OLLAMA + path,
        data=json.dumps(payload).encode(),
        method=method,
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read().decode()


# ── Métricas do Mac ──────────────────────────────────────────
def sh(cmd, timeout=5):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout).stdout
    except Exception:
        return ""


_mem_total = None
_models_size = {"t": 0, "v": 0}


def mem_info():
    global _mem_total
    if _mem_total is None:
        try:
            _mem_total = int(sh(["/usr/sbin/sysctl", "-n", "hw.memsize"]).strip())
        except ValueError:
            _mem_total = 0
    out = {"total": _mem_total}
    vm = sh(["/usr/bin/vm_stat"])
    m = re.search(r"page size of (\d+)", vm)
    page = int(m.group(1)) if m else 16384

    def pages(label):
        mm = re.search(label + r":\s+(\d+)", vm)
        return int(mm.group(1)) if mm else 0

    wired = pages("Pages wired down")
    active = pages("Pages active")
    compressed = pages("Pages occupied by compressor")
    purgeable = pages("Pages purgeable")
    inactive = pages("Pages inactive")
    out["used"] = (wired + active + compressed - purgeable) * page
    out["cached"] = (inactive + purgeable) * page
    mp = sh(["/usr/bin/memory_pressure", "-Q"], timeout=4)
    m = re.search(r"free percentage:\s*(\d+)%", mp)
    out["free_pct"] = int(m.group(1)) if m else None
    # "usada" coerente com a pressão de memória do macOS (o que o sistema não consegue liberar)
    if out["free_pct"] is not None and _mem_total:
        out["used"] = int(_mem_total * (100 - out["free_pct"]) / 100)
    sw = sh(["/usr/sbin/sysctl", "-n", "vm.swapusage"])
    m = re.search(r"used = ([\d.]+)M", sw)
    out["swap_mb"] = float(m.group(1)) if m else 0.0
    # RAM residente dos processos do Ollama deste SSD
    rss = 0
    for line in sh(["/bin/ps", "-axo", "rss=,command="]).splitlines():
        parts = line.strip().split(None, 1)
        if len(parts) == 2 and BIN in parts[1]:
            try:
                rss += int(parts[0]) * 1024
            except ValueError:
                pass
    out["ollama_rss"] = rss
    return out


def dir_size(path):
    total = 0
    for dp, _, files in os.walk(path):
        for f in files:
            try:
                total += os.path.getsize(os.path.join(dp, f))
            except OSError:
                pass
    return total


def disk_info():
    try:
        du = shutil.disk_usage(ROOT)
    except OSError:
        return None
    now = time.time()
    if now - _models_size["t"] > 30:
        _models_size["v"] = dir_size(os.path.join(ROOT, "models"))
        _models_size["t"] = now
    parts = ROOT.split("/")
    return {
        "total": du.total, "free": du.free, "used": du.used,
        "models": _models_size["v"],
        "volume": parts[2] if len(parts) > 2 and parts[1] == "Volumes" else ROOT,
        "root": ROOT,
    }


def read_pid(name):
    try:
        with open(os.path.join(RUN, name)) as f:
            return int(f.read().strip())
    except Exception:
        return None


# ── Download de modelos em segundo plano ─────────────────────
PULL = {"model": None, "status": "", "completed": 0, "total": 0, "done": True, "error": None}
PULL_LOCK = threading.Lock()


def pull_worker(model):
    try:
        req = urllib.request.Request(
            OLLAMA + "/api/pull", data=json.dumps({"model": model, "stream": True}).encode(),
            headers={"Content-Type": "application/json"}, method="POST")
        with urllib.request.urlopen(req, timeout=None) as r:
            for raw in r:
                try:
                    j = json.loads(raw.decode())
                except ValueError:
                    continue
                with PULL_LOCK:
                    if j.get("error"):
                        PULL["error"] = j["error"]
                    PULL["status"] = j.get("status", PULL["status"])
                    if "total" in j:
                        PULL["total"] = j.get("total") or 0
                        PULL["completed"] = j.get("completed") or 0
        with PULL_LOCK:
            PULL["done"] = True
            if not PULL["error"]:
                PULL["status"] = "concluído"
    except Exception as e:  # noqa: BLE001
        with PULL_LOCK:
            PULL["done"] = True
            PULL["error"] = str(e)
    _models_size["t"] = 0


# ── Execução do dlab.sh ──────────────────────────────────────
ACTION_LOCK = threading.Lock()
BUSY = {"action": None, "since": 0}


def run_dlab(*args, timeout=320):
    p = subprocess.run(["/bin/bash", DLAB] + list(args), capture_output=True, text=True,
                       timeout=timeout, cwd=ROOT)
    return p.returncode, (p.stdout + p.stderr).strip()


def status_payload():
    ver = ollama_get("/api/version", 1.5)
    up = ver is not None
    ps = ollama_get("/api/ps") if up else None
    tags = ollama_get("/api/tags") if up else None
    started = read_pid("ollama.started")
    with PULL_LOCK:
        pull = dict(PULL)
    return {
        "ollama": {
            "up": up,
            "version": (ver or {}).get("version"),
            "pid": read_pid("ollama.pid"),
            "uptime": int(time.time() - started) if (up and started) else None,
            "url": OLLAMA,
        },
        "loaded": (ps or {}).get("models", []),
        "installed": (tags or {}).get("models", []),
        "mem": mem_info(),
        "disk": disk_info(),
        "pull": pull,
        "busy": BUSY["action"],
        "config": read_config(),
        "binary": os.path.exists(BIN),
    }


class Handler(BaseHTTPRequestHandler):
    server_version = "DostoLabPainel/1.0"

    def log_message(self, fmt, *args):  # silencioso (log só de erros)
        pass

    # segurança: só localhost (evita DNS rebinding) + cabeçalho custom em POST
    def _guard(self, post=False):
        if self.headers.get("Host", "") not in ALLOWED_HOSTS:
            self.send_error(403, "host não permitido")
            return False
        if post and self.headers.get("X-DLab") != "1":
            self.send_error(403, "cabeçalho X-DLab ausente")
            return False
        return True

    def _json(self, obj, code=200):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _body(self):
        n = int(self.headers.get("Content-Length") or 0)
        if not n:
            return {}
        try:
            return json.loads(self.rfile.read(n).decode())
        except ValueError:
            return {}

    def _static(self, rel):
        rel = rel.lstrip("/") or "index.html"
        path = os.path.normpath(os.path.join(PAINEL_DIR, rel))
        if not path.startswith(PAINEL_DIR) or not os.path.isfile(path):
            self.send_error(404)
            return
        ctype = {
            ".html": "text/html; charset=utf-8", ".js": "application/javascript",
            ".css": "text/css", ".woff2": "font/woff2", ".woff": "font/woff",
            ".ttf": "font/ttf", ".svg": "image/svg+xml", ".png": "image/png",
            ".md": "text/markdown; charset=utf-8",
        }.get(os.path.splitext(path)[1].lower(), "application/octet-stream")
        with open(path, "rb") as f:
            data = f.read()
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-cache" if path.endswith(".html") else "max-age=86400")
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if not self._guard():
            return
        u = urlparse(self.path)
        if u.path == "/api/ctl/ping":
            return self._json({"ok": True, "root": ROOT})
        if u.path == "/api/ctl/status":
            return self._json(status_payload())
        if u.path == "/api/ctl/logs":
            n = int(parse_qs(u.query).get("n", ["200"])[0])
            which = parse_qs(u.query).get("f", ["ollama"])[0]
            fn = {"ollama": "ollama.log", "painel": "painel.log"}.get(which, "ollama.log")
            try:
                with open(os.path.join(LOGS, fn), encoding="utf-8", errors="replace") as f:
                    lines = f.readlines()[-max(10, min(n, 2000)):]
            except FileNotFoundError:
                lines = []
            return self._json({"lines": [l.rstrip("\n") for l in lines]})
        if u.path == "/api/ctl/config":
            return self._json({"config": read_config(), "editable": list(EDITABLE)})
        if u.path == "/api/mem":
            with MEM_LOCK:
                return self._json(mem_load())
        return self._static(u.path)

    def do_POST(self):
        if not self._guard(post=True):
            return
        u = urlparse(self.path)
        body = self._body()
        model = str(body.get("model", "")).strip()
        if model and not re.match(r"^[A-Za-z0-9._:/\-]+$", model):
            return self._json({"ok": False, "msg": "nome de modelo inválido"}, 400)

        if u.path == "/api/ctl/action":
            action = body.get("action")
            simple = {"start", "stop", "restart", "unload", "warm", "purge"}
            deferred = {"down", "eject"}
            if action in deferred:
                # responde antes: o próprio painel será encerrado
                self._json({"ok": True, "msg": "Encerrando..." if action == "down" else "Ejetando o SSD..."})
                threading.Timer(0.6, lambda: run_dlab(action)).start()
                return
            if action not in simple:
                return self._json({"ok": False, "msg": "ação desconhecida"}, 400)
            if not ACTION_LOCK.acquire(blocking=False):
                return self._json({"ok": False, "msg": "Aguarde: '%s' em andamento" % BUSY["action"]}, 409)
            try:
                BUSY["action"], BUSY["since"] = action, time.time()
                args = [action] + ([model] if model and action in ("unload", "warm") else [])
                code, out = run_dlab(*args)
                return self._json({"ok": code == 0, "msg": out.replace("[dlab] ", "")})
            except subprocess.TimeoutExpired:
                return self._json({"ok": False, "msg": "tempo esgotado"}, 504)
            finally:
                BUSY["action"] = None
                ACTION_LOCK.release()

        if u.path == "/api/ctl/pull":
            if not model:
                return self._json({"ok": False, "msg": "informe o modelo"}, 400)
            with PULL_LOCK:
                if not PULL["done"]:
                    return self._json({"ok": False, "msg": "já baixando %s" % PULL["model"]}, 409)
                PULL.update(model=model, status="iniciando", completed=0, total=0, done=False, error=None)
            threading.Thread(target=pull_worker, args=(model,), daemon=True).start()
            return self._json({"ok": True, "msg": "Download iniciado: " + model})

        if u.path == "/api/ctl/delete":
            if not model:
                return self._json({"ok": False, "msg": "informe o modelo"}, 400)
            try:
                ollama_req("/api/delete", {"model": model}, method="DELETE")
                _models_size["t"] = 0
                return self._json({"ok": True, "msg": "Removido do SSD: " + model})
            except Exception as e:  # noqa: BLE001
                return self._json({"ok": False, "msg": str(e)}, 500)

        if u.path == "/api/ctl/config":
            updates = {}
            for k, v in (body.get("config") or {}).items():
                v = str(v).strip()
                if k in EDITABLE and re.match(EDITABLE[k], v):
                    updates[k] = v
                elif k in EDITABLE:
                    return self._json({"ok": False, "msg": "valor inválido para %s: %s" % (k, v)}, 400)
            if updates:
                write_config(updates)
            msg = "Ajustes salvos."
            if body.get("restart"):
                code, out = run_dlab("restart")
                msg += " " + out.replace("[dlab] ", "")
            return self._json({"ok": True, "msg": msg, "config": read_config()})

        if u.path == "/api/mem":
            op = body.get("op")
            with MEM_LOCK:
                m = mem_load()
                if op == "add":
                    known = {_norm(x["texto"]) for x in m["fatos"]}
                    added = []
                    for t in (body.get("fatos") or [])[:12]:
                        t = str(t).strip().strip("-• ")[:300]
                        if len(t) < 4 or _norm(t) in known:
                            continue
                        known.add(_norm(t))
                        item = {"id": "%x%04x" % (int(time.time() * 1000), len(m["fatos"]) & 0xFFFF),
                                "texto": t, "origem": body.get("origem", "auto"),
                                "modelo": str(body.get("modelo", ""))[:40], "ts": int(time.time())}
                        m["fatos"].append(item)
                        added.append(item)
                    if added:
                        mem_save(m)
                    return self._json({"ok": True, "added": added, "fatos": m["fatos"]})
                if op == "del":
                    m["fatos"] = [x for x in m["fatos"] if x["id"] != body.get("id")]
                    mem_save(m) if m["fatos"] else mem_clear()
                    return self._json({"ok": True, "fatos": m["fatos"]})
                if op == "clear":
                    mem_clear()
                    return self._json({"ok": True, "fatos": []})
            return self._json({"ok": False, "msg": "op inválida"}, 400)

        return self._json({"ok": False, "msg": "rota desconhecida"}, 404)


def main():
    os.makedirs(LOGS, exist_ok=True)
    srv = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    srv.daemon_threads = True
    print("[painel] %s  →  http://127.0.0.1:%d" % (time.strftime("%F %T"), PORT), flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
