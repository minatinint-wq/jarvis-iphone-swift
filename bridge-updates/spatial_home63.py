"""Typed handset controls, at most one dispatch per paired installation and request."""
import re
import sqlite3
from contextlib import closing
from uuid import UUID

_COMMANDS = {
    "status": "estado da cafeteira", "on": "ligue a cafeteira",
    "off": "desligue a cafeteira", "heat": "esquenta um café",
}


def _claim(journal, installation, request_id):
    """Reserve before dispatch. A failure after this point needs a fresh deliberate request."""
    try:
        identity = (UUID(installation).hex, UUID(request_id).hex)
    except (AttributeError, TypeError, ValueError):
        return False
    with closing(sqlite3.connect(journal, timeout=2)) as conn, conn:
        conn.execute("CREATE TABLE IF NOT EXISTS sent (phone TEXT NOT NULL, request TEXT NOT NULL, "
                     "PRIMARY KEY(phone,request)) WITHOUT ROWID")
        return conn.execute("INSERT OR IGNORE INTO sent VALUES (?,?)", identity).rowcount == 1


def run(tools, action, hex_color=None, *, installation=None, request_id=None, journal=None):
    if not isinstance(action, str):
        return {"ok": False, "message": "Controle inválido."}
    if action == "color" and isinstance(hex_color, str) and re.fullmatch(r"#[0-9A-Fa-f]{6}", hex_color):
        phrase, domain = "deixe a lâmpada na cor " + hex_color.upper(), "light"
    elif action in _COMMANDS:
        phrase, domain = _COMMANDS[action], "appliance"
    else:
        return {"ok": False, "message": "Controle inválido."}
    plan = tools.intents.parse(phrase)
    if not plan or plan[0] != domain or plan[1].get("kind") != "execute":
        return {"ok": False, "message": "A ponte não reconheceu esse controle."}
    request = plan[1].get("request", {})
    if domain == "light" and (request.get("color") != hex_color.upper() or request.get("value") != hex_color[1:].upper()):
        return {"ok": False, "message": "A cor da amostra não foi confirmada pela ponte."}
    if domain == "appliance":
        expected = "on" if action == "heat" else action
        duration = 60 if action == "heat" else None
        if request.get("device") != "cafeteira" or request.get("action") != expected or request.get("duration_seconds") != duration:
            return {"ok": False, "message": "O comando da cafeteira não foi confirmado pela ponte."}
    if action != "status":
        try:
            if journal is None or not _claim(journal, installation, request_id):
                return {"ok": False, "message": "Pedido repetido ou inválido. Consulte o estado do dispositivo."}
        except (OSError, sqlite3.Error):
            return {"ok": False, "message": "Não consegui registrar o pedido. Nenhum comando foi enviado."}
    result = tools.handle(phrase, parsed=plan) or {}
    text = result.get("text") or "Sem confirmação da Tuya."
    confirmed = result.get("ok") is True and not text.startswith("VIRTUAL")
    out = {"ok": confirmed, "message": text}
    if confirmed and domain == "appliance":
        if re.search(r"\bdesligada\b", text, re.I):
            out["on"] = False
        elif re.search(r"\bligada\b", text, re.I):
            out["on"] = True
        if action == "heat" and out.get("on") and "60 segundos" in text:
            out["duration"] = 60
    return out
