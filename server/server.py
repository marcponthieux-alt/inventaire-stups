"""Serveur local « Inventaire stupéfiants ».

Fonctionne sur le PC de l'officine, sans internet :
- reçoit les inventaires des smartphones (Wi-Fi de l'officine) ;
- stocke tout dans une base SQLite à côté du programme ;
- sert une page web de consultation (PC et smartphones sur le Wi-Fi).
"""
import csv
import hmac
import io
import json
import secrets
import os
import shutil
import socket
import sqlite3
import sys
import threading
import webbrowser
from datetime import datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, unquote, urlparse

import lgo_pdf
import optical

VERSION = "1.10.0"
BRAND = ["Alice", "Inventaire", "Stup"]  # nom de la gamme, un mot par couleur
# « reseau » : les smartphones se synchronisent par le Wi-Fi.
# « optique » : aucun accès réseau ; échanges par codes affichés à l'écran (QR -> caméra, DataMatrix -> douchette).
MODE = os.environ.get("INVENTAIRE_MODE", "reseau")
OPTIQUE = MODE == "optique"
PORT = int(os.environ.get("INVENTAIRE_PORT", "8766" if OPTIQUE else "8765"))
BIND = "127.0.0.1" if OPTIQUE else "0.0.0.0"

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
    candidate = os.path.join(APP_DIR, "donnees_optique" if OPTIQUE else "donnees")
    try:
        os.makedirs(candidate, exist_ok=True)
        test = os.path.join(candidate, ".ecriture")
        with open(test, "w") as f:
            f.write("ok")
        os.remove(test)
        return candidate
    except OSError:
        base = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
        return os.path.join(base, "".join(BRAND), "donnees_optique" if OPTIQUE else "donnees")


DATA_DIR = _pick_data_dir()
DB_PATH = os.path.join(DATA_DIR, "inventaire.sqlite")
BACKUP_DIR = os.path.join(DATA_DIR, "sauvegardes")
PHOTO_DIR = os.path.join(DATA_DIR, "bons_livraison")
DEFAULT_PDF_DIR = os.path.join(os.path.dirname(DATA_DIR), "PDF_LGO")

SEED_REFERENCES = [  # liste du dépôt STUP (LGO, 01/12/2026) : CIP13, désignation, forme, unités/boîte
    ('3400939104355', 'ABSTRAL 100MCG CPR SUBLING 30 = FENTANYL GE BGR', 'Comprimé sublingual', 30),
    ('3400939104584', 'ABSTRAL 200MCG CPR SUBLING 30', 'Comprimé sublingual', 30),
    ('3400934951374', 'ACTISKENAN 5MG GELU BT 14', 'Gélule', 14),
    ('3400934990007', 'ACTISKENAN 10MG GELU BT 14', 'Gélule', 14),
    ('3400934991295', 'ACTISKENAN 20MG GELU BT 14', 'Gélule', 14),
    ('3400934992308', 'ACTISKENAN 30MG GELU BT 14', 'Gélule', 14),
    ('3400930233351', 'ACTISKENAN 10MG CPR ORO 14X1', 'Comprimé orodispersible', 14),
    ('3400930233313', 'ACTISKENAN 1MG CPR ORO 14X1', 'Comprimé orodispersible', 14),
    ('3400930233337', 'ACTISKENAN 2,5MG CPR ORO 14X1', 'Comprimé orodispersible', 14),
    ('3400930233368', 'ACTISKENAN 20MG CPR ORO 14X1', 'Comprimé orodispersible', 14),
    ('3400930233375', 'ACTISKENAN 30MG CPR ORO 14X1', 'Comprimé orodispersible', 14),
    ('3400930233344', 'ACTISKENAN 5MG CPR ORO 14X1', 'Comprimé orodispersible', 14),
    ('3400938873573', 'BUPRENORP BGR 8mg Cpr subl Plq/7 NPC VIATRIS', 'Comprimé sublingual', 7),
    ('3400938200867', 'BUPRENORP MYLA 1MG CPR SUBL 7', 'Comprimé sublingual', 7),
    ('3400937050432', 'BUPRENORPHINE 0,4MG VIATRIS CPR 7', 'Comprimé', 7),
    ('3400937464215', 'BUPRENORPHINE 2MG VIATRIS CPR SUBL 7', 'Comprimé sublingual', 7),
    ('3400938201000', 'BUPRENORPHINE 4MG VIATRIS CPR SUBL 7', 'Comprimé sublingual', 7),
    ('3400938201239', 'BUPRENORPHINE VIATRIS 6MG CPR SUBL 7', 'Comprimé sublingual', 7),
    ('3400936155411', 'CONCERTA LP 18MG CPR 28', 'Comprimé', 28),
    ('3400936155589', 'CONCERTA LP 36MG CPR 28', 'Comprimé', 28),
    ('3400930220139', 'FENTANYL 100MCG BGR CP SUB 30X1 NPC VIATRIS', 'Comprimé sublingual', 30),
    ('3400922303420', 'FENTANYL 100MCG/H VIATRIS D/TRANS 5', 'Dispositif transdermique', 5),
    ('3400922301938', 'FENTANYL 12MCG/H MYLAN D/TRANS 5', 'Dispositif transdermique', 5),
    ('3400938149500', 'FENTANYL 12MCG/H SANDOZ D/TRANS 5', 'Dispositif transdermique', 5),
    ('3400922302300', 'FENTANYL 25MCG/H MYLAN D/TRANS 5', 'Dispositif transdermique', 5),
    ('3400922302768', 'FENTANYL 50MCG/H MYLAN D/TRANS 5', 'Dispositif transdermique', 5),
    ('3400922303079', 'FENTANYL 75MCG/H VIATRIS D/TRANS 5', 'Dispositif transdermique', 5),
    ('3400949914531', 'FENTANYL BGR 50µg/h DISP TRANS B/5 NPC VIATRIS', 'Dispositif transdermique', 5),
    ('3400949481385', 'MEDIKINET 10mg Gél LM Plq/28', 'Gélule', 28),
    ('3400949481507', 'MEDIKINET 20mg Gél LM Plq/28', 'Gélule', 28),
    ('3400949481736', 'MEDIKINET 30mg Gél LM Plq/28', 'Gélule', 28),
    ('3400949482108', 'MEDIKINET 40mg Gél LM Plq/28', 'Gélule', 28),
    ('3400949478545', 'MEDIKINET 5mg Gél LM Plq/28', 'Gélule', 28),
    ('3400937914628', 'METHADONE CHLORHYD 1MG GELU 7', 'Gélule', 7),
    ('3400933894580', 'METHADONE CHLORHYD 5MG 3ML75', 'Solution buvable', 1),
    ('3400937914796', 'METHADONE CHLORHYD 5MG GELU 7', 'Gélule', 7),
    ('3400933894351', 'METHADONE CHLORHYD 10MG 7ML5', 'Solution buvable', 1),
    ('3400937914857', 'METHADONE CHLORHYD 10MG GELU 7', 'Gélule', 7),
    ('3400933894412', 'METHADONE CHLORHYD 20MG 15ML', 'Solution buvable', 1),
    ('3400937914918', 'METHADONE CHLORHYD 20MG GELU 7', 'Gélule', 7),
    ('3400934004155', 'METHADONE CHLORHYD 40MG 15ML', 'Solution buvable', 1),
    ('3400938050813', 'METHADONE CHLORHYD 40MG GELU 7', 'Gélule', 7),
    ('3400934004216', 'METHADONE CHLORHYD 60MG 15ML', 'Solution buvable', 1),
    ('3400928001535', 'METHYLPHEN MYL PH 36mg Cpr LP Fl/28', 'Comprimé', 28),
    ('3400930227886', 'METHYLPHENIDATE LP 10MG ARW GEL 28', 'Gélule', 28),
    ('3400930227893', 'METHYLPHENIDATE LP 20MG ARW GEL 28', 'Gélule', 28),
    ('3400930227909', 'METHYLPHENIDATE LP 30MG ARW GEL 28', 'Gélule', 28),
    ('3400930227916', 'METHYLPHENIDATE LP 40MG ARW GEL 28', 'Gélule', 28),
    ('3400928001825', 'METHYLPHENIDATE LP 54MG VTS CPR28', 'Comprimé', 28),
    ('3400928001306', 'METHYLPHENIDATE VTS LP 18mg CPR FL 28', 'Comprimé', 28),
    ('3400934410932', 'MORPHINE 20MG/ML LAV AMP 1ML 10', 'Ampoule injectable', 10),
    ('3400936905771', 'MORPHINE 40MG/ML AGUET AMP 10ML 10', 'Ampoule injectable', 10),
    ('3400934291234', 'MORPHINE 50MG/5ML LAV AMP 5ML 10', 'Ampoule injectable', 10),
    ('3400936911635', 'MORPHINE CHL AGT 100mg/10ml S inj 10Amp NPD', 'Ampoule injectable', 10),
    ('3400936907553', 'MORPHINE COOPER 10MG/1ML BT10 AMPOULES', 'Ampoule injectable', 10),
    ('3400934387258', 'ORAMORPH SOL BUV 10MG/5ML BOITE DE 10', 'Solution buvable', 10),
    ('3400936587281', 'ORAMORPH SOL BUV 20MG/ML 1', 'Solution buvable', 1),
    ('3400930068571', 'OXYCODONE ARRW 10mg Gél Plq/14', 'Gélule', 14),
    ('3400930068519', 'OXYCODONE ARRW 5mg Gél Plq/14', 'Gélule', 14),
    ('3400927789045', 'OXYCODONE BGR LP 30mg Cpr pe Plq/28x1NPC', 'Comprimé', 28),
    ('3400927889370', 'OXYCODONE LP 10MG VIATRIS CPR 28', 'Comprimé', 28),
    ('3400930306932', 'OXYCODONE LP 15MG VIATRIS CPR 28X1', 'Comprimé', 28),
    ('3400927889721', 'OXYCODONE LP 20MG VIATRIS CPR 28', 'Comprimé', 28),
    ('3400930306949', 'OXYCODONE LP 30MG VIATRIS CPR 28X1', 'Comprimé', 28),
    ('3400927890031', 'OXYCODONE LP 40mg MYLAN CP 28', 'Comprimé', 28),
    ('3400927889080', 'OXYCODONE VIATRIS LP cinq MG 28 CP', 'Comprimé', 28),
    ('3400938042139', 'OXYNORMORO 5MG CPR ORODISP 14CP', 'Comprimé orodispersible', 14),
    ('3400938042597', 'OXYNORMORO 10MG CPR ORODISP 14 CP', 'Comprimé orodispersible', 14),
    ('3400938042887', 'OXYNORMORO 20MG CPR ORODISP 14', 'Comprimé orodispersible', 14),
    ('3400949726165', 'QUASYM LP 10MG GELU BT 28', 'Gélule', 28),
    ('3400949726226', 'QUASYM LP 20MG GELU BT 28', 'Gélule', 28),
    ('3400949726745', 'QUASYM LP 30MG GELU BT 28', 'Gélule', 28),
    ('3400930299944', 'RITALIN 30MG GELULE 30 AET', 'Gélule', 30),
    ('3400933929404', 'RITALINE 10MG CPR SEC BT 30', 'Comprimé', 30),
    ('3400941686535', 'RITALINE LP 10MG GELU FL 28', 'Gélule', 28),
    ('3400936534933', 'RITALINE LP 20MG GELU FL 28', 'Gélule', 28),
    ('3400933323523', 'SKENAN LP 10MG GELU BT 14', 'Gélule', 14),
    ('3400933323691', 'SKENAN LP 30MG GELU BT 14', 'Gélule', 14),
    ('3400933323752', 'SKENAN LP 60MG GELU BT 14', 'Gélule', 14),
    ('3400933323813', 'SKENAN LP 100MG GELU BT 14', 'Gélule', 14),
    ('3400933951405', 'SUBUTEX 2MG CPR SUBLING BT 7', 'Comprimé sublingual', 7),
    ('3400933943998', 'SUBUTEX 8MG CPR SUBLING BT 7', 'Comprimé sublingual', 7),
]

COUNT_FIELDS = [
    "id", "session_id", "session_type", "counted_at", "collaborator", "cip", "name",
    "units_per_box", "theo", "boxes", "units", "total", "result",
    "comment", "off_list", "device",  # lot, péremption et n° de série : jamais enregistrés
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
    os.makedirs(PHOTO_DIR, exist_ok=True)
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
            CREATE TABLE IF NOT EXISTS lgo_exports (
                id TEXT PRIMARY KEY, created_at TEXT, n INTEGER, ecarts INTEGER,
                filename TEXT, content BLOB, operator TEXT);
            CREATE TABLE IF NOT EXISTS lgo_lines (
                export_id TEXT, cip TEXT, count_id TEXT, counted_at TEXT, total INTEGER, result TEXT);
            CREATE INDEX IF NOT EXISTS lgo_lines_cip ON lgo_lines(cip);
            CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT);
            CREATE TABLE IF NOT EXISTS photos (
                id TEXT PRIMARY KEY, session_id TEXT, taken_at TEXT, collaborator TEXT,
                filename TEXT, comment TEXT, received_at TEXT);
            """
        )
        # lot, péremption et n° de série ne sont pas conservés : purge des valeurs éventuellement reçues
        c.execute("UPDATE counts SET lot=NULL, exp=NULL, serial=NULL WHERE lot IS NOT NULL OR exp IS NOT NULL OR serial IS NOT NULL")
        cols = [r[1] for r in c.execute("PRAGMA table_info(lgo_exports)")]
        if "kind" not in cols:
            c.execute("ALTER TABLE lgo_exports ADD COLUMN kind TEXT")
        # références de base : ajoutées si absentes, sans écraser les modifications faites sur le PC
        c.executemany(
            "INSERT OR IGNORE INTO refs(cip,name,form,units_per_box,active,updated_at) VALUES(?,?,?,?,1,?)",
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

def lgo_dates(c):
    """Date de dernière mise à jour LGO (= date de génération du fichier d'import) par CIP."""
    return {r[0]: r[1] for r in c.execute(
        "SELECT l.cip, MAX(e.created_at) FROM lgo_lines l JOIN lgo_exports e ON e.id = l.export_id GROUP BY l.cip")}


def all_refs(c, include_inactive=False):
    q = "SELECT * FROM refs" + ("" if include_inactive else " WHERE active=1") + " ORDER BY name"
    dates = lgo_dates(c)
    return [dict(r, lgo_date=dates.get(r["cip"])) for r in c.execute(q)]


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


def rotations(c, days, basis="alice"):
    """basis = "alice" : date du dernier inventaire AliceInventaireStup ;
    basis = "lgo" : date de la dernière mise à jour du LGO (génération du fichier d'import)."""
    limit = datetime.now() - timedelta(days=days)
    by = counts_by_cip(c)
    out = []
    for ref in all_refs(c):
        lst = by.get(ref["cip"], [])
        last = lst[-1] if lst else None
        ref_date = ref["lgo_date"] if basis == "lgo" else (last["counted_at"] if last else None)
        if ref_date:
            dt = datetime.fromisoformat(ref_date[:19])
            if dt > limit:
                continue
            age = (datetime.now() - dt).days
        else:
            age = None
        out.append({
            "cip": ref["cip"], "name": ref["name"], "units_per_box": ref["units_per_box"],
            "last_date": ref_date,
            "last_who": (last["collaborator"] if last else None) if basis != "lgo" else None,
            "alice_date": last["counted_at"] if last else None,
            "lgo_date": ref["lgo_date"],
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


def _clock_skew(payload):
    """Décalage (s) entre l'horloge du PC et celle du téléphone ; ignoré sous 90 s."""
    try:
        dev = datetime.fromisoformat(str(payload.get("device_time"))[:19])
    except (TypeError, ValueError):
        return 0
    skew = (datetime.now() - dev).total_seconds()
    return int(skew) if abs(skew) >= 90 else 0


def _shift(ts, skew):
    if not skew or not ts:
        return ts
    try:
        return (datetime.fromisoformat(ts[:19]) + timedelta(seconds=skew)).strftime("%Y-%m-%dT%H:%M:%S")
    except ValueError:
        return ts


def sync(payload, ip=""):
    skew = _clock_skew(payload)
    for cnt in payload.get("counts", []):
        cnt["counted_at"] = _shift(cnt.get("counted_at"), skew)
    for se in payload.get("sessions", []):
        se["started_at"] = _shift(se.get("started_at"), skew)
        se["finished_at"] = _shift(se.get("finished_at"), skew)
    if payload.get("counts") or payload.get("sessions") or skew:
        who = sorted({x.get("collaborator") or "?" for x in payload.get("counts", []) + payload.get("sessions", [])})
        journal("SYNCHRO", ip, "%s · %s · %d comptage(s), %d inventaire(s) terminé(s)%s"
                % (payload.get("device", "?"), ", ".join(who) or "-", len(payload.get("counts", [])),
                   len(payload.get("sessions", [])), " · horloge du téléphone corrigée de %+d s" % skew if skew else ""))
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
            "clock_skew": skew,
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


TYPE_TAGS = {"RECEPTION": "#INV_RECEPTION", "ROTATION": "#INV_ROTATION", "ECART": "#INV_ECART", "LIBRE": "#INV_LIBRE"}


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
    lines += ["BILAN :", "%d ❌ #ECART" % n["ECART"], "%d ✅ #CONFORME" % n["CONFORME"]]
    if n["SANSTHEO"]:
        lines.append("%d ⚪ #SANSTHEO" % n["SANSTHEO"])
    attention, conformes = [], []
    for c in counts:
        upb = c["units_per_box"] or 1
        dec = "%d bt + %d u" % (c["total"] // upb, c["total"] % upb)
        if c["result"] == "CONFORME":
            grp, txt = conformes, "✅ %s : %d u (%s)" % (c["name"], c["total"], dec)
        elif c["result"] == "ECART":
            d = c["total"] - c["theo"]
            grp, txt = attention, "❌ #ECART %s : %d u / théo %d (%s%d)" % (c["name"], c["total"], c["theo"], "+" if d > 0 else "", d)
        else:
            grp, txt = attention, "⚪ #SANSTHEO %s : %d u (%s)" % (c["name"], c["total"], dec)
        grp.append(txt)
        if c["comment"]:
            grp.append("     « %s »" % c["comment"])
    # écarts d'abord ; 2 lignes vides avant les conformes
    body = "\n\n\n".join("\n".join(g) for g in (attention, conformes) if g)
    return "\n".join(lines) + "\n\n" + body


def list_sessions(c, qs):
    """Inventaires (un par séance) avec leur topo, du plus récent au plus ancien."""
    by = {}
    for r in c.execute("SELECT * FROM counts ORDER BY counted_at"):
        by.setdefault(r["session_id"], []).append(dict(r))
    stored = {r["id"]: dict(r) for r in c.execute("SELECT * FROM sessions")}
    photos = {}
    for r in c.execute("SELECT id, session_id FROM photos WHERE session_id IS NOT NULL"):
        photos.setdefault(r[1], []).append(r[0])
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
            "photos": photos.get(sid, []),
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


# ---------------------------------------------------------------- export vers le LGO

LGO_MAX_MINUTES = 30  # export autorisé jusqu'à 30 min après la fin de l'inventaire
LGO_DEFAULTS = {
    "lgo_sep": "POSITIONS",  # "POSITIONS" (format LGPI), ";" "," "TAB" ou "FIXE"
    # format « AliceInventaireStup » déclaré dans LGPI : colonne:position:taille
    "lgo_layout": "cip13:1:13;quantite:15:5;designation:22:40",
    "lgo_columns": "cip13;quantite",
    "lgo_header": "0",
    "lgo_ext": "txt",
    "lgo_encoding": "cp1252",
    "lgo_date_format": "%d/%m/%Y",
    "pdf_dir": "",  # dossier où le LGO enregistre les PDF (vide = dossier PDF_LGO à côté du programme)
}
LGO_COLUMNS = {
    "cip13": "CIP13", "cip7": "CIP7", "quantite": "Quantité (unités)", "boites": "Boîtes pleines",
    "unites": "Unités boîte entamée", "designation": "Désignation", "date": "Date de mise à jour LGO",
    "date_inventaire": "Date de l'inventaire",
}


def get_settings(c):
    out = dict(LGO_DEFAULTS)
    for k, v in c.execute("SELECT key, value FROM settings"):
        out[k] = v
    return out


def save_settings(c, data):
    for k in LGO_DEFAULTS:
        if k in data and data[k] is not None:
            c.execute("INSERT OR REPLACE INTO settings(key, value) VALUES(?, ?)", (k, str(data[k])))


def lgo_status(cnt, finished_at, now=None):
    """conforme / ecart / sanstheo (exportables) ; en_cours ou trop_ancien (interdits).
    Export autorisé seulement pour un inventaire TERMINÉ il y a moins de 30 minutes."""
    now = now or datetime.now()
    if not finished_at:
        return "en_cours"
    fin = datetime.fromisoformat(finished_at[:19])
    if now - fin > timedelta(minutes=LGO_MAX_MINUTES) or fin > now + timedelta(minutes=5):
        return "trop_ancien"
    return {"CONFORME": "conforme", "ECART": "ecart"}.get(cnt["result"], "sanstheo")


def lgo_pending(c):
    """Dernier comptage de chaque référence, pas encore transmis au LGO."""
    last_sent = {r[0]: r[1] for r in c.execute("SELECT cip, MAX(counted_at) FROM lgo_lines GROUP BY cip")}
    finished = {r[0]: r[1] for r in c.execute("SELECT id, finished_at FROM sessions")}
    dates = lgo_dates(c)
    now = datetime.now()
    out = []
    for cip, lst in counts_by_cip(c).items():
        last = lst[-1]
        if last_sent.get(cip) and last["counted_at"] <= last_sent[cip]:
            continue
        fin = finished.get(last["session_id"])
        last["finished_at"] = fin
        last["status"] = lgo_status(last, fin, now)
        last["lgo_date"] = dates.get(cip)
        last["age_minutes"] = int((now - datetime.fromisoformat(fin[:19])).total_seconds() // 60) if fin else None
        out.append(last)
    order = {"conforme": 0, "ecart": 1, "sanstheo": 2, "en_cours": 3, "trop_ancien": 4}
    out.sort(key=lambda x: (order[x["status"]], x["name"]))
    return out


def _cip7(cip13):
    return cip13[5:12] if len(cip13) == 13 and cip13.startswith("34009") else ""


def build_lgo_file(rows, cfg, when):
    cols = [x.strip() for x in cfg["lgo_columns"].replace(",", ";").split(";") if x.strip() in LGO_COLUMNS]
    sep = {"TAB": "\t", "FIXE": ""}.get(cfg["lgo_sep"], cfg["lgo_sep"])
    widths = {"cip13": 13, "cip7": 7, "quantite": 6, "boites": 5, "unites": 5, "designation": 40,
              "date": 10, "date_inventaire": 10}

    def val(r, col):
        upb = r["units_per_box"] or 1
        return {
            "cip13": r["cip"], "cip7": _cip7(r["cip"]), "quantite": str(r["total"]),
            "boites": str(r["total"] // upb), "unites": str(r["total"] % upb),
            "designation": (r["name"] or "").replace(sep or ";", " ") if sep else (r["name"] or ""),
            "date": when.strftime(cfg["lgo_date_format"]),
            "date_inventaire": datetime.fromisoformat(r["counted_at"][:19]).strftime(cfg["lgo_date_format"]),
        }[col]

    if cfg["lgo_sep"] == "POSITIONS":
        spec = []
        for part in cfg["lgo_layout"].split(";"):
            bits = part.strip().split(":")
            if len(bits) == 3 and bits[0] in LGO_COLUMNS:
                spec.append((bits[0], int(bits[1]), int(bits[2])))
        out = []
        for r in rows:
            width = max(p + t - 1 for _, p, t in spec) if spec else 0
            line = [" "] * width
            for col, pos, size in spec:
                v = val(r, col)
                v = v.rjust(size, "0")[-size:] if col in ("quantite", "boites", "unites") else v[:size].ljust(size)
                line[pos - 1:pos - 1 + size] = list(v)
            out.append("".join(line).rstrip())
        return ("\r\n".join(out) + "\r\n").encode(cfg["lgo_encoding"], errors="replace")

    lines = []
    if cfg["lgo_header"] == "1":
        lines.append((sep or " ").join(LGO_COLUMNS[col] for col in cols))
    for r in rows:
        if sep:
            lines.append(sep.join(val(r, col) for col in cols))
        else:  # largeur fixe
            parts = []
            for col in cols:
                v = val(r, col)
                w = widths[col]
                parts.append(v.rjust(w, "0") if col in ("quantite", "boites", "unites") else v[:w].ljust(w))
            lines.append("".join(parts))
    return ("\r\n".join(lines) + "\r\n").encode(cfg["lgo_encoding"], errors="replace")


def lgo_export(c, cips, kind, confirm_ecarts, operator=""):
    """kind = "CONFORMES" (stocks conformes) ou "ECARTS" (écarts et sans stock théorique, avec confirmation)."""
    allowed = {"CONFORMES": ("conforme",), "ECARTS": ("ecart", "sanstheo")}[kind]
    pending = {p["cip"]: p for p in lgo_pending(c)}
    chosen = [pending[x] for x in cips if x in pending]
    if not chosen:
        raise ValueError("Aucune référence à exporter")
    refused = [p["name"] for p in chosen if p["status"] in ("en_cours", "trop_ancien")]
    if refused:
        raise ValueError("Export interdit (inventaire non terminé ou terminé depuis plus de %d min) : %s"
                         % (LGO_MAX_MINUTES, ", ".join(refused)))
    wrong = [p["name"] for p in chosen if p["status"] not in allowed]
    if wrong:
        raise ValueError("Ces références ne vont pas dans ce fichier : " + ", ".join(wrong))
    if kind == "ECARTS" and not confirm_ecarts:
        raise ValueError("Confirmation requise pour les écarts / sans stock théorique")
    cfg = get_settings(c)
    when = datetime.now()
    eid = "LGO" + when.strftime("%Y%m%d-%H%M%S") + ("C" if kind == "CONFORMES" else "E")
    filename = "import_stup_%s_%s.%s" % ("conformes" if kind == "CONFORMES" else "ecarts", when.strftime("%Y%m%d_%H%M%S"),
                                         cfg["lgo_ext"].lstrip("."))
    content = build_lgo_file(chosen, cfg, when)
    n_ecarts = sum(1 for p in chosen if p["status"] != "conforme")
    c.execute("INSERT INTO lgo_exports(id, created_at, n, ecarts, filename, content, operator, kind) VALUES(?,?,?,?,?,?,?,?)",
              (eid, when.strftime("%Y-%m-%dT%H:%M:%S"), len(chosen), n_ecarts, filename, content, operator, kind))
    c.executemany("INSERT INTO lgo_lines(export_id, cip, count_id, counted_at, total, result) VALUES(?,?,?,?,?,?)",
                  [(eid, p["cip"], p["id"], p["counted_at"], p["total"], p["result"]) for p in chosen])
    return {"id": eid, "filename": filename, "n": len(chosen)}


def lgo_exports(c):
    out = []
    for e in c.execute("SELECT id, created_at, n, ecarts, filename, operator, kind FROM lgo_exports ORDER BY created_at DESC LIMIT 200"):
        d = dict(e)
        d["lines"] = [dict(r) for r in c.execute(
            "SELECT l.cip, l.total, l.result, l.counted_at, r.name FROM lgo_lines l LEFT JOIN refs r ON r.cip = l.cip "
            "WHERE l.export_id = ? ORDER BY r.name", (e["id"],))]
        out.append(d)
    return out


# ---------------------------------------------------------------- PDF du LGO (dossier surveillé)

PDF_MAX_MINUTES = {lgo_pdf.RECEPTIONNES: 30, lgo_pdf.INVENTAIRE: 30}
PDF_LABEL = {lgo_pdf.RECEPTIONNES: "Stupéfiants réceptionnés", lgo_pdf.INVENTAIRE: "Inventaire"}


def pdf_dir(c):
    d = get_settings(c).get("pdf_dir") or DEFAULT_PDF_DIR
    os.makedirs(d, exist_ok=True)
    return d


def _age_minutes(iso):
    return int((datetime.now() - datetime.fromisoformat(iso[:19])).total_seconds() // 60)


def list_pdfs(c, days=7):
    folder = pdf_dir(c)
    upb = {r["cip"]: r["units_per_box"] for r in all_refs(c, True)}
    limit = datetime.now().timestamp() - days * 86400
    out = []
    for name in os.listdir(folder):
        path = os.path.join(folder, name)
        if not name.lower().endswith(".pdf") or not os.path.isfile(path) or os.path.getmtime(path) < limit:
            continue
        r = lgo_pdf.parse_file(path, upb)
        age = _age_minutes(r["generated_at"])
        out.append({
            "file": name, "type": r["type"], "label": PDF_LABEL.get(r["type"], "Non reconnu"),
            "generated_at": r["generated_at"], "stamp_found": bool(r["stamp"]), "age_minutes": age,
            "n": len(r["rows"]), "error": r["error"],
            "usable": bool(r["type"] and not r["error"] and age <= PDF_MAX_MINUTES.get(r["type"], 0)),
            "max_minutes": PDF_MAX_MINUTES.get(r["type"]),
        })
    out.sort(key=lambda x: x["generated_at"], reverse=True)
    return out


def pdf_rows(c, name):
    path = os.path.join(pdf_dir(c), os.path.basename(name))
    if not os.path.isfile(path):
        raise ValueError("Fichier introuvable")
    refs = {r["cip"]: r for r in all_refs(c, True)}
    r = lgo_pdf.parse_file(path, {k: v["units_per_box"] for k, v in refs.items()})
    rows = []
    for x in r["rows"]:
        ref = refs.get(x["cip"])
        rows.append({"cip": x["cip"], "stock": x["stock"], "received": x.get("received"),
                     "name": ref["name"] if ref else (x.get("name") or ""), "units_per_box": ref["units_per_box"] if ref else 1,
                     "known": bool(ref)})
    return r, rows


def find_stocks(c, kind):
    """Stocks du PDF le plus récent du type demandé, s'il a été généré il y a moins de 30 min."""
    files = [f for f in list_pdfs(c, days=2) if f["type"] == kind and not f["error"]]
    if not files:
        return {"found": False, "reason": "Aucun PDF « %s » dans le dossier du PC" % PDF_LABEL[kind]}
    newest = files[0]
    if not newest["usable"]:
        return {"found": False, "reason": "Le PDF « %s » le plus récent date de %d min (maximum %d min). Regénérez-le depuis le LGO."
                % (PDF_LABEL[kind], newest["age_minutes"], PDF_MAX_MINUTES[kind]), "age_minutes": newest["age_minutes"]}
    _, rows = pdf_rows(c, newest["file"])
    if kind == lgo_pdf.INVENTAIRE:  # « Liste des produits » : tout le dépôt, y compris des produits à 0 hors liste
        known = {r["cip"] for r in all_refs(c, True)}
        rows = [r for r in rows if r["cip"] in known or r["stock"]]
    return {"found": True, "type": kind, "file": newest["file"], "generated_at": newest["generated_at"],
            "age_minutes": newest["age_minutes"], "rows": rows}


def save_pdf(c, name, data):
    if not data.startswith(b"%PDF"):
        raise ValueError("Ce fichier n'est pas un PDF")
    base = os.path.basename(name or "document.pdf")
    base = "".join(ch for ch in base if ch.isalnum() or ch in " ._-()") or "document.pdf"
    if not base.lower().endswith(".pdf"):
        base += ".pdf"
    folder = pdf_dir(c)
    path = os.path.join(folder, base)
    stem, n = base[:-4], 1
    while os.path.exists(path):
        path = os.path.join(folder, "%s (%d).pdf" % (stem, n))
        n += 1
    with open(path, "wb") as f:
        f.write(data)
    return os.path.basename(path)


# ---------------------------------------------------------------- bons de livraison (photos)

def save_photo(c, qs, data):
    pid = "".join(ch for ch in (qs.get("id") or [""])[0] if ch.isalnum() or ch in "-_")
    if not pid or not data.startswith(b"\xff\xd8"):
        raise ValueError("Photo invalide")
    filename = pid + ".jpg"
    with open(os.path.join(PHOTO_DIR, filename), "wb") as f:
        f.write(data)
    c.execute("INSERT OR REPLACE INTO photos(id, session_id, taken_at, collaborator, filename, comment, received_at)"
              " VALUES(?,?,?,?,?,?,?)",
              (pid, (qs.get("session") or [""])[0] or None, (qs.get("taken_at") or [""])[0],
               (qs.get("collab") or [""])[0], filename, (qs.get("comment") or [""])[0], now_iso()))


def list_photos(c):
    sess = {r["id"]: dict(r) for r in c.execute("SELECT id, type, finished_at FROM sessions")}
    out = []
    for r in c.execute("SELECT * FROM photos ORDER BY taken_at DESC LIMIT 500"):
        d = dict(r)
        s_ = sess.get(d["session_id"]) or {}
        d["session_type"] = s_.get("type")
        d["session_date"] = s_.get("finished_at")
        out.append(d)
    return out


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


# ---------------------------------------------------------------- sécurité : jeton d'appairage

_TOKEN_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
_token_cache = None


def _norm_token(t):
    return "".join(ch for ch in (t or "").upper() if ch.isalnum())


def api_token(regenerate=False):
    """Code d'appairage (ex. K7QM-2XR9-4TPA) : exigé pour tout accès qui ne vient pas du PC lui-même."""
    global _token_cache
    with db() as c:
        row = c.execute("SELECT value FROM settings WHERE key='api_token'").fetchone()
        if row and not regenerate:
            _token_cache = row[0]
        else:
            raw = "".join(secrets.choice(_TOKEN_ALPHABET) for _ in range(12))
            _token_cache = "-".join(raw[i:i + 4] for i in range(0, 12, 4))
            c.execute("INSERT OR REPLACE INTO settings(key, value) VALUES('api_token', ?)", (_token_cache,))
    return _token_cache


def token_matches(candidate):
    tok = _token_cache or api_token()
    return bool(candidate) and hmac.compare_digest(_norm_token(candidate), _norm_token(tok))


# ---------------------------------------------------------------- journal des échanges (traçabilité)

_journal_lock = threading.Lock()


def journal(event, ip="", detail=""):
    line = "%s | %-14s | %-15s | %s\n" % (datetime.now().strftime("%Y-%m-%d %H:%M:%S"), event, ip, detail)
    with _journal_lock:
        with open(os.path.join(DATA_DIR, "journal_echanges.log"), "a", encoding="utf-8") as f:
            f.write(line)


def read_journal(n=300):
    path = os.path.join(DATA_DIR, "journal_echanges.log")
    if not os.path.exists(path):
        return []
    with open(path, encoding="utf-8") as f:
        return f.readlines()[-n:][::-1]


# ---------------------------------------------------------------- démarrage automatique avec Windows

def _startup_file():
    appdata = os.environ.get("APPDATA")
    if os.name != "nt" or not appdata:
        return None
    return os.path.join(appdata, "Microsoft", "Windows", "Start Menu", "Programs", "Startup",
                        "AliceInventaireStupOptique.cmd" if OPTIQUE else "AliceInventaireStup.cmd")


def autostart_status():
    f = _startup_file()
    return {"supported": bool(f and getattr(sys, "frozen", False)), "enabled": bool(f and os.path.exists(f))}


def set_autostart(enable):
    f = _startup_file()
    if not f or not getattr(sys, "frozen", False):
        raise ValueError("Disponible uniquement avec le programme Windows (.exe)")
    if enable:
        with open(f, "w", encoding="cp1252", errors="replace") as fh:
            fh.write('@echo off\r\ncd /d "%s"\r\nstart "AliceInventaireStup%s" /min "%s" --no-browser\r\n'
                     % (os.path.dirname(sys.executable), " Optique" if OPTIQUE else "", sys.executable))
    elif os.path.exists(f):
        os.remove(f)
    return autostart_status()


def server_url():
    return "http://%s:%d" % ("localhost" if OPTIQUE else lan_ip(), PORT)


# ---------------------------------------------------------------- échanges optiques

_assembler = optical.Assembler()
_RESULT_CODES = {"C": "CONFORME", "E": "ECART", "S": "SANSTHEO"}


def _short_cip(cip):
    return cip[5:] if len(cip) == 13 and cip.startswith("34009") else cip


def _full_cip(c):
    c = str(c)
    return "34009" + c if len(c) == 8 else c


def optical_stocks(c, kind):
    """Stocks du PDF du LGO (moins de 30 min) mis en QR codes pour la caméra du téléphone."""
    res = find_stocks(c, kind)
    if not res["found"]:
        return res
    lgo = {_short_cip(k): v[:10].replace("-", "") for k, v in lgo_dates(c).items() if v}
    payload = {"v": 1, "k": kind, "g": res["generated_at"], "n": now_iso(),
               "r": [[_short_cip(r["cip"]), r["stock"]] for r in res["rows"]], "lgo": lgo}
    frames = optical.encode(payload, optical.KIND_STOCKS, chunk=700)  # QR moins denses, défilement
    return {"found": True, "type": kind, "file": res["file"], "generated_at": res["generated_at"],
            "age_minutes": res["age_minutes"], "n": len(res["rows"]), "n_lgo": len(lgo),
            "codes": [qr_svg(f).decode("utf-8") for f in frames]}


def optical_refs(c):
    """Toutes les références du PC (à n'utiliser qu'après une modification sur le PC)."""
    refs = all_refs(c, True)
    payload = {"v": 1, "k": "REFS", "n": now_iso(),
               "refs": [[_short_cip(r["cip"]), r["name"], r["units_per_box"], r["active"]] for r in refs]}
    frames = optical.encode(payload, optical.KIND_STOCKS, chunk=700)
    return {"n": len(refs), "codes": [qr_svg(f).decode("utf-8") for f in frames]}


def optical_list(c, list_kind, cips):
    """Liste de contrôle (faibles rotations / écarts) pour le téléphone, avec les stocks du PDF
    « Inventaire » s'il a moins de 30 min (sinon la liste seule : stocks à saisir sur le téléphone)."""
    if not cips:
        raise ValueError("Aucune référence sélectionnée")
    stocks = find_stocks(c, lgo_pdf.INVENTAIRE)
    lgo = {_short_cip(k): v[:10].replace("-", "") for k, v in lgo_dates(c).items() if v}
    payload = {"v": 1, "k": "LISTE", "lk": list_kind, "list": [_short_cip(x) for x in cips],
               "g": stocks["generated_at"] if stocks["found"] else None, "n": now_iso(),
               "r": [[_short_cip(r["cip"]), r["stock"]] for r in stocks["rows"]] if stocks["found"] else [],
               "lgo": lgo}
    frames = optical.encode(payload, optical.KIND_STOCKS, chunk=700)
    return {"n_list": len(cips), "with_stocks": stocks["found"], "age_minutes": stocks.get("age_minutes"),
            "reason": None if stocks["found"] else stocks["reason"], "n_lgo": len(lgo),
            "codes": [qr_svg(f).decode("utf-8") for f in frames]}


def import_optical(data):
    """Inventaires transmis par la douchette -> même traitement qu'une synchronisation réseau."""
    refs = {}
    with db() as c:
        refs = {r["cip"]: r for r in all_refs(c, True)}
    device = data.get("d") or "optique"
    counts, sessions, new_refs, collabs = [], [], [], set()
    for se in data.get("s", []):
        sid, stype, collab, start, fin = se["i"], se["y"], se.get("c") or "", se.get("a"), se.get("f")
        collabs.add(collab)
        for r in se.get("r", []):
            new_refs.append({"cip": _full_cip(r[0]), "name": r[1], "units_per_box": r[2], "form": r[3] if len(r) > 3 else ""})
        names = {_full_cip(r[0]): (r[1], r[2]) for r in se.get("r", [])}
        t0 = datetime.fromisoformat(start[:19]) if start else datetime.now()
        for l in se.get("l", []):
            # ligne : [cip, théorique (ou null), total compté, minutes depuis le début (, hors liste, commentaire)]
            cip, theo, total, minutes = l[0], l[1], int(l[2]), int(l[3] or 0)
            off = int(l[4]) if len(l) > 4 else 0
            comment = l[5] if len(l) > 5 else ""
            offset = minutes * 60
            cip = _full_cip(cip)
            ref = refs.get(cip)
            name, upb = (ref["name"], ref["units_per_box"]) if ref else names.get(cip, ("CIP " + cip, 1))
            upb = max(1, int(upb or 1))
            boxes, units = total // upb, total % upb
            res = "S" if theo is None else ("C" if int(theo) == total else "E")
            counts.append({
                "id": "%s_%s" % (sid, cip), "session_id": sid, "session_type": stype,
                "counted_at": (t0 + timedelta(seconds=int(offset or 0))).strftime("%Y-%m-%dT%H:%M:%S"),
                "collaborator": collab, "cip": cip, "name": name, "units_per_box": upb, "theo": theo,
                "boxes": boxes, "units": units, "total": total, "result": _RESULT_CODES.get(res, "SANSTHEO"),
                "comment": comment or "", "off_list": int(off or 0), "device": device,
            })
        sessions.append({"id": sid, "type": stype, "collaborator": collab, "started_at": start,
                         "finished_at": fin, "topo": None, "device": device})
    sync({"device": device, "counts": counts, "sessions": sessions, "references": new_refs,
          "collaborators": sorted(x for x in collabs if x)}, "optique")
    return {"sessions": [{"type": s["type"], "collaborator": s["collaborator"], "finished_at": s["finished_at"],
                          "n": sum(1 for x in counts if x["session_id"] == s["id"]),
                          "ecarts": sum(1 for x in counts if x["session_id"] == s["id"] and x["result"] == "ECART")}
                         for s in sessions]}


def qr_svg(text):
    try:
        import segno
    except ImportError:
        return None
    buf = io.BytesIO()
    segno.make(text, error="m").save(buf, kind="svg", scale=8, border=4, omitsize=True)  # viewBox : redimensionnable sans être coupé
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

    # --- contrôle d'accès : le PC lui-même est toujours autorisé ; les autres appareils
    #     doivent présenter le code d'appairage (en-tête Bearer, ou cookie pour le navigateur).
    def _is_local(self):
        return self.client_address[0] in ("127.0.0.1", "::1", "::ffff:127.0.0.1")

    def _cookie_token(self):
        for part in (self.headers.get("Cookie") or "").split(";"):
            k, _, v = part.strip().partition("=")
            if k == "alice_token":
                return v
        return None

    def _authorized(self):
        h = self.headers.get("Authorization") or ""
        if h.startswith("Bearer ") and token_matches(h[7:].strip()):
            return True
        return self._is_local() or token_matches(self._cookie_token())

    def _deny(self, path):
        journal("ACCES REFUSE", self.client_address[0], path)
        if path.startswith("/api/"):
            return self._send(401, {"error": "Code d'appairage requis : scannez le QR code du PC (Réglages de l'application)."})
        return self._send(401, "<!doctype html><meta charset=utf-8><meta name=viewport content='width=device-width'>"
                               "<body style='font-family:sans-serif;padding:24px'><h2>Accès protégé</h2>"
                               "<p>Pour consulter depuis un smartphone, scannez le QR code « Consultation depuis un smartphone » "
                               "affiché sur le PC (page de consultation, onglet Réglages).</p></body>", "text/html; charset=utf-8")

    def do_GET(self):
        u = urlparse(self.path)
        qs = parse_qs(u.query)
        try:
            if u.path in ("/", "/index.html"):
                t = (qs.get("t") or [""])[0]
                if t and token_matches(t):
                    journal("CONSULTATION", self.client_address[0], "navigateur autorisé par QR code")
                    return self._send(302, "", "text/plain", {
                        "Location": "/",
                        "Set-Cookie": "alice_token=%s; Path=/; Max-Age=31536000; SameSite=Strict; HttpOnly" % _norm_token(t)})
                if not self._authorized():
                    return self._deny(u.path)
                with open(os.path.join(RES_DIR, "web", "index.html"), "rb") as f:
                    return self._send(200, f.read(), "text/html; charset=utf-8")
            if u.path == "/api/info":
                return self._send(200, {"app": "inventaire-stups", "version": VERSION, "brand": BRAND, "mode": MODE,
                                        "url": server_url(), "time": now_iso(), "auth": self._authorized()})
            if not self._authorized():
                return self._deny(u.path)
            if u.path in ("/qr.svg", "/qr-web.svg"):
                tok = api_token()
                text = "%s|%s" % (server_url(), tok) if u.path == "/qr.svg" else "%s/?t=%s" % (server_url(), _norm_token(tok))
                svg = qr_svg(text)
                if svg is None:
                    return self._send(404, {"error": "QR indisponible"})
                return self._send(200, svg, "image/svg+xml")
            if u.path == "/api/security":
                if not self._is_local():
                    return self._send(403, {"error": "Uniquement depuis le PC"})
                return self._send(200, {"token": api_token(), "url": server_url(), "autostart": autostart_status()})
            if u.path == "/api/journal":
                return self._send(200, read_journal())
            if u.path == "/api/optical/refs":
                with db() as c:
                    return self._send(200, optical_refs(c))
            if u.path == "/api/optical/stocks":
                kind = (qs.get("type") or [lgo_pdf.RECEPTIONNES])[0]
                if kind not in PDF_MAX_MINUTES:
                    return self._send(400, {"error": "type inconnu"})
                with db() as c:
                    return self._send(200, optical_stocks(c, kind))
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
                    basis = (qs.get("basis") or ["alice"])[0]
                    return self._send(200, rotations(c, days, basis))
                if u.path == "/api/lgo/pending":
                    return self._send(200, {"max_minutes": LGO_MAX_MINUTES, "rows": lgo_pending(c)})
                if u.path == "/api/lgo/exports":
                    return self._send(200, lgo_exports(c))
                if u.path.startswith("/api/lgo/file/"):
                    row = c.execute("SELECT filename, content FROM lgo_exports WHERE id=?", (u.path.rsplit("/", 1)[1],)).fetchone()
                    if not row:
                        return self._send(404, {"error": "fichier introuvable"})
                    return self._send(200, bytes(row["content"]), "application/octet-stream",
                                      {"Content-Disposition": 'attachment; filename="%s"' % row["filename"]})
                if u.path == "/api/settings":
                    return self._send(200, {"settings": get_settings(c), "columns": LGO_COLUMNS,
                                            "pdf_dir_effective": pdf_dir(c)})
                if u.path == "/api/stocks":
                    kind = (qs.get("type") or [lgo_pdf.RECEPTIONNES])[0]
                    if kind not in PDF_MAX_MINUTES:
                        return self._send(400, {"error": "type inconnu"})
                    return self._send(200, find_stocks(c, kind))
                if u.path == "/api/pdfs":
                    return self._send(200, {"folder": pdf_dir(c), "files": list_pdfs(c)})
                if u.path.startswith("/api/pdfs/"):
                    r, rows = pdf_rows(c, unquote(u.path[len("/api/pdfs/"):]))
                    return self._send(200, {"type": r["type"], "generated_at": r["generated_at"], "error": r["error"], "rows": rows})
                if u.path == "/api/photos":
                    return self._send(200, list_photos(c))
                if u.path.startswith("/api/photos/"):
                    fn = os.path.basename(u.path)
                    path = os.path.join(PHOTO_DIR, fn)
                    if not fn.endswith(".jpg") or not os.path.isfile(path):
                        return self._send(404, {"error": "photo introuvable"})
                    with open(path, "rb") as f:
                        return self._send(200, f.read(), "image/jpeg")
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
        if not self._authorized():
            return self._deny(u.path)
        try:
            if u.path in ("/api/token/regenerate", "/api/autostart") and not self._is_local():
                return self._send(403, {"error": "Uniquement depuis le PC"})
            if u.path == "/api/token/regenerate":
                tok = api_token(regenerate=True)
                journal("NOUVEAU CODE", self.client_address[0], "code d'appairage régénéré : les téléphones doivent rescanner le QR")
                return self._send(200, {"token": tok})
            if u.path == "/api/autostart":
                st = set_autostart(bool(self._json().get("enable")))
                journal("DEMARRAGE AUTO", self.client_address[0], "activé" if st["enabled"] else "désactivé")
                return self._send(200, st)
            if u.path == "/api/optical/list":
                body = self._json()
                with db() as c:
                    return self._send(200, optical_list(c, body.get("kind", "ROTATION"), body.get("cips", [])))
            if u.path == "/api/optical/chunk":
                try:
                    res = _assembler.add(self._json().get("text", ""), optical.KIND_INVENTAIRES)
                except ValueError as e:
                    return self._send(200, {"ok": False, "error": str(e)})
                if res["complete"]:
                    res["summary"] = import_optical(res.pop("data"))
                    journal("IMPORT OPTIQUE", "douchette", "%d inventaire(s) reçu(s) en %d code(s)" % (len(res["summary"]["sessions"]), res["total"]))
                    daily_backup()
                else:
                    res.pop("data", None)
                res["ok"] = True
                return self._send(200, res)
            if u.path == "/api/sync":
                result = sync(self._json(), self.client_address[0])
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
            if u.path == "/api/lgo/export":
                body = self._json()
                kind = body.get("kind", "CONFORMES")
                if kind not in ("CONFORMES", "ECARTS"):
                    raise ValueError("Type de fichier inconnu")
                with _lock, db() as c:
                    res = lgo_export(c, body.get("cips", []), kind, bool(body.get("confirm_ecarts")), body.get("operator", ""))
                journal("EXPORT LGO", self.client_address[0], "%s · %d référence(s) · %s" % (kind, res["n"], res["filename"]))
                return self._send(200, res)
            if u.path == "/api/pdf":
                name = unquote((parse_qs(u.query).get("name") or ["document.pdf"])[0])
                with _lock, db() as c:
                    saved = save_pdf(c, name, self._body())
                    info = next((f for f in list_pdfs(c) if f["file"] == saved), {"file": saved})
                journal("PDF DEPOSE", self.client_address[0], saved)
                return self._send(200, info)
            if u.path == "/api/photos":
                with _lock, db() as c:
                    save_photo(c, parse_qs(u.query), self._body())
                journal("BON LIVRAISON", self.client_address[0], (parse_qs(u.query).get("id") or [""])[0])
                return self._send(200, {"ok": True})
            if u.path == "/api/settings":
                with _lock, db() as c:
                    save_settings(c, self._json())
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
        if not self._authorized():
            return self._deny(u.path)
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
    api_token()
    journal("DEMARRAGE", "", "serveur v%s · %s" % (VERSION, server_url()))
    httpd = ThreadingHTTPServer((BIND, PORT), Handler)
    url = server_url()
    print("=" * 60)
    print(" " + "".join(BRAND) + (" OPTIQUE (sans reseau)" if OPTIQUE else " - serveur local") + "  v" + VERSION)
    print("=" * 60)
    if OPTIQUE:
        print(" Mode optique : aucun acces reseau. Echanges par codes (onglet Echange optique).")
    else:
        print(" Adresse a saisir dans les smartphones :  " + url)
        print(" Code d'appairage :                       " + api_token())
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
