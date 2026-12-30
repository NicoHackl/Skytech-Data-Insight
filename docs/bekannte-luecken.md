# Bekannte Lücken

| # | Thema | Stand | Folge / nächster Schritt |
|---|---|---|---|
| L-001 | Test auf echter HA-Instanz | M0 vom User am 27.09.2026 bestätigt. M1 ist lokal gegen einen nachgebauten HA getestet (WebSocket über den Supervisor-Proxy noch nicht) | Nach dem Update: Übersicht „Aufzeichnung läuft", Sensoren anlegen, Werte in VSCode sehen |
| L-002 | Header `X-Remote-User-Name` des Supervisors | Name des Headers aus der Supervisor-Doku übernommen, nicht auf echter Instanz gesehen | Fehlt er, meldet nginx den festen Benutzer `homeassistant` an – funktioniert, aber ohne Zuordnung zum HA-Benutzer. Bei L-001 mitprüfen |
| L-003 | HA-Backup sichert `/data/pgdata` als Dateien | Mit 0.4.0 behoben (D-023) | – |
| L-004 | Kein Icon/Logo | `icon.png`/`logo.png` fehlen, HA zeigt ein Standardsymbol | Grafik liefern lassen |
| L-005 | Grafana-Warnungen „duplicate plugin" beim Start | harmlos, entstehen durch die mitgelieferten Plugins des Debian-Pakets | beobachten |
| L-006 | Längere Ausfallzeiten | Der Collector lädt höchstens 10 Tage aus dem HA-Verlauf nach – praktisch begrenzt die Aufbewahrung des HA-Recorders (auf der Referenzanlage am 06.10.2026 nur ≈ 5 Tage, `purge_keep_days`). War das Add-on länger aus, gilt für die Lücke der letzte Wert fort (Minutenwerte), obwohl nichts bekannt ist. Kürzere Lücken lädt der Collector seit 13.10.2026 in kleinen Stücken und mit Wiederholung nach (`nachlade_luecke`); bis dahin scheiterte das Nachladen bei vielen Sensoren an der Größe der Antwort | Altdaten-Import (M3b) aus der Langzeitstatistik – die gibt es nur für Sensoren mit `state_class`; später Lücken markieren |
| L-007 | Minutenwerte nach Änderungen per SQL | Werden Rohwerte von Hand eingefügt oder geändert, rechnet der Collector die Minutenwerte nicht automatisch neu | Bis M3b: Neuberechnung nur über Neustart mit Lücke bzw. Import |
| L-008 | Neue Schemas von `skytech_admin` | Lesen darf `skytech_reader` neue Tabellen automatisch; bei einem neuen **Schema** fehlt ihm aber `USAGE`, wenn es nicht per Standardrecht vererbt wird | `GRANT USAGE ON SCHEMA … TO skytech_reader` mitschreiben |
| L-009 | `backup_exclude` auf echter HA-Instanz | Muster `pgdata`, `pgdata/*`, `pgdata/**` sind lokal nicht mit dem Supervisor prüfbar. Greift der Ausschluss nicht, enthält das Backup zusätzlich die Rohdateien (größer); die Wiederherstellung nutzt dann die Dateien statt des Dumps | Nach dem ersten HA-Backup Größe prüfen; Wiederherstellung einmal an einer Testinstanz durchspielen |
| L-010 | Dump und TimescaleDB-Version | Timescale unterstützt das Einspielen nur in dieselbe Erweiterungsversion. Bisher ist nur 2.30.1 im Umlauf. Am 30.12.2026 nachgestellt: Dump aus 2.30.1 in 2.30.3 endet mit „catalog version mismatch“, die Datenbank bleibt unvollständig | Vor dem ersten Versionswechsel: Version im Dump prüfen und beim Einspielen warnen |
| L-011 | Größe und Dauer bei vielen Daten | `backup_pre` läuft vor dem HA-Backup; bei Gigabyte-Datenbanken dauert der Dump Minuten. Ein Zeitlimit des Supervisors ist nicht dokumentiert. Uploads laufen über den Ingress – eine Größengrenze dort ist nicht bekannt | Bei großen Datenmengen beobachten; notfalls `pg_dump` über Port 5432 |
| L-012 | Stillstand der Minutenwerte am 27.09.2026 | Ursache dank Protokoll aus 0.4.1 gefunden: gleichzeitiges `flush()` beider Schleifen („pop from an empty deque"). Mit 0.4.2 behoben. Zwischen 27.09. und dem Update können vereinzelt Rohwerte fehlen, die während eines solchen Zusammentreffens eingingen | – |
| L-013 | Datenwachstum | Referenzanlage 06.10.2026: ≈ 168 000 Rohwerte/Tag (Netzleistung ≈ 1/s), ≈ 20 MB/Tag unkomprimiert, Hochrechnung ≈ 7–8 GB/Jahr vor Kompression. Kompression greift erst für Abschnitte älter als 7 Tage (erster ≈ 11.10.2026) und ist auf echten Daten noch nicht gemessen | Seite „Speicher“ nach dem 11.10.2026 prüfen; bleibt es groß: Aufbewahrung der Rohwerte senken oder schnelle Sensoren drosseln (M6) |
| L-015 | HEMS-Anbindung auf echter HA-Instanz | Auf der Referenzanlage am 13.10.2026 bestätigt: Zugang `hems` auf der Seite „Zugänge“, Anmeldung aus dem Add-on-Netz, Läufe, Grundlast und HEMS-Reihen kommen an. Nicht geprüft: Ablehnung von `skytech_hems` über den LAN-Port | Aus dem LAN mit `skytech_hems` anmelden → muss abgelehnt werden |
| L-017 | Zeitfilter in `v_prognose_vs_ist` und `v_prognose_guete_tag` | Ein Filter auf `zeit` erreicht nur die aktuelle Prognose; Vortagsprognose und Ist werden vollständig gelesen, die Gütesicht rechnet immer die ganze Historie. Bei einem Jahr Läufen (≈ 3,4 Mio. Prognosewerte) dauert das Sekunden | Dashboards filtern jede Seite selbst ([grafana/dashboards](../grafana/dashboards/README.md)). Bei Bedarf die Sichten mit einer Migration umbauen (gleiche Spalten, Vertrag unberührt) |
| L-016 | Aufbewahrung der Prognoseläufe | `aufbewahrung_prognose_tage` lässt sich nur per SQL ändern; die Seite „Speicher“ zeigt ihn nicht | Bei Bedarf in die Seite „Speicher“ aufnehmen |
| L-014 | Seite „Zugänge“ auf echter HA-Instanz | Lokal gegen einen nachgebauten Supervisor getestet. Nicht auf echter Instanz gesehen: Rolle `manager` beim Update, `/network/info` mit dieser Rolle, `grafana cli` bei laufendem Grafana, `bashio::config` nach dem Speichern im MCP-Dienst | Nach dem Update 0.5.0: Passwort „nur lesen“ neu erzeugen und aus dem LAN anmelden; MCP-Token neu erzeugen (altes → 401, neues → 200) |

## Geplante EVMS-Anbindung

Der [Vertragsentwurf](../contract/contract_evms_data_insight/contract_evms_data_insight.md)
definiert die geplante Langzeitablage von Fahrzeugen, Zuordnungen, Ladevorgängen und
zeitlichen Energieabschnitten. EVMS übernimmt die Fachlogik. Data-Insight-Seite
implementiert (D-029): Rolle `skytech_evms`, Funktionen und Sichten (Migration 0008),
Herkunfts- und Kostensicht samt Tarifliste (Migration 0007). Das EVMS-Add-on selbst
schreibt noch nicht. Entscheidungen, offene Fragen und Abnahmefälle stehen im
[EVMS-Arbeitsplan](roadmap.md#geplante-evms-anbindung).
Die Herkunftssicht rechnet bei jeder Abfrage über alle Minutenwerte neu; für Abfragen über
lange Zeiträume einen Zeitfilter auf `abschnitt` setzen. Speicherladung aus dem Netz zählt
in Rangfolge vor nachrangigen Wallboxen. Der Speicheranteil gilt immer als PV-Strom
bewertet (entgangene Einspeisevergütung), auch wenn der Speicher aus dem Netz geladen wurde.
Data Insight wird keine Voraussetzung für die laufende HEMS-Leistungsregelung.
