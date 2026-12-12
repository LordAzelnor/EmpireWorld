#!/usr/bin/python3 -I
"""Déploie les commits de main sur le staging. Installer hors du dépôt, en root."""
import json
import os
import re
import subprocess
import tempfile
import time
from pathlib import Path
from urllib.error import URLError
from urllib.request import urlopen

APP = Path("/opt/empire-world")
STATE = Path("/var/lib/empire-staging-update")
WEB = Path("/srv/empire-world-web")
CADDY = Path("/etc/empire-world-web/Caddyfile")
EXPORTER = "/usr/local/libexec/empire-export-firefox"
ORIGIN = "http://127.0.0.1:8080"
GAME_ENTRY = b'''    vars game_release /jeu/0/
    @entry {
        path_regexp game_page ^(/|/jeu/?|/jeu/[0-9a-f]+(/(index[.]html)?)?)$
        expression `{http.request.uri.path} != {http.vars.game_release}`
    }
    header /jeu/*/ Cache-Control "no-store"
    header @entry Cache-Control "no-store"
    redir @entry {http.vars.game_release} 302'''


def run(*args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


def as_empire(*args, **kwargs):
    return run("runuser", "-u", "empire", "--", "env", "HOME=/var/lib/empire",
               "GIT_TERMINAL_PROMPT=0", *args, **kwargs)


def git(*args):
    return as_empire("git", "-C", APP, *args, stdout=subprocess.PIPE).stdout.strip()


def write_atomic(path, content):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        name = Path(tmp.name)
        try:
            os.fchmod(tmp.fileno(), 0o644)
            tmp.write(content)
            tmp.flush()
            os.fsync(tmp.fileno())
            os.replace(name, path)
        finally:
            name.unlink(missing_ok=True)


def healthy(build):
    try:
        with urlopen(ORIGIN + "/healthz", timeout=3) as response:
            info = json.load(response)
        return info.get("ok") is True and info.get("godot") is True and info.get("build") == build
    except (URLError, TimeoutError, ValueError):
        return False


def export_web(revision):
    dest = WEB / "jeu" / revision
    if dest.is_dir():
        return
    # Hors de /jeu pendant la compilation. Caddy ne voit que l'export complet.
    with tempfile.TemporaryDirectory(dir=WEB) as staging:
        os.chmod(staging, 0o711)
        output = Path(staging) / "export"
        run("install", "-d", "-m", "0755", "-o", "empire", "-g", "empire", output)
        as_empire(EXPORTER, revision, output)
        output.rename(dest)


def publish_web(revision):
    old = CADDY.read_bytes()
    route = f"/jeu/{revision}/"
    # Migre aussi les installations qui redirigeaient uniquement la racine du site.
    new = re.sub(rb'(?m)^    @entry path /\n    header @entry Cache-Control "no-store"\n'
                 rb'    redir @entry /jeu/[0-9a-f]+/ 302$', GAME_ENTRY, old)
    new, count = re.subn(rb"(?m)^    vars game_release /jeu/[0-9a-f]+/$",
                         b"    vars game_release " + route.encode(), new)
    if count != 1:
        raise RuntimeError("Redirection de staging introuvable ou ambiguë dans le Caddyfile")
    if old == new and web_ready(route):
        return
    try:
        write_atomic(CADDY, new)
        run("caddy", "validate", "--config", CADDY, "--adapter", "caddyfile")
        reload_web()
        for _ in range(15):
            if web_ready(route):
                return
            time.sleep(1)
        raise RuntimeError("La nouvelle version Firefox ne répond pas")
    except BaseException:
        write_atomic(CADDY, old)
        reload_web()
        raise


def web_ready(route):
    try:
        expected = (WEB / route.strip("/") / "index.html").read_bytes()
        if not expected or b"$GODOT_CONFIG" in expected:
            return False
        for entry in ("/", "/jeu/0/index.html"):
            with urlopen(ORIGIN + entry, timeout=3) as response:
                if (response.geturl() != ORIGIN + route or
                        response.headers.get("Cache-Control") != "no-store" or
                        response.read(len(expected) + 1) != expected):
                    return False
        return True
    except OSError:
        return False


def reload_web():
    run("systemctl", "kill", "--kill-whom=main", "--signal=USR1", "empire-web.service")


def update():
    if git("branch", "--show-current") != "main":
        raise RuntimeError("Le staging doit suivre la branche main")
    git("fetch", "--quiet", "--no-tags", "origin", "main")
    revision = git("rev-parse", "FETCH_HEAD^{commit}")
    if not re.fullmatch("[0-9a-f]{40,64}", revision):
        raise RuntimeError("Révision Git invalide")
    previous = git("rev-parse", "HEAD")
    server = STATE / "server-revision"
    short = git("rev-parse", "--short", revision)
    git("merge-base", "--is-ancestor", previous, revision)
    git("diff", "--quiet", "HEAD", "--")
    web = CADDY.is_file()
    if web:
        export_web(revision)
    applied = server.read_text().strip() if server.exists() else ""
    if previous != revision or applied != revision:
        if previous != revision or applied or not healthy(short):
            git("merge", "--ff-only", revision)
            as_empire("npm", "ci", "--omit=dev", cwd=APP / "server")
            as_empire("/opt/godot/godot", "--headless", "--path", APP, "--import")
            run("systemctl", "restart", "empire-godot.service")
            time.sleep(2)
            run("systemctl", "restart", "empire-gateway.service")
        for _ in range(30):
            if healthy(short):
                break
            time.sleep(1)
        else:
            raise RuntimeError("Le serveur Godot ou la passerelle ne confirme pas le nouveau commit")
        write_atomic(server, (revision + "\n").encode())
    if web:
        publish_web(revision)


if __name__ == "__main__":
    import fcntl

    STATE.mkdir(mode=0o755, exist_ok=True)
    with (STATE / "update.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        update()
