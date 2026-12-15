#!/usr/bin/env python3
"""Chronicles: local web control for AzerothCore (Linux, Python 3.9+, tmux)."""
import argparse
import base64
import hmac
import ipaddress
import json
import os
import secrets
import stat
import shlex
import shutil
import ssl
import subprocess
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

NAMES = ("authserver", "worldserver")
SOCKET = "chronicles-game"
LOCKS = {name: threading.Lock() for name in NAMES}
BIN = None
PASSWORD = b""
PORT = 8090
BIND = "0.0.0.0"
SCHEME = "http"
PASSWORD_FILE = Path.home() / ".config/wot-panel/admin.password"
LAN_NETWORKS = tuple(ipaddress.IPv4Network(n) for n in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "127.0.0.0/8", "100.64.0.0/10"))


def lan_address(value):
    try:
        return any(ipaddress.IPv4Address(value) in network for network in LAN_NETWORKS)
    except ValueError:
        return False


def interface_addresses():
    addresses = {"127.0.0.1"}
    result = run(["hostname", "-I"])
    if result.returncode == 0:
        for value in result.stdout.split():
            try:
                address = ipaddress.IPv4Address(value)
            except ValueError:
                continue
            if SCHEME == "https" or lan_address(str(address)):
                addresses.add(str(address))
    return addresses


def allowed_hosts():
    addresses = interface_addresses() if BIND == "0.0.0.0" else {BIND}
    hosts = {f"{address}:{PORT}" for address in addresses}
    if "127.0.0.1" in addresses:
        hosts.add(f"localhost:{PORT}")
    if (SCHEME == "http" and PORT == 80) or (SCHEME == "https" and PORT == 443):
        hosts.update({host.rsplit(":", 1)[0] for host in list(hosts)})
    return hosts


class PanelError(Exception):
    pass


def load_password(path):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    try:
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    except FileExistsError:
        pass
    else:
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            stream.write(secrets.token_urlsafe(24) + "\n")
        print(f"Создан файл пароля: {path}", flush=True)
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "r", encoding="utf-8") as stream:
        info = os.fstat(stream.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
            raise PanelError(f"Файл пароля должен принадлежать текущему пользователю и иметь права 600: {path}")
        password = stream.read(1025).rstrip("\r\n")
    if not 12 <= len(password) <= 256 or not all(char.isprintable() for char in password):
        raise PanelError("Пароль в файле должен содержать 12–256 печатных символов")
    return password.encode("utf-8")


def run(args, timeout=8):
    try:
        return subprocess.run(args, text=True, encoding="utf-8", errors="replace",
                              capture_output=True, timeout=timeout, check=False)
    except (OSError, subprocess.TimeoutExpired) as exc:
        raise PanelError(str(exc)) from exc


def tmux(*args, required=True):
    result = run(["tmux", "-L", SOCKET, "-f", "/dev/null", *args])
    if required and result.returncode:
        raise PanelError(result.stderr.strip() or "Ошибка tmux")
    return result


def target(name):
    return "=chronicles-" + name + ":0.0"


def pane(name):
    # display-message can succeed with empty fields when a target is missing.
    # List existing panes and match the exact session, window and pane.
    result = tmux("list-panes", "-a", "-F",
                  "#{session_name}|#{window_index}|#{pane_index}|#{?pane_dead,1,0}|#{pane_pid}",
                  required=False)
    if result.returncode:
        error = result.stderr.strip()
        if "no server running" in error or "no sessions" in error or (
                "error connecting to" in error and "No such file or directory" in error):
            return None
        raise PanelError("Ошибка tmux: " + (error or str(result.returncode)))
    session = "chronicles-" + name
    for line in result.stdout.splitlines():
        fields = line.split("|")
        if not fields or fields[0] != session:
            continue
        if len(fields) != 5:
            raise PanelError("Некорректный ответ tmux: " + repr(line))
        if fields[1:3] != ["0", "0"]:
            continue
        if fields[3] == "1":
            return True, 0  # a dead pane may no longer have a PID
        if fields[3] == "0" and fields[4].isdigit() and int(fields[4]) > 0:
            return False, int(fields[4])
        raise PanelError("Некорректное состояние tmux: " + repr(line))
    return None


def external(name):
    result = run(["pgrep", "-x", name])
    if result.returncode not in (0, 1):
        raise PanelError("Ошибка проверки процессов: " + result.stderr.strip())
    return result.returncode == 0


def state(name):
    info = pane(name)
    if info and not info[0]:
        # Verify the pane really contains the game executable, not a shell.
        try:
            exe = Path(os.readlink("/proc/%d/exe" % info[1]))
            if exe.name == name or exe.name == name + " (deleted)":
                return "running"
        except OSError:
            pass
        return "starting"
    return "external" if external(name) else "stopped"


def start(name):
    status = state(name)
    if status in ("running", "starting"):
        raise PanelError("Сервер уже запущен или запускается")
    if status == "external":
        raise PanelError("Сервер запущен вне панели. Остановите его штатным способом.")
    binary = BIN / name
    if not binary.is_file() or not os.access(binary, os.X_OK):
        raise PanelError("Исполняемый файл не найден: " + str(binary))
    if pane(name) is None:
        # Create a temporary pane to set remain-on-exit before launching the game.
        tmux("new-session", "-d", "-s", "chronicles-" + name,
             "-x", "150", "-y", "42", "-c", str(BIN), "sleep 3600")
        try:
            tmux("set-option", "-w", "-t", target(name), "remain-on-exit", "on")
        except PanelError:
            tmux("kill-session", "-t", "chronicles-" + name, required=False)
            raise
    try:
        tmux("respawn-pane", "-k", "-t", target(name), "-c", str(BIN),
             "exec " + shlex.quote(str(binary)))
    except PanelError:
        tmux("kill-session", "-t", "chronicles-" + name, required=False)
        raise
    for _ in range(30):
        status = state(name)
        if status == "running":
            return "Процесс запущен. Готовность смотрите в консоли."
        if status == "stopped":
            raise PanelError("Процесс завершился при запуске. Проверьте консоль.")
        time.sleep(0.1)
    raise PanelError("Запуск не подтверждён. Проверьте консоль.")


def send_command(command):
    if state("worldserver") != "running":
        raise PanelError("WorldServer не запущен через панель")
    if not isinstance(command, str) or not 1 <= len(command.strip()) <= 500:
        raise PanelError("Введите команду длиной до 500 символов")
    if not all(char.isprintable() for char in command):
        raise PanelError("Управляющие символы запрещены")
    t = target("worldserver")
    tmux("send-keys", "-t", t, "C-u")
    tmux("send-keys", "-t", t, "-l", "--", command.strip())
    tmux("send-keys", "-t", t, "Enter")


def stop(name):
    status = state(name)
    if status == "stopped":
        return "Сервер уже остановлен."
    if status != "running":
        raise PanelError("Сервер не управляется панелью или ещё запускается")
    if name == "worldserver":
        send_command("server shutdown 1")
    else:
        tmux("send-keys", "-t", target(name), "C-c")
    deadline = time.monotonic() + 60
    while time.monotonic() < deadline:
        if state(name) == "stopped":
            return "Сервер остановлен."
        time.sleep(0.5)
    raise PanelError("Остановка не подтверждена за 60 секунд; принудительно процесс не убит.")


def console(name):
    if pane(name) is None:
        return "Консоль появится после запуска через панель."
    result = tmux("capture-pane", "-p", "-J", "-S", "-500",
                  "-t", target(name))
    return result.stdout[-64000:].rstrip()


def action(name, operation, command=None):
    if name not in NAMES:
        raise PanelError("Неизвестный сервер")
    if not LOCKS[name].acquire(blocking=False):
        raise PanelError("Операция уже выполняется")
    try:
        if operation == "start":
            return start(name)
        if operation == "stop":
            return stop(name)
        if operation == "restart":
            stop(name)
            return start(name)
        if operation == "command" and name == "worldserver":
            send_command(command)
            return "Команда отправлена."
        raise PanelError("Неизвестная операция")
    finally:
        LOCKS[name].release()


HTML = """<!DOCTYPE html>
<html lang="ru"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Chronicles — сервер</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#14171c;color:#e4e7eb;font:15px system-ui,sans-serif}
main{max-width:1100px;margin:auto;padding:28px 20px}header{display:flex;justify-content:space-between;align-items:center;margin-bottom:24px;gap:12px}
h1{font-size:24px;margin:0}small,.muted{color:#9da7b6}section{background:#1d222a;border:1px solid #303845;border-radius:9px;padding:18px}
.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(260px,1fr));gap:14px;margin-bottom:18px}
h2{font-size:16px;margin:0 0 14px}.status{font-size:14px;margin-left:8px;color:#9da7b6}.running{color:#72d49a}.external,.starting{color:#e9bf78}.stopped{color:#f09292}
.buttons,.tabs,.command{display:flex;gap:8px;flex-wrap:wrap}button,input{font:inherit;border:1px solid #46515f;border-radius:5px;padding:8px 12px;background:#262d36;color:#e4e7eb}
button{cursor:pointer}button:hover:not(:disabled){background:#374351}button:disabled{opacity:.4;cursor:default}.start{color:#8de1ac}.stop{color:#ffaaaa}.active{border-color:#84aefb;color:#b2ccff}
pre{height:440px;overflow:auto;background:#0d1014;border:1px solid #303845;padding:14px;font:13px/1.45 monospace;white-space:pre-wrap;overflow-wrap:anywhere;color:#cdd7e2;margin:12px 0}
input{flex:1;min-width:160px;background:#14171c}.message{min-height:24px;margin:10px 0;color:#c4d7f5;white-space:pre-wrap}.error{color:#ffabab}
@media(max-width:600px){main{padding:16px}pre{height:55vh}}
</style></head><body><main>
<header><div><h1>Хроники Азерота</h1><small>Управление игровым сервером</small></div><small id="connection">Подключение…</small></header>
<div class="cards">
<section><h2>AuthServer <span class="status" id="authserver-state">—</span></h2><div class="buttons" data-server="authserver">
<button class="start" data-op="start">▶ Запуск</button><button class="stop" data-op="stop">■ Стоп</button><button data-op="restart">↻ Перезапуск</button></div></section>
<section><h2>WorldServer <span class="status" id="worldserver-state">—</span></h2><div class="buttons" data-server="worldserver">
<button class="start" data-op="start">▶ Запуск</button><button class="stop" data-op="stop">■ Стоп</button><button data-op="restart">↻ Перезапуск</button></div></section>
</div>
<section><h2>Консоль</h2><div class="tabs">
<button data-tab="worldserver" class="active">WorldServer</button><button data-tab="authserver">AuthServer</button>
<button id="follow" class="active">Автопрокрутка</button></div>
<pre id="console">Загрузка…</pre>
<form id="command" class="command"><input id="input" maxlength="500" placeholder="server info" autocomplete="off" aria-label="Команда WorldServer"><button type="submit" id="send">Отправить</button><button type="button" id="reload">reload ale</button></form>
<div id="message" class="message" role="status"></div>
<small>Статус обозначает наличие процесса, не готовность к входу игроков.</small></section>
</main><script>
const $=id=>document.getElementById(id);
let selected="worldserver",follow=true,states={},busy=new Set(),polling=false;
const labels={running:"Запущен",stopped:"Остановлен",external:"Вне панели",starting:"Запускается"};
function render(){
  for(const [name,status] of Object.entries(states)){
    const el=$(name+"-state");el.textContent=labels[status]||status;el.className="status "+status;
  }
  document.querySelectorAll("[data-server]").forEach(group=>{
    const name=group.dataset.server,status=states[name];
    group.querySelectorAll("button").forEach(b=>{
      b.disabled=busy.has(name)||(b.dataset.op==="start"?status!=="stopped":status!=="running");
    });
  });
  const disabled=selected!=="worldserver"||states.worldserver!=="running"||busy.has("worldserver");
  for(const id of ["input","send","reload"])$(id).disabled=disabled;
}
function message(text,error=false){$("message").textContent=text;$("message").className="message"+(error?" error":"");}
async function request(url,body){
  const options=body?{method:"POST",headers:{"Content-Type":"application/json","X-Panel-Request":"1"},body:JSON.stringify(body)}:{};
  const response=await fetch(url,{...options,cache:"no-store"});
  const data=await response.json();if(!response.ok)throw Error(data.error||"Ошибка запроса");return data;
}
async function refresh(){
  if(polling)return;polling=true;const tab=selected;
  try{
    const data=await request("/api/status?server="+tab);states=data.states;
    $("connection").textContent="Подключено";render();
    if(tab===selected&&$("console").textContent!==data.console){
      $("console").textContent=data.console;
      if(follow)$("console").scrollTop=$("console").scrollHeight;
    }
  }catch(e){$("connection").textContent="Нет связи";states={};render();message(e.message,true);}
  finally{polling=false;}
}
async function operate(name,op,command){
  if(busy.has(name))return;busy.add(name);render();message("Выполняется…");
  try{const data=await request("/api/action",{server:name,operation:op,command});message(data.message);}
  catch(e){message(e.message,true);}
  finally{busy.delete(name);await refresh();render();}
}
document.querySelectorAll("[data-op]").forEach(b=>b.onclick=()=>{
  const op=b.dataset.op,name=b.closest("[data-server]").dataset.server;
  if(op==="start"||confirm((op==="stop"?"Остановить ":"Перезапустить ")+name+"?"))operate(name,op);
});
document.querySelectorAll("[data-tab]").forEach(b=>b.onclick=()=>{
  selected=b.dataset.tab;document.querySelectorAll("[data-tab]").forEach(x=>x.classList.toggle("active",x===b));
  $("console").textContent="Загрузка…";render();refresh();
});
$("follow").onclick=()=>{follow=!follow;$("follow").classList.toggle("active",follow);};
$("command").onsubmit=e=>{e.preventDefault();const value=$("input").value.trim();if(value){$("input").value="";operate("worldserver","command",value);}};
$("reload").onclick=()=>operate("worldserver","command","reload ale");
render();refresh();setInterval(refresh,2000);
</script></body></html>"""


class Handler(BaseHTTPRequestHandler):
    def setup(self):
        super().setup()
        self.connection.settimeout(10)

    def log_message(self, fmt, *args):
        # Do not log commands, credentials or request bodies.
        return

    def response(self, status, content, mime="application/json; charset=utf-8", auth=False):
        if not isinstance(content, bytes):
            content = json.dumps(content, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(content)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Content-Security-Policy", "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'")
        if auth:
            self.send_header("WWW-Authenticate", 'Basic realm="Chronicles", charset="UTF-8"')
        self.end_headers()
        self.wfile.write(content)

    def authorized(self):
        if SCHEME == "http" and not lan_address(self.client_address[0]):
            self.response(403, {"error": "HTTP доступен только из локальной сети/VPN"})
            return False
        if self.headers.get("Host") not in allowed_hosts():
            self.response(403, {"error": "Недопустимый Host"})
            return False
        supplied = self.headers.get("Authorization", "")
        try:
            decoded = base64.b64decode(supplied[6:], validate=True) if supplied.startswith("Basic ") else b""
        except ValueError:
            decoded = b""
        if not hmac.compare_digest(decoded, b"admin:" + PASSWORD):
            self.response(401, {"error": "Требуется авторизация"}, auth=True)
            return False
        return True

    def do_GET(self):
        if not self.authorized():
            return
        if self.path == "/":
            self.response(200, HTML.encode("utf-8"), "text/html; charset=utf-8")
            return
        prefix = "/api/status?server="
        if self.path.startswith(prefix) and self.path[len(prefix):] in NAMES:
            try:
                self.response(200, {"states": {n: state(n) for n in NAMES},
                                    "console": console(self.path[len(prefix):])})
            except PanelError as exc:
                self.response(503, {"error": str(exc)})
            return
        self.response(404, {"error": "Не найдено"})

    def do_POST(self):
        if not self.authorized():
            return
        if self.path != "/api/action":
            self.response(404, {"error": "Не найдено"})
            return
        if self.headers.get("X-Panel-Request") != "1" or self.headers.get_content_type() != "application/json":
            self.response(403, {"error": "Недопустимый запрос"})
            return
        origin = self.headers.get("Origin")
        if origin and origin not in {f"{SCHEME}://{host}" for host in allowed_hosts()}:
            self.response(403, {"error": "Недопустимый Origin"})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if not 1 <= length <= 4096:
                raise ValueError()
            body = json.loads(self.rfile.read(length))
            if not isinstance(body, dict) or not isinstance(body.get("server"), str) or not isinstance(body.get("operation"), str):
                raise ValueError()
        except (ValueError, UnicodeError):
            self.response(400, {"error": "Некорректный JSON"})
            return
        try:
            result = action(body["server"], body["operation"], body.get("command"))
            self.response(200, {"message": result})
        except PanelError as exc:
            self.response(409, {"error": str(exc)})


def main():
    global BIN, PASSWORD, PORT, BIND, SCHEME
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin", type=Path, default=Path.home() / "azerothcore/env/dist/bin")
    parser.add_argument("--port", type=int, default=8090)
    parser.add_argument("--bind", default="0.0.0.0", help="IPv4 address (default: all interfaces; HTTP LAN only)")
    parser.add_argument("--tls-cert", type=Path, help="PEM TLS certificate (with chain if needed)")
    parser.add_argument("--tls-key", type=Path, help="PEM TLS private key")
    args = parser.parse_args()
    try:
        address = ipaddress.IPv4Address(args.bind)
        if address.is_multicast or address.is_reserved:
            raise ValueError("Specify an IPv4 address or 0.0.0.0")
    except ValueError as exc:
        parser.error(str(exc))
    if not 1 <= args.port <= 65535:
        parser.error("Port must be between 1 and 65535")
    if bool(args.tls_cert) != bool(args.tls_key):
        parser.error("--tls-cert and --tls-key must be used together")
    BIND = str(address)
    SCHEME = "https" if args.tls_cert else "http"
    if not address.is_loopback and SCHEME == "http":
        print("WARNING: HTTP exposes credentials to network observers; use a trusted LAN/VPN or TLS.", flush=True)
    if os.geteuid() == 0:
        parser.error("Запускайте от обычного пользователя AzerothCore, не root")
    for program in ("tmux", "pgrep"):
        if not shutil.which(program):
            parser.error("Установите " + program)
    BIN = args.bin.expanduser().resolve()
    if not BIN.is_dir():
        parser.error("Каталог AzerothCore не найден: " + str(BIN))
    PORT = args.port
    try:
        PASSWORD = load_password(PASSWORD_FILE)
        server = ThreadingHTTPServer((BIND, PORT), Handler)
    except (OSError, UnicodeError, PanelError) as exc:
        parser.exit(1, f"Ошибка запуска панели: {exc}\n")
    if args.tls_cert:
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.minimum_version = ssl.TLSVersion.TLSv1_2
        context.load_cert_chain(str(args.tls_cert), str(args.tls_key))
        server.socket = context.wrap_socket(server.socket, server_side=True)
    addresses = interface_addresses() if BIND == "0.0.0.0" else {BIND}
    for host in sorted(addresses):
        print(f"Панель: {SCHEME}://{host}:{PORT} (admin)", flush=True)
    print(f"Пароль: {PASSWORD_FILE}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
