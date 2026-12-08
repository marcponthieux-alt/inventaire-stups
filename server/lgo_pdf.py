"""Lecture des PDF enregistrés depuis le LGO (LGPI) :

- « Stupéfiants réceptionnés » : liste des produits reçus + colonne Stock (unités) ;
- « Inventaire … valorisé par PAMP net » : tous les produits du dépôt + Qté boîte / Qté unité ;
- « Liste des produits pour l'inventaire » : tous les produits du dépôt + Nb unité/boîte + Stock total (en unités).

Le CIP13 (clé de contrôle valide) sert d'ancrage sur chaque ligne.
"""
import os
import re
from datetime import datetime

RECEPTIONNES = "RECEPTIONNES"
INVENTAIRE = "INVENTAIRE"

_CIP = re.compile(r"(?<!\d)(3400\d{9})(?!\d)")
_INT = re.compile(r"^\d{1,6}$")
_DEC = re.compile(r"^\d+,\d+$")
_STAMP = re.compile(r"(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})\s*(?:à|a)?\s*(\d{1,2})\s*(?:h|:)\s*(\d{2})", re.I)


def valid_cip(c):
    if len(c) != 13 or not c.isdigit():
        return False
    s = sum(int(d) * (1 if i % 2 == 0 else 3) for i, d in enumerate(c[:12]))
    return (10 - s % 10) % 10 == int(c[12])


def extract_text(path):
    from pypdf import PdfReader

    reader = PdfReader(path)
    pages = []
    for page in reader.pages:
        try:
            pages.append(page.extract_text(extraction_mode="layout") or "")
        except Exception:  # noqa: BLE001 - certains PDF ne supportent pas le mode « layout »
            pages.append(page.extract_text() or "")
    return "\n".join(pages)


def detect_type(text):
    t = text.lower()
    if "réceptionn" in t or "receptionn" in t:
        return RECEPTIONNES
    if "inventaire" in t:
        return INVENTAIRE
    return None


def detect_stamp(text):
    m = _STAMP.search(text)
    if not m:
        return None
    d, mo, y, h, mi = (int(x) for x in m.groups())
    try:
        return datetime(y, mo, d, h, mi)
    except ValueError:
        return None


def parse_line(line, kind, units_per_box=None):
    """Retourne (cip, stock, extra) ou None."""
    m = None
    for cand in _CIP.finditer(line):
        if valid_cip(cand.group(1)):
            m = cand
            break
    if not m:
        return None
    cip = m.group(1)
    after = line[m.end():].split()
    before = line[:m.start()].split()
    if kind == RECEPTIONNES:
        stock = next((int(t) for t in after if _INT.match(t)), None)
        ints_before = [int(t) for t in before if _INT.match(t)]
        received = ints_before[1] if len(ints_before) >= 2 else None
        name = " ".join(t for t in before if not _INT.match(t) and not re.match(r"^\d{2}/\d{2}/\d{4}$", t))
        return cip, stock, {"received": received, "name": name}
    # « Liste des produits pour l'inventaire » : pas de prix. Après la zone (STUPS, parfois collée au nom) :
    # Nb unité/boîte, puis Stock total en unités (dernier entier de la ligne).
    if not any(_DEC.match(t) for t in after):
        mz = re.search(r"STUPS?\b(.*)$", line[m.end():])
        if not mz:
            return cip, None, {}
        ints = [int(t) for t in mz.group(1).split() if _INT.match(t)]
        if not ints:
            return cip, None, {}
        name = line[m.end():m.end() + mz.start()].strip()
        name = re.sub(r"\s{2,}", " ", name)
        return cip, ints[-1], {"name": name, "upb": ints[0] if len(ints) > 1 else None}
    # INVENTAIRE : les entiers juste avant le premier prix (nombre décimal) = Qté boîte / Qté unité
    idx = next((i for i, t in enumerate(after) if _DEC.match(t)), None)
    if idx is None:
        return cip, None, {}
    qty = []
    j = idx - 1
    while j >= 0 and _INT.match(after[j]) and len(qty) < 2:
        qty.insert(0, int(after[j]))
        j -= 1
    # le premier entier « collé » derrière la zone/dépôt (ex. « STUP 30 ») : on ne garde que ceux après un mot
    if not qty:
        return cip, None, {}
    upb = units_per_box or 1
    stock = qty[-1] + (qty[0] * upb if len(qty) == 2 else 0)
    name_tokens = []
    for t in after[:j + 1]:
        if t.upper() in ("STUP", "STUPS"):
            break
        name_tokens.append(t)
    name = " ".join(name_tokens).lstrip("*").strip()
    name = re.sub(r"\s+\d{1,3}$", "", name) if len(qty) else name
    return cip, stock, {"name": name, "boxes": qty[0] if len(qty) == 2 else 0}


def parse_text(text, units_per_box=None):
    kind = detect_type(text)
    stamp = detect_stamp(text)
    rows, seen = [], set()
    orphans, lone = [], []  # « Liste des produits » : parfois le CIP d'une ligne est imprimé à part (saut de page)
    for line in text.splitlines():
        res = parse_line(line, kind or INVENTAIRE, (units_per_box or {}).get(_first_cip(line)))
        if not res:
            if kind == INVENTAIRE and not _first_cip(line) and re.search(r"STUPS?\b", line):
                mz = re.search(r"STUPS?\b(.*)$", line)
                ints = [int(t) for t in mz.group(1).split() if _INT.match(t)]
                if ints:
                    orphans.append({"stock": ints[-1], "name": re.sub(r"\s{2,}", " ", line[:mz.start()]).strip(),
                                    "upb": ints[0] if len(ints) > 1 else None})
            continue
        cip, stock, extra = res
        if stock is None:
            if line.strip() == cip:
                lone.append(cip)
            continue
        if cip in seen:
            continue  # même produit sur plusieurs lignes (plusieurs livraisons) : même stock total, gardé une fois
        seen.add(cip)
        rows.append(dict(cip=cip, stock=stock, **extra))
    lone = [c for c in lone if c not in seen]
    if orphans and len(orphans) == len(lone):
        for cip, o in zip(lone, orphans):
            rows.append(dict(cip=cip, **o))
    return {"type": kind, "stamp": stamp.strftime("%Y-%m-%dT%H:%M:%S") if stamp else None, "rows": rows}


def _first_cip(line):
    for cand in _CIP.finditer(line):
        if valid_cip(cand.group(1)):
            return cand.group(1)
    return None


_cache = {}


def parse_file(path, units_per_box=None):
    st = os.stat(path)
    key = (path, st.st_mtime, st.st_size)
    if key in _cache:
        return _cache[key]
    try:
        res = parse_text(extract_text(path), units_per_box)
        res["error"] = None if res["rows"] else "Aucune ligne CIP / stock reconnue"
    except Exception as e:  # noqa: BLE001
        res = {"type": None, "stamp": None, "rows": [], "error": "Lecture impossible : %s" % e}
    res["file"] = os.path.basename(path)
    res["mtime"] = datetime.fromtimestamp(st.st_mtime).strftime("%Y-%m-%dT%H:%M:%S")
    # date de génération : celle imprimée par le LGO, sinon celle du fichier
    res["generated_at"] = res["stamp"] or res["mtime"]
    _cache[key] = res
    return res
