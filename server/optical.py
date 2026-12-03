"""Transfert optique (sans réseau) entre le smartphone et le PC.

Le message (JSON) est compressé (zlib), converti en un grand nombre écrit UNIQUEMENT en chiffres
— la douchette, qui agit comme un clavier, tape les chiffres sans erreur quel que soit le clavier —
puis découpé en trames :

    7 | version(1) | type(1) | transfert(5) | n° trame(2) | nb trames(2) | données | contrôle(5)

type 1 = inventaires (téléphone -> PC, DataMatrix lus à la douchette)
type 2 = stocks (PC -> téléphone, QR codes lus par la caméra)
contrôle = CRC32(en-tête + données) modulo 100000.
Le même format est implémenté côté application (lib/optical.dart).
"""
import json
import random
import zlib

MAGIC = "7"
VERSION = "1"
KIND_INVENTAIRES = "1"
KIND_STOCKS = "2"
HEADER_LEN = 1 + 1 + 1 + 5 + 2 + 2


def _crc(s):
    return "%05d" % (zlib.crc32(s.encode("ascii")) % 100000)


def encode(obj, kind, chunk=1000, transfer_id=None):
    raw = zlib.compress(json.dumps(obj, ensure_ascii=False, separators=(",", ":")).encode("utf-8"), 9)
    digits = str(int.from_bytes(b"\x01" + raw, "big"))
    n = max(1, -(-len(digits) // chunk))          # nombre de trames
    size = -(-len(digits) // n)                    # tailles équilibrées
    parts = [digits[i:i + size] for i in range(0, len(digits), size)] or [""]
    if len(parts) > 99:
        raise ValueError("Message trop long pour un transfert optique")
    tid = transfer_id if transfer_id is not None else random.randint(0, 99999)
    frames = []
    for i, p in enumerate(parts, 1):
        head = "%s%s%s%05d%02d%02d" % (MAGIC, VERSION, kind, tid, i, len(parts))
        frames.append(head + p + _crc(head + p))
    return frames


def parse_frame(text):
    """Vérifie une trame. Retourne (type, transfert, n°, total, données) ou lève ValueError."""
    t = "".join(ch for ch in (text or "") if ch.isdigit())
    if len(t) < HEADER_LEN + 5 or t[0] != MAGIC:
        raise ValueError("Code non reconnu (ce n'est pas un code AliceInventaireStup)")
    if t[1] != VERSION:
        raise ValueError("Version de code incompatible : mettez à jour l'application")
    body, crc = t[:-5], t[-5:]
    if _crc(body) != crc:
        raise ValueError("Lecture incomplète ou erronée : rescannez ce code")
    return t[2], int(t[3:8]), int(t[8:10]), int(t[10:12]), body[HEADER_LEN:]


def decode(parts):
    """parts : liste ordonnée des données de chaque trame."""
    n = int("".join(parts))
    raw = n.to_bytes((n.bit_length() + 7) // 8, "big")
    if not raw or raw[0] != 1:
        raise ValueError("Données corrompues")
    return json.loads(zlib.decompress(raw[1:]).decode("utf-8"))


class Assembler:
    """Rassemble les trames d'un transfert, dans n'importe quel ordre, doublons ignorés."""

    def __init__(self):
        self.transfers = {}

    def add(self, text, expected_kind):
        kind, tid, idx, total, data = parse_frame(text)
        if kind != expected_kind:
            raise ValueError("Ce code n'est pas du bon type pour cet écran")
        tr = self.transfers.setdefault(tid, {"total": total, "parts": {}})
        if not 1 <= idx <= total or tr["total"] != total:
            raise ValueError("Code incohérent : rescannez")
        tr["parts"][idx] = data
        received = sorted(tr["parts"])
        done = len(received) == total
        result = None
        if done:
            result = decode([tr["parts"][i] for i in range(1, total + 1)])
            del self.transfers[tid]
        return {"transfer": tid, "part": idx, "total": total, "received": received, "complete": done, "data": result}
