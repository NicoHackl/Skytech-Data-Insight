"""Tarifliste der Herkunftssicht: Prüfung der Eingaben (ohne Datenbank)."""

import datetime

import pytest

from tariff_service import TariffError, validate_tariff


def test_gueltiger_tarif():
    tariff = validate_tariff({"gueltig_ab": "2026-12-01", "arbeitspreis_eur_kwh": 0.31,
                              "einspeiseverguetung_eur_kwh": 0.08, "notiz": " Grundversorgung "})
    assert tariff == {"gueltig_ab": datetime.date(2026, 12, 1), "arbeitspreis_eur_kwh": 0.31,
                      "einspeiseverguetung_eur_kwh": 0.08, "notiz": "Grundversorgung"}


@pytest.mark.parametrize("body,field", [
    ({"gueltig_ab": "01.12.2026"}, "gueltig_ab"),
    ({"arbeitspreis_eur_kwh": -0.1}, "arbeitspreis_eur_kwh"),
    ({"arbeitspreis_eur_kwh": "0.3"}, "arbeitspreis_eur_kwh"),
    ({"arbeitspreis_eur_kwh": float("nan")}, "arbeitspreis_eur_kwh"),
    ({"einspeiseverguetung_eur_kwh": True}, "einspeiseverguetung_eur_kwh"),
    ({"einspeiseverguetung_eur_kwh": 11}, "einspeiseverguetung_eur_kwh"),
])
def test_ungueltige_eingaben(body, field):
    base = {"gueltig_ab": "2026-12-01", "arbeitspreis_eur_kwh": 0.3, "einspeiseverguetung_eur_kwh": 0.08}
    with pytest.raises(TariffError) as caught:
        validate_tariff({**base, **body})
    assert field in caught.value.field_errors


def test_kein_objekt():
    with pytest.raises(TariffError):
        validate_tariff([])
