"""Serveur local « Inventaire stupéfiants ».

Fonctionne sur le PC de l'officine, sans internet :
- reçoit les inventaires des smartphones (Wi-Fi de l'officine) ;
- stocke tout dans une base SQLite à côté du programme ;
- sert une page web de consultation (PC et smartphones sur le Wi-Fi).
"""
import csv
import io
import json
import os
import shutil
import socket
import sqlite3
import sys
import threading
import webbrowser
from datetime import datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

VERSION = "1.1.0"
BRAND = ["Alice", "Inventaire", "Stup"]  # nom de la gamme, un mot par couleur
PORT = int(os.environ.get("INVENTAIRE_PORT", "8765"))

if getattr(sys, "frozen", False):
    APP_DIR = os.path.dirname(sys.executable)
    RES_DIR = getattr(sys, "_MEIPASS", APP_DIR)
else:
    APP_DIR = os.path.dirname(os.path.abspath(__file__))
    RES_DIR = APP_DIR

def _pick_data_dir():
    """Dossier « donnees » à côté du programme ; s'il n'est pas modifiable
    (ex. programme placé dans Program Files), repli dans le profil utilisateur."""
    if os.environ.get("INVENTAIRE_DATA"):
        return os.environ["INVENTAIRE_DATA"]
    candidate = os.path.join(APP_DIR, "donnees")
    try:
        os.makedirs(candidate, exist_ok=True)
        test = os.path.join(candidate, ".ecriture")
        with open(test, "w") as f:
            f.write("ok")
        os.remove(test)
        return candidate
    except OSError:
        base = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
        return os.path.join(base, "".join(BRAND), "donnees")


DATA_DIR = _pick_data_dir()
DB_PATH = os.path.join(DATA_DIR, "inventaire.sqlite")
BACKUP_DIR = os.path.join(DATA_DIR, "sauvegardes")

SEED_REFERENCES = [
    ("3400930233337", "ACTISKENAN 2,5MG CPR ORO 14X1", "Comprimé orodispersible", 14),
    ("3400922301938", "FENTANYL 12MCG/H MYLAN D/TRANS 5", "Dispositif transdermique", 5),
    ("3400922302300", "FENTANYL 25MCG/H MYLAN D/TRANS 5", "Dispositif transdermique", 5),
    ("3400949481507", "MEDIKINET 20mg Gél LM Plq/28", "Gélule LM", 28),
    ("3400949478545", "MEDIKINET 5mg Gél LM Plq/28", "Gélule LM", 28),
    ("3400930227886", "METHYLPHENIDATE LP 10MG ARW GEL 28", "Gélule LP", 28),
    ("3400930227893", "METHYLPHENIDATE LP 20MG ARW GEL 28", "Gélule LP", 28),
    ("3400928001306", "METHYLPHENIDATE VTS LP 18mg CPR FL 28", "Comprimé LP", 28),
    ("3400934387258", "ORAMORPH SOL BUV 10MG/5ML BOITE DE 10", "Unidose", 10),
    ("3400936587281", "ORAMORPH SOL BUV 20MG/ML 1", "Flacon", 1),
    ("3400930068519", "OXYCODONE ARRW 5mg Gél Plq/14", "Gélule", 14),
    ("3400927889370", "OXYCODONE LP 10MG VIATRIS CPR 28", "Comprimé LP", 28),
    ("3400927889080", "OXYCODONE VIATRIS LP 5MG 28 CP", "Comprimé LP", 28),
]

COUNT_FIELDS = [
    "id", "session_id", "session_type", "counted_at", "collaborator", "cip", "name",
    "units_per_box", "theo", "boxes", "units", "total", "result", "lot", "exp",
    "serial", "comment", "off_list", "device",
]

_lock = threading.Lock()


def now_iso():
    return datetime.now().strftime("%Y-%m-%dT%H:%M:%S")


def db():
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    return conn


def init_db():
    os.makedirs(DATA_DIR, exist_ok=True)
    os.makedirs(BACKUP_DIR, exist_ok=True)
    with db() as c:
        c.executescript(
            """
            CREATE TABLE IF NOT EXISTS refs (
                cip TEXT PRIMARY KEY, name TEXT NOT NULL, form TEXT DEFAULT '',
                units_per_box INTEGER NOT NULL DEFAULT 1, active INTEGER NOT NULL DEFAULT 1,
                updated_at TEXT);
            CREATE TABLE IF NOT EXISTS counts (
                id TEXT PRIMARY KEY, session_id TEXT, session_type TEXT, counted_at TEXT,
                collaborator TEXT, cip TEXT, name TEXT, units_per_box INTEGER, theo INTEGER,
                boxes INTEGER, units INTEGER, total INTEGER, result TEXT, lot TEXT, exp TEXT,
                serial TEXT, comment TEXT, off_list INTEGER, device TEXT, received_at TEXT);
            CREATE INDEX IF NOT EXISTS counts_cip ON counts(cip, counted_at);
            CREATE TABLE IF NOT EXISTS collaborators (name TEXT PRIMARY KEY);
            CREATE TABLE IF NOT EXISTS sessions (
                id TEXT PRIMARY KEY, type TEXT, collaborator TEXT, started_at TEXT,
                finished_at TEXT, topo TEXT, device TEXT, received_at TEXT);
            CREATE TABLE IF NOT EXISTS proposals (
                id TEXT PRIMARY KEY, kind TEXT, cips TEXT, created_at TEXT, consumed_at TEXT);
            """
        )
        if c.execute("SELECT COUNT(*) FROM refs").fetchone()[0] == 0:
            c.executemany(
                "INSERT INTO refs(cip,name,form,units_per_box,active,updated_at) VALUES(?,?,?,?,1,?)",
                [(a, b, f, u, now_iso()) for a, b, f, u in SEED_REFERENCES],
            )


def daily_backup():
    if not os.path.exists(DB_PATH):
        return
    target = os.path.join(BACKUP_DIR, "inventaire_%s.sqlite" % datetime.now().strftime("%Y-%m-%d"))
    if not os.path.exists(target):
        shutil.copy2(DB_PATH, target)
        files = sorted(f for f in os.listdir(BACKUP_DIR) if f.endswith(".sqlite"))
        for old in files[:-60]:
            os.remove(os.path.join(BACKUP_DIR, old))


# ---------------------------------------------------------------- logique métier

def all_refs(c, include_inactive=False):
    q = "SELECT * FROM refs" + ("" if include_inactive else " WHERE active=1") + " ORDER BY name"
    return [dict(r) for r in c.execute(q)]


def counts_by_cip(c):
    by = {}
    for r in c.execute("SELECT * FROM counts ORDER BY counted_at"):
        by.setdefault(r["cip"], []).append(dict(r))
    return by


def open_ecarts(c):
    """Références dont le dernier écart n'a pas été suivi d'un inventaire CONFORME."""
    out = []
    refs = {r["cip"]: r for r in all_refs(c, True)}
    for cip, lst in counts_by_cip(c).items():
        opened = None
        for cnt in lst:
            if cnt["result"] == "ECART":
                opened = cnt
            elif cnt["result"] == "CONFORME":
                opened = None
        if opened:
            ref = refs.get(cip)
            opened["ref_name"] = ref["name"] if ref else opened["name"]
            opened["diff"] = (opened["total"] or 0) - (opened["theo"] or 0)
            out.append(opened)
    out.sort(key=lambda x: x["counted_at"], reverse=True)
    return out


def rotations(c, days):
    limit = datetime.now() - timedelta(days=days)
    by = counts_by_cip(c)
    out = []
    for ref in all_refs(c):
        lst = by.get(ref["cip"], [])
        last = lst[-1] if lst else None
        if last:
            dt = datetime.fromisoformat(last["counted_at"][:19])
            if dt > limit:
                continue
            age = (datetime.now() - dt).days
        else:
            age = None
        out.append({
            "cip": ref["cip"], "name": ref["name"], "units_per_box": ref["units_per_box"],
            "last_date": last["counted_at"] if last else None,
            "last_who": last["collaborator"] if last else None,
            "age_days": age,
        })
    out.sort(key=lambda x: -1 if x["age_days"] is None else -x["age_days"])
    out.sort(key=lambda x: 0 if x["age_days"] is None else 1)
    return out


def upsert_count(c, cnt):
    vals = [cnt.get(f) for f in COUNT_FIELDS]
    c.execute(
        "INSERT OR REPLACE INTO counts(%s, received_at) VALUES(%s, ?)"
        % (",".join(COUNT_FIELDS), ",".join("?" * len(COUNT_FIELDS))),
        vals + [now_iso()],
    )


def upsert_ref(c, ref):
    cip = str(ref.get("cip", "")).strip()
    name = str(ref.get("name", "")).strip()
    if not cip or not name:
        raise ValueError("CIP et dénomination obligatoires")
    upb = int(ref.get("units_per_box") or 1)
    c.execute(
        """INSERT INTO refs(cip,name,form,units_per_box,active,updated_at) VALUES(?,?,?,?,?,?)
           ON CONFLICT(cip) DO UPDATE SET name=excluded.name, form=excluded.form,
           units_per_box=excluded.units_per_box, active=excluded.active, updated_at=excluded.updated_at""",
        (cip, name, ref.get("form") or "", max(1, upb), int(ref.get("active", 1)), now_iso()),
    )


def sync(payload):
    with _lock, db() as c:
        for ref in payload.get("references", []):
            # une référence créée sur un téléphone ne remplace pas celle du PC
            if not c.execute("SELECT 1 FROM refs WHERE cip=?", (ref.get("cip"),)).fetchone():
                upsert_ref(c, ref)
        for cnt in payload.get("counts", []):
            upsert_count(c, cnt)
        for name in payload.get("collaborators", []):
            if name and name.strip():
                c.execute("INSERT OR IGNORE INTO collaborators(name) VALUES(?)", (name.strip(),))
        for se in payload.get("sessions", []):
            c.execute(
                "INSERT OR REPLACE INTO sessions(id,type,collaborator,started_at,finished_at,topo,device,received_at)"
                " VALUES(?,?,?,?,?,?,?,?)",
                (se.get("id"), se.get("type"), se.get("collaborator"), se.get("started_at"),
                 se.get("finished_at"), se.get("topo"), se.get("device"), now_iso()),
            )
        for pid in payload.get("consumed", []):
            c.execute("UPDATE proposals SET consumed_at=? WHERE id=? AND consumed_at IS NULL", (now_iso(), pid))
        return {
            "ok": True,
            "server_time": now_iso(),
            "references": all_refs(c, True),
            "counts": [dict(r) for r in c.execute("SELECT * FROM counts")],
            "collaborators": [r[0] for r in c.execute("SELECT name FROM collaborators ORDER BY name")],
            "proposals": [
                dict(r, cips=json.loads(r["cips"]))
                for r in c.execute("SELECT * FROM proposals WHERE consumed_at IS NULL ORDER BY created_at")
            ],
        }


def search_counts(c, qs):
    q = "SELECT * FROM counts WHERE 1=1"
    args = []
    text = (qs.get("q") or [""])[0].strip()
    if text:
        q += " AND (name LIKE ? OR cip LIKE ?)"
        args += ["%" + text + "%", "%" + text + "%"]
    result = (qs.get("result") or [""])[0]
    if result:
        q += " AND result=?"
        args.append(result)
    stype = (qs.get("type") or [""])[0]
    if stype:
        q += " AND session_type=?"
        args.append(stype)
    days = (qs.get("days") or [""])[0]
    if days.isdigit():
        q += " AND counted_at >= ?"
        args.append((datetime.now() - timedelta(days=int(days))).strftime("%Y-%m-%d"))
    day = (qs.get("date") or [""])[0]
    if len(day) == 10:
        q += " AND substr(counted_at,1,10) = ?"
        args.append(day)
    q += " ORDER BY counted_at DESC LIMIT 2000"
    return [dict(r) for r in c.execute(q, args)]


TYPE_TAGS = {"RECEPTION": "#INV_RECEPTION", "ROTATION": "#INV_ROTATION", "ECART": "#INV_ECART"}


def fmt_dt(iso):
    return "%s/%s/%s %s" % (iso[8:10], iso[5:7], iso[0:4], iso[11:16]) if iso and len(iso) >= 16 else (iso or "")


def build_topo(stype, collaborator, counts):
    """Topo reconstitué depuis les comptages (inventaires sans topo enregistré)."""
    n = {"CONFORME": 0, "ECART": 0, "SANSTHEO": 0}
    for c in counts:
        n[c["result"]] = n.get(c["result"], 0) + 1
    when = counts[-1]["counted_at"] if counts else ""
    lines = ["%s %s" % (TYPE_TAGS.get(stype, "#INVENTAIRE"), fmt_dt(when)),
             "Par : %s · %d réf." % (collaborator, len(counts))]
    parts = ["%d #CONFORME" % n["CONFORME"], "%d #ECART" % n["ECART"]]
    if n["SANSTHEO"]:
        parts.append("%d #SANSTHEO" % n["SANSTHEO"])
    lines += ["BILAN : " + " · ".join(parts), ""]
    order = {"ECART": 0, "SANSTHEO": 1, "CONFORME": 2}
    for c in sorted(counts, key=lambda x: order.get(x["result"], 3)):
        upb = c["units_per_box"] or 1
        dec = "%d bt + %d u" % (c["total"] // upb, c["total"] % upb)
        hl = " (hors liste)" if c["off_list"] else ""
        if c["result"] == "CONFORME":
            lines.append("✅ #CONFORME %s%s : %d u (%s)" % (c["name"], hl, c["total"], dec))
        elif c["result"] == "ECART":
            d = c["total"] - c["theo"]
            lines.append("❌ #ECART %s%s : %d u / théo %d (%s%d)" % (c["name"], hl, c["total"], c["theo"], "+" if d > 0 else "", d))
        else:
            lines.append("⚪ #SANSTHEO %s%s : %d u (%s)" % (c["name"], hl, c["total"], dec))
        if c["comment"]:
            lines.append("     « %s »" % c["comment"])
    return "\n".join(lines)


def list_sessions(c, qs):
    """Inventaires (un par séance) avec leur topo, du plus récent au plus ancien."""
    by = {}
    for r in c.execute("SELECT * FROM counts ORDER BY counted_at"):
        by.setdefault(r["session_id"], []).append(dict(r))
    stored = {r["id"]: dict(r) for r in c.execute("SELECT * FROM sessions")}
    out = []
    for sid in set(by) | set(stored):
        cnts = by.get(sid, [])
        st = stored.get(sid) or {}
        first = cnts[0] if cnts else {}
        stype = st.get("type") or first.get("session_type", "")
        collab = st.get("collaborator") or first.get("collaborator", "")
        when = st.get("finished_at") or (cnts[-1]["counted_at"] if cnts else "")
        out.append({
            "id": sid, "type": stype, "collaborator": collab, "date": when,
            "n": len(cnts),
            "ecarts": sum(1 for x in cnts if x["result"] == "ECART"),
            "topo": st.get("topo") or build_topo(stype, collab, cnts),
            "names": " ".join(x["name"] for x in cnts),
        })
    text = ((qs.get("q") or [""])[0]).strip().upper()
    day = (qs.get("date") or [""])[0]
    if text:
        out = [o for o in out if text in o["names"].upper() or text in (o["collaborator"] or "").upper()]
    if len(day) == 10:
        out = [o for o in out if (o["date"] or "")[:10] == day]
    out.sort(key=lambda o: o["date"] or "", reverse=True)
    for o in out:
        o.pop("names")
    return out[:500]


def last_inventory(c):
    r = c.execute("SELECT counted_at, collaborator, session_type FROM counts ORDER BY counted_at DESC LIMIT 1").fetchone()
    return dict(r) if r else None


def import_csv(text):
    """CSV (séparateur ; ou ,) : cip;denomination;unites_par_boite[;forme]"""
    sample = text[:2000]
    delim = ";" if sample.count(";") >= sample.count(",") else ","
    n = 0
    with _lock, db() as c:
        for row in csv.reader(io.StringIO(text), delimiter=delim):
            if len(row) < 3:
                continue
            cip = "".join(ch for ch in row[0] if ch.isdigit())
            if len(cip) == 14 and cip.startswith("0"):
                cip = cip[1:]
            if len(cip) != 13:
                continue
            try:
                upb = int(row[2].strip())
            except ValueError:
                continue
            upsert_ref(c, {"cip": cip, "name": row[1].strip(), "units_per_box": upb,
                           "form": row[3].strip() if len(row) > 3 else ""})
            n += 1
    return n


def format_collaborator(first, last=""):
    """Prénom + 2 premières lettres du nom : ("marie", "dupont") -> "Marie Du." """
    cap = lambda w: w[:1].upper() + w[1:].lower()
    f = " ".join("-".join(cap(p) for p in w.split("-")) for w in first.split())
    letters = "".join(ch for ch in last if ch.isalpha())
    if not f:
        return ""
    return f + (" " + cap(letters[:2]) + "." if letters else "")


def lan_ip():
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("10.255.255.255", 1))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except OSError:
        try:
            return socket.gethostbyname(socket.gethostname())
        except OSError:
            return "127.0.0.1"


def server_url():
    return "http://%s:%d" % (lan_ip(), PORT)


def qr_svg(text):
    try:
        import segno
    except ImportError:
        return None
    buf = io.BytesIO()
    segno.make(text, error="m").save(buf, kind="svg", scale=8, border=2)
    return buf.getvalue()


# ---------------------------------------------------------------- HTTP

class Handler(BaseHTTPRequestHandler):
    server_version = "InventaireStups/" + VERSION

    def log_message(self, fmt, *args):
        if "/api/sync" in (args[0] if args else ""):
            sys.stdout.write("[%s] synchronisation depuis %s\n" % (datetime.now().strftime("%H:%M:%S"), self.client_address[0]))

    def _send(self, code, body, ctype="application/json; charset=utf-8", extra=None):
        if isinstance(body, (dict, list)):
            body = json.dumps(body, ensure_ascii=False).encode("utf-8")
        elif isinstance(body, str):
            body = body.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def _body(self):
        n = int(self.headers.get("Content-Length") or 0)
        return self.rfile.read(n) if n else b""

    def _json(self):
        raw = self._body()
        return json.loads(raw.decode("utf-8")) if raw else {}

    def do_GET(self):
        u = urlparse(self.path)
        qs = parse_qs(u.query)
        try:
            if u.path in ("/", "/index.html"):
                with open(os.path.join(RES_DIR, "web", "index.html"), "rb") as f:
                    return self._send(200, f.read(), "text/html; charset=utf-8")
            if u.path == "/api/info":
                return self._send(200, {"app": "inventaire-stups", "version": VERSION, "brand": BRAND,
                                        "url": server_url(), "time": now_iso()})
            if u.path == "/qr.svg":
                svg = qr_svg(server_url())
                if svg is None:
                    return self._send(404, {"error": "QR indisponible"})
                return self._send(200, svg, "image/svg+xml")
            with db() as c:
                if u.path == "/api/counts":
                    return self._send(200, search_counts(c, qs))
                if u.path == "/api/sessions":
                    return self._send(200, list_sessions(c, qs))
                if u.path == "/api/last":
                    return self._send(200, last_inventory(c) or {})
                if u.path == "/api/ecarts":
                    return self._send(200, open_ecarts(c))
                if u.path == "/api/rotations":
                    days = int((qs.get("days") or ["30"])[0])
                    return self._send(200, rotations(c, days))
                if u.path == "/api/references":
                    return self._send(200, all_refs(c, True))
                if u.path == "/api/collaborators":
                    return self._send(200, [r[0] for r in c.execute("SELECT name FROM collaborators ORDER BY name")])
                if u.path == "/api/proposals":
                    return self._send(200, [dict(r, cips=json.loads(r["cips"])) for r in
                                            c.execute("SELECT * FROM proposals ORDER BY created_at DESC LIMIT 50")])
                if u.path == "/api/export.csv":
                    rows = search_counts(c, qs)
                    out = io.StringIO()
                    w = csv.writer(out, delimiter=";")
                    w.writerow(COUNT_FIELDS)
                    for r in rows:
                        w.writerow([r.get(f, "") for f in COUNT_FIELDS])
                    return self._send(200, "﻿" + out.getvalue(), "text/csv; charset=utf-8",
                                      {"Content-Disposition": "attachment; filename=inventaires.csv"})
            return self._send(404, {"error": "introuvable"})
        except Exception as e:  # noqa: BLE001
            return self._send(500, {"error": str(e)})

    def do_POST(self):
        u = urlparse(self.path)
        try:
            if u.path == "/api/sync":
                result = sync(self._json())
                daily_backup()
                return self._send(200, result)
            if u.path == "/api/references":
                with _lock, db() as c:
                    upsert_ref(c, self._json())
                return self._send(200, {"ok": True})
            if u.path == "/api/references/import":
                n = import_csv(self._body().decode("utf-8-sig"))
                return self._send(200, {"ok": True, "imported": n})
            if u.path == "/api/collaborators":
                body = self._json()
                name = format_collaborator(body.get("first") or "", body.get("last") or "")
                if name:
                    with _lock, db() as c:
                        c.execute("INSERT OR IGNORE INTO collaborators(name) VALUES(?)", (name,))
                return self._send(200, {"ok": True})
            if u.path == "/api/proposals":
                p = self._json()
                pid = "P" + datetime.now().strftime("%Y%m%d%H%M%S")
                with _lock, db() as c:
                    c.execute("INSERT INTO proposals(id,kind,cips,created_at) VALUES(?,?,?,?)",
                              (pid, p.get("kind", "ROTATION"), json.dumps(p.get("cips", [])), now_iso()))
                return self._send(200, {"ok": True, "id": pid})
            return self._send(404, {"error": "introuvable"})
        except ValueError as e:
            return self._send(400, {"error": str(e)})
        except Exception as e:  # noqa: BLE001
            return self._send(500, {"error": str(e)})

    def do_DELETE(self):
        u = urlparse(self.path)
        parts = u.path.strip("/").split("/")
        with _lock, db() as c:
            if len(parts) == 3 and parts[:2] == ["api", "references"]:
                c.execute("UPDATE refs SET active=0, updated_at=? WHERE cip=?", (now_iso(), parts[2]))
                return self._send(200, {"ok": True})
            if len(parts) == 3 and parts[:2] == ["api", "collaborators"]:
                from urllib.parse import unquote
                c.execute("DELETE FROM collaborators WHERE name=?", (unquote(parts[2]),))
                return self._send(200, {"ok": True})
        return self._send(404, {"error": "introuvable"})


def main():
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(errors="replace")
        except (AttributeError, ValueError):
            pass
    init_db()
    daily_backup()
    httpd = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)
    url = server_url()
    print("=" * 60)
    print(" " + "".join(BRAND) + " - serveur local  v" + VERSION)
    print("=" * 60)
    print(" Adresse a saisir dans les smartphones :  " + url)
    print(" Consultation sur ce PC :                 http://localhost:%d" % PORT)
    print(" Donnees :                                " + DATA_DIR)
    print(" Laissez cette fenetre ouverte. Ctrl+C pour arreter.")
    print("=" * 60)
    if "--no-browser" not in sys.argv:
        threading.Timer(1.0, lambda: webbrowser.open("http://localhost:%d" % PORT)).start()
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
