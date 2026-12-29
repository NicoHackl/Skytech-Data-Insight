# Git-Workflow

> Die Grundregel — Commit und Push ausschließlich im Branch `dev/dev` — steht in
> [`AGENTS.md`](../AGENTS.md). Hier steht der ausführliche Ablauf.

## Branch-Modell

| Branch | Zweck |
|---|---|
| `agent/main` | Freigegebener Stand. **Kein direkter Commit** — nur der Repo-Besitzer übernimmt dorthin. |
| `dev/main` | Mit allen Tests grün geprüfter Stand. Dorthin schiebt nur Skytech X. |
| `dev/dev` | Arbeitsbranch für KI-Agenten und laufende Entwicklung. Hier wird committet; der Stand kann rot sein. |

```text
dev/dev ──push──▶ Skytech X: alle Tests grün? ──ja──▶ dev/main ──Freigabe──▶ agent/main
                                                      (automatisch)        (Repo-Besitzer)
```

## Prüfung und Freigabe

GitHub Actions entscheidet nichts: Die Prüfung läuft auf dem Server von Skytech X und verbraucht kein
Kontingent.

1. Push auf `dev/dev`. Skytech X bemerkt neue Stände selbst, spätestens nach 15 Minuten; sofort
   geht es mit „Jetzt prüfen“ in Skytech X.
2. Skytech X führt `bash scripts/check.sh` aus — dieselbe Prüfung wie lokal (eiserne Regel 15,
   [test-strategie.md](test-strategie.md)).
3. Grün → der Stand kommt per Fast-Forward nach `dev/main`. Rot → `dev/main` bleibt stehen, der
   Repo-Besitzer bekommt eine Meldung, und der Fehler wird im Arbeitsbranch behoben.
4. **Der Repo-Besitzer gibt frei:** mit „Nach agent/main übernehmen“ in Skytech X oder mit einem Merge von
   `dev/main` auf GitHub. Ein Agent tut das nie. Es entsteht ein **Merge-Commit** — nicht Squash, nicht
   Rebase —, damit die Historie des zweiten Elternteils erhalten bleibt (ein Release-Job liest daraus,
   was neu ist).
5. Danach zieht Skytech X `dev/dev` und `dev/main` auf den Stand von `agent/main` nach, auch wenn ein
   Release-Job dort die Version erhöht hat. Lokale Klone holen den Stand mit `git pull --ff-only`.

### Eigener Inhalt auf agent/main

Hat `agent/main` Inhalte, die im Arbeitsbranch fehlen (Version, Changelog, Dependabot), prüft Skytech X das
zusammengeführte Ergebnis und übernimmt es bei Grün nach `dev/dev` und `dev/main`. Bei einem
Konflikt passiert nichts: `agent/main` im Arbeitsbranch mergen, den Konflikt dort lösen, pushen; nie rebasen.
Von `agent/main` gestempelte Werte (Version) bleiben dabei, wie `agent/main` sie hat.

**Vorbeugen:** Zeilen neben Werten, die ein Release-Job ändert (z. B. Kommentare direkt über
`version:`), im Arbeitsbranch möglichst nicht anfassen.

### Workflows auf GitHub

- `ci.yaml` bleibt: Er testet gegen eine echte TimescaleDB, prüft die Shell-Skripte und baut das Image. Beides gibt es
  in der Prüfumgebung von Skytech X nicht. Über `dev/main` entscheidet er nicht; vor einer Freigabe lohnt der Blick darauf.
- `bump-version.yaml` bleibt: Die Freigabe nach `agent/main` hebt die Patch-Stelle in `config.yaml` an, sonst bietet
  Home Assistant kein Update an. Skytech X zieht `dev/dev` und `dev/main` danach nach.

## Commit-Format

[Conventional Commits](https://www.conventionalcommits.org/), Betreffzeile deutsch, max. 72 Zeichen:

```text
<typ>(<bereich>): <was sich ändert, Imperativ>

<optionaler Rumpf: warum, nicht was>
```

Typen: `feat`, `fix`, `docs`, `refactor`, `test`, `chore`, `perf`, `build`, `ci`.

```text
feat(planer): Vorschlagswerte je Gerät berechnen
fix(api): Zeitzone bei Tageswechsel korrigiert
docs(architektur): Datenfluss aktualisiert
```

Der Rumpf ist nur nötig, wenn das „warum" nicht aus der Betreffzeile hervorgeht.

## Ablauf je Arbeitspaket

1. Aktuellen Stand holen: `git pull --rebase`
2. Ändern, `bash scripts/check.sh` grün bekommen
3. Wurde an `web/` gearbeitet: `cd web && npm run build` — das erzeugte Bundle in `app/static/`
   gehört **in denselben Commit** (D-007). `scripts/check.sh` bricht sonst mit einem Drift-Fehler ab.
4. [CHANGELOG.md](../CHANGELOG.md) ergänzen
5. Betroffene `docs/`-Dateien aktualisieren
6. `git add` gezielt — **nie** `git add -A` ohne vorherige Prüfung von `git status`
7. Committen und pushen auf `dev/dev`

Ein Commit bildet **eine** abgeschlossene Änderung ab. Sammelcommits über mehrere unabhängige
Themen sind nicht zulässig — sie machen ein späteres `git revert` unmöglich.

## Versionierung

[Semantic Versioning](https://semver.org/lang/de/): `MAJOR.MINOR.PATCH`

| Teil | Wann erhöhen |
|---|---|
| `PATCH` | Fehlerbehebung, keine Schnittstellenänderung |
| `MINOR` | Neue Funktion, abwärtskompatibel |
| `MAJOR` | Bricht bestehende Schnittstellen oder Datenformate |

Versionsstand wird gepflegt in: `config.yaml` (Feld `version`). Home Assistant erkennt ein Update
des Add-ons ausschließlich an diesem Feld.

**Die Patch-Stelle hebt der Workflow [`bump-version.yaml`](../.github/workflows/bump-version.yaml)
bei jeder Freigabe nach `agent/main` automatisch an** — sie wird nicht von Hand gepflegt. Von Hand angehoben
werden nur `MINOR` und `MAJOR`.

## Release

0. Enthält das Release eine neue Migration: sie gegen eine Sicherung der echten Datenbank testen
   ([test-strategie.md](test-strategie.md#migrationen-gegen-eine-sicherung-der-echten-datenbank-pflicht-vor-release))
1. Bei neuer Funktion oder brechender Änderung: `MINOR` bzw. `MAJOR` in `config.yaml` anheben
2. `CHANGELOG.md`: Abschnitt `Unreleased` in die neue Versionsnummer mit Datum (`TT.MM.JJJJ`)
   umbenennen
3. Commit `chore(release): Version X.Y.Z`
4. Freigabe nach `agent/main` durch den Repo-Besitzer — der Bump-Workflow erhöht die Patch-Stelle und pusht sie zurück
5. Tag setzen: `git tag -a vX.Y.Z -m "Version X.Y.Z"` und pushen: `git push --tags`

## Was nie passiert

- Kein `git push --force` auf gemeinsam genutzte Branches
- Kein Commit direkt auf `agent/main`
- Keine Secrets im Commit — vor dem Commit `git diff --staged` prüfen
- Keine generierten Artefakte (`node_modules/`, `.venv/`, Caches) im Repo. **Ausnahme mit
  Begründung:** das SPA-Bundle unter `app/static/` (D-007) — der Add-on-Build auf dem
  HA-Host hat kein Node.js.
