-- 0008 Anbindung von Skytech EVMS (Vertrag contract_evms_data_insight 0.8).
-- Läuft als skytech_app.
--
-- EVMS schreibt Fahrzeuge, Erkennungsmerkmale, Platzzuordnungen und Ladevorgänge
-- ausschließlich über die Funktionen unten. Energie sendet EVMS nicht: sie stammt aus
-- der HEMS-Reihe energie:<ladepunkt> (Vertrag contract_hems_data_insight 0.5).
-- Korrigiert wird nur im EVMS; jede angenommene Revision eines Vorgangs bleibt erhalten.

-- ---------------------------------------------------------------------------
-- Tabellen
-- ---------------------------------------------------------------------------

CREATE TABLE skytech.evms_fahrzeug (
    fahrzeug_id       text PRIMARY KEY CHECK (fahrzeug_id <> ''),
    name              text NOT NULL CHECK (name <> ''),
    kennzeichen       text,
    kapazitaet_kwh    double precision CHECK (kapazitaet_kwh IS NULL OR kapazitaet_kwh >= 0),
    hersteller_modell text,
    icon              text,
    farbe             text,
    archiviert        boolean NOT NULL DEFAULT false,
    revision          integer NOT NULL CHECK (revision >= 1),
    geaendert_am      timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE skytech.evms_fahrzeug IS 'Reale Fahrzeuge aus Skytech EVMS (führend im EVMS).';

-- Erkennungsmerkmal nur als EVMS-eigene ID, nie die rohe RFID-UID.
CREATE TABLE skytech.evms_merkmal (
    merkmal_id   text PRIMARY KEY CHECK (merkmal_id <> ''),
    art          text NOT NULL CHECK (art IN ('rfid', 'fahrzeugkennung')),
    name         text NOT NULL CHECK (name <> ''),
    fahrzeug_id  text REFERENCES skytech.evms_fahrzeug (fahrzeug_id),
    gueltig_ab   timestamptz NOT NULL,
    revision     integer NOT NULL CHECK (revision >= 1),
    geaendert_am timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE skytech.evms_merkmal IS 'Erkennungsmerkmale; fahrzeug_id NULL = wiedererkennbare Gastkennung.';

CREATE TABLE skytech.evms_platz_zuordnung (
    platz       text NOT NULL CHECK (platz ~ '^[a-z0-9_]+$'),
    gueltig_ab  timestamptz NOT NULL,
    fahrzeug_id text REFERENCES skytech.evms_fahrzeug (fahrzeug_id),
    PRIMARY KEY (platz, gueltig_ab)
);
COMMENT ON TABLE skytech.evms_platz_zuordnung IS
    'Virtueller Fahrzeugplatz → reales Fahrzeug ab gueltig_ab bis zum nächsten Eintrag; NULL = frei.';

CREATE TABLE skytech.evms_vorgang (
    vorgang_id        text PRIMARY KEY CHECK (vorgang_id <> ''),
    ladepunkt         text NOT NULL CHECK (ladepunkt ~ '^[a-z0-9_]+$'),
    beginn            timestamptz NOT NULL,
    ende              timestamptz CHECK (ende IS NULL OR ende >= beginn),
    zulassung         text NOT NULL CHECK (zulassung IN ('fahrzeug', 'gast')),
    fahrzeug_id       text REFERENCES skytech.evms_fahrzeug (fahrzeug_id),
    merkmal_id        text REFERENCES skytech.evms_merkmal (merkmal_id),
    erkannt_ab        timestamptz,
    korrektur_grund   text,
    korrigiert_von    text,
    revision          integer NOT NULL CHECK (revision >= 1),
    geaendert_am      timestamptz NOT NULL DEFAULT now(),
    festgeschrieben_am timestamptz
);
CREATE INDEX evms_vorgang_ladepunkt_zeit ON skytech.evms_vorgang (ladepunkt, beginn);
COMMENT ON TABLE skytech.evms_vorgang IS 'Ladevorgänge vom Anstecken bis zum Abstecken; ende NULL = läuft.';

CREATE TABLE skytech.evms_vorgang_revision (
    vorgang_id   text NOT NULL REFERENCES skytech.evms_vorgang (vorgang_id),
    revision     integer NOT NULL,
    daten        jsonb NOT NULL,
    empfangen_am timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (vorgang_id, revision)
);
COMMENT ON TABLE skytech.evms_vorgang_revision IS 'Jede angenommene Revision eines Vorgangs unverändert.';

CREATE TABLE skytech.evms_vorgang_tag (
    vorgang_id          text NOT NULL REFERENCES skytech.evms_vorgang (vorgang_id),
    tag                 date NOT NULL,
    energie_kwh         double precision NOT NULL,
    minuten             integer NOT NULL,
    minuten_mit_wert    integer NOT NULL,
    bestimmbar          boolean NOT NULL,
    pv_kwh              double precision,
    speicher_kwh        double precision,
    netz_kwh            double precision,
    kosten_dynamisch_eur double precision,
    kosten_festpreis_eur double precision,
    PRIMARY KEY (vorgang_id, tag)
);
COMMENT ON TABLE skytech.evms_vorgang_tag IS
    'Festgeschriebene Energie, Herkunft und Kosten je abgeschlossenem Vorgang und Berliner Tag.';

-- ---------------------------------------------------------------------------
-- Prüfhilfen
-- ---------------------------------------------------------------------------

CREATE FUNCTION skytech_config.evms_fehler(p_text text) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION '%', p_text USING ERRCODE = '22023';
END
$$;

CREATE FUNCTION skytech_config.evms_text(p_daten jsonb, p_feld text, p_pflicht boolean) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE
    v jsonb := p_daten -> p_feld;
BEGIN
    IF v IS NULL OR v = 'null'::jsonb THEN
        IF p_pflicht THEN
            PERFORM skytech_config.evms_fehler(format('Feld %s fehlt.', p_feld));
        END IF;
        RETURN NULL;
    END IF;
    IF jsonb_typeof(v) <> 'string' OR (v #>> '{}') = '' THEN
        PERFORM skytech_config.evms_fehler(format('Feld %s muss ein nichtleerer Text sein.', p_feld));
    END IF;
    RETURN v #>> '{}';
END
$$;

CREATE FUNCTION skytech_config.evms_zeit(p_daten jsonb, p_feld text, p_pflicht boolean) RETURNS timestamptz
LANGUAGE plpgsql AS $$
DECLARE
    v text := skytech_config.evms_text(p_daten, p_feld, p_pflicht);
BEGIN
    IF v IS NULL THEN
        RETURN NULL;
    END IF;
    IF v !~ '([+-]\d{2}(:?\d{2})?|Z)$' THEN
        PERFORM skytech_config.evms_fehler(format('Feld %s braucht eine Zeitzone, z. B. 2026-12-07T10:00:00+01:00.', p_feld));
    END IF;
    RETURN v::timestamptz;
EXCEPTION WHEN invalid_datetime_format OR datetime_field_overflow THEN
    PERFORM skytech_config.evms_fehler(format('Feld %s ist kein Zeitpunkt.', p_feld));
    RETURN NULL;
END
$$;

-- Revision gegen den gespeicherten Stand: neu, veraltet, unveraendert oder weiter.
CREATE FUNCTION skytech_config.evms_revision(p_alt integer, p_neu integer) RETURNS text
LANGUAGE plpgsql AS $$
BEGIN
    IF p_neu IS NULL OR p_neu < 1 THEN
        PERFORM skytech_config.evms_fehler('Revision muss eine ganze Zahl ab 1 sein.');
    END IF;
    IF p_alt IS NULL THEN RETURN 'neu'; END IF;
    IF p_neu < p_alt THEN RETURN 'veraltet'; END IF;
    IF p_neu = p_alt THEN RETURN 'unveraendert'; END IF;
    RETURN 'geaendert';
END
$$;

-- ---------------------------------------------------------------------------
-- Schreibfunktionen der Rolle skytech_evms
-- ---------------------------------------------------------------------------

CREATE FUNCTION skytech.evms_fahrzeug_schreiben(p_fahrzeug_id text, p_revision integer, p_daten jsonb)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = skytech, pg_temp AS $$
DECLARE
    v_ergebnis text;
    v_kapazitaet double precision;
    v_archiviert boolean := false;
BEGIN
    IF p_fahrzeug_id IS NULL OR p_fahrzeug_id = '' THEN
        PERFORM skytech_config.evms_fehler('fahrzeug_id fehlt.');
    END IF;
    IF p_daten IS NULL OR jsonb_typeof(p_daten) <> 'object' THEN
        PERFORM skytech_config.evms_fehler('daten muss ein Objekt sein.');
    END IF;
    v_ergebnis := skytech_config.evms_revision(
        (SELECT revision FROM skytech.evms_fahrzeug WHERE fahrzeug_id = p_fahrzeug_id FOR UPDATE), p_revision);
    IF v_ergebnis IN ('veraltet', 'unveraendert') THEN
        RETURN v_ergebnis;
    END IF;
    IF p_daten ? 'kapazitaet_kwh' AND p_daten -> 'kapazitaet_kwh' <> 'null'::jsonb THEN
        IF jsonb_typeof(p_daten -> 'kapazitaet_kwh') <> 'number' OR (p_daten ->> 'kapazitaet_kwh')::double precision < 0 THEN
            PERFORM skytech_config.evms_fehler('kapazitaet_kwh muss eine Zahl ab 0 sein.');
        END IF;
        v_kapazitaet := (p_daten ->> 'kapazitaet_kwh')::double precision;
    END IF;
    IF p_daten ? 'archiviert' THEN
        IF jsonb_typeof(p_daten -> 'archiviert') <> 'boolean' THEN
            PERFORM skytech_config.evms_fehler('archiviert muss true oder false sein.');
        END IF;
        v_archiviert := (p_daten ->> 'archiviert')::boolean;
    END IF;
    INSERT INTO skytech.evms_fahrzeug AS f (fahrzeug_id, name, kennzeichen, kapazitaet_kwh, hersteller_modell,
                                            icon, farbe, archiviert, revision)
    VALUES (p_fahrzeug_id, skytech_config.evms_text(p_daten, 'name', true),
            skytech_config.evms_text(p_daten, 'kennzeichen', false), v_kapazitaet,
            skytech_config.evms_text(p_daten, 'hersteller_modell', false),
            skytech_config.evms_text(p_daten, 'icon', false), skytech_config.evms_text(p_daten, 'farbe', false),
            v_archiviert, p_revision)
    ON CONFLICT (fahrzeug_id) DO UPDATE SET
        name = EXCLUDED.name, kennzeichen = EXCLUDED.kennzeichen, kapazitaet_kwh = EXCLUDED.kapazitaet_kwh,
        hersteller_modell = EXCLUDED.hersteller_modell, icon = EXCLUDED.icon, farbe = EXCLUDED.farbe,
        archiviert = EXCLUDED.archiviert, revision = EXCLUDED.revision, geaendert_am = now();
    RETURN v_ergebnis;
END
$$;

CREATE FUNCTION skytech.evms_merkmal_schreiben(p_merkmal_id text, p_revision integer, p_daten jsonb)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = skytech, pg_temp AS $$
DECLARE
    v_ergebnis text;
    v_art text;
    v_fahrzeug text;
BEGIN
    IF p_merkmal_id IS NULL OR p_merkmal_id = '' THEN
        PERFORM skytech_config.evms_fehler('merkmal_id fehlt.');
    END IF;
    IF p_daten IS NULL OR jsonb_typeof(p_daten) <> 'object' THEN
        PERFORM skytech_config.evms_fehler('daten muss ein Objekt sein.');
    END IF;
    v_ergebnis := skytech_config.evms_revision(
        (SELECT revision FROM skytech.evms_merkmal WHERE merkmal_id = p_merkmal_id FOR UPDATE), p_revision);
    IF v_ergebnis IN ('veraltet', 'unveraendert') THEN
        RETURN v_ergebnis;
    END IF;
    v_art := skytech_config.evms_text(p_daten, 'art', true);
    IF v_art NOT IN ('rfid', 'fahrzeugkennung') THEN
        PERFORM skytech_config.evms_fehler('art muss rfid oder fahrzeugkennung sein.');
    END IF;
    v_fahrzeug := skytech_config.evms_text(p_daten, 'fahrzeug_id', false);
    IF v_fahrzeug IS NOT NULL AND NOT EXISTS (SELECT FROM skytech.evms_fahrzeug WHERE fahrzeug_id = v_fahrzeug) THEN
        PERFORM skytech_config.evms_fehler(format('Fahrzeug %s ist unbekannt.', v_fahrzeug));
    END IF;
    INSERT INTO skytech.evms_merkmal (merkmal_id, art, name, fahrzeug_id, gueltig_ab, revision)
    VALUES (p_merkmal_id, v_art, skytech_config.evms_text(p_daten, 'name', true), v_fahrzeug,
            skytech_config.evms_zeit(p_daten, 'gueltig_ab', true), p_revision)
    ON CONFLICT (merkmal_id) DO UPDATE SET
        art = EXCLUDED.art, name = EXCLUDED.name, fahrzeug_id = EXCLUDED.fahrzeug_id,
        gueltig_ab = EXCLUDED.gueltig_ab, revision = EXCLUDED.revision, geaendert_am = now();
    RETURN v_ergebnis;
END
$$;

CREATE FUNCTION skytech.evms_platz_zuordnen(p_platz text, p_fahrzeug_id text, p_gueltig_ab timestamptz)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = skytech, pg_temp AS $$
BEGIN
    IF p_platz IS NULL OR p_platz !~ '^[a-z0-9_]+$' THEN
        PERFORM skytech_config.evms_fehler('platz muss aus Kleinbuchstaben, Ziffern und Unterstrichen bestehen.');
    END IF;
    IF p_gueltig_ab IS NULL THEN
        PERFORM skytech_config.evms_fehler('gueltig_ab fehlt.');
    END IF;
    IF p_fahrzeug_id IS NOT NULL AND NOT EXISTS (SELECT FROM skytech.evms_fahrzeug WHERE fahrzeug_id = p_fahrzeug_id) THEN
        PERFORM skytech_config.evms_fehler(format('Fahrzeug %s ist unbekannt.', p_fahrzeug_id));
    END IF;
    INSERT INTO skytech.evms_platz_zuordnung (platz, gueltig_ab, fahrzeug_id)
    VALUES (p_platz, p_gueltig_ab, p_fahrzeug_id)
    ON CONFLICT (platz, gueltig_ab) DO NOTHING;
    IF NOT FOUND AND (SELECT fahrzeug_id FROM skytech.evms_platz_zuordnung
                      WHERE platz = p_platz AND gueltig_ab = p_gueltig_ab) IS DISTINCT FROM p_fahrzeug_id THEN
        PERFORM skytech_config.evms_fehler('Für diesen Platz und Zeitpunkt gibt es schon eine andere Zuordnung.');
    END IF;
END
$$;

CREATE FUNCTION skytech.evms_vorgang_schreiben(p_vorgang_id text, p_revision integer, p_daten jsonb)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = skytech, pg_temp AS $$
DECLARE
    v_alt skytech.evms_vorgang%ROWTYPE;
    v_ergebnis text;
    v_ladepunkt text;
    v_beginn timestamptz;
    v_ende timestamptz;
    v_zulassung text;
    v_fahrzeug text;
    v_merkmal text;
BEGIN
    IF p_vorgang_id IS NULL OR p_vorgang_id = '' THEN
        PERFORM skytech_config.evms_fehler('vorgang_id fehlt.');
    END IF;
    IF p_daten IS NULL OR jsonb_typeof(p_daten) <> 'object' THEN
        PERFORM skytech_config.evms_fehler('daten muss ein Objekt sein.');
    END IF;
    SELECT * INTO v_alt FROM skytech.evms_vorgang WHERE vorgang_id = p_vorgang_id FOR UPDATE;
    v_ergebnis := skytech_config.evms_revision(v_alt.revision, p_revision);
    IF v_ergebnis IN ('veraltet', 'unveraendert') THEN
        RETURN v_ergebnis;
    END IF;

    v_ladepunkt := skytech_config.evms_text(p_daten, 'ladepunkt', true);
    IF v_ladepunkt !~ '^[a-z0-9_]+$' THEN
        PERFORM skytech_config.evms_fehler('ladepunkt ist der HEMS-Gerätename (Kleinbuchstaben, Ziffern, Unterstriche).');
    END IF;
    v_beginn := skytech_config.evms_zeit(p_daten, 'beginn', true);
    v_ende := skytech_config.evms_zeit(p_daten, 'ende', false);
    IF v_ende IS NOT NULL AND v_ende < v_beginn THEN
        PERFORM skytech_config.evms_fehler('ende liegt vor beginn.');
    END IF;
    v_zulassung := skytech_config.evms_text(p_daten, 'zulassung', true);
    IF v_zulassung NOT IN ('fahrzeug', 'gast') THEN
        PERFORM skytech_config.evms_fehler('zulassung muss fahrzeug oder gast sein.');
    END IF;
    v_fahrzeug := skytech_config.evms_text(p_daten, 'fahrzeug_id', false);
    IF v_fahrzeug IS NOT NULL AND NOT EXISTS (SELECT FROM skytech.evms_fahrzeug WHERE fahrzeug_id = v_fahrzeug) THEN
        PERFORM skytech_config.evms_fehler(format('Fahrzeug %s ist unbekannt.', v_fahrzeug));
    END IF;
    v_merkmal := skytech_config.evms_text(p_daten, 'merkmal_id', false);
    IF v_merkmal IS NOT NULL AND NOT EXISTS (SELECT FROM skytech.evms_merkmal WHERE merkmal_id = v_merkmal) THEN
        PERFORM skytech_config.evms_fehler(format('Merkmal %s ist unbekannt.', v_merkmal));
    END IF;
    -- Nach dem Festschreiben ändert eine Korrektur nur die Zuordnung, nie die Energie.
    IF v_alt.festgeschrieben_am IS NOT NULL
       AND (v_alt.ladepunkt, v_alt.beginn, v_alt.ende) IS DISTINCT FROM (v_ladepunkt, v_beginn, v_ende) THEN
        PERFORM skytech_config.evms_fehler(
            'Der Vorgang ist festgeschrieben: Ladepunkt, Beginn und Ende sind nicht mehr änderbar.');
    END IF;

    INSERT INTO skytech.evms_vorgang (vorgang_id, ladepunkt, beginn, ende, zulassung, fahrzeug_id, merkmal_id,
                                      erkannt_ab, korrektur_grund, korrigiert_von, revision)
    VALUES (p_vorgang_id, v_ladepunkt, v_beginn, v_ende, v_zulassung, v_fahrzeug, v_merkmal,
            skytech_config.evms_zeit(p_daten, 'erkannt_ab', false),
            skytech_config.evms_text(p_daten, 'korrektur_grund', false),
            skytech_config.evms_text(p_daten, 'korrigiert_von', false), p_revision)
    ON CONFLICT (vorgang_id) DO UPDATE SET
        ladepunkt = EXCLUDED.ladepunkt, beginn = EXCLUDED.beginn, ende = EXCLUDED.ende,
        zulassung = EXCLUDED.zulassung, fahrzeug_id = EXCLUDED.fahrzeug_id, merkmal_id = EXCLUDED.merkmal_id,
        erkannt_ab = EXCLUDED.erkannt_ab, korrektur_grund = EXCLUDED.korrektur_grund,
        korrigiert_von = EXCLUDED.korrigiert_von, revision = EXCLUDED.revision, geaendert_am = now();
    INSERT INTO skytech.evms_vorgang_revision (vorgang_id, revision, daten)
    VALUES (p_vorgang_id, p_revision, p_daten);
    RETURN v_ergebnis;
END
$$;

-- ---------------------------------------------------------------------------
-- Sichten
-- ---------------------------------------------------------------------------

-- Minutenenergie je Vorgang aus der HEMS-Reihe des Ladepunkts (Wh → kWh).
CREATE VIEW skytech.v_evms_vorgang_minute AS
SELECT v.vorgang_id, r.zeit, r.mittel / 1000.0 AS kwh
FROM skytech.evms_vorgang v
JOIN skytech.v_hems_rolle_1min r
  ON r.rolle = 'energie:' || v.ladepunkt
 AND r.zeit >= date_trunc('minute', v.beginn)
 AND r.zeit < coalesce(v.ende, now());

-- Fahrzeugplatz des Fahrzeugs zum Beginn des Vorgangs.
CREATE VIEW skytech.v_evms_vorgang AS
SELECT v.vorgang_id, v.ladepunkt, v.beginn, v.ende, v.ende IS NULL AS laeuft, v.zulassung,
       v.fahrzeug_id, f.name AS fahrzeug_name, f.kennzeichen,
       (SELECT z.platz FROM skytech.evms_platz_zuordnung z
        WHERE z.fahrzeug_id = v.fahrzeug_id AND z.gueltig_ab <= v.beginn
          AND NOT EXISTS (SELECT FROM skytech.evms_platz_zuordnung n
                          WHERE n.platz = z.platz AND n.gueltig_ab > z.gueltig_ab AND n.gueltig_ab <= v.beginn)
        ORDER BY z.gueltig_ab DESC LIMIT 1) AS platz,
       v.merkmal_id, m.name AS merkmal_name, v.erkannt_ab, v.revision, v.korrektur_grund, v.korrigiert_von,
       v.festgeschrieben_am,
       coalesce((SELECT sum(kwh) FROM skytech.v_evms_vorgang_minute e WHERE e.vorgang_id = v.vorgang_id), 0)
           AS energie_kwh,
       (SELECT count(*) FROM skytech.v_evms_vorgang_minute e WHERE e.vorgang_id = v.vorgang_id)
           AS minuten_mit_wert
FROM skytech.evms_vorgang v
LEFT JOIN skytech.evms_fahrzeug f ON f.fahrzeug_id = v.fahrzeug_id
LEFT JOIN skytech.evms_merkmal m ON m.merkmal_id = v.merkmal_id;
COMMENT ON VIEW skytech.v_evms_vorgang IS
    'Ladevorgänge mit Fahrzeug, Platz und Energie aus hems.energie_<ladepunkt> (laufend oder abgeschlossen).';

-- Laufend berechnete Tageswerte: Minutenenergie, Herkunft und Kosten anteilig aus der
-- Herkunftssicht des Ladepunkts (Anteil der Vorgangsminuten an der Abschnittsenergie).
CREATE VIEW skytech.v_evms_vorgang_tag_laufend AS
WITH minuten AS (
    SELECT e.vorgang_id, (e.zeit AT TIME ZONE 'Europe/Berlin')::date AS tag, e.zeit, e.kwh,
           time_bucket(INTERVAL '15 minutes', e.zeit) AS abschnitt, v.ladepunkt
    FROM skytech.v_evms_vorgang_minute e
    JOIN skytech.evms_vorgang v USING (vorgang_id)
),
anteil AS (
    SELECT m.*, h.bestimmbar,
           CASE WHEN h.energie_kwh > 0 THEN m.kwh / h.energie_kwh ELSE 0 END AS quote,
           h.pv_kwh, h.speicher_kwh, h.netz_kwh, h.kosten_dynamisch_eur, h.kosten_festpreis_eur
    FROM minuten m
    LEFT JOIN skytech.v_wallbox_herkunft_15min h ON h.abschnitt = m.abschnitt AND h.geraet = m.ladepunkt
)
SELECT a.vorgang_id, a.tag,
       sum(a.kwh) AS energie_kwh,
       count(*)::integer AS minuten_mit_wert,
       coalesce(bool_and(a.bestimmbar OR a.kwh = 0), false) AS bestimmbar,
       sum(a.quote * a.pv_kwh) AS pv_kwh,
       sum(a.quote * a.speicher_kwh) AS speicher_kwh,
       sum(a.quote * a.netz_kwh) AS netz_kwh,
       sum(a.quote * a.kosten_dynamisch_eur) AS kosten_dynamisch_eur,
       sum(a.quote * a.kosten_festpreis_eur) AS kosten_festpreis_eur
FROM anteil a
GROUP BY a.vorgang_id, a.tag;

-- Festgeschriebene Tageswerte haben Vorrang; sonst laufend berechnet.
CREATE VIEW skytech.v_evms_vorgang_tag AS
SELECT t.vorgang_id, t.tag, true AS festgeschrieben, t.energie_kwh, t.minuten_mit_wert, t.bestimmbar,
       CASE WHEN t.bestimmbar THEN t.pv_kwh END AS pv_kwh,
       CASE WHEN t.bestimmbar THEN t.speicher_kwh END AS speicher_kwh,
       CASE WHEN t.bestimmbar THEN t.netz_kwh END AS netz_kwh,
       CASE WHEN t.bestimmbar THEN t.kosten_dynamisch_eur END AS kosten_dynamisch_eur,
       CASE WHEN t.bestimmbar THEN t.kosten_festpreis_eur END AS kosten_festpreis_eur,
       v.ladepunkt, v.zulassung, v.fahrzeug_id, v.fahrzeug_name, v.platz, v.merkmal_id
FROM skytech.evms_vorgang_tag t
JOIN skytech.v_evms_vorgang v USING (vorgang_id)
UNION ALL
SELECT l.vorgang_id, l.tag, false, l.energie_kwh, l.minuten_mit_wert, l.bestimmbar,
       CASE WHEN l.bestimmbar THEN l.pv_kwh END, CASE WHEN l.bestimmbar THEN l.speicher_kwh END,
       CASE WHEN l.bestimmbar THEN l.netz_kwh END, CASE WHEN l.bestimmbar THEN l.kosten_dynamisch_eur END,
       CASE WHEN l.bestimmbar THEN l.kosten_festpreis_eur END,
       v.ladepunkt, v.zulassung, v.fahrzeug_id, v.fahrzeug_name, v.platz, v.merkmal_id
FROM skytech.v_evms_vorgang_tag_laufend l
JOIN skytech.v_evms_vorgang v USING (vorgang_id)
WHERE v.festgeschrieben_am IS NULL;
COMMENT ON VIEW skytech.v_evms_vorgang_tag IS
    'Energie, Herkunft und Kosten je Vorgang und Berliner Tag; Grundlage der Auswertung nach Fahrzeug, Platz, Ladepunkt und Gast.';

CREATE VIEW skytech.v_evms_vertrag AS SELECT '0.8'::text AS version;
COMMENT ON VIEW skytech.v_evms_vertrag IS 'Version des Vertrags contract_evms_data_insight, die diese Datenbank erfüllt.';

-- ---------------------------------------------------------------------------
-- Festschreiben abgeschlossener Vorgänge (ruft der Verwaltungsdienst regelmäßig)
-- ---------------------------------------------------------------------------
--
-- Ein Vorgang wird festgeschrieben, sobald er seit 10 Minuten beendet ist und für jede
-- Minute seines Zeitraums ein Energiewert vorliegt; spätestens nach 24 Stunden auch mit
-- Lücken (minuten_mit_wert < minuten zeigt sie). Gibt die Zahl der Vorgänge zurück.

CREATE FUNCTION skytech_config.evms_tage_festschreiben() RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = skytech, pg_temp AS $$
DECLARE
    v record;
    v_anzahl integer := 0;
    v_minuten integer;
BEGIN
    FOR v IN
        SELECT o.vorgang_id, o.beginn, o.ende,
               (SELECT count(*) FROM skytech.v_evms_vorgang_minute e WHERE e.vorgang_id = o.vorgang_id) AS mit_wert
        FROM skytech.evms_vorgang o
        WHERE o.festgeschrieben_am IS NULL AND o.ende IS NOT NULL AND o.ende <= now() - INTERVAL '10 minutes'
        FOR UPDATE OF o SKIP LOCKED
    LOOP
        v_minuten := ceil(extract(epoch FROM (v.ende - date_trunc('minute', v.beginn))) / 60)::integer;
        CONTINUE WHEN v.mit_wert < v_minuten AND v.ende > now() - INTERVAL '24 hours';
        INSERT INTO skytech.evms_vorgang_tag (vorgang_id, tag, energie_kwh, minuten, minuten_mit_wert, bestimmbar,
                                              pv_kwh, speicher_kwh, netz_kwh, kosten_dynamisch_eur,
                                              kosten_festpreis_eur)
        SELECT l.vorgang_id, l.tag, l.energie_kwh,
               -- Minuten des Vorgangs an diesem Berliner Tag.
               ceil(extract(epoch FROM (
                   least(v.ende, ((l.tag + 1)::timestamp AT TIME ZONE 'Europe/Berlin'))
                   - greatest(date_trunc('minute', v.beginn), (l.tag::timestamp AT TIME ZONE 'Europe/Berlin'))
               )) / 60)::integer,
               l.minuten_mit_wert, l.bestimmbar, l.pv_kwh, l.speicher_kwh, l.netz_kwh,
               l.kosten_dynamisch_eur, l.kosten_festpreis_eur
        FROM skytech.v_evms_vorgang_tag_laufend l
        WHERE l.vorgang_id = v.vorgang_id;
        UPDATE skytech.evms_vorgang SET festgeschrieben_am = now() WHERE vorgang_id = v.vorgang_id;
        v_anzahl := v_anzahl + 1;
    END LOOP;
    RETURN v_anzahl;
END
$$;
REVOKE ALL ON FUNCTION skytech_config.evms_tage_festschreiben() FROM PUBLIC;

-- ---------------------------------------------------------------------------
-- Rechte der Rolle skytech_evms
-- ---------------------------------------------------------------------------

REVOKE ALL ON FUNCTION skytech.evms_fahrzeug_schreiben(text, integer, jsonb),
    skytech.evms_merkmal_schreiben(text, integer, jsonb),
    skytech.evms_platz_zuordnen(text, text, timestamptz),
    skytech.evms_vorgang_schreiben(text, integer, jsonb) FROM PUBLIC;
GRANT USAGE ON SCHEMA skytech TO skytech_evms;
GRANT EXECUTE ON FUNCTION skytech.evms_fahrzeug_schreiben(text, integer, jsonb),
    skytech.evms_merkmal_schreiben(text, integer, jsonb),
    skytech.evms_platz_zuordnen(text, text, timestamptz),
    skytech.evms_vorgang_schreiben(text, integer, jsonb) TO skytech_evms;
GRANT SELECT ON skytech.evms_fahrzeug, skytech.evms_merkmal, skytech.evms_platz_zuordnung, skytech.evms_vorgang,
    skytech.evms_vorgang_revision, skytech.v_evms_vorgang, skytech.v_evms_vorgang_tag, skytech.v_evms_vertrag
    TO skytech_evms;
