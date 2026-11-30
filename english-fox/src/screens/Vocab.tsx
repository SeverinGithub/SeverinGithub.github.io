import { useEffect, useMemo, useRef, useState } from 'react'
import confetti from 'canvas-confetti'
import { useStore, type VocabFinishInfo } from '../store'
import { categories, checkAnswer, pickRound, vocabConfig, vocabLevel, words, type Card, type VocabVerdict } from '../lib/vocab'
import { badgeById } from '../config/achievements'
import { scoring } from '../config/scoring'
import { theme } from '../config/theme'
import { brand } from '../config/brand'
import { Mascot } from '../components/Mascot'
import { playSound } from '../lib/sound'
import { go } from '../router'

const FLAG = { en: '🇬🇧', de: '🇩🇪' }

// ---------- start page (tab "Vokabeln") ----------
export function VocabHome() {
  const vocab = useStore((s) => s.vocab)
  const lvl = vocabLevel(vocab.correct)
  const [cat, setCat] = useState('')
  const known = (c?: string) => words.filter((w) => (!c || w.cat === c) && (vocab.words[w.id]?.right ?? 0) > 0).length
  const total = (c?: string) => words.filter((w) => !c || w.cat === c).length
  const weak = words.filter((w) => { const s = vocab.words[w.id]; return s && s.wrong > s.right })

  return (
    <div className="page">
      <div className="page-hero">
        <Mascot mood="read" size={100} />
        <div>
          <p className="eyebrow">Vokabeltrainer</p>
          <h1>Vokabel-Level {lvl.level}</h1>
          <div className="xpbar xpbar-blue"><span style={{ width: `${lvl.progress * 100}%` }} /></div>
          <p className="muted small">Noch {vocabConfig.perLevel - lvl.into} richtige bis Level {lvl.level + 1}</p>
        </div>
      </div>
      <div className="stat-row">
        <div className="stat"><strong>{vocab.correct}</strong><span>richtig</span></div>
        <div className="stat"><strong>{known()}/{words.length}</strong><span>Wörter gekonnt</span></div>
        <div className="stat"><strong>{vocab.rounds}</strong><span>Runden</span></div>
        <div className="stat"><strong>{vocab.answered ? Math.round((vocab.correct / vocab.answered) * 100) : 0} %</strong><span>Trefferquote</span></div>
      </div>

      <button className="btn btn-primary btn-block btn-big" onClick={() => go(`/vocab/run${cat ? `?cat=${encodeURIComponent(cat)}` : ''}`)}>
        🃏 {vocabConfig.perRound} Vokabeln {cat ? `· ${cat}` : 'üben'}
      </button>
      <p className="hint">Du bekommst ein englisches Wort und schreibst das deutsche – oder umgekehrt. Artikel und „to“ musst du nicht schreiben. Alle {vocabConfig.perLevel} richtigen steigst du ein Level auf.</p>

      <section className="panel">
        <h3>Thema wählen</h3>
        <div className="topic-grid">
          <button className={`topic ${cat === '' ? 'topic-on' : ''}`} onClick={() => setCat('')}>
            <strong>Alle Themen</strong>
            <span className="muted">{known()}/{total()}</span>
          </button>
          {categories.map((c) => (
            <button key={c} className={`topic ${cat === c ? 'topic-on' : ''}`} onClick={() => setCat(c)}>
              <strong>{c}</strong>
              <span className="minibar"><span style={{ width: `${(known(c) / total(c)) * 100}%` }} /></span>
              <span className="muted">{known(c)}/{total(c)}</span>
            </button>
          ))}
        </div>
      </section>

      {weak.length > 0 && (
        <section className="panel">
          <h3>Wackelkandidaten</h3>
          <p className="muted small">Diese Wörter kommen in den nächsten Runden öfter dran.</p>
          <ul className="vocab-list">
            {weak.slice(0, 12).map((w) => (
              <li key={w.id}><span>{w.en[0]}</span><span className="muted">{w.de[0]}</span></li>
            ))}
          </ul>
        </section>
      )}
    </div>
  )
}

// ---------- one round of 10 cards ----------
interface Answered {
  card: Card
  answer: string
  verdict: VocabVerdict
  match?: string
}

export function VocabRun({ cat }: { cat?: string }) {
  const stats = useStore((s) => s.vocab.words)
  const finishVocab = useStore((s) => s.finishVocab)
  const sound = useStore((s) => s.settings.sound)
  const cards = useMemo(() => pickRound(stats, cat), []) // eslint-disable-line react-hooks/exhaustive-deps
  const [i, setI] = useState(0)
  const [input, setInput] = useState('')
  const [log, setLog] = useState<Answered[]>([])
  const [info, setInfo] = useState<VocabFinishInfo | null>(null)
  const inputRef = useRef<HTMLInputElement>(null)
  const nextRef = useRef<HTMLButtonElement>(null)
  const card = cards[i]
  const current = log[i]

  useEffect(() => {
    if (current) nextRef.current?.focus()
    else inputRef.current?.focus()
  }, [i, current])

  const check = (giveUp = false) => {
    if (current) return
    const res = giveUp ? { verdict: 'wrong' as const } : checkAnswer(card, input)
    setLog((l) => [...l, { card, answer: giveUp ? '' : input.trim(), ...res }])
    if (sound) playSound(res.verdict === 'wrong' ? 'meh' : 'good')
  }

  const next = () => {
    if (i < cards.length - 1) {
      setI(i + 1)
      setInput('')
      return
    }
    const result = finishVocab(log.map((a) => ({ id: a.card.word.id, ok: a.verdict !== 'wrong' })))
    setInfo(result)
    if (result.levelAfter > result.levelBefore) setTimeout(() => confetti({ particleCount: 160, spread: 90, origin: { y: 0.35 }, disableForReducedMotion: true }), 500)
    if (sound) playSound('win')
  }

  const quit = () => {
    if (info || !log.length || window.confirm('Runde beenden? Die Antworten dieser Runde zählen dann nicht.')) go('/vocab')
  }

  if (!card) {
    return (
      <div className="result">
        <p>Keine Vokabeln gefunden.</p>
        <button className="btn btn-primary" onClick={() => go('/vocab')}>Zurück</button>
      </div>
    )
  }

  if (info) return <VocabResult log={log} info={info} cat={cat} />

  const from = card.dir === 'en-de' ? 'en' : 'de'
  const to = card.dir === 'en-de' ? 'de' : 'en'
  return (
    <div className="runner">
      <header className="runner-top">
        <button className="icon-btn" onClick={quit} aria-label="Beenden">✕</button>
        <div className="progress" aria-label={`Karte ${i + 1} von ${cards.length}`}>
          <div style={{ width: `${((i + (current ? 1 : 0)) / cards.length) * 100}%` }} />
        </div>
        <span className="runner-count">{i + 1}/{cards.length}</span>
      </header>
      <div className="runner-body vocab-body">
        <div key={i} className={`vcard ${current ? `vcard-${current.verdict}` : ''}`}>
          <p className="eyebrow">{card.word.cat}</p>
          <span className="vcard-dir">{FLAG[from]} → {FLAG[to]}</span>
          <h1 className="vcard-word" lang={from}>{card.prompt}</h1>
          <form onSubmit={(e) => { e.preventDefault(); if (current) next(); else check() }}>
            <input
              ref={inputRef}
              className="txt txt-line vcard-input"
              lang={to}
              value={input}
              disabled={!!current}
              onChange={(e) => setInput(e.target.value)}
              placeholder={to === 'de' ? 'auf Deutsch …' : 'in English …'}
              aria-label={to === 'de' ? 'Deutsches Wort' : 'Englisches Wort'}
              autoCapitalize="off"
              autoCorrect="off"
              autoComplete="off"
              spellCheck={false}
            />
          </form>
          {current && (
            <div className="vcard-fb" role="status">
              {current.verdict === 'correct' && <p className="ok">✓ Richtig!</p>}
              {current.verdict === 'almost' && <p className="part">≈ Fast – achte auf die Schreibweise: <strong>{current.match}</strong></p>}
              {current.verdict === 'wrong' && (
                <p className="bad">✗ {current.answer ? 'Leider falsch.' : 'Kein Problem.'} Richtig: <strong>{card.accepted.slice(0, 3).join(' / ')}</strong></p>
              )}
              {current.verdict === 'correct' && card.accepted.length > 1 && (
                <p className="muted small">Auch richtig: {card.accepted.filter((x) => x !== current.match).slice(0, 3).join(' / ')}</p>
              )}
            </div>
          )}
        </div>
      </div>
      <footer className="runner-bottom">
        {!current ? (
          <>
            <button className="btn btn-ghost" onClick={() => check(true)}>Weiß ich nicht</button>
            <button className="btn btn-primary" disabled={!input.trim()} onClick={() => check()}>Prüfen</button>
          </>
        ) : (
          <button ref={nextRef} className="btn btn-primary" onClick={next}>{i < cards.length - 1 ? 'Weiter' : 'Auswertung'}</button>
        )}
      </footer>
    </div>
  )
}

function VocabResult({ log, info, cat }: { log: Answered[]; info: VocabFinishInfo; cat?: string }) {
  const total = useStore((s) => s.vocab.correct)
  const right = log.filter((a) => a.verdict !== 'wrong').length
  const after = vocabLevel(total)
  const up = info.levelAfter > info.levelBefore
  const wrong = log.filter((a) => a.verdict === 'wrong')
  const again = () => go(`/vocab/run?${cat ? `cat=${encodeURIComponent(cat)}&` : ''}r=${Date.now()}`)
  return (
    <div className="result">
      <div className="result-hero">
        <Mascot mood={up || right === log.length ? 'celebrate' : right >= log.length * 0.7 ? 'happy' : 'motivated'} size={130} />
        <h1>{up ? `Level ${info.levelAfter}!` : right === log.length ? 'Alles richtig!' : 'Runde geschafft!'}</h1>
        {up && <p className="level-up">🎉 Du bist auf Vokabel-Level {info.levelAfter} aufgestiegen!</p>}
        <div className="xpbar xpbar-blue xpbar-wide"><span style={{ width: `${after.progress * 100}%` }} /></div>
        <p className="muted small">Level {after.level} · {after.into}/{vocabConfig.perLevel} bis Level {after.level + 1}</p>
      </div>
      <div className="stat-row">
        <div className="stat"><strong>{right}/{log.length}</strong><span>richtig</span></div>
        <div className="stat"><strong>+{info.xp}</strong><span>{theme.xp}</span></div>
        <div className="stat"><strong>{info.levelAfter}</strong><span>Vokabel-Level</span></div>
        <div className="stat"><strong>{total}</strong><span>richtig gesamt</span></div>
      </div>
      {info.freezesUsed > 0 && <p className="notice-box">🚧 Das {theme.freeze} hat deine {theme.streak} gerettet.</p>}
      {info.newBadges.length > 0 && (
        <section className="panel badge-new">
          <h3>{info.newBadges.length > 1 ? `${info.newBadges.length} neue Abzeichen` : 'Neues Abzeichen'}!</h3>
          <div className="badges">
            {info.newBadges.map((id) => badgeById[id]).filter(Boolean).map((b) => (
              <div key={b.id} className="badge badge-pop">
                <span className="badge-icon">{b.icon}</span>
                <strong>{b.title}</strong>
                <span className="muted">{b.desc} · +{scoring.badgeGems} 🏆</span>
              </div>
            ))}
          </div>
        </section>
      )}
      <section className="panel">
        <h3>Deine Karten</h3>
        <ul className="vocab-list vocab-review">
          {log.map((a, k) => (
            <li key={k} className={a.verdict === 'wrong' ? 'bad' : a.verdict === 'almost' ? 'part' : 'ok'}>
              <span>{a.verdict === 'wrong' ? '✗' : a.verdict === 'almost' ? '≈' : '✓'} {a.card.prompt}</span>
              <span>{a.card.accepted.slice(0, 2).join(' / ')}{a.verdict === 'wrong' && a.answer && <span className="muted"> (du: {a.answer})</span>}</span>
            </li>
          ))}
        </ul>
        {wrong.length > 0 && <p className="muted small">{brand.foxName} bringt dir die falschen Wörter bald wieder.</p>}
      </section>
      <div className="result-actions">
        <button className="btn btn-ghost" onClick={() => go('/home')}>Fertig</button>
        <button className="btn btn-primary" onClick={again}>Noch eine Runde</button>
      </div>
    </div>
  )
}
