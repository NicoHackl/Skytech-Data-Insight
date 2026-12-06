import { useState } from 'react'
import { api, ApiError } from '../api'
import { Icon } from './Icon'
import { useToast } from './Toast'

/* Neuer Eintrag der Tarifliste (Migration 0007). Komma oder Punkt als Dezimaltrenner. */

export const fmtIsoDate = (iso: string) => iso.split('-').reverse().join('.')

function toPrice(text: string): number | undefined {
  const value = Number(text.trim().replace(',', '.'))
  return text.trim() && Number.isFinite(value) ? value : undefined
}

export function TariffForm({ onSaved }: { onSaved: () => Promise<void> }) {
  const [from, setFrom] = useState('')
  const [work, setWork] = useState('')
  const [feedIn, setFeedIn] = useState('')
  const [note, setNote] = useState('')
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [busy, setBusy] = useState(false)
  const { toast } = useToast()

  const add = async () => {
    const local: Record<string, string> = {}
    const workValue = toPrice(work)
    const feedInValue = toPrice(feedIn)
    if (!from) local.gueltig_ab = 'Datum erforderlich.'
    if (workValue === undefined) local.arbeitspreis_eur_kwh = 'Zahl in €/kWh erwartet, z. B. 0,31.'
    if (feedInValue === undefined) local.einspeiseverguetung_eur_kwh = 'Zahl in €/kWh erwartet, z. B. 0,08.'
    setErrors(local)
    if (Object.keys(local).length > 0 || workValue === undefined || feedInValue === undefined) return
    setBusy(true)
    try {
      await api.createTariff({ gueltig_ab: from, arbeitspreis_eur_kwh: workValue,
        einspeiseverguetung_eur_kwh: feedInValue, notiz: note || null })
      toast(`Tarif ab ${fmtIsoDate(from)} gespeichert.`)
      setFrom(''); setWork(''); setFeedIn(''); setNote('')
      await onSaved()
    } catch (error) {
      setErrors((error as ApiError).fieldErrors ?? {})
      toast((error as Error).message, 'err')
    } finally {
      setBusy(false)
    }
  }

  const fieldClass = (key: string) => `field${errors[key] ? ' invalid' : ''}`
  const hint = (key: string, text: string) =>
    errors[key] ? <small className="field-error">{errors[key]}</small> : <small>{text}</small>

  return (
    <div className="card-body">
      <div className="form-grid">
        <label className={fieldClass('gueltig_ab')}>
          <span>Gültig ab</span>
          <input type="date" value={from} onChange={(event) => setFrom(event.target.value)} />
          {hint('gueltig_ab', 'Ab diesem Tag (Berliner Zeit)')}
        </label>
        <label className={fieldClass('arbeitspreis_eur_kwh')}>
          <span>Arbeitspreis (€/kWh)</span>
          <input inputMode="decimal" value={work} placeholder="0,31" onChange={(event) => setWork(event.target.value)} />
          {hint('arbeitspreis_eur_kwh', 'Festpreis für den Netzanteil')}
        </label>
        <label className={fieldClass('einspeiseverguetung_eur_kwh')}>
          <span>Einspeisevergütung (€/kWh)</span>
          <input inputMode="decimal" value={feedIn} placeholder="0,08" onChange={(event) => setFeedIn(event.target.value)} />
          {hint('einspeiseverguetung_eur_kwh', 'Entgangene Vergütung für PV- und Speicheranteil')}
        </label>
        <label className="field">
          <span>Notiz</span>
          <input value={note} onChange={(event) => setNote(event.target.value)} placeholder="optional" />
          <small>Etwa Anbieter oder Tarifname</small>
        </label>
      </div>
      <div className="inline-actions card-actions">
        <button type="button" className="btn btn-primary" disabled={busy} onClick={() => void add()}>
          <Icon name="plus" size={16} />{busy ? 'Speichern…' : 'Tarif hinzufügen'}
        </button>
      </div>
    </div>
  )
}
