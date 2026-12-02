"use client"
// « Où rouler ? » étape 3 — propositions de roulage : proposer, autre horaire, accepter (revérifié par le serveur),
// refuser, retirer, annuler, Mes roulages, numéro réciproque, carnet. L'écran n'affiche que ce que le serveur renvoie
// (aucun identifiant de compte) ; heures à l'heure du lieu ; rien n'est confirmé sans l'accord des deux.
import { useEffect, useMemo, useState } from "react"
import { ArrowLeft, Check, ExternalLink, Flag, MapPin, Navigation, Phone, Search as SearchIcon, ShieldCheck, UserX, X } from "lucide-react"
import { Tick } from "@/components/uzu/directory"
import { searchClubs, type DirClubHit, type DirDisc } from "@/lib/uzu/directory"
import {
  CAT_LBL, CHECK_LBL, EXPIRE_LBL, INTENT_LBL, INT_LBL, PLACE_WARNING, RDISC_LBL, REASONS, ROLL_MINUTES, STATE_LBL, dayLabel, fmtMinutes, fmtTime, mapHref,
  parisNote, rangeLine, roulerAccept, roulerBlock, roulerCancel, roulerDecline, roulerReport, roulerRoll, roulerRolls,
  roulerShareContact, roulerUnshareContact, roulerWithdraw, routeHref, searchExtPlaces, startOptions, syncClock, telHref, fmtPhone, tzName, untilLine,
  type ExtPlace, type Intensity, type Intention, type PlacePick, type Roll, type RollCheck, type RollDisc, type RollPlace, type Rolls, type Terms,
} from "@/lib/uzu/rouler"

function Back({ onClick, children = "Retour" }: { onClick: () => void; children?: React.ReactNode }) {
  return <button type="button" className="uzu-rl-back" onClick={onClick}><ArrowLeft size={16} aria-hidden="true" />{children}</button>
}
function Pick<T extends string>({ label, all, value, onChange, lbl, off }: { label: string; all: T[]; value: T | null; onChange: (v: T) => void; lbl: (v: T) => string; off?: (v: T) => boolean }) {
  return <div className="uzu-field"><span className="uzu-label">{label}</span><div className="uzu-chips uzu-chips--small" role="radiogroup" aria-label={label}>
    {all.map(k => <button key={k} type="button" role="radio" aria-checked={value === k} className={value === k ? "on" : ""} disabled={off?.(k)} onClick={() => onChange(k)}>{lbl(k)}</button>)}
  </div></div>
}
// Rouge réservé aux annulations ; « Terminé » neutre, jamais présenté comme un échec
const stateCls = (s: Roll["state"]) => s === "confirmed" ? " uzu-rl-badge-ok" : s === "pending" ? " uzu-dir-badge--ref" : s === "done" ? " uzu-rl-badge-done"
  : s === "cancelled" || s === "withdrawn" ? " uzu-dir-badge--warn" : " uzu-rl-badge-off"

// ---------------------------------------------------------------- Proposer / Autre horaire
export type ProposeCtx = {
  mode: "propose" | "counter" | "amend"; name: string; win: { start: string; end: string; tz: string }; discs: DirDisc[]; ints: Intensity[]
  minMinutes: number; insee: string | null; initial?: Partial<Terms>; countersLeft?: number
}
export function ProposeForm({ c, onBack, onSubmit }: { c: ProposeCtx; onBack: () => void; onSubmit: (t: Terms) => Promise<string | null> }) {
  const tz = c.win.tz
  const starts = useMemo(() => startOptions(c.win.start, c.win.end, tz, Math.max(30, c.minMinutes)), [c.win.start, c.win.end, tz, c.minMinutes])
  const [start, setStart] = useState(() => c.initial?.start && starts.includes(new Date(c.initial.start).toISOString()) ? new Date(c.initial.start).toISOString() : starts[0] || "")
  const fits = (m: number, s = start) => m >= c.minMinutes && !!s && Date.parse(s) + m * 60000 <= Date.parse(c.win.end)
  const [minutes, setMinutes] = useState(() => { const w = c.initial?.minutes || Math.max(c.minMinutes, 60); return fits(w) ? w : ROLL_MINUTES.filter(m => fits(m)).pop() || c.minMinutes })
  const discOpts: RollDisc[] = [...c.discs.filter(d => d === "jjb_gi" || d === "grappling_nogi") as RollDisc[], ...(c.discs.includes("jjb_gi") && c.discs.includes("grappling_nogi") ? ["both" as RollDisc] : [])]
  const [disc, setDisc] = useState<RollDisc | null>(c.initial?.discipline && discOpts.includes(c.initial.discipline) ? c.initial.discipline : discOpts[0] || null)
  const [intensity, setIntensity] = useState<Intensity | null>(c.initial?.intensity && c.ints.includes(c.initial.intensity) ? c.initial.intensity : c.ints[0] || null)
  const [intention, setIntention] = useState<Intention | null>(c.initial?.intention || null)
  const lastCounter = c.mode === "counter" && c.countersLeft === 1
  const [place, setPlace] = useState<PlacePick | null>(c.initial?.place && !(lastCounter && c.initial.place.mode === "tbd") ? c.initial.place : null)
  const [ack, setAck] = useState(false), [err, setErr] = useState(""), [busy, setBusy] = useState(false)
  // L'accord porte sur un lieu précis : il est redemandé dès que le lieu change ; toute correction efface l'erreur affichée
  const pickPlace = (p: PlacePick) => { setPlace(p); setAck(false); setErr("") }
  const chooseStart = (s: string) => { setStart(s); setErr(""); if (!fits(minutes, s)) setMinutes(ROLL_MINUTES.filter(m => fits(m, s)).pop() || c.minMinutes) }
  const send = async () => {
    setErr("")
    if (!start) return setErr("Plus assez de temps commun pour proposer un roulage")
    if (!fits(minutes)) return setErr("Durée en dehors du temps commun")
    if (!disc) return setErr("Choisis Gi, No-Gi ou les deux")
    if (!intensity) return setErr("Choisis une intensité")
    if (!intention) return setErr("Choisis une intention")
    if (!place) return setErr("Choisis un lieu")
    if (!ack) return setErr("Confirme que l'établissement permet de rouler")
    if (busy) return
    setBusy(true); const e = await onSubmit({ start, minutes, discipline: disc, intensity, intention, place }); setBusy(false)
    if (e) setErr(e)
  }
  const end = start ? new Date(Date.parse(start) + minutes * 60000).toISOString() : ""
  const title = c.mode === "propose" ? `Proposer un roulage à ${c.name}` : c.mode === "counter" ? `Autre horaire pour ${c.name}` : `Modifier ma proposition à ${c.name}`
  const cta = c.mode === "propose" ? "Envoyer la proposition" : c.mode === "counter" ? "Envoyer cet horaire" : "Envoyer la modification"
  const left = c.mode === "counter" ? c.countersLeft : c.mode === "amend" ? c.countersLeft : undefined
  return <><Back onClick={onBack} />
    <form noValidate className="panel uzu-panel-col uzu-grid-gap uzu-rl-form" aria-label={title} onSubmit={e => { e.preventDefault(); send() }}>
      <h2 className="uzu-h2">{title}</h2>
      <p className="uzu-text uzu-small uzu-muted">Ensemble : {rangeLine(c.win.start, c.win.end, tz)}{tzName(tz) ? ` · heure de ${tzName(tz)}` : ""}{left != null ? ` · encore ${left} ${c.mode === "amend" ? "modification" : "autre horaire"}${left > 1 ? "s" : ""}` : ""}</p>
      {!starts.length ? <div className="uzu-banner" role="status">Il ne reste plus assez de temps en commun pour proposer un roulage.</div> : <>
        <label className="uzu-field"><span className="uzu-label">Début</span>
          <select className="uzu-input" value={start} onChange={e => chooseStart(e.target.value)} aria-label="Heure de début">
            {starts.map(s => <option key={s} value={s}>{dayLabel(s, tz)} · {fmtTime(s, tz)}</option>)}</select></label>
        <Pick label="Durée" all={ROLL_MINUTES.map(String)} value={String(minutes)} onChange={v => { setMinutes(Number(v)); setErr("") }} lbl={v => fmtMinutes(Number(v))} off={v => !fits(Number(v))} />
      </>}
      <Pick label="Discipline" all={discOpts} value={disc} onChange={v => { setDisc(v); setErr("") }} lbl={d => RDISC_LBL[d]} />
      <Pick label="Intensité" all={c.ints} value={intensity} onChange={v => { setIntensity(v); setErr("") }} lbl={i => INT_LBL[i]} />
      <Pick label="Intention" all={Object.keys(INTENT_LBL) as Intention[]} value={intention} onChange={v => { setIntention(v); setErr("") }} lbl={i => INTENT_LBL[i]} />
      <PlacePicker insee={c.insee} value={place} onChange={pickPlace} noTbd={lastCounter} />
      {place && <Tick on={ack} onClick={() => { setAck(!ack); setErr("") }}>{PLACE_WARNING}</Tick>}
      {err && <div className="uzu-banner uzu-banner--error" role="alert">{err}</div>}
      <div className="uzu-submit-bar">
        {start && <p className="uzu-rl-barsum" aria-label="Récapitulatif"><b>{dayLabel(start, tz)} · {fmtTime(start, tz)} → {fmtTime(end, tz)}</b>
          <span>{fmtMinutes(minutes)}{disc ? ` · ${RDISC_LBL[disc]}` : ""}{place ? ` · ${place.mode === "tbd" ? "lieu à convenir" : place.name}` : ""}</span></p>}
        <button type="submit" className="button button--dark uzu-submit-main" disabled={busy || !starts.length} aria-busy={busy}>{busy ? "Envoi…" : cta}</button>
      </div>
      <p className="uzu-text uzu-small uzu-muted">{c.name} devra accepter : rien n&apos;est confirmé avant.{start && parisNote(start, end, tz) ? ` ${parisNote(start, end, tz)}.` : ""}</p>
    </form></>
}

// Lieu : annuaire UZU, autre établissement sportif (recherche signée par le site), ou « à convenir »
function PlacePicker({ insee, value, onChange, noTbd }: { insee: string | null; value: PlacePick | null; onChange: (p: PlacePick) => void; noTbd?: boolean }) {
  const [tab, setTab] = useState<"uzu" | "ext" | "tbd">(value?.mode === "ext" ? "ext" : value?.mode === "tbd" ? "tbd" : "uzu")
  const [clubs, setClubs] = useState<DirClubHit[] | null>(null), [q, setQ] = useState(""), [ext, setExt] = useState<ExtPlace[] | null>(null)
  const [attr, setAttr] = useState(""), [msg, setMsg] = useState(""), [busy, setBusy] = useState(false)
  useEffect(() => { if (tab !== "uzu" || clubs || !insee) return; let live = true; searchClubs(insee, 25, null, null, null).then(r => { if (live) setClubs(r.ok ? r.data.clubs : []) }); return () => { live = false } }, [tab, insee, clubs])
  const find = async () => {
    if (!insee) return setMsg("Commune inconnue")
    setBusy(true); setMsg(""); const r = await searchExtPlaces(insee, q); setBusy(false)
    if (!r.ok) { setExt([]); return setMsg(r.msg) }
    setExt(r.data.places); setAttr(r.data.attribution)
    if (!r.data.sources.data_es && !r.data.sources.osm) setMsg("Recherche d'établissements momentanément indisponible : choisis un club de l'annuaire ou « À convenir ».")
  }
  return <div className="uzu-field"><span className="uzu-label">Lieu</span>
    <div className="uzu-chips uzu-chips--small" role="tablist" aria-label="Type de lieu">
      <button type="button" role="tab" aria-selected={tab === "uzu"} className={tab === "uzu" ? "on" : ""} onClick={() => setTab("uzu")}>Annuaire UZU</button>
      <button type="button" role="tab" aria-selected={tab === "ext"} className={tab === "ext" ? "on" : ""} onClick={() => setTab("ext")}>Autre établissement</button>
      <button type="button" role="tab" aria-selected={tab === "tbd"} className={tab === "tbd" ? "on" : ""} disabled={noTbd} onClick={() => { setTab("tbd"); onChange({ mode: "tbd" }) }}>À convenir</button>
    </div>
    {tab === "uzu" && (!clubs ? <p className="uzu-text uzu-small uzu-muted">Chargement des clubs…</p>
      : !clubs.length ? <p className="uzu-text uzu-small uzu-muted">Aucun club de l&apos;annuaire à moins de 25 km : cherche un autre établissement.</p>
      : <ul className="uzu-rl-places">{clubs.slice(0, 12).map(cl => { const on = value?.mode === "uzu" && value.slug === cl.slug
        return <li key={cl.slug}><button type="button" className={on ? "on" : ""} aria-pressed={on} onClick={() => onChange({ mode: "uzu", slug: cl.slug, name: cl.name, commune: cl.commune, band: cl.band })}>
          <b>{cl.name}</b><span>{cl.commune} ({cl.dep}) · {cl.band}</span><em className="uzu-rl-src">Annuaire UZU</em></button></li> })}</ul>)}
    {tab === "ext" && <>
      <div className="uzu-rl-findrow"><input className="uzu-input" value={q} maxLength={60} placeholder="Nom ou type : dojo, gymnase, Fitness Park…" aria-label="Rechercher un établissement"
        onChange={e => setQ(e.target.value)} onKeyDown={e => { if (e.key === "Enter") { e.preventDefault(); find() } }} />
        <button type="button" className="button button--outline uzu-small-btn" disabled={busy} onClick={find}><SearchIcon size={15} aria-hidden="true" />Chercher</button></div>
      <p className="uzu-text uzu-small uzu-muted">Établissements sportifs uniquement : clubs, dojos, salles de combat et de MMA, gymnases, salles de fitness (ON AIR, Fitness Park, Basic-Fit…). Jamais de domicile ni d&apos;adresse libre. Être listé ne veut pas dire que le grappling y est autorisé.</p>
      {msg && <p className="uzu-text uzu-small uzu-rl-warn" role="status">{msg}</p>}
      {ext && ext.length > 0 && <ul className="uzu-rl-places">{ext.map(p => { const on = value?.mode === "ext" && value.source === p.source && value.ref === p.ref
        return <li key={p.source + p.ref}><button type="button" className={on ? "on" : ""} aria-pressed={on} onClick={() => onChange({ mode: "ext", ...p })}>
          <b>{p.name}</b><span>{CAT_LBL[p.category]} · {[p.address, p.city].filter(Boolean).join(", ")} · {p.km.toString().replace(".", ",")} km</span>
          <em className="uzu-rl-src uzu-rl-src--ext">Hors annuaire UZU</em></button></li> })}</ul>}
      {ext && !ext.length && !msg && <p className="uzu-text uzu-small uzu-muted">Aucun établissement trouvé à moins de 15 km : essaie un autre mot.</p>}
      {attr && <p className="uzu-text uzu-small uzu-muted">{attr}</p>}
    </>}
    {tab === "tbd" && <p className="uzu-text uzu-small uzu-muted">Le lieu reste à convenir le temps de vous accorder : un lieu précis sera obligatoire pour confirmer.</p>}
    {noTbd && <p className="uzu-text uzu-small uzu-muted">Dernier autre horaire possible : choisis un lieu précis.</p>}
  </div>
}

// ---------------------------------------------------------------- Mes roulages
export function RollsList({ onBack, onOpen }: { onBack: () => void; onOpen: (id: string) => void }) {
  const [d, setD] = useState<Rolls | null>(null), [err, setErr] = useState("")
  useEffect(() => { let live = true; roulerRolls().then(r => { if (!live) return; if (r.ok) { syncClock(r.data.now); setD(r.data) } else setErr(r.msg) }); return () => { live = false } }, [])
  const groups: [string, Roll[]][] = d ? [
    ["À toi de répondre", d.items.filter(x => x.state === "pending" && x.role === "target")],
    ["En attente de réponse", d.items.filter(x => x.state === "pending" && x.role === "author")],
    ["À venir", d.items.filter(x => x.state === "confirmed").sort((a, b) => a.starts_at.localeCompare(b.starts_at))],
    ["Passés et clos", d.items.filter(x => !["pending", "confirmed"].includes(x.state))],
  ] : []
  return <><Back onClick={onBack}>Retour à la recherche</Back>
    <section className="uzu-panel-col uzu-grid-gap uzu-rl-list" aria-label="Mes roulages">
      <h2 className="uzu-h2">Mes roulages</h2>
      {err ? <div className="uzu-banner uzu-banner--error" role="alert">{err}</div>
        : !d ? <div className="uzu-banner" aria-busy="true">Chargement…</div>
        : !d.items.length ? <p className="uzu-text uzu-muted">Aucune proposition pour l&apos;instant. Trouve un partenaire et propose-lui un roulage.</p>
        : groups.filter(([, l]) => l.length).map(([t, l]) => <div key={t} className="uzu-rl-group"><h3 className="uzu-rl-gtitle">{t} <span>{l.length}</span></h3>
          <ul className="uzu-dir-list">{l.map(x => <li key={x.id}><RollCard r={x} onOpen={() => onOpen(x.id)} /></li>)}</ul></div>)}
      <p className="uzu-text uzu-small uzu-muted">Sans réponse, une proposition expire à l&apos;heure de début. Rien n&apos;est confirmé sans l&apos;accord des deux.</p>
    </section></>
}
function RollCard({ r, onOpen }: { r: Roll; onOpen: () => void }) {
  return <button type="button" className={"uzu-dir-card uzu-rl-rollcard" + (r.state === "pending" && r.role === "target" ? " is-todo" : "")} onClick={onOpen} aria-label={`Roulage avec ${r.other.name}, ${STATE_LBL[r.state]}`}>
    <span className="uzu-dir-card-top"><b>{r.other.name}</b><span className={"uzu-dir-badge" + stateCls(r.state)}>{STATE_LBL[r.state]}</span></span>
    <span className="uzu-rl-slotline">{rangeLine(r.starts_at, r.ends_at, r.tz)} · {fmtMinutes(r.minutes)}</span>
    <span className="uzu-dir-meta">{RDISC_LBL[r.discipline]} · {INTENT_LBL[r.intention]} · {r.place.mode === "tbd" ? "lieu à convenir" : r.place.name}</span>
    {r.state === "pending" && <span className={"uzu-small " + (r.role === "target" ? "uzu-rl-todo" : "uzu-muted")}>{r.role === "target" ? `À toi de répondre · encore ${untilLine(r.starts_at)}` : `En attente de ${r.other.name} · encore ${untilLine(r.starts_at)}`}</span>}
    {r.state === "done" && r.can.log && <span className="uzu-small uzu-rl-ok">+ Ajouter à mon carnet</span>}
  </button>
}

// ---------------------------------------------------------------- Une proposition ou un roulage
export function RollSheet({ id, onBack, onToast, onCounter, onAmend, onLog }: { id: string; onBack: () => void; onToast: (m: string) => void; onCounter: (r: Roll) => void; onAmend: (r: Roll) => void; onLog: (r: Roll) => void }) {
  const [r, setR] = useState<Roll | null>(null), [err, setErr] = useState(""), [tick, setTick] = useState(0)
  const [ack, setAck] = useState(false), [confirm, setConfirm] = useState<"" | "decline" | "withdraw" | "cancel" | "block" | "report">(""), [busy, setBusy] = useState(false)
  const [fail, setFail] = useState<{ checks: RollCheck[]; reason: string } | null>(null)
  const [phone, setPhone] = useState(""), [phoneOk, setPhoneOk] = useState(false), [reason, setReason] = useState(""), [details, setDetails] = useState(""), [aerr, setAerr] = useState("")
  useEffect(() => { let live = true; roulerRoll(id).then(x => { if (!live) return; if (x.ok) { setR(x.data); setErr("") } else setErr(x.msg) }); return () => { live = false } }, [id, tick])
  if (err) return <><Back onClick={onBack}>Mes roulages</Back><div className="uzu-banner uzu-banner--error" role="alert">{err}</div></>
  if (!r) return <div className="uzu-banner" aria-busy="true">Chargement…</div>
  const tz = r.tz, refresh = () => setTick(t => t + 1)
  const run = async (fn: () => Promise<{ ok: true; data: { ok: boolean; roll: Roll; reason?: string; checks?: RollCheck[] } } | { ok: false; msg: string }>, msg: string) => {
    setBusy(true); setAerr(""); const x = await fn(); setBusy(false); setConfirm("")
    if (!x.ok) { setAerr(x.msg); return refresh() }
    if (!x.data.ok) { setFail({ checks: x.data.checks || [], reason: x.data.reason || "" }); setR(x.data.roll); return }
    setR(x.data.roll); onToast(msg)
  }
  const accept = () => { if (busy) return; if (!ack) return setAerr("Confirme que l'établissement permet de rouler"); run(() => roulerAccept(r.id, r.version), "Roulage confirmé") }
  const share = () => { if (busy) return; if (!phoneOk) return setAerr(`Coche ton accord pour partager ton numéro avec ${r.other.name}`); run(() => roulerShareContact(r.id, phone), "Numéro partagé") }
  const block = async () => { setBusy(true); const x = await roulerBlock(r.id); setBusy(false); if (!x.ok) return setAerr(x.msg); onToast(`Tu ne verras plus ${r.other.name}`); onBack() }
  const report = async () => { if (!reason) return setAerr("Choisis un motif"); setBusy(true); const x = await roulerReport(r.id, reason, details); setBusy(false); if (!x.ok) return setAerr(x.msg); onToast("Signalement transmis au référent UZU"); setConfirm("") }
  const pn = parisNote(r.starts_at, r.ends_at, tz)
  return <article className="uzu-dir-sheet uzu-rl-sheet" aria-labelledby="rl-roll-title">
    <Back onClick={onBack}>Mes roulages</Back>
    {fail && <section className="panel uzu-panel-col uzu-grid-gap uzu-rl-fail" role="alert" aria-label="Revérification">
      <h3 className="uzu-h3">Rien n&apos;a été confirmé</h3>
      <p className="uzu-text">{EXPIRE_LBL[fail.reason] || "Une vérification a échoué au moment d'accepter."} La proposition a expiré ; {r.other.name} est prévenu.</p>
      <ul className="uzu-rl-checks">{fail.checks.map(c => <li key={c.k} className={c.ok ? "ok" : "ko"}>{c.ok ? <Check size={14} aria-hidden="true" /> : <X size={14} aria-hidden="true" />}{CHECK_LBL[c.k]}</li>)}</ul>
      <button type="button" className="button button--outline uzu-small-btn" onClick={onBack}>Chercher un autre partenaire</button>
    </section>}
    <section className="panel uzu-panel-col uzu-grid-gap">
      <span className="uzu-dir-card-top"><h2 id="rl-roll-title" className="uzu-h2 uzu-rl-title">Roulage avec {r.other.name}</h2><span className={"uzu-dir-badge" + stateCls(r.state)}>{STATE_LBL[r.state]}</span></span>
      {(r.other.belt || r.other.club || r.other.years != null) && <p className="uzu-text uzu-small uzu-muted">{[r.other.belt ? `Ceinture ${r.other.belt}` : "", r.other.club || "", r.other.years != null ? `${r.other.years} an${r.other.years > 1 ? "s" : ""} de pratique` : ""].filter(Boolean).join(" · ")}</p>}
      <div className="uzu-rl-recap"><b>{rangeLine(r.starts_at, r.ends_at, tz)}</b>
        <span>{fmtMinutes(r.minutes)} · {RDISC_LBL[r.discipline]} · {INT_LBL[r.intensity]} · {INTENT_LBL[r.intention]}</span>
        {(tzName(tz) || pn) && <span>{tzName(tz) ? `Heure de ${tzName(tz)}` : ""}{pn ? `${tzName(tz) ? " · " : ""}${pn}` : ""}</span>}</div>
      <StateLine r={r} />
      <PlaceBlock p={r.place} />
      {aerr && <div className="uzu-banner uzu-banner--error" role="alert">{aerr}</div>}
      {r.state === "pending" && r.role === "target" && r.place.mode === "tbd" && <p className="uzu-text uzu-small uzu-rl-warn">Lieu à convenir : choisis un établissement (autre horaire) pour pouvoir confirmer.</p>}
      {r.can.accept && <><Tick on={ack} onClick={() => { setAck(!ack); setAerr("") }}>{PLACE_WARNING}</Tick>
        <div className="uzu-submit-bar"><button type="button" className="button button--dark uzu-submit-main" disabled={busy} aria-busy={busy} onClick={accept}><Check size={16} aria-hidden="true" />{busy ? "Vérification…" : "Accepter le roulage"}</button></div>
        <p className="uzu-text uzu-small uzu-muted">Au moment d&apos;accepter, UZU vérifie que vous êtes toujours disponibles tous les deux.</p></>}
      <div className="uzu-actions uzu-actions--start">
        {r.can.counter && <button type="button" className={"button uzu-small-btn " + (r.place.mode === "tbd" ? "button--dark" : "button--outline")} onClick={() => onCounter(r)}>{r.place.mode === "tbd" ? "Choisir le lieu et l'horaire" : "Proposer un autre horaire"}</button>}
        {r.can.amend && <button type="button" className="button button--outline uzu-small-btn" onClick={() => onAmend(r)}>Modifier ma proposition</button>}
        {r.can.decline && <button type="button" className="button button--outline uzu-small-btn" onClick={() => setConfirm("decline")}>Refuser</button>}
        {r.can.withdraw && <button type="button" className="button button--outline uzu-small-btn uzu-rl-danger-btn" onClick={() => setConfirm("withdraw")}>Retirer</button>}
        {r.can.cancel && <button type="button" className="button button--outline uzu-small-btn uzu-rl-danger-btn" onClick={() => setConfirm("cancel")}>Annuler le roulage</button>}
        {r.can.log && <button type="button" className="button button--dark uzu-small-btn" onClick={() => onLog(r)}>Ajouter à mon carnet</button>}
      </div>
      {(confirm === "decline" || confirm === "withdraw" || confirm === "cancel") && <div className="uzu-rl-box" role="group" aria-label="Confirmation">
        <p className="uzu-text">{confirm === "decline" ? `Refuser la proposition de ${r.other.name} ? Aucun motif n'est demandé.` : confirm === "withdraw" ? "Retirer ta proposition ? Elle ne pourra plus être acceptée."
          : `Annuler le roulage ? ${r.other.name} sera prévenu et le temps redeviendra disponible pour vous deux.`}</p>
        <div className="uzu-actions uzu-actions--start">
          <button type="button" className={"button button--dark uzu-small-btn" + (confirm === "decline" ? "" : " uzu-danger-solid")} disabled={busy} onClick={() => confirm === "decline" ? run(() => roulerDecline(r.id, r.version), "Proposition refusée")
            : confirm === "withdraw" ? run(() => roulerWithdraw(r.id, r.version), "Proposition retirée") : run(() => roulerCancel(r.id), "Roulage annulé")}>Confirmer</button>
          <button type="button" className="button button--outline uzu-small-btn" onClick={() => setConfirm("")}>Non</button></div></div>}
    </section>
    {r.can.share && <section className="panel uzu-panel-col uzu-grid-gap" aria-label="Numéro de téléphone">
      <h3 className="uzu-h3"><Phone size={16} aria-hidden="true" /> Échanger vos numéros (facultatif)</h3>
      {r.phone.mine ? <div className="uzu-rl-phonerow"><span className="uzu-text">Ton numéro partagé : <b>{fmtPhone(r.phone.mine)}</b></span>
          <button type="button" className="button button--outline uzu-small-btn uzu-rl-danger-btn" disabled={busy} onClick={() => run(() => roulerUnshareContact(r.id), "Numéro retiré")}>Retirer</button></div>
        : <><div className="uzu-rl-findrow"><input className="uzu-input" type="tel" inputMode="tel" autoComplete="tel" maxLength={20} placeholder="06 12 34 56 78" aria-label="Mon numéro" value={phone} onChange={e => setPhone(e.target.value)} />
          <button type="button" className="button button--outline uzu-small-btn" disabled={busy || !phone.trim()} onClick={share}>Partager</button></div>
          <Tick on={phoneOk} onClick={() => setPhoneOk(!phoneOk)}>Je partage mon numéro avec {r.other.name} pour ce roulage.</Tick></>}
      {r.phone.other ? <a className="button button--dark uzu-small-btn" href={telHref(r.phone.other)}><Phone size={15} aria-hidden="true" />Appeler {r.other.name} · {fmtPhone(r.phone.other)}</a>
        : <p className="uzu-text uzu-small uzu-muted">{r.phone.mine ? `${r.other.name} n'a pas encore partagé son numéro.` : `Le numéro de ${r.other.name} n'est visible que si vous partagez tous les deux le vôtre.`}</p>}
      <p className="uzu-text uzu-small uzu-muted">Effacé 7 jours après le roulage, à l&apos;annulation ou au blocage. Retirer ton numéro n&apos;efface pas ce que l&apos;autre personne a déjà vu.</p>
    </section>}
    {r.state === "confirmed" && <p className="uzu-text uzu-small uzu-muted uzu-rl-safety"><ShieldCheck size={14} aria-hidden="true" /><span>Pour rouler en sécurité : préviens un proche, reste dans l&apos;établissement prévu, signale tout comportement inapproprié.</span></p>}
    {confirm !== "block" && confirm !== "report" && <div className="uzu-actions uzu-actions--start">
      <button type="button" className="button button--outline uzu-small-btn" onClick={() => { setConfirm("block"); setAerr("") }}><UserX size={15} aria-hidden="true" />Ne plus voir {r.other.name}</button>
      <button type="button" className="button button--outline uzu-small-btn" onClick={() => { setConfirm("report"); setAerr("") }}><Flag size={15} aria-hidden="true" />Signaler</button></div>}
    {confirm === "block" && <section className="panel uzu-panel-col uzu-grid-gap" aria-label="Ne plus voir">
      <h3 className="uzu-h3">Ne plus voir {r.other.name}</h3>
      <p className="uzu-text">Vous ne vous verrez plus. Les propositions et roulages à venir entre vous sont annulés ; {r.other.name} voit seulement « annulé », sans motif.</p>
      <div className="uzu-actions uzu-actions--start"><button type="button" className="button button--dark uzu-small-btn" disabled={busy} onClick={block}>Confirmer</button>
        <button type="button" className="button button--outline uzu-small-btn" onClick={() => setConfirm("")}>Annuler</button></div></section>}
    {confirm === "report" && <form noValidate className="panel uzu-panel-col uzu-grid-gap" aria-label="Signaler" onSubmit={e => { e.preventDefault(); report() }}>
      <h3 className="uzu-h3"><ShieldCheck size={16} aria-hidden="true" /> Signaler</h3>
      <p className="uzu-text uzu-small uzu-muted">Transmis au référent UZU, jamais à la personne signalée.</p>
      <div className="uzu-chips uzu-chips--small" role="radiogroup" aria-label="Motif">{REASONS.map(([k, lb]) => <button key={k} type="button" role="radio" aria-checked={reason === k} className={reason === k ? "on" : ""} onClick={() => setReason(k)}>{lb}</button>)}</div>
      <label className="uzu-label" htmlFor="rl-roll-details">Précision (facultatif)</label>
      <textarea id="rl-roll-details" className="uzu-input" rows={3} maxLength={500} value={details} onChange={e => setDetails(e.target.value)} />
      <div className="uzu-actions uzu-actions--start"><button type="submit" className="button button--dark uzu-small-btn" disabled={busy}>Envoyer le signalement</button>
        <button type="button" className="button button--outline uzu-small-btn" onClick={() => setConfirm("")}>Annuler</button></div></form>}
  </article>
}
function StateLine({ r }: { r: Roll }) {
  const t = fmtTime(r.starts_at, r.tz)
  const line = r.state === "pending" ? (r.role === "target" ? `À toi de répondre avant ${t}.${r.version > 1 ? ` Nouvelle version (${r.version}) : l'ancienne n'est plus valable.` : ""}`
      : `En attente de ${r.other.name}. Sans réponse avant ${t}, la proposition expire.`)
    : r.state === "confirmed" ? `Confirmé par vous deux. Rendez-vous dans ${untilLine(r.starts_at)}.`
    : r.state === "expired" ? `${EXPIRE_LBL[r.reason || ""] || ""} Rien n'a été confirmé.`
    : r.state === "declined" ? (r.closed_by_me ? "Tu as refusé cette proposition." : `${r.other.name} a refusé. Rien n'a été confirmé.`)
    : r.state === "withdrawn" ? (r.closed_by_me ? "Tu as retiré ta proposition." : `${r.other.name} a retiré sa proposition.`)
    : r.state === "cancelled" ? (r.closed_by_me ? "Tu as annulé ce roulage." : "Ce roulage a été annulé.")
    : r.logged ? "Terminé · ajouté à ton carnet." : "Terminé. Ajoute-le à ton carnet pour suivre ta progression."
  return <p className={"uzu-text" + (r.state === "confirmed" ? " uzu-rl-ok" : "")} role="status">{line}</p>
}
function PlaceBlock({ p }: { p: RollPlace }) {
  if (p.mode === "tbd") return <div className="uzu-rl-place"><b><MapPin size={14} aria-hidden="true" /> Lieu à convenir</b><span className="uzu-text uzu-small uzu-muted">Un établissement précis est nécessaire pour confirmer.</span></div>
  return <div className="uzu-rl-place">
    <span className="uzu-dir-card-top"><b><MapPin size={14} aria-hidden="true" /> {p.name}</b><em className={"uzu-rl-src" + (p.external ? " uzu-rl-src--ext" : "")}>{p.external ? "Hors annuaire UZU" : "Annuaire UZU"}</em></span>
    <span className="uzu-dir-meta">{CAT_LBL[p.category]}{p.km != null ? ` · ${String(p.km).replace(".", ",")} km` : ""}</span>
    {(p.address || p.city) && <span className="uzu-text uzu-small">{[p.address, p.city].filter(Boolean).join(", ")}</span>}
    {p.hours && <span className="uzu-text uzu-small">Horaires : {p.hours}</span>}
    {!p.listed && <span className="uzu-text uzu-small uzu-rl-warn">Ce club n&apos;est plus dans l&apos;annuaire.</span>}
    {/* Cartes externes ouvertes seulement sur demande : seule la position du lieu est transmise */}
    <span className="uzu-actions uzu-actions--start">
      <a className="button button--outline uzu-small-btn" href={mapHref(p)} target="_blank" rel="noopener noreferrer"><MapPin size={15} aria-hidden="true" />Voir sur la carte</a>
      <a className="button button--outline uzu-small-btn" href={routeHref(p)} target="_blank" rel="noopener noreferrer"><Navigation size={15} aria-hidden="true" />Itinéraire</a>
      {p.url && <a className="button button--outline uzu-small-btn" href={p.url} target="_blank" rel="noopener noreferrer"><ExternalLink size={15} aria-hidden="true" />{p.source === "osm" ? "Fiche" : "Site"}</a>}
    </span>
    {p.external && <span className="uzu-text uzu-small uzu-muted">Trouvé dans des données publiques ({p.source === "osm" ? "© contributeurs OpenStreetMap" : "Data ES, ministère des Sports"}). UZU ne connaît ni ses horaires réels ni ses conditions d&apos;accès.</span>}
  </div>
}

// ---------------------------------------------------------------- Accueil : prochain roulage, propositions à répondre
export function RollsHome({ onNavigate }: { onNavigate: (arg: string) => void }) {
  const [d, setD] = useState<Rolls | null>(null)
  useEffect(() => { let live = true; roulerRolls().then(r => { if (live && r.ok) setD(r.data) }); return () => { live = false } }, [])
  if (!d || (!d.to_answer && !d.upcoming)) return null
  const next = d.items.filter(x => x.state === "confirmed").sort((a, b) => a.starts_at.localeCompare(b.starts_at))[0]
  const todo = d.items.find(x => x.state === "pending" && x.role === "target")
  return <div className="uzu-rl-remind" role="status">
    {next && <><b>Prochain roulage · {next.other.name}</b><span>{rangeLine(next.starts_at, next.ends_at, next.tz)} · {next.place.mode === "tbd" ? "lieu à convenir" : next.place.name}</span>
      <span><button type="button" className="text-link" onClick={() => onNavigate(`partners:roll:${next.id}`)}>Voir</button></span></>}
    {d.to_answer > 0 && <span><b>{d.to_answer} proposition{d.to_answer > 1 ? "s" : ""} à répondre</b> · <button type="button" className="text-link" onClick={() => onNavigate(todo ? `partners:roll:${todo.id}` : "partners:rolls")}>Répondre</button></span>}
  </div>
}

