# Roadmap

Meilensteine laut [Umsetzungsplan](umsetzungsplan.md#meilensteine).

| Meilenstein | Inhalt | Stand |
|---|---|---|
| M0 Gerüst & Spike | Repo, Regeln, CI; Container mit Postgres + TimescaleDB, Grafana, nginx, Verwaltungsdienst unter s6; Grafana unter Ingress-Sub-Pfad | **umgesetzt 27.09.2026**, auf echter HA-Instanz bestätigt |
| M1 Datenbank & Collector | Schema, Migrationsrunner, Rollen, LAN-Zugang 5432, Collector mit Nachladen, Minutenwerte, Verdichtungen, Aufbewahrung; dazu die komplette Sensorverwaltung aus M3 (D-019) | **umgesetzt 27.09.2026** — Test auf echter HA-Instanz offen |
| M2 Backup | Dump vor HA-Backup, Auto-Restore, Download/Upload, Seite „Sicherungen" | **umgesetzt 27.09.2026** (0.4.0) |
| M3 Verwaltungsoberfläche | Aufbewahrung, Zugänge, Migrationen, Protokoll (Sensoren in M1, Sicherungen in M2) | **umgesetzt 06.10.2026** (0.5.0) — Seiten Speicher, Protokoll, Migrationen, Zugänge (D-025); Test auf echter HA-Instanz offen |
| M3b Altdaten-Import | Recorder und Langzeitstatistik | offen |
| M4 Grafana | Datasource (vorgezogen in 0.3.0, D-022), Startdashboards | teilweise; versioniert unter `grafana/dashboards/`: „Skytech Dynamischer Strompreis“ (13.10.2026, per MCP gespeichert) |
| M5 MCP | Server, Werkzeuge, Protokoll, automatische Sicherung | **umgesetzt 27.09.2026** (vorgezogen, D-021) |
| M6 Härtung & Release | Last, Restore-Probe, Release | offen |
| M7 HEMS-Anbindung | Weg B (direktes Schreiben, Rolle `skytech_hems`) gewählt für den dynamischen Strompreis (SkytechHEMS D-065): Prognose- und Preistabellen, vom HEMS verwaltete und gesperrte Sensoren, Vertrag `contract_hems_data_insight` | **Data-Insight-Seite umgesetzt 12.10.2026** (Migration 0003, [Vertrag 0.2](../contract/contract_hems_data_insight/contract_hems_data_insight.md), D-027); HEMS-Seite umgesetzt 13.10.2026 (HEMS-Phasen P4 und P5); Dashboard „Skytech Dynamischer Strompreis“ 13.10.2026 (HEMS-Phase P6) |

## Geplante EVMS-Anbindung

**Stand 06.12.2026.** Der [Vertragsentwurf](../contract/contract_evms_data_insight/contract_evms_data_insight.md)
beschreibt die V1-Historie. Für EVMS sind Schema, DB-Rolle, Migration,
Schreibfunktionen und Leseansichten noch zu implementieren. EVMS bildet die
Sitzungen. Data Insight speichert sie außerhalb der Echtzeitregelung.

| Schritt | Entscheidung oder Arbeit | Abnahme |
|---|---|---|
| Auswertung | Gemessene Energie je Zeitabschnitt und Sitzung nach realem Auto, Fahrzeugplatz, Anschluss, Auto und Anschluss sowie Gastkennung bereitstellen. Anzeige im EVMS-Ingress, ergänzend Grafana. | Ein Wechsel von VW auf Audi erhält die Einzelsummen und die gemeinsame Summe für den Fahrzeugplatz. |
| Zuordnung | Zeitliche 1:1-Beziehungen, Gastzulassung und nachvollziehbare rückwirkende Korrekturen abbilden. Korrekturrechte festlegen. Ein Vorgang reicht vom Anstecken bis zum Abstecken; späte Erkennung ordnet ihn ganz zu. | Ein Gast lädt 8 und 5 kWh an zwei Anschlüssen, ein anonymer Gast weitere 3 kWh. Nach Zuordnung der ersten beiden Vorgänge stehen 13 kWh beim Fahrzeug, 16 kWh bei „damals als Gast geladen“ und insgesamt weiterhin 16 kWh. |
| Messung | Quelle, Einheit, zeitliche Auflösung, Messlücken, Zählerrücksprünge und Aufbewahrung vereinbaren. | Eine Sitzung über eine Monatsgrenze wird anhand ihrer Zeitabschnitte aufgeteilt. Rohwertlöschung und Zeitumstellung verfälschen die Jahressumme nicht. |
| Übertragung | Funktionen und Revisionen festgelegt (Vertrag 0.8, 07.12.2026): Rolle `skytech_evms`, Fahrzeuge, Merkmale, Platzzuordnung, Vorgänge mit Revisionen, Energie aus `hems.energie_<ladepunkt>`, Tagessummen. Migration 0008 und Funktionen in Data Insight **fertig 07.12.2026** (D-029). | Wiederholung, veraltete Revision und Teilfehler erzeugen keine Doppelzählung. Bei DB-Ausfall kann EVMS puffern und später bestätigt übertragen. |
| Betrieb | Sicherung und Wiederherstellung von Zuordnungen, Sitzungen und Energieabschnitten gemeinsam prüfen. | Nach Wiederherstellung stimmen Referenzen und Vergleichssummen. |
| Herkunft und Kosten — **fertig 06.12.2026** (Migration 0007, Seite „Tarife“) | Tarifliste (Arbeitspreis, Einspeisevergütung, gültig ab) mit Oberfläche, Kennzeichen „im Gesamtzähler“ je Wallbox aus dem HEMS (Migration 0009); Lesesicht `v_wallbox_herkunft_15min` für PV-/Speicher-/Netzanteil mit nachrangigen Wallboxen in HEMS-Zuteilungsrang (`hems.rang_<geraet>`), Wallbox-Energie aus `hems.energie_<geraet>`, parallelen Kosten dynamisch und Festpreis. [Regel](../contract/contract_evms_data_insight/contract_evms_data_insight.md#herkunft-und-kosten-v1-data-insight-implementiert). | Beispiel aus dem Vertrag ergibt A 3 kWh PV, B 1 kWh PV und 2 kWh Netz. Eine Preisänderung rechnet ältere Zeiträume nicht um. |

Externe Importe bedürfen eigener fachlicher Regeln. [Gemeinsamer V1-Plan](https://github.com/NicoHackl/Skytech-EVMS/blob/agent/main/docs/umsetzungsplan.md)
