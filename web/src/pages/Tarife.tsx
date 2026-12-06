import { useCallback, useEffect, useState } from 'react'
import { api } from '../api'
import { Icon } from '../components/Icon'
import { PageHeader } from '../components/Layout'
import { TariffForm, fmtIsoDate } from '../components/TariffForm'
import { useToast } from '../components/Toast'
import type { TariffsResponse } from '../types'

/* Tarifliste und Einstellung der Herkunftssicht (Migration 0007, Vertrag
   EVMS–Data Insight 0.7): Festpreis und Einspeisevergütung je Gültig-ab-Datum.
   Ein neuer Eintrag gilt nur ab seinem Datum; ältere Zeiträume bleiben unverändert. */

const fmtPrice = (value: number) =>
  `${value.toLocaleString('de-DE', { minimumFractionDigits: 2, maximumFractionDigits: 5 })} €/kWh`

export function Tarife() {
  const [data, setData] = useState<TariffsResponse | null>(null)
  const [loadError, setLoadError] = useState('')
  const [busy, setBusy] = useState(false)
  const { toast } = useToast()

  const load = useCallback(async () => {
    try {
      setData(await api.tariffs())
      setLoadError('')
    } catch (error) {
      setLoadError((error as Error).message)
    }
  }, [])

  useEffect(() => { void load() }, [load])

  /* Zeile sperren, ausführen, Rückmeldung, neu laden – auch im Fehlerfall entsperren. */
  const run = async (action: () => Promise<unknown>, done: string) => {
    setBusy(true)
    try {
      await action()
      toast(done)
      await load()
    } catch (error) {
      toast((error as Error).message, 'err')
    } finally {
      setBusy(false)
    }
  }

  const remove = (id: number, iso: string) => {
    if (!window.confirm(`„Tarif ab ${fmtIsoDate(iso)}" wirklich löschen?`)) return
    void run(() => api.deleteTariff(id), `Tarif ab ${fmtIsoDate(iso)} gelöscht.`)
  }

  return (
    <>
      <PageHeader title="Tarife" subtitle="Festpreis und Einspeisevergütung für die Herkunft der Ladeenergie" />
      <div className="content">
        {loadError ? <div className="alert">{loadError}</div> : null}
        {!data && !loadError ? <div className="center"><div className="spinner" /></div> : null}

        {data ? (
          <>
            <div className="card section-card">
              <div className="card-head">
                <div>
                  <h2>Tarifliste</h2>
                  <div className="sub">Ein Eintrag gilt ab seinem Datum bis zum nächsten</div>
                </div>
              </div>
              {data.tarife.length === 0 ? (
                <div className="empty">
                  <Icon name="chart" size={40} />
                  <p>Noch kein Tarif. Ohne Tarif bleiben die Kosten der Herkunftssicht leer – unten den ersten anlegen.</p>
                </div>
              ) : (
                <div className="table-wrap">
                  <table className="data static-rows">
                    <thead>
                      <tr><th>Gültig ab</th><th>Arbeitspreis</th><th>Einspeisevergütung</th><th>Notiz</th><th /></tr>
                    </thead>
                    <tbody>
                      {data.tarife.map((tariff) => (
                        <tr key={tariff.id}>
                          <td><span className="cell-title">{fmtIsoDate(tariff.gueltig_ab)}</span></td>
                          <td>{fmtPrice(tariff.arbeitspreis_eur_kwh)}</td>
                          <td>{fmtPrice(tariff.einspeiseverguetung_eur_kwh)}</td>
                          <td>{tariff.notiz ?? '–'}</td>
                          <td>
                            <div className="row-actions">
                              <button type="button" className="icon-btn danger-icon" disabled={busy}
                                      aria-label={`Tarif ab ${fmtIsoDate(tariff.gueltig_ab)} löschen`}
                                      onClick={() => remove(tariff.id, tariff.gueltig_ab)}>
                                <Icon name="trash" size={16} />
                              </button>
                            </div>
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
              <TariffForm onSaved={load} />
            </div>

            <div className="card section-card">
              <div className="card-head">
                <div>
                  <h2>Hausverbrauch</h2>
                  <div className="sub">Wie die Herkunftssicht den Zähler hausverbrauch_energie liest</div>
                </div>
              </div>
              <div className="card-body">
                <label className="switch">
                  <input type="checkbox" checked={data.wallboxen_im_hausverbrauch} disabled={busy}
                         onChange={(event) => {
                           const included = event.target.checked
                           void run(() => api.updateOriginSetting(included),
                             included ? 'Hausverbrauch enthält die Wallboxen.' : 'Hausverbrauch ohne Wallboxen.')
                         }} />
                  <span className="track" />
                  <span className="switch-label">
                    Zähler enthält die Wallboxen
                    <small>Dann zieht die Sicht die gemessene Wallbox-Energie vom Hausverbrauch ab. Nach der Installation der Wallbox prüfen.</small>
                  </span>
                </label>
              </div>
            </div>
          </>
        ) : null}
      </div>
    </>
  )
}
