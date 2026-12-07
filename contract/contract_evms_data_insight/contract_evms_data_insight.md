# Vertrag: Skytech EVMS ↔ Skytech Data Insight

**Version: 0.7 — 06.12.2026. Status: Entwurf auf beiden Seiten; Herkunft und Kosten in Data Insight implementiert.**

Keine DB-Rolle und keine Schreibfunktion dieses Vertrags sind bereits implementiert.
Implementiert ist nur die Herkunfts- und Kostensicht samt Tarifliste (Data Insight,
Migration 0007), weil sie ausschließlich HEMS-Daten nutzt. Beide Kopien liegen wortgleich am selben relativen Pfad.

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
Konkrete SQL-Signaturen folgen erst nach Festlegung des Datenmodells.

## Fachliche Daten

- Fahrzeuge mit stabiler ID, Anzeigename und zeitlich nachvollziehbaren Änderungen.
- Physische Ladepunkte, Ladeziele und Fahrzeug-/RFID-Zuordnungen mit Gültigkeit.
- Ladevorgänge mit Anschluss und, soweit zugeordnet, realem Fahrzeug, Anfang/Ende, Status und Datenqualität.
- Zeitlich begrenzte Energieabschnitte mit Messquelle und Kennzeichnung gemessen/geschätzt.
- Nachvollziehbare Korrekturen und Versionierung abgeschlossener Vorgänge.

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
verwenden dieselben gemessenen Abschnitte. Eine Korrektur der Zuordnung
verändert weder die Energiemenge noch die Zahl der Ladevorgänge.
Wiederholung gleicher Übertragungen ist idempotent; bestätigte Revisionen schützen
vor verspäteten älteren Updates. Vorgang und zugehörige Abschnitte müssen konsistent sein.

## Zeit und Energie

Maschinenzeitpunkte als eindeutig zonierte Zeitpunkte speichern. Monats-/Jahresauswertung
nach `Europe/Berlin`, einschließlich Zeitumstellung. Grenzüberschreitende Sitzungen
anhand zeitlicher Energieabschnitte aufteilen; keine gesamte Sitzung dem Startmonat zuweisen.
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

Ob `hausverbrauch_energie` die Wallboxen enthält, legt eine Einstellung in Data
Insight fest (kein HA-Helfer). Voreinstellung: enthalten. Dann zieht die Sicht
die gemessene Wallboxenergie vom Hausverbrauch ab. Die Einstellung wird nach
der Installation der go-e geprüft.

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
EVMS puffert Abschnitte und Vorgänge dauerhaft lokal bis 30 Tage, überträgt
bestätigt und wiederholt nach Ausfall. Vor Erreichen der Grenze warnt EVMS. Bei
Überlauf verdichtet es die ältesten Abschnitte zu Tagessummen statt sie zu
löschen und kennzeichnet sie entsprechend.
Ein Data-Insight-Ausfall darf nicht in veraltete positive Ladefreigaben münden.
Backups müssen Fahrzeug-/Zuordnungsdaten und Sitzungen gemeinsam wiederherstellen.
Aufbewahrung so festlegen, dass Jahresauswertungen nach Rohwertlöschung nachvollziehbar bleiben.

## Noch zu entscheiden und zu testen

Zeitauflösung der Messabschnitte, Felder der Fahrzeugkonfiguration, Korrekturrechte, Aufbewahrung und konkrete Funktionssignaturen.
Tests: DB-Rechte, Versionsabweichung, Wiederholung, veraltete Revision, Teilfehler,
Ausfall/Wiederanlauf, Zeitumstellung, Monats-/Jahresgrenze und Wiederherstellung.
