-- 0007 Herkunft und Kosten der Wallbox-Ladeenergie.
-- Läuft als skytech_app.
--
-- Vertrag contract_hems_data_insight 0.5 (Rolle energie:<geraet>) und Vertrag
-- contract_evms_data_insight 0.7, Abschnitt „Herkunft und Kosten“. Grundlage sind
-- ausschließlich HEMS-Rollen; EVMS liefert für diese Sicht nichts.

-- ---------------------------------------------------------------------------
-- Tarifliste: Arbeitspreis und Einspeisevergütung mit Gültig-ab-Datum
-- ---------------------------------------------------------------------------

CREATE TABLE skytech_config.tarif (
    id                          integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    gueltig_ab                  date    NOT NULL UNIQUE,
    arbeitspreis_eur_kwh        numeric(8, 5) NOT NULL CHECK (arbeitspreis_eur_kwh >= 0),
    einspeiseverguetung_eur_kwh numeric(8, 5) NOT NULL CHECK (einspeiseverguetung_eur_kwh >= 0),
    notiz                       text,
    geaendert_am                timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE skytech_config.tarif IS
    'Zentral gepflegter Festpreis: ein Eintrag gilt ab seinem Datum (Berliner Tag) bis zum nächsten.';

-- Ob der Hausverbrauch-Zähler die Wallboxen enthält. Voreinstellung: enthalten.
INSERT INTO skytech_config.einstellung (schluessel, wert, beschreibung) VALUES
    ('wallboxen_im_hausverbrauch', 'true',
     'true = der Zähler hausverbrauch_energie enthält die Wallboxen; die Herkunftssicht zieht ihre Energie ab.');

-- ---------------------------------------------------------------------------
-- Herkunftssicht je 15 min und Ladepunkt
-- ---------------------------------------------------------------------------
--
-- Reihenfolge je Abschnitt: Haus ohne Wallboxen aus PV, Speicher, Netz. Den PV-Rest
-- teilen sich Wallboxen und Speicherladung nach dem HEMS-Zuteilungsrang; danach
-- erhalten die Wallboxen Speicher- und Netzrest in Rangfolge (Speicherladung nur
-- aus PV und Netz). Was keine Quelle mehr deckt, steht in ohne_quelle_kwh.
-- Unvollständige Abschnitte erfinden nichts: bestimmbar = false, Anteile leer.

CREATE VIEW skytech.v_wallbox_herkunft_15min AS
WITH minuten AS (
    SELECT time_bucket(INTERVAL '15 minutes', zeit) AS abschnitt,
           rolle,
           split_part(rolle, ':', 2) AS geraet,
           CASE
               WHEN rolle LIKE 'rang:%' THEN mittel
               WHEN rolle LIKE 'energie:%' THEN mittel / 1000.0
               ELSE zuwachs * CASE einheit WHEN 'Wh' THEN 0.001 ELSE 1.0 END
           END AS wert
    FROM skytech.v_hems_rolle_1min
    WHERE rolle IN ('pv_ist_energie', 'netz_bezug_energie', 'hausverbrauch_energie')
       OR rolle LIKE 'speicher_entladen_energie:%'
       OR rolle LIKE 'speicher_laden_energie:%'
       OR rolle LIKE 'energie:%'
       OR rolle LIKE 'rang:%'
),
summen AS (
    SELECT abschnitt, rolle, geraet, sum(wert) AS kwh, count(wert) AS minuten
    FROM minuten
    WHERE rolle NOT LIKE 'rang:%'
    GROUP BY abschnitt, rolle, geraet
),
raenge AS (
    -- Je Abschnitt der Rang, der in den meisten Minuten galt; bei Gleichstand der kleinere.
    SELECT DISTINCT ON (abschnitt, geraet) abschnitt, geraet, rang
    FROM (SELECT abschnitt, geraet, wert AS rang, count(*) AS n
          FROM minuten WHERE rolle LIKE 'rang:%' AND wert IS NOT NULL
          GROUP BY abschnitt, geraet, wert) r
    ORDER BY abschnitt, geraet, n DESC, rang ASC
),
einstellung AS (
    SELECT coalesce((SELECT (wert #>> '{}')::boolean FROM skytech_config.einstellung
                     WHERE schluessel = 'wallboxen_im_hausverbrauch'), true) AS wallboxen_im_haus
),
bilanz AS (
    SELECT s.abschnitt,
           sum(s.kwh) FILTER (WHERE s.rolle = 'pv_ist_energie') AS pv,
           sum(s.kwh) FILTER (WHERE s.rolle = 'netz_bezug_energie') AS netz,
           sum(s.kwh) FILTER (WHERE s.rolle = 'hausverbrauch_energie') AS haus,
           coalesce(sum(s.kwh) FILTER (WHERE s.rolle LIKE 'speicher_entladen_energie:%'), 0) AS speicher,
           coalesce(sum(s.kwh) FILTER (WHERE s.rolle LIKE 'energie:%'), 0) AS wallboxen,
           -- Jede vorhandene Größe muss alle 15 Minuten abdecken; die drei Pflichtzähler müssen existieren.
           bool_and(s.minuten = 15)
               AND count(*) FILTER (WHERE s.rolle IN ('pv_ist_energie', 'netz_bezug_energie',
                                                      'hausverbrauch_energie')) = 3 AS vollstaendig
    FROM summen s
    GROUP BY s.abschnitt
),
haus AS (
    SELECT b.*,
           greatest(b.haus - CASE WHEN e.wallboxen_im_haus THEN b.wallboxen ELSE 0 END, 0) AS haus_ohne
    FROM bilanz b CROSS JOIN einstellung e
),
rest AS (
    SELECT h.abschnitt, h.vollstaendig,
           h.pv - least(h.haus_ohne, h.pv) AS pv_rest,
           h.speicher - least(greatest(h.haus_ohne - h.pv, 0), h.speicher) AS speicher_rest,
           greatest(h.netz - greatest(h.haus_ohne - h.pv - h.speicher, 0), 0) AS netz_rest
    FROM haus h
),
verbraucher AS (
    SELECT s.abschnitt, s.geraet, s.kwh,
           CASE WHEN s.rolle LIKE 'energie:%' THEN 'wallbox' ELSE 'speicher' END AS art,
           r.rang
    FROM summen s
    LEFT JOIN raenge r ON r.abschnitt = s.abschnitt AND r.geraet = s.geraet
    WHERE s.rolle LIKE 'energie:%' OR s.rolle LIKE 'speicher_laden_energie:%'
),
pruefung AS (
    -- Fehlt einem Gerät mit Energie der Rang, ist der ganze Abschnitt nicht bestimmbar.
    SELECT r.abschnitt,
           r.vollstaendig AND NOT EXISTS (
               SELECT 1 FROM verbraucher v
               WHERE v.abschnitt = r.abschnitt AND v.kwh > 0 AND v.rang IS NULL) AS bestimmbar,
           r.pv_rest, r.speicher_rest, r.netz_rest
    FROM rest r
),
pv AS (
    SELECT v.*, p.bestimmbar, p.pv_rest, p.speicher_rest, p.netz_rest,
           greatest(least(v.kwh, p.pv_rest
               - (sum(v.kwh) OVER w - v.kwh)), 0) AS pv_kwh
    FROM verbraucher v JOIN pruefung p USING (abschnitt)
    WINDOW w AS (PARTITION BY v.abschnitt ORDER BY v.rang, v.geraet ROWS UNBOUNDED PRECEDING)
),
speicher AS (
    -- Speicherrest nur für Wallboxen, in Rangfolge.
    SELECT pv.*,
           CASE WHEN art = 'wallbox' THEN greatest(least(kwh - pv_kwh, speicher_rest
               - (sum(CASE WHEN art = 'wallbox' THEN kwh - pv_kwh ELSE 0 END) OVER w
                  - CASE WHEN art = 'wallbox' THEN kwh - pv_kwh ELSE 0 END)), 0)
           ELSE 0 END AS speicher_kwh
    FROM pv
    WINDOW w AS (PARTITION BY abschnitt ORDER BY rang, geraet ROWS UNBOUNDED PRECEDING)
),
netz AS (
    -- Netzrest für Wallboxen und Speicherladung, in Rangfolge.
    SELECT speicher.*,
           greatest(least(kwh - pv_kwh - speicher_kwh, netz_rest
               - (sum(kwh - pv_kwh - speicher_kwh) OVER w - (kwh - pv_kwh - speicher_kwh))), 0) AS netz_kwh
    FROM speicher
    WINDOW w AS (PARTITION BY abschnitt ORDER BY rang, geraet ROWS UNBOUNDED PRECEDING)
)
SELECT n.abschnitt,
       n.geraet,
       n.kwh AS energie_kwh,
       n.bestimmbar,
       n.rang::integer AS rang,
       CASE WHEN n.bestimmbar THEN n.pv_kwh END AS pv_kwh,
       CASE WHEN n.bestimmbar THEN n.speicher_kwh END AS speicher_kwh,
       CASE WHEN n.bestimmbar THEN n.netz_kwh END AS netz_kwh,
       CASE WHEN n.bestimmbar THEN n.kwh - n.pv_kwh - n.speicher_kwh - n.netz_kwh END AS ohne_quelle_kwh,
       p.preis_eur_kwh,
       t.arbeitspreis_eur_kwh,
       t.einspeiseverguetung_eur_kwh,
       CASE WHEN n.bestimmbar THEN n.netz_kwh * p.preis_eur_kwh
                                   + (n.pv_kwh + n.speicher_kwh) * t.einspeiseverguetung_eur_kwh
       END AS kosten_dynamisch_eur,
       CASE WHEN n.bestimmbar THEN n.netz_kwh * t.arbeitspreis_eur_kwh
                                   + (n.pv_kwh + n.speicher_kwh) * t.einspeiseverguetung_eur_kwh
       END AS kosten_festpreis_eur
FROM netz n
LEFT JOIN LATERAL (
    SELECT preis_eur_kwh FROM skytech.v_preis v
    WHERE v.zeit <= n.abschnitt AND n.abschnitt < v.bis
    ORDER BY v.zeit DESC LIMIT 1
) p ON true
LEFT JOIN LATERAL (
    SELECT arbeitspreis_eur_kwh, einspeiseverguetung_eur_kwh FROM skytech_config.tarif
    WHERE gueltig_ab <= (n.abschnitt AT TIME ZONE 'Europe/Berlin')::date
    ORDER BY gueltig_ab DESC LIMIT 1
) t ON true
WHERE n.art = 'wallbox';

COMMENT ON VIEW skytech.v_wallbox_herkunft_15min IS
    'Herkunft (PV, Speicher, Netz) und Kosten (dynamisch, Festpreis) der Ladeenergie je Ladepunkt und 15 min.';

-- ---------------------------------------------------------------------------
-- Vertragsversion
-- ---------------------------------------------------------------------------

CREATE OR REPLACE VIEW skytech.v_hems_vertrag AS SELECT '0.5'::text AS version;
