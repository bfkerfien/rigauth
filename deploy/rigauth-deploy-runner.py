#!/usr/bin/env python3
import fcntl
import hashlib
import hmac
import json
import os
import subprocess
import threading
import time
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

REPO = Path(os.environ.get("RIGAUTH_REPO", "/opt/rigauth"))
BIND = os.environ.get("RIGAUTH_DEPLOY_BIND", "127.0.0.1")
PORT = int(os.environ.get("RIGAUTH_DEPLOY_PORT", "8765"))
SECRET = os.environ.get("RIGAUTH_DEPLOY_SECRET", "")
STATE_DIR = Path("/var/lib/rigauth-deployer")
LOG_DIR = Path("/var/log/rigauth-deploy")
LOCK_FILE = STATE_DIR / "deploy.lock"
STATE_FILE = STATE_DIR / "status.json"
ALLOWED = {
    "divine-reign": REPO / "deploy-divine-reign.sh",
    "exploration": REPO / "deploy-exploration.sh",
    "reactions": REPO / "deploy-reactions.sh",
}
state_lock = threading.Lock()
seen_signatures = {}

STATE_DIR.mkdir(parents=True, exist_ok=True)
LOG_DIR.mkdir(parents=True, exist_ok=True)


def read_state():
    try:
        return json.loads(STATE_FILE.read_text())
    except Exception:
        return {key: {"state": "idle", "script": key, "started_at": None, "finished_at": None,
                      "exit_code": None, "log": ""} for key in ALLOWED}


def write_state(state):
    tmp = STATE_FILE.with_suffix(".tmp")
    tmp.write_text(json.dumps(state, indent=2))
    os.replace(tmp, STATE_FILE)


def verify(handler, method, path, script):
    if not SECRET:
        return False
    timestamp = handler.headers.get("X-Rigauth-Timestamp", "")
    signature = handler.headers.get("X-Rigauth-Signature", "")
    try:
        issued = int(timestamp)
    except ValueError:
        return False
    if abs(int(time.time()) - issued) > 60:
        return False
    expected = hmac.new(SECRET.encode(), f"{timestamp}\n{method}\n{path}\n{script}".encode(),
                        hashlib.sha256).hexdigest()
    if not hmac.compare_digest(expected, signature):
        return False
    now = time.time()
    with state_lock:
        for sig, expiry in list(seen_signatures.items()):
            if expiry < now:
                seen_signatures.pop(sig, None)
        if signature in seen_signatures:
            return False
        seen_signatures[signature] = now + 120
    return True


def finish_job(script, process, log_handle, lock_handle):
    code = process.wait()
    log_handle.flush()
    log_handle.close()
    lock_handle.close()
    with state_lock:
        state = read_state()
        item = state.get(script, {})
        item.update({
            "state": "completed" if code == 0 else "failed",
            "finished_at": datetime.now(timezone.utc).isoformat(),
            "exit_code": code,
            "log": read_log(script),
        })
        state[script] = item
        write_state(state)


def read_log(script):
    path = LOG_DIR / f"{script}.log"
    try:
        with path.open("rb") as handle:
            handle.seek(max(0, path.stat().st_size - 8000))
            return handle.read().decode("utf-8", errors="replace")
    except FileNotFoundError:
        return ""


class Handler(BaseHTTPRequestHandler):
    server_version = "RigauthDeploy/1.0"

    def send_json(self, code, payload):
        body = json.dumps(payload).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        parsed = urlsplit(self.path)
        if parsed.path != "/run":
            return self.send_json(404, {"message": "Not found"})
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if length < 1 or length > 1024:
                return self.send_json(400, {"message": "Invalid request body"})
            body = json.loads(self.rfile.read(length))
            script = body.get("script", "")
        except Exception:
            return self.send_json(400, {"message": "Invalid JSON"})
        if script not in ALLOWED or not verify(self, "POST", "/run", script):
            return self.send_json(403, {"message": "Unauthorized or unsupported deployment"})
        script_path = ALLOWED[script]
        if not script_path.is_file():
            return self.send_json(503, {"message": "Deployment script is missing on the host"})

        lock_handle = open(LOCK_FILE, "a+")
        try:
            fcntl.flock(lock_handle.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            lock_handle.close()
            return self.send_json(409, {"message": "Another deployment is already running. Wait for it to finish."})

        log_handle = (LOG_DIR / f"{script}.log").open("ab", buffering=0)
        started = datetime.now(timezone.utc).isoformat()
        try:
            process = subprocess.Popen(
                ["/bin/bash", str(script_path)],
                cwd=str(REPO),
                stdin=subprocess.DEVNULL,
                stdout=log_handle,
                stderr=subprocess.STDOUT,
                start_new_session=True,
                pass_fds=(lock_handle.fileno(),),
                env={**os.environ, "PATH": "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"},
            )
        except Exception as exc:
            log_handle.close()
            lock_handle.close()
            return self.send_json(500, {"message": f"Could not start deployment: {exc}"})

        with state_lock:
            state = read_state()
            state[script] = {
                "state": "running", "script": script, "started_at": started,
                "finished_at": None, "exit_code": None, "log": "Deployment started.",
            }
            write_state(state)
        threading.Thread(target=finish_job, args=(script, process, log_handle, lock_handle), daemon=True).start()
        return self.send_json(202, {"state": "running", "script": script, "started_at": started})

    def do_GET(self):
        parsed = urlsplit(self.path)
        if parsed.path != "/status":
            return self.send_json(404, {"message": "Not found"})
        script = parse_qs(parsed.query).get("script", [""])[0]
        if script not in ALLOWED or not verify(self, "GET", self.path, script):
            return self.send_json(403, {"message": "Unauthorized or unsupported status request"})
        with state_lock:
            state = read_state()
            item = dict(state.get(script, {"state": "idle", "script": script}))
        item["log"] = read_log(script)
        return self.send_json(200, item)

    def log_message(self, fmt, *args):
        # Keep request data and signatures out of the service journal.
        return


if __name__ == "__main__":
    if not SECRET:
        raise SystemExit("RIGAUTH_DEPLOY_SECRET is required")
    ThreadingHTTPServer((BIND, PORT), Handler).serve_forever()
