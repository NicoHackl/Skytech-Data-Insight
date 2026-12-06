"""Tarifliste und Einstellung der Herkunftssicht (Migration 0007).

Vertrag contract_evms_data_insight 0.7, Abschnitt „Herkunft und Kosten“: Arbeitspreis
und Einspeisevergütung pflegt der Betreiber mit Gültig-ab-Datum; eine Änderung gilt nur
ab ihrem Datum. Die Einstellung `wallboxen_im_hausverbrauch` sagt, ob der Zähler
`hausverbrauch_energie` die Wallboxen enthält. Protokoll schreibt der Aufrufer.
"""

import datetime
import json
import math
from typing import Any

import asyncpg

WALLBOX_KEY = "wallboxen_im_hausverbrauch"
MAX_PRICE_EUR_KWH = 10.0


class TariffError(ValueError):
    """Ungültige Eingabe; `field_errors` wie in der API."""

    def __init__(self, message: str, field_errors: dict[str, str] | None = None) -> None:
        super().__init__(message)
        self.field_errors = field_errors or {}


def _price(value: Any, field: str, errors: dict[str, str]) -> float | None:
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
        errors[field] = "Zahl in €/kWh erwartet, z. B. 0.3."
        return None
    if not 0 <= value <= MAX_PRICE_EUR_KWH:
        errors[field] = f"Zulässig sind 0 bis {MAX_PRICE_EUR_KWH:g} €/kWh."
        return None
    return float(value)


def validate_tariff(body: Any) -> dict[str, Any]:
    """Prüft einen neuen Tarifeintrag; das Datum kommt als JJJJ-MM-TT (Maschinenformat)."""
    if not isinstance(body, dict):
        raise TariffError("Erwartet ein Objekt mit gueltig_ab, arbeitspreis_eur_kwh und einspeiseverguetung_eur_kwh.")
    errors: dict[str, str] = {}
    try:
        valid_from = datetime.date.fromisoformat(str(body.get("gueltig_ab") or ""))
    except ValueError:
        valid_from = None
        errors["gueltig_ab"] = "Datum erforderlich."
    work = _price(body.get("arbeitspreis_eur_kwh"), "arbeitspreis_eur_kwh", errors)
    feed_in = _price(body.get("einspeiseverguetung_eur_kwh"), "einspeiseverguetung_eur_kwh", errors)
    note = body.get("notiz")
    if note is not None and not isinstance(note, str):
        errors["notiz"] = "Text erwartet."
    if errors:
        raise TariffError("Tarif ungültig.", errors)
    return {"gueltig_ab": valid_from, "arbeitspreis_eur_kwh": work,
            "einspeiseverguetung_eur_kwh": feed_in, "notiz": (note or "").strip() or None}


def _row(row: asyncpg.Record) -> dict[str, Any]:
    return {"id": row["id"], "gueltig_ab": row["gueltig_ab"].isoformat(),
            "arbeitspreis_eur_kwh": float(row["arbeitspreis_eur_kwh"]),
            "einspeiseverguetung_eur_kwh": float(row["einspeiseverguetung_eur_kwh"]),
            "notiz": row["notiz"]}


async def list_tariffs(connection: asyncpg.Connection) -> list[dict[str, Any]]:
    rows = await connection.fetch(
        "SELECT id, gueltig_ab, arbeitspreis_eur_kwh, einspeiseverguetung_eur_kwh, notiz "
        "FROM skytech_config.tarif ORDER BY gueltig_ab DESC")
    return [_row(row) for row in rows]


async def add_tariff(connection: asyncpg.Connection, tariff: dict[str, Any]) -> dict[str, Any]:
    try:
        row = await connection.fetchrow(
            "INSERT INTO skytech_config.tarif (gueltig_ab, arbeitspreis_eur_kwh, einspeiseverguetung_eur_kwh, notiz) "
            "VALUES ($1, $2, $3, $4) "
            "RETURNING id, gueltig_ab, arbeitspreis_eur_kwh, einspeiseverguetung_eur_kwh, notiz",
            tariff["gueltig_ab"], tariff["arbeitspreis_eur_kwh"], tariff["einspeiseverguetung_eur_kwh"],
            tariff["notiz"])
    except asyncpg.UniqueViolationError as exc:
        raise TariffError("Für dieses Datum gibt es bereits einen Tarif.",
                          {"gueltig_ab": "Für dieses Datum gibt es bereits einen Tarif."}) from exc
    return _row(row)


async def delete_tariff(connection: asyncpg.Connection, tariff_id: int) -> dict[str, Any] | None:
    row = await connection.fetchrow(
        "DELETE FROM skytech_config.tarif WHERE id = $1 "
        "RETURNING id, gueltig_ab, arbeitspreis_eur_kwh, einspeiseverguetung_eur_kwh, notiz", tariff_id)
    return _row(row) if row else None


async def read_wallbox_setting(connection: asyncpg.Connection) -> bool:
    value = await connection.fetchval(
        "SELECT wert FROM skytech_config.einstellung WHERE schluessel = $1", WALLBOX_KEY)
    return True if value is None else bool(json.loads(value))


async def set_wallbox_setting(connection: asyncpg.Connection, included: bool) -> None:
    await connection.execute(
        "UPDATE skytech_config.einstellung SET wert = $1::jsonb, geaendert_am = now() WHERE schluessel = $2",
        json.dumps(included), WALLBOX_KEY)
