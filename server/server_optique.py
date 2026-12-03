"""Version « optique » du serveur AliceInventaireStup : aucun accès réseau,
échanges avec le smartphone par codes affichés à l'écran (QR et DataMatrix)."""
import os

os.environ.setdefault("INVENTAIRE_MODE", "optique")

import server  # noqa: E402

if __name__ == "__main__":
    server.main()
