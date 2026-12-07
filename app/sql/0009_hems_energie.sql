-- 0009 Vertrag contract_hems_data_insight 0.6 (SkytechHEMS D-075, Bereich „Energie“).
-- Läuft als skytech_app.
--
-- Ob eine Wallbox im Gesamtzähler des Hausverbrauchs steckt, meldet jetzt das HEMS je
-- Gerät über die Rolle im_haus:<geraet> (hems.im_haus_<geraet>, 1/0 je Minute). Die
-- Einstellung wallboxen_im_hausverbrauch aus Migration 0007 entfällt. Neu sind außerdem
-- die Zählerrollen geraet_energie:<geraet>; die HEMS-Grundlast kommt je 15-min-Slot.

CREATE OR REPLACE VIEW skytech.v_wallbox_herkunft_15min AS
WITH minuten AS (
    SELECT time_bucket(INTERVAL '15 minutes', zeit) AS abschnitt,
           rolle,
           split_part(rolle, ':', 2) AS geraet,
           CASE
               WHEN rolle LIKE 'rang:%' OR rolle LIKE 'im_haus:%' THEN mittel
               WHEN rolle LIKE 'energie:%' THEN mittel / 1000.0
               ELSE zuwachs * CASE einheit WHEN 'Wh' THEN 0.001 ELSE 1.0 END
           END AS wert
    FROM skytech.v_hems_rolle_1min
    WHERE rolle IN ('pv_ist_energie', 'netz_bezug_energie', 'hausverbrauch_energie')
       OR rolle LIKE 'speicher_entladen_energie:%'
       OR rolle LIKE 'speicher_laden_energie:%'
       OR rolle LIKE 'energie:%'
       OR rolle LIKE 'rang:%'
       OR rolle LIKE 'im_haus:%'
),
summen AS (
    SELECT abschnitt, rolle, geraet, sum(wert) AS kwh, count(wert) AS minuten
    FROM minuten
    WHERE rolle NOT LIKE 'rang:%' AND rolle NOT LIKE 'im_haus:%'
    GROUP BY abschnitt, rolle, geraet
),
im_haus AS (
    -- HEMS-Kennzeichen „steckt im Gesamtzähler“ je Gerät; überwiegend in den Minuten des Abschnitts.
    SELECT abschnitt, geraet, avg(wert) >= 0.5 AS im_haus
    FROM minuten WHERE rolle LIKE 'im_haus:%' AND wert IS NOT NULL
    GROUP BY abschnitt, geraet
),
raenge AS (
    -- Je Abschnitt der Rang, der in den meisten Minuten galt; bei Gleichstand der kleinere.
    SELECT DISTINCT ON (abschnitt, geraet) abschnitt, geraet, rang
    FROM (SELECT abschnitt, geraet, wert AS rang, count(*) AS n
          FROM minuten WHERE rolle LIKE 'rang:%' AND wert IS NOT NULL
          GROUP BY abschnitt, geraet, wert) r
    ORDER BY abschnitt, geraet, n DESC, rang ASC
),
bilanz AS (
    SELECT s.abschnitt,
           sum(s.kwh) FILTER (WHERE s.rolle = 'pv_ist_energie') AS pv,
           sum(s.kwh) FILTER (WHERE s.rolle = 'netz_bezug_energie') AS netz,
           sum(s.kwh) FILTER (WHERE s.rolle = 'hausverbrauch_energie') AS haus,
           coalesce(sum(s.kwh) FILTER (WHERE s.rolle LIKE 'speicher_entladen_energie:%'), 0) AS speicher,
           -- Nur Wallboxen, die laut HEMS im Gesamtzähler stecken; ohne Kennzeichen: enthalten.
           coalesce(sum(s.kwh) FILTER (WHERE s.rolle LIKE 'energie:%' AND coalesce(h.im_haus, true)), 0)
               AS wallboxen,
           -- Jede vorhandene Größe muss alle 15 Minuten abdecken; die drei Pflichtzähler müssen existieren.
           bool_and(s.minuten = 15)
               AND count(*) FILTER (WHERE s.rolle IN ('pv_ist_energie', 'netz_bezug_energie',
                                                      'hausverbrauch_energie')) = 3 AS vollstaendig
    FROM summen s
    LEFT JOIN im_haus h ON h.abschnitt = s.abschnitt AND h.geraet = s.geraet AND s.rolle LIKE 'energie:%'
    GROUP BY s.abschnitt
),
haus AS (
    SELECT b.*,
           greatest(b.haus - b.wallboxen, 0) AS haus_ohne
    FROM bilanz b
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

DELETE FROM skytech_config.einstellung WHERE schluessel = 'wallboxen_im_hausverbrauch';

CREATE OR REPLACE VIEW skytech.v_hems_vertrag AS SELECT '0.6'::text AS version;
