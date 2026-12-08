# Vertrag: Skytech EVMS ↔ Skytech Data Insight

**Version: 0.8 — 07.12.2026. Status: Data Insight implementiert (Migrationen 0007, 0008); EVMS implementiert (Add-on 0.2.0, 08.12.2026).**

Data Insight hat Rolle, Funktionen, Sichten und Festschreiben implementiert und gegen
TimescaleDB getestet (Migration 0008, D-029), dazu die Herkunfts- und Kostensicht samt
Tarifliste (Migration 0007). Das EVMS-Add-on schreibt Fahrzeuge, Merkmale und Plätze seit 0.1.0, Ladevorgänge seit 0.2.0 (gegen dieselbe Datenbank getestet). Beide Kopien liegen wortgleich am selben relativen Pfad.

## Zuständigkeiten

EVMS besitzt Fahrzeugverwaltung, RFID-Zuordnung, Sitzungsbildung und fachliche
Bewertung. Data Insight übernimmt dauerhafte Ablage und Abfragemöglichkeiten.
Datenbankzugriffe liegen außerhalb der HEMS-/Wallbox-Regelkette.

## Geplanter Zugriff

Analog zur HEMS-Anbindung: eigene Rolle `skytech_evms`, Zugang nur im internen
Add-on-Netz, eigene Zugangsdaten, versionierte Vertragsansicht, Schreiben über
geprüfte Datenbankfunktionen und Lesen über freigegebene Sichten. Kein Admin-Zugang,
keine direkten Tabellenänderungen, keine durch EVMS ausgeführten Schemaänderungen.
Migrationen und Rechte werden im Data-Insight-Repository implementiert und getestet.
Tabellen, Funktionen und Sichten stehen im Abschnitt „Datenmodell und Funktionen“.

## Fachliche Daten

- Fahrzeuge mit stabiler ID, Anzeigename und zeitlich nachvollziehbaren Änderungen.
- Physische Ladepunkte, Ladeziele und Fahrzeug-/RFID-Zuordnungen mit Gültigkeit.
- Ladevorgänge mit Anschluss und, soweit zugeordnet, realem Fahrzeug, Anfang/Ende, Status und Datenqualität.
- Die Energie eines Vorgangs sendet EVMS nicht. Data Insight bildet sie aus der HEMS-Reihe
  `hems.energie_<ladepunkt>` (Vertrag HEMS–Data Insight 0.5) über den Vorgangszeitraum,
  Auflösung 1 Minute. Das HEMS erhält den Zählerstand automatisch über die Schnittstelle
  seines Ladepunkts (`<prefix>_energie_wh`, im Weg über EVMS von EVMS durchgereicht).
- Nachvollziehbare Korrekturen und Versionierung abgeschlossener Vorgänge. Korrigiert wird
  nur im EVMS durch den Betreiber; jede Korrektur ist eine neue Revision mit Zeitpunkt,
  Benutzer und optionalem Grund. Data Insight speichert und zeigt Revisionen, ändert aber
  nichts (keine Korrektur über Oberfläche, Grafana oder MCP).

Ein virtueller Fahrzeugplatz und ein reales Fahrzeug haben eigene stabile IDs.
Ihre Zuordnung ist je Zeitraum 1:1. So bleiben VW und Audi nach einem Wechsel
getrennt auswertbar, während der Fahrzeugplatz beide Zeiträume umfasst.
Umbenennen und Archivieren erhalten die Historie.

Ein Ladevorgang reicht vom Anstecken bis zum Abstecken und umfasst alle Pausen
und Ladephasen dazwischen. Wird ein Gast während des Vorgangs erkannt, gehört der
ganze Vorgang dem erkannten Fahrzeug. Die Gastzulassung bis zum Erkennungszeitpunkt
bleibt am Vorgang sichtbar. Jeder Vorgang hält die Zulassung zum Ladezeitpunkt fest. Für eine Gastladung
sind Fahrzeug und Erkennungsmerkmal optional. Die gemessene Energie zählt zum
Ladepunkt und zur Gastsumme über alle Ladepunkte. Liegt eine wiedererkennbare
Kennung vor, ist zusätzlich deren Summe auswertbar. Der Betreiber kann frühere
eindeutig erkannte Vorgänge vollständig oder ab einem gewählten Datum zuordnen.
Dabei bleiben damalige Gastzulassung und spätere Zuordnung nachvollziehbar.
Auswertungen nach Auto, Fahrzeugplatz, Ladepunkt oder Auto und Ladepunkt
verwenden dieselben Minutenwerte der HEMS-Reihe. Eine Korrektur der Zuordnung
verändert weder die Energiemenge noch die Zahl der Ladevorgänge.
Wiederholung gleicher Übertragungen ist idempotent; bestätigte Revisionen schützen
vor verspäteten älteren Updates.

## Zeit und Energie

Maschinenzeitpunkte als eindeutig zonierte Zeitpunkte speichern. Monats-/Jahresauswertung
nach `Europe/Berlin`, einschließlich Zeitumstellung. Grenzüberschreitende Sitzungen
anhand der Minutenwerte aufteilen; keine gesamte Sitzung dem Startmonat zuweisen.
Wallboxzähler sind Ladeenergie am Messpunkt, nicht Batterieenergie.

## Herkunft und Kosten (V1, Data Insight implementiert)

Data Insight berechnet Herkunft und Kosten je Ladepunkt in der Lesesicht
`skytech.v_wallbox_herkunft_15min`. Die Wallbox-Energie stammt seit 0.7 aus dem HEMS
(Rolle `energie:<geraet>`, Vertrag HEMS–Data Insight 0.5), nicht aus EVMS; das HEMS erhält
den Zählerstand von EVMS bzw. Provider. EVMS liefert Vorgänge und Fahrzeugzuordnung; eine
Auswertung je Fahrzeug verknüpft beide über Ladepunkt und Zeit. Weitere Grundlagen sind die
HEMS-Zählerrollen (`pv_ist_energie`, `speicher_entladen_energie:*`,
`speicher_laden_energie:*`, `netz_bezug_energie`, `hausverbrauch_energie`), der Endpreis
`preis` und der Zuteilungsrang `rang:<geraet>`.

Bilanzabschnitt sind 15 Minuten. Je Abschnitt gilt für ein Gerät der Rang, der in den
meisten Minuten des Abschnitts galt, bei Gleichstand der kleinere. Fehlt einer der
Zähler, ist ein Zähler oder eine Wallbox-Energie nicht für alle 15 Minuten vorhanden oder
fehlt der Rang eines Geräts mit Energie, sind die Anteile dieses Abschnitts nicht
bestimmbar (leer, Kennzeichen `bestimmbar = false`). Die Sicht liefert je Abschnitt und
Ladepunkt: Energie, PV-, Speicher- und Netzanteil in kWh, Kosten dynamisch und Festpreis
in €. Vom User am 07.12.2026 bestätigt: Speicherladung aus dem Netz kommt in Rangfolge vor
nachrangigen Wallboxen; der Speicheranteil wird stets mit der Einspeisevergütung bewertet;
mehr als 1000 Wh Wallbox-Energie je Minute gilt als Messfehler (Vertrag HEMS–Data Insight).

Die Wallboxen sind nachrangig. Je Bilanzabschnitt deckt zuerst das Haus ohne
Wallboxen seinen Verbrauch aus PV, dann aus Speicherentladung, dann aus dem Netz.
Die Wallboxen erhalten den Rest in derselben Quellenreihenfolge. Den PV-Rest
teilen sich Wallboxen und Speicherladung nach dem Zuteilungsrang des HEMS, also
wie in der Regelung: Priorität, bei Gleichstand Reihenfolge der Geräteliste,
eine Wallbox auf „Schnell“ vorrangig. Aufgeteilt wird nicht. Fehlt der Rang in
einem Abschnitt, kennzeichnet die Sicht die Herkunft dort als nicht bestimmbar.

Ob `hausverbrauch_energie` eine Wallbox enthält, meldet seit 07.12.2026 das HEMS je
Gerät (Rolle `im_haus:<geraet>`, Vertrag HEMS–Data Insight 0.6, Bereich „Energie“ im
HEMS); die frühere Einstellung in Data Insight entfällt (Migration 0009). Ohne Kennzeichen
gilt die Wallbox als enthalten. Für enthaltene Wallboxen zieht die Sicht die gemessene
Wallboxenergie vom Hausverbrauch ab. Nach der Installation der go-e prüfen.

Beispiel: 6 kWh PV, 0 kWh Speicher, Haus 2 kWh. Wallbox A (Priorität 1) lädt
3 kWh, Wallbox B (Priorität 2) 3 kWh. A erhält 3 kWh PV, B 1 kWh PV und 2 kWh Netz.

Kosten werden parallel ausgewiesen. „Dynamisch“ bewertet den Netzanteil mit dem
Endpreis des Slots, „Festpreis“ mit dem zentralen Arbeitspreis. PV- und
Speicheranteil kosten die entgangene Einspeisevergütung. Fehlt der dynamische
Preis, bleibt dieser Wert leer. Arbeitspreis und Einspeisevergütung pflegt der
Betreiber in Data Insight als Tarifliste mit Gültig-ab-Datum. Eine Änderung gilt
nur ab ihrem Datum.

Zählerrücksprünge, Reset und Messlücken müssen ausdrücklich behandelt werden. Die bestehende
generische Data-Insight-Zählerverdichtung allein beweist keine korrekte EV-Sitzung.
Keine fehlende Fahrzeugzuordnung, Energie oder Quellenaufteilung erfinden.

## Ausfall, Aufbewahrung und Sicherung

Die EVMS-Konfiguration (Fahrzeuge, Erkennungsmerkmale, Ladepunktverknüpfung)
liegt führend lokal im EVMS-Add-on und ist im HA-Backup enthalten. EVMS läuft
ohne Data Insight. Data Insight erhält eine versionierte Kopie für die Historie.
EVMS puffert Fahrzeug-, Zuordnungs- und Vorgangsrevisionen dauerhaft lokal bis 30 Tage,
überträgt bestätigt und wiederholt nach Ausfall. Vor Erreichen der Grenze warnt EVMS. Weil
EVMS keine Energie hält, behält es bei Überlauf je Objekt nur die jüngste Revision statt
der Zwischenstände (F-09 sinngemäß); Energie geht dabei nicht verloren.
Vorgänge, Zuordnungen und Fahrzeuge bewahrt Data Insight unbegrenzt auf. Nach Abschluss
eines Vorgangs hält es dessen Energie und Herkunft je Berliner Tag fest, damit Jahres-
auswertungen auch nach dem Löschen alter Minutenwerte stimmen.
Ein Data-Insight-Ausfall darf nicht in veraltete positive Ladefreigaben münden.
Backups müssen Fahrzeug-/Zuordnungsdaten und Sitzungen gemeinsam wiederherstellen.
Aufbewahrung so festlegen, dass Jahresauswertungen nach Rohwertlöschung nachvollziehbar bleiben.

## Datenmodell und Funktionen (0.8, Data Insight implementiert)

Festgelegt am 07.12.2026. IDs vergibt EVMS (Text, stabil); Data Insight übernimmt sie.
Erkennungsmerkmale überträgt EVMS nur als eigene Merkmal-ID mit Art (`rfid`,
`fahrzeugkennung`) und Anzeigename, nie die rohe RFID-UID.

| Tabelle (Schema `skytech`) | Inhalt |
|---|---|
| `evms_fahrzeug` | `fahrzeug_id`, `name`, `kennzeichen`, `kapazitaet_kwh`, `hersteller_modell`, `icon`, `farbe`, `archiviert`, `revision`, `geaendert_am`; alle Felder außer `name` optional |
| `evms_merkmal` | `merkmal_id`, `art`, `name`, `fahrzeug_id` (null = Gastkennung), `gueltig_ab`, `revision` |
| `evms_platz_zuordnung` | `platz` (z. B. `fahrzeug1`), `fahrzeug_id` (null = frei), `gueltig_ab`; gilt bis zum nächsten Eintrag desselben Platzes |
| `evms_vorgang` | `vorgang_id`, `ladepunkt` (HEMS-Gerätename), `beginn`, `ende` (null = läuft), `zulassung` (`fahrzeug`, `gast`), `fahrzeug_id`, `merkmal_id`, `erkannt_ab`, `revision`, `korrektur_grund`, `korrigiert_von` |
| `evms_vorgang_revision` | jede angenommene Revision eines Vorgangs unverändert (Nachvollziehbarkeit) |
| `evms_vorgang_tag` | festgeschriebene Energie, PV-, Speicher-, Netzanteil und Kosten je Vorgang und Berliner Tag |

| Funktion (Rolle `skytech_evms`) | Wirkung |
|---|---|
| `evms_fahrzeug_schreiben(fahrzeug_id text, revision integer, daten jsonb) → text` | Anlegen oder Ändern; Ergebnis `neu`, `geaendert`, `unveraendert` oder `veraltet` (kleinere Revision wird ignoriert) |
| `evms_merkmal_schreiben(merkmal_id text, revision integer, daten jsonb) → text` | wie oben |
| `evms_platz_zuordnen(platz text, fahrzeug_id text, gueltig_ab timestamptz) → void` | idempotent; gleicher Eintrag ändert nichts |
| `evms_vorgang_schreiben(vorgang_id text, revision integer, daten jsonb) → text` | wie oben; legt jede neue Revision zusätzlich in `evms_vorgang_revision` ab |

Eingabefehler melden SQLSTATE `22023` mit deutscher Meldung. Sichten: `v_evms_vertrag`
(Version), `v_evms_vorgang` (Vorgang mit Energie aus `hems.energie_<ladepunkt>`, laufend oder
abgeschlossen), `v_evms_vorgang_tag` (festgeschrieben, sonst laufend berechnet). Das
Festschreiben übernimmt Data Insight, sobald ein Vorgang seit 10 Minuten abgeschlossen ist
und alle Minutenwerte seines Zeitraums vorliegen; eine spätere Korrektur der Zuordnung
ändert nur die Zuordnung, nicht die festgeschriebene Energie.

## Tests

Tests: DB-Rechte, Versionsabweichung, Wiederholung, veraltete Revision, Teilfehler,
Ausfall/Wiederanlauf, Zeitumstellung, Monats-/Jahresgrenze und Wiederherstellung.
