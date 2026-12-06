-- 0006 Vertrag contract_hems_data_insight 0.4: Zuteilungsrang des HEMS.
-- Läuft als skytech_app.
--
-- Die Rolle rang:<geraet> und die Reihe hems.rang_<geraet> brauchen kein neues
-- Schema: Rollensyntax, verwaltete Sensoren mit Quelle hems und die Regel
-- „keine Fortführung“ gelten bereits seit 0.3. Neu ist nur die Version, die das
-- HEMS beim Verbindungsaufbau prüft.

CREATE OR REPLACE VIEW skytech.v_hems_vertrag AS SELECT '0.4'::text AS version;
