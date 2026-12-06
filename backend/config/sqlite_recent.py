"""SQLite récent pour les systèmes dont le SQLite est trop ancien pour Django 6 (AlmaLinux / RHEL 9 : 3.34).

Utilise le paquet « sqlean.py » (SQLite récent intégré), installé par deploy/construire.sh seulement
quand c'est nécessaire, et lui ajoute ce que Django attend du module sqlite3 standard
(Connection.getlimit / setlimit et constantes SQLITE_LIMIT_*), absents de ce paquet.
"""
import sys

import sqlean.dbapi2 as _base
from sqlean.dbapi2 import *  # noqa: F401,F403

# Constantes de sqlite3.h et valeurs par défaut de SQLite (compilation standard)
SQLITE_LIMIT_LENGTH = 0
SQLITE_LIMIT_SQL_LENGTH = 1
SQLITE_LIMIT_COLUMN = 2
SQLITE_LIMIT_EXPR_DEPTH = 3
SQLITE_LIMIT_COMPOUND_SELECT = 4
SQLITE_LIMIT_VDBE_OP = 5
SQLITE_LIMIT_FUNCTION_ARG = 6
SQLITE_LIMIT_ATTACHED = 7
SQLITE_LIMIT_LIKE_PATTERN_LENGTH = 8
SQLITE_LIMIT_VARIABLE_NUMBER = 9
SQLITE_LIMIT_TRIGGER_DEPTH = 10
SQLITE_LIMIT_WORKER_THREADS = 11

_LIMITES = {
    SQLITE_LIMIT_LENGTH: 1_000_000_000,
    SQLITE_LIMIT_SQL_LENGTH: 1_000_000_000,
    SQLITE_LIMIT_COLUMN: 2000,
    SQLITE_LIMIT_EXPR_DEPTH: 1000,
    SQLITE_LIMIT_COMPOUND_SELECT: 500,
    SQLITE_LIMIT_VDBE_OP: 250_000_000,
    SQLITE_LIMIT_FUNCTION_ARG: 127,
    SQLITE_LIMIT_ATTACHED: 10,
    SQLITE_LIMIT_LIKE_PATTERN_LENGTH: 50_000,
    SQLITE_LIMIT_VARIABLE_NUMBER: 32_766,
    SQLITE_LIMIT_TRIGGER_DEPTH: 1000,
    SQLITE_LIMIT_WORKER_THREADS: 0,
}


class Connection(_base.Connection):
    def getlimit(self, categorie):
        return _LIMITES[categorie]

    def setlimit(self, categorie, limite):
        return _LIMITES[categorie]  # les limites ne sont pas modifiées


def connect(*args, factory=Connection, **kwargs):
    return _base.connect(*args, factory=factory, **kwargs)


dbapi2 = sys.modules[__name__]


def activer():
    """Remplace le module sqlite3 standard par celui-ci (à appeler avant l'import de Django)."""
    sys.modules["sqlite3"] = dbapi2
    sys.modules["sqlite3.dbapi2"] = dbapi2
