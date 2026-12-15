#!/usr/bin/env python3
"""adbox unblock page (http://unblock.home), one per box, behind Caddy.

Two things for the people at the client site:
  * Pause ad blocking for 15 minutes (PIN). Only the ad/tracker filter lists are switched off, on both boxes; custom rules
    (Fox, outlets, ...), blocked services (Roblox and the rest) and the DNS-bypass list stay on. The pause is recorded as a
    comment line in the red box's custom rules, so either box (this app's timer, or adbox-reconcile.sh hourly) can end it.
  * Ask to allow a site. Sites blocked by a custom rule, a blocked service or the bypass list are refused on the page.
    Anything else is sent to the admin (n8n workflow -> Signal group) with one-time approve/deny links that
    work only from Tailscale addresses. The admin can also react 👍/👎 in Signal: n8n keeps that decision, and this app asks for it
    (POST DECISIONS_URL every 30 s while it has open requests; nothing reaches the box from outside) and reports what it applied.
    Approve adds `@@||name^$important` to the red box's custom rules (sync copies it).

Python standard library only. Caddy (same host network) sends Host unblock.home and /unblock/* here and sets
X-Forwarded-For; everything else on :80 goes to AdGuard's admin UI on 127.0.0.1:3080.
Never sends AdGuard credentials to a browser. Logs one line per action to stdout and /state/unblock.log
(shipped to Loki as job="adbox-unblock").
"""
import base64
import hashlib
import hmac
import html
import ipaddress
import json
import os
import re
import secrets
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

BOX = os.environ.get("BOX", "red")                       # role: red or yellow
BOX_HOST = os.environ.get("BOX_HOST", BOX)              # this box's hostname and Tailscale machine name
ADMIN = os.environ.get("ADMIN_NAME", "Admin")           # who the page says requests go to
LISTEN = int(os.environ.get("LISTEN_PORT", "8081"))
LOCAL_AGH = os.environ.get("LOCAL_AGH", "http://127.0.0.1:3080")
RED_AGH = os.environ.get("RED_AGH", LOCAL_AGH)          # the red box's admin API (origin of the sync)
PEER_AGH = os.environ.get("PEER_AGH", "")               # the other box's admin API, for immediate effect
NOTIFY_URL = os.environ.get("NOTIFY_URL", "")           # n8n webhook via the monitoring host (http://<monitoring-ts-ip>:3100/webhook/adbox-unblock)
# n8n's decisions webhook, same relay and secret: .../webhook/adbox-unblock -> .../webhook/adbox-decisions
DECISIONS_URL = os.environ.get("DECISIONS_URL") or (NOTIFY_URL.rsplit("/", 1)[0] + "/adbox-decisions" if NOTIFY_URL else "")
DECISIONS_EVERY = int(os.environ.get("DECISIONS_EVERY", "30"))
TAILNET = os.environ.get("TAILNET_DOMAIN", "")          # <tailnet-name>.ts.net, for the approve and deny links
PAUSE_MIN = int(os.environ.get("PAUSE_MINUTES", "15"))
CONF = os.environ.get("CONF_DIR", "/etc/unblock")
STATE = os.environ.get("STATE_DIR", "/state")
# Filter lists that are never paused and whose blocks are never offered for approval (they stop DNS-over-HTTPS/VPN bypass).
KEEP_LISTS = ("filter_52.txt",)
PAUSE_TAG = "! adbox-pause"
TS_NET = ipaddress.ip_network("100.64.0.0/10")
REQ_TTL = 7 * 86400

lock = threading.RLock()


def readfile(name, default=""):
    try:
        with open(os.path.join(CONF, name)) as f:
            return f.read().strip()
    except OSError:
        return default


def env_file(name):
    out = {}
    for line in readfile(name).splitlines():
        if "=" in line:
            k, v = line.split("=", 1)
            out[k.strip()] = v.strip()
    return out


AGH = env_file("agh.env")
SECRET = readfile("app.secret").encode() or secrets.token_bytes(32)


def log(action, **kw):
    kw = {"ts": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "box": BOX, "action": action, **kw}
    line = json.dumps(kw, sort_keys=False)
    print(line, flush=True)
    try:
        p = os.path.join(STATE, "unblock.log")
        if os.path.exists(p) and os.path.getsize(p) > 1_000_000:
            os.replace(p, p + ".1")
        with open(p, "a") as f:
            f.write(line + "\n")
    except OSError:
        pass


# ---------------------------------------------------------------- AdGuard API

def agh(base, method, path, body=None, timeout=10):
    req = urllib.request.Request(base + path, method=method, data=None if body is None else json.dumps(body).encode())
    tok = base64.b64encode(f"{AGH.get('AGH_USER', '')}:{AGH.get('AGH_PASS', '')}".encode()).decode()
    req.add_header("Authorization", "Basic " + tok)
    if body is not None:
        req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req, timeout=timeout) as r:
        data = r.read()
    try:
        return json.loads(data) if data else None
    except ValueError:
        return None


def bases():
    """The red box first (sync origin), then the other box if known, deduplicated."""
    out = [RED_AGH]
    if BOX == "red":
        if PEER_AGH:
            out.append(PEER_AGH)
    else:
        out.append(LOCAL_AGH)
    return [b for i, b in enumerate(out) if b and b not in out[:i]]


def keep_list(url):
    return any(k in url for k in KEEP_LISTS)


def pause_state():
    """(until_epoch, [urls]) from the red box's custom rules, or (0, [])."""
    st = agh(RED_AGH, "GET", "/control/filtering/status")
    for r in st.get("user_rules") or []:
        if r.startswith(PAUSE_TAG):
            m = re.search(r"until=(\d+)", r)
            urls = re.search(r"lists=(\S+)", r)
            return (int(m.group(1)) if m else 0, urls.group(1).split("|") if urls else [])
    return 0, []


def set_list(base, f, enabled):
    agh(base, "POST", "/control/filtering/set_url",
        {"url": f["url"], "whitelist": False, "data": {"name": f["name"], "url": f["url"], "enabled": enabled}})


def set_pause_marker(base, line):
    st = agh(base, "GET", "/control/filtering/status")
    rules = [r for r in (st.get("user_rules") or []) if not r.startswith(PAUSE_TAG)]
    if line:
        rules.append(line)
    agh(base, "POST", "/control/filtering/set_rules", {"rules": rules})


def pause(client):
    with lock:
        until, urls = pause_state()
        now = int(time.time())
        st = agh(RED_AGH, "GET", "/control/filtering/status")
        if not urls:
            urls = [f["url"] for f in st.get("filters") or [] if f.get("enabled") and not keep_list(f["url"])]
        until = now + PAUSE_MIN * 60
        marker = f"{PAUSE_TAG} until={until} lists={'|'.join(urls)} (paused from the unblock page, {client} via {BOX_HOST})"
        for b in bases():
            try:
                fl = {f["url"]: f for f in agh(b, "GET", "/control/filtering/status").get("filters") or []}
                for u in urls:
                    if u in fl:
                        set_list(b, fl[u], False)
                set_pause_marker(b, marker)
                agh(b, "POST", "/control/cache_clear")
            except (OSError, urllib.error.URLError, ValueError) as e:
                log("pause-partial", base=b, error=str(e)[:120])
        log("pause", client=client, until=until, lists=len(urls))
        return until


def resume(why, client=""):
    with lock:
        until, urls = pause_state()
        if not until:
            return False
        for b in bases():
            try:
                fl = {f["url"]: f for f in agh(b, "GET", "/control/filtering/status").get("filters") or []}
                for u in urls:
                    if u in fl and not fl[u].get("enabled"):
                        set_list(b, fl[u], True)
                set_pause_marker(b, "")
                agh(b, "POST", "/control/cache_clear")
            except (OSError, urllib.error.URLError, ValueError) as e:
                log("resume-partial", base=b, error=str(e)[:120])
        log("resume", why=why, client=client, lists=len(urls))
        return True


def pause_watch():
    while True:
        time.sleep(30)
        try:
            until, _ = pause_state()
            if until and time.time() >= until:
                resume("expired")
        except Exception as e:  # keep the thread alive; reconcile is the second safety net
            log("watch-error", error=str(e)[:120])


# ---------------------------------------------------------------- what may be requested

DOMAIN_RE = re.compile(r"^(?=.{4,253}$)([a-z0-9_-]{1,63}\.)+[a-z]{2,63}$")


def clean_domain(s):
    s = (s or "").strip().lower()
    s = re.sub(r"^[a-z]+://", "", s).split("/")[0].split(":")[0].strip(".")
    return s if DOMAIN_RE.match(s) else ""


def filter_urls(base):
    return {f["id"]: f["url"] for f in agh(base, "GET", "/control/filtering/status").get("filters") or []}


def verdict(domain):
    """('ok'|'protected'|'notblocked'|'allowed', text)"""
    r = agh(LOCAL_AGH, "GET", "/control/filtering/check_host?name=" + urllib.parse.quote(domain))
    reason = r.get("reason", "")
    if reason == "FilteredBlockedService":
        return "protected", f"{domain} is blocked as part of {r.get('service_name') or 'a blocked service'} on purpose, so it can't be unblocked from here."
    if reason.startswith("NotFilteredWhiteList"):
        return "allowed", f"{domain} is already allowed."
    if not reason.startswith("Filtered"):
        return "notblocked", f"{domain} is not blocked by the ad blocker. If it doesn't load, the problem is somewhere else."
    urls = filter_urls(LOCAL_AGH)
    for rule in r.get("rules") or []:
        fid = rule.get("filter_list_id")
        if fid == 0:
            return "protected", f"{domain} is on the family block list on purpose, so it can't be unblocked from here."
        if keep_list(urls.get(fid, "")):
            return "protected", f"{domain} is blocked so the ad blocker can't be gone around, so it can't be unblocked from here."
    return "ok", ""


def recent_blocked(client):
    """Names blocked for this client in the last 30 minutes, by ad lists only, newest first, both boxes."""
    since = time.time() - 1800
    seen, out = set(), []
    for b in [LOCAL_AGH] + ([PEER_AGH] if PEER_AGH else []):
        try:
            q = agh(b, "GET", "/control/querylog?limit=300&response_status=blocked&search=" + urllib.parse.quote(client))
            urls = filter_urls(b)
        except (OSError, urllib.error.URLError, ValueError):
            continue
        for e in q.get("data") or []:
            try:
                t = time.mktime(time.strptime(e["time"][:19], "%Y-%m-%dT%H:%M:%S"))
            except (KeyError, ValueError):
                continue
            name = (e.get("question") or {}).get("name", "").rstrip(".").lower()
            if t < since or e.get("client") != client or e.get("reason") != "FilteredBlackList" or name in seen:
                continue
            rules = e.get("rules") or []
            if not rules or any(r.get("filter_list_id") == 0 or keep_list(urls.get(r.get("filter_list_id"), "")) for r in rules):
                continue
            seen.add(name)
            out.append(name)
    return out[:25]


# ---------------------------------------------------------------- requests and approvals

def requests_db():
    try:
        with open(os.path.join(STATE, "requests.json")) as f:
            db = json.load(f)
    except (OSError, ValueError):
        db = {}
    now = time.time()
    return {k: v for k, v in db.items() if now - v.get("ts", 0) < REQ_TTL}


def save_db(db):
    p = os.path.join(STATE, "requests.json")
    with open(p + ".tmp", "w") as f:
        json.dump(db, f)
    os.replace(p + ".tmp", p)


def n8n_post(url, body, timeout=30):
    """POST JSON to an n8n webhook through the relay with the shared secret. Returns the parsed reply, or None."""
    sec = readfile("webhook.secret")
    if not (url and sec):
        return None
    req = urllib.request.Request(url, method="POST", data=json.dumps(body).encode())
    req.add_header("X-Adbox-Secret", sec)
    req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req, timeout=timeout) as r:
        if not 200 <= r.status < 300:
            return None
        data = r.read()
    try:
        return json.loads(data) if data else {}
    except ValueError:
        return {}


def notify(domain, client, approve, deny):
    """One Signal message to the admin, sent by an n8n workflow."""
    if not (NOTIFY_URL and readfile("webhook.secret")):
        log("notify-skipped", why="no webhook address or secret")
        return False
    try:
        return n8n_post(NOTIFY_URL, {"domain": domain, "box": BOX, "client": client, "approve": approve, "deny": deny}) is not None
    except (OSError, urllib.error.URLError) as ex:
        log("notify-failed", error=str(ex)[:120])
        return False


def add_allow(domain, note):
    rule = f"@@||{domain}^$important"
    for b in bases():
        st = agh(b, "GET", "/control/filtering/status")
        rules = list(st.get("user_rules") or [])
        if rule not in rules:
            rules += [f"! {note}", rule]
            agh(b, "POST", "/control/filtering/set_rules", {"rules": rules})
        agh(b, "POST", "/control/cache_clear")
    return rule


def decide(rid, r, what, by, db):
    """Apply one decision to request rid (status must be "sent"); caller holds `lock` and saves db. Returns the rule added."""
    if what == "approve":
        rule = add_allow(r["domain"], f"{time.strftime('%Y-%m-%d')} {r['domain']} approved via {'Signal' if by == 'signal' else 'unblock page'} "
                                      f"(asked from {r['client']} via {BOX_HOST})")
        r["status"] = "approved"
    else:
        rule = ""
        r["status"] = "denied"
    r["decided_ts"] = time.time()
    r["report_token"] = r["token"]   # n8n knows the request by it; dropped once reported
    r["reported"] = False
    r["token"] = ""                  # single use
    db[rid] = r
    return rule


gone = set()    # tokens n8n decided that this box no longer has: reported once as "gone"


def sync_decisions():
    """Ask n8n for Signal decisions on this box's open requests; report what was applied (any way). Quiet when nothing is open."""
    with lock:
        db = requests_db()
        open_ = any(r["status"] == "sent" for r in db.values())
        done = [{"token": r["report_token"], "status": r["status"]} for r in db.values()
                if r.get("reported") is False and r.get("report_token")]
        done += [{"token": t, "status": "gone"} for t in gone]
    if not (open_ or done) or not DECISIONS_URL:
        return False
    reply = n8n_post(DECISIONS_URL, {"box": BOX, "done": done})
    if reply is None:
        return False
    applied = False
    with lock:
        db = requests_db()
        sent_tokens = {d["token"] for d in done}
        for r in db.values():
            if r.get("report_token") in sent_tokens:
                r["reported"] = True
                r.pop("report_token", None)
        gone.difference_update(sent_tokens)
        for d in (reply.get("decisions") or [])[:50]:
            tok, what = str(d.get("token", "")), d.get("decision")
            if what not in ("approve", "deny") or not tok:
                continue
            rid, r = next(((k, v) for k, v in db.items() if v.get("token") and hmac.compare_digest(v["token"], tok)), (None, None))
            if not r or r["status"] != "sent":
                gone.add(tok)
                continue
            rule = decide(rid, r, what, "signal", db)
            applied = True
            log(what, by="signal", domain=r["domain"], request=rid, rule=rule)
        save_db(db)
    return applied or bool(gone)   # report it right away rather than in 30 s


def decisions_watch():
    while True:
        time.sleep(DECISIONS_EVERY)
        try:
            for _ in range(3):
                if not sync_decisions():
                    break
        except Exception as e:  # keep the thread alive; the links still work
            log("decisions-error", error=str(e)[:120])


# ---------------------------------------------------------------- rate limits, CSRF

fails = {}      # client -> [timestamps] of wrong PINs
asks = {}       # client -> [timestamps] of requests sent


def recent(d, client, window):
    now = time.time()
    d[client] = [t for t in d.get(client, []) if now - t < window]
    return d[client]


def csrf(client):
    day = str(int(time.time() // 86400))
    return hmac.new(SECRET, f"{client}|{day}".encode(), hashlib.sha256).hexdigest()[:32]


def csrf_ok(client, tok):
    day = int(time.time() // 86400)
    return any(hmac.compare_digest(hmac.new(SECRET, f"{client}|{d}".encode(), hashlib.sha256).hexdigest()[:32], tok or "")
               for d in (str(day), str(day - 1)))


def pin_ok(pin):
    stored = readfile("pin.hash")  # salt:sha256(salt+pin)
    if ":" not in stored or not pin:
        return False
    salt, h = stored.split(":", 1)
    return hmac.compare_digest(hashlib.sha256((salt + pin).encode()).hexdigest(), h)


# ---------------------------------------------------------------- pages

CSS = """
:root{color-scheme:light dark;--bg:#faf7f2;--fg:#1e1f24;--card:#fff;--line:#d9d2c7;--accent:#6b4f82;--go:#c4641b;--ok:#1f7a4d;--bad:#b3261e}
@media (prefers-color-scheme:dark){:root{--bg:#1e1f24;--fg:#f3efe8;--card:#2a2b33;--line:#3a3d47;--accent:#b79bd0;--go:#eb8d3d;--ok:#5fd39a;--bad:#ff8a80}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:22px/1.45 system-ui,-apple-system,Segoe UI,Roboto,sans-serif}
main{max-width:40rem;margin:0 auto;padding:1.2rem}h1{font-size:1.6rem;margin:.4rem 0 1rem}h2{font-size:1.2rem;margin:1.4rem 0 .5rem}
.card{background:var(--card);border:2px solid var(--line);border-radius:14px;padding:1rem 1.1rem;margin:0 0 1rem}
.btn{display:block;width:100%;padding:1rem;margin:.6rem 0;font:inherit;font-weight:700;text-align:center;text-decoration:none;
 border:0;border-radius:12px;background:var(--go);color:#fff;cursor:pointer}.btn.alt{background:var(--accent)}.btn.plain{background:transparent;color:var(--fg);border:2px solid var(--line)}
input[type=text],input[type=password]{width:100%;font:inherit;padding:.7rem;border:2px solid var(--line);border-radius:10px;background:var(--bg);color:var(--fg)}
label.pick{display:flex;gap:.7rem;align-items:center;padding:.6rem .4rem;border-bottom:1px solid var(--line);word-break:break-all}
input[type=radio]{width:1.5rem;height:1.5rem;flex:none}.msg{padding:.8rem 1rem;border-radius:10px;border:2px solid var(--line)}
.ok{border-color:var(--ok)}.bad{border-color:var(--bad)}small{opacity:.75}a{color:var(--accent)}
"""


def page(title, body):
    return (f"<!doctype html><html lang=en><head><meta charset=utf-8><meta name=viewport content='width=device-width,initial-scale=1'>"
            f"<title>{html.escape(title)}</title><style>{CSS}</style></head><body><main>{body}</main></body></html>")


def e(s):
    return html.escape(str(s))


def hhmm(t):
    return time.strftime("%-I:%M %p", time.localtime(t))


class H(BaseHTTPRequestHandler):
    server_version = "adbox-unblock"

    def log_message(self, *a):
        pass

    def client(self):
        ip = self.client_address[0]
        if ip in ("127.0.0.1", "::1"):
            xff = self.headers.get("X-Forwarded-For", "")
            if xff:
                ip = xff.split(",")[-1].strip()
        return ip

    def send(self, code, body, ctype="text/html; charset=utf-8"):
        b = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(b)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Referrer-Policy", "no-referrer")
        self.end_headers()
        self.wfile.write(b)

    def redirect(self, to):
        self.send_response(303)
        self.send_header("Location", to)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def form(self):
        n = min(int(self.headers.get("Content-Length") or 0), 4096)
        return {k: v[0] for k, v in urllib.parse.parse_qs(self.rfile.read(n).decode(errors="replace")).items()}

    # -------------------------------------------------------- GET
    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path
        try:
            if path in ("/", "/unblock", "/unblock/"):
                return self.home()
            if path in ("/ask", "/unblock/ask"):
                return self.ask_page()
            m = re.match(r"^/unblock/(approve|deny)/([A-Za-z0-9_-]{20,64})$", path)
            if m:
                return self.decide_page(m.group(1), m.group(2))
            if path == "/healthz":
                return self.send(200, "ok\n", "text/plain")
            self.send(404, page("Not found", "<h1>Not found</h1><a class='btn plain' href='/'>Back</a>"))
        except (OSError, urllib.error.URLError, ValueError) as ex:
            log("error", path=path, error=str(ex)[:160])
            self.send(503, page("Try again", "<h1>Something went wrong</h1><p>The ad blocker didn't answer. Wait a minute and try again.</p>"
                                "<a class='btn plain' href='/'>Back</a>"))

    def home(self, note=""):
        c = self.client()
        until, _ = pause_state()
        paused = until and until > time.time()
        body = f"<h1>Ad blocker</h1>{note}"
        if paused:
            body += (f"<div class='card'><p><b>Ads are allowed until {hhmm(until)}.</b> After that the ad blocker turns back on by itself.</p>"
                     f"<form method=post action='/resume'><input type=hidden name=csrf value='{csrf(c)}'>"
                     f"<button class='btn plain'>Turn the ad blocker back on now</button></form></div>")
        else:
            body += (f"<div class='card'><h2>A page or app isn't working?</h2><p>Allow ads for {PAUSE_MIN} minutes, then try again.</p>"
                     f"<form method=post action='/pause'><input type=hidden name=csrf value='{csrf(c)}'>"
                     f"<label>PIN<br><input type=password name=pin inputmode=numeric autocomplete=off maxlength=12></label>"
                     f"<button class='btn'>Allow ads for {PAUSE_MIN} minutes</button></form>"
                     f"<p><small>Fox, Roblox and the other family blocks stay on.</small></p></div>")
        body += (f"<div class='card'><h2>Need a site all the time?</h2><p>Ask {e(ADMIN)} to allow it for good.</p>"
                 "<a class='btn alt' href='/ask'>Ask to allow a site</a></div>")
        mine = [r for r in requests_db().values() if r.get("client") == c]
        if mine:
            body += "<div class='card'><h2>Your requests</h2>"
            for r in sorted(mine, key=lambda r: -r["ts"])[:8]:
                st = {"sent": f"sent to {ADMIN}", "approved": "approved", "denied": "not approved"}.get(r["status"], r["status"])
                body += f"<p>{e(r['domain'])}: <b>{e(st)}</b></p>"
            body += "</div>"
        self.send(200, page("Ad blocker", body))

    def ask_page(self, note=""):
        c = self.client()
        names = recent_blocked(c)
        body = f"<h1>Ask to allow a site</h1>{note}<form method=post action='/ask'><input type=hidden name=csrf value='{csrf(c)}'><div class='card'>"
        if names:
            body += "<h2>Blocked on this device in the last 30 minutes</h2><p>Tap the one you need:</p>"
            for n in names:
                body += f"<label class='pick'><input type=radio name=pick value='{e(n)}'>{e(n)}</label>"
        else:
            body += "<p>Nothing was blocked on this device in the last 30 minutes.</p>"
        body += ("<h2>Or type the site</h2><input type=text name=domain placeholder='example.com' autocapitalize=off autocomplete=off>"
                 f"<button class='btn alt'>Send to {e(ADMIN)}</button></div></form>"
                 "<p><small>Fox, Roblox, and the other sites blocked on purpose can't be asked for here.</small></p>"
                 "<a class='btn plain' href='/'>Back</a>")
        self.send(200, page("Ask to allow a site", body))

    def decide_page(self, what, token):
        c = self.client()
        if not ipaddress.ip_address(c) in TS_NET:
            log("decide-refused", client=c, why="not a tailnet address")
            return self.send(403, page("Not here", "<h1>Not from here</h1><p>Approve and deny links only work over Tailscale.</p>"))
        db = requests_db()
        r = next((v for v in db.values() if hmac.compare_digest(v.get("token", ""), token)), None)
        if not r:
            return self.send(404, page("Expired", "<h1>Link expired</h1><p>This request is unknown or older than 7 days.</p>"))
        if r["status"] != "sent":
            return self.send(200, page("Done", f"<h1>Already {e(r['status'])}</h1><p>{e(r['domain'])}</p>"))
        label = "Allow" if what == "approve" else "Don't allow"
        self.send(200, page(label, f"<h1>{label} {e(r['domain'])}?</h1><p>Asked from {e(r['client'])} via {e(BOX_HOST)}, "
                                   f"{e(time.strftime('%b %-d %-I:%M %p', time.localtime(r['ts'])))}.</p>"
                                   f"<form method=post><input type=hidden name=csrf value='{csrf(c)}'>"
                                   f"<button class='btn {'alt' if what == 'approve' else 'plain'}'>{label}</button></form>"))

    # -------------------------------------------------------- POST
    def do_POST(self):
        path = urllib.parse.urlparse(self.path).path
        c = self.client()
        f = self.form()
        if not csrf_ok(c, f.get("csrf")):
            log("csrf-refused", client=c, path=path)
            return self.send(403, page("Try again", "<h1>Please try again</h1><p>The page was out of date.</p><a class='btn plain' href='/'>Back</a>"))
        try:
            if path == "/pause":
                return self.post_pause(c, f)
            if path == "/resume":
                resume("button", c)
                return self.redirect("/")
            if path == "/ask":
                return self.post_ask(c, f)
            m = re.match(r"^/unblock/(approve|deny)/([A-Za-z0-9_-]{20,64})$", path)
            if m:
                return self.post_decide(c, m.group(1), m.group(2))
            self.send(404, page("Not found", "<h1>Not found</h1>"))
        except (OSError, urllib.error.URLError, ValueError) as ex:
            log("error", path=path, error=str(ex)[:160])
            self.send(503, page("Try again", "<h1>Something went wrong</h1><p>The ad blocker didn't answer. Wait a minute and try again.</p>"
                                "<a class='btn plain' href='/'>Back</a>"))

    def post_pause(self, c, f):
        with lock:
            if len(recent(fails, c, 900)) >= 5 or len(recent(fails, "*", 3600)) >= 20:
                log("pin-locked", client=c)
                return self.home("<p class='msg bad'>Too many wrong PINs. Try again in 15 minutes.</p>")
            if not pin_ok(f.get("pin", "")):
                fails[c].append(time.time())
                fails.setdefault("*", []).append(time.time())
                log("pin-wrong", client=c)
                return self.home("<p class='msg bad'>That PIN isn't right.</p>")
        until = pause(c)
        self.home(f"<p class='msg ok'>Ads are allowed until {hhmm(until)}. Reload the page or app that wasn't working.</p>")

    def post_ask(self, c, f):
        d = clean_domain(f.get("domain") or f.get("pick"))
        if not d:
            return self.ask_page("<p class='msg bad'>Pick a site or type one like example.com.</p>")
        kind, text = verdict(d)
        if kind != "ok":
            log("ask-refused", client=c, domain=d, kind=kind)
            return self.ask_page(f"<p class='msg bad'>{e(text)}</p>")
        with lock:
            if len(recent(asks, c, 3600)) >= 10:
                return self.ask_page("<p class='msg bad'>That's a lot of requests. Try again in an hour.</p>")
            db = requests_db()
            if any(r["domain"] == d and r["status"] == "sent" for r in db.values()):
                return self.home(f"<p class='msg ok'>{e(d)} was already sent to {e(ADMIN)}.</p>")
            rid, tok = secrets.token_hex(6), secrets.token_urlsafe(24)
            db[rid] = {"token": tok, "domain": d, "client": c, "box": BOX, "ts": time.time(), "status": "sent"}
            save_db(db)
            asks[c].append(time.time())
        base = f"http://{BOX_HOST}{'.' + TAILNET if TAILNET else ''}/unblock"
        sent = notify(d, c, f"{base}/approve/{tok}", f"{base}/deny/{tok}")
        log("ask", client=c, domain=d, request=rid, notified=sent)
        self.home(f"<p class='msg ok'>Sent to {e(ADMIN)}: {e(d)}. Check back here later.</p>" if sent else
                  f"<p class='msg ok'>Saved: {e(d)}. {e(ADMIN)} will see it.</p>")

    def post_decide(self, c, what, token):
        if not ipaddress.ip_address(c) in TS_NET:
            log("decide-refused", client=c, why="not a tailnet address")
            return self.send(403, page("Not here", "<h1>Not from here</h1><p>Approve and deny links only work over Tailscale.</p>"))
        with lock:
            db = requests_db()
            rid, r = next(((k, v) for k, v in db.items() if hmac.compare_digest(v.get("token", ""), token)), (None, None))
            if not r or r["status"] != "sent":
                return self.send(404, page("Expired", "<h1>Link used or expired</h1>"))
            rule = decide(rid, r, what, c, db)
            save_db(db)
        log(what, by=c, domain=r["domain"], request=rid, rule=rule)
        self.send(200, page("Done", f"<h1>{'Allowed' if what == 'approve' else 'Not allowed'}: {e(r['domain'])}</h1>"
                                    f"<p>{'Both boxes now allow it.' if what == 'approve' else 'Nothing changed.'}</p>"))


def main():
    if sys.argv[1:] == ["resume-if-expired"]:   # adbox-reconcile.sh safety net (docker exec)
        until, _ = pause_state()
        if until and time.time() >= until:
            resume("expired (reconcile)")
            print("resumed")
        return 0
    os.makedirs(STATE, exist_ok=True)
    threading.Thread(target=pause_watch, daemon=True).start()
    threading.Thread(target=decisions_watch, daemon=True).start()
    srv = ThreadingHTTPServer(("127.0.0.1", LISTEN), H)
    log("start", listen=LISTEN, red=RED_AGH, peer=PEER_AGH, notify=bool(NOTIFY_URL and readfile("webhook.secret")), decisions=DECISIONS_URL)
    srv.serve_forever()


if __name__ == "__main__":
    sys.exit(main())
