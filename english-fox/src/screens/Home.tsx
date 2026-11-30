import { lessons } from '../content'
import { isUnlocked, streakAlive, today, useStore } from '../store'
import { Mascot } from '../components/Mascot'
import { Stars } from '../components/Stars'
import { badges } from '../config/achievements'
import { scoring } from '../config/scoring'
import { levelFor, theme } from '../config/theme'
import { brand } from '../config/brand'
import { vocabConfig, vocabLevel, words } from '../lib/vocab'
import { go } from '../router'

const DAY_NAMES = ['So', 'Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa']

function greeting() {
  const h = new Date().getHours()
  return h < 11 ? 'Guten Morgen' : h < 18 ? 'Hallo' : 'Guten Abend'
}

// Start page: what has happened so far, and the two ways to learn.
export function Home() {
  const s = useStore()
  const order = lessons.map((l) => l.id)
  const current = lessons.find((l) => isUnlocked(order, l.id, s.progress) && (s.progress[l.id]?.bestStars ?? 0) < scoring.unlockStars) ?? null
  const starsGot = lessons.reduce((a, l) => a + (s.progress[l.id]?.bestStars ?? 0), 0)
  const lessonsDone = lessons.filter((l) => (s.progress[l.id]?.bestStars ?? 0) >= scoring.unlockStars).length
  const lvl = levelFor(s.xp)
  const vlvl = vocabLevel(s.vocab.correct)
  const known = words.filter((w) => (s.vocab.words[w.id]?.right ?? 0) > 0).length
  const todayXp = s.daily.date === today() ? s.daily.xp : 0
  const goal = Math.min(1, todayXp / s.settings.dailyGoal)
  const alive = streakAlive(s.streak.lastActive, s.freezes)
  const due = Object.values(s.mistakes).filter((m) => !m.resolved && m.dueAt <= today()).length
  const openMistakes = Object.values(s.mistakes).filter((m) => !m.resolved).length

  // last 7 days: XP per day (older progress without activity log: from the lesson attempts)
  const week = Array.from({ length: 7 }, (_, k) => {
    const d = new Date(Date.now() - (6 - k) * 864e5)
    const key = d.toISOString().slice(0, 10)
    const xp = s.activity?.[key] ?? s.attempts.filter((a) => a.finishedAt.slice(0, 10) === key).reduce((x, a) => x + a.xp, 0)
    return { key, xp, label: k === 6 ? 'Heute' : DAY_NAMES[d.getDay()] }
  })
  const maxXp = Math.max(s.settings.dailyGoal, ...week.map((d) => d.xp))
  const activeDays = week.filter((d) => d.xp > 0).length

  return (
    <div className="page home">
      <section className="home-hero">
        <Mascot mood={goal >= 1 ? 'celebrate' : todayXp ? 'happy' : 'motivated'} size={104} />
        <div className="home-hello">
          <h1>{greeting()}{s.settings.name ? `, ${s.settings.name}` : ''}!</h1>
          <p className="muted">
            {goal >= 1 ? 'Tagesziel geschafft – stark!' : todayXp ? `Noch ${s.settings.dailyGoal - todayXp} ${theme.xp} bis zum Tagesziel.` : `${brand.foxName} wartet schon auf dich. Los geht's!`}
          </p>
          <div className="goal">
            <span className="goal-bar"><span style={{ width: `${goal * 100}%` }} /></span>
            <span className="goal-val">{todayXp}/{s.settings.dailyGoal} {theme.xpShort}</span>
          </div>
        </div>
      </section>

      <div className="stat-row">
        <div className="stat"><strong>🔥 {alive ? s.streak.current : 0}</strong><span>{theme.streak}{s.freezes ? ` · 🚧${s.freezes}` : ''}</span></div>
        <div className="stat"><strong>{s.xp}</strong><span>{theme.xp} · {lvl.name}</span></div>
        <div className="stat"><strong>🏆 {s.gems}</strong><span>{theme.gems}</span></div>
        <div className="stat"><strong>🏅 {s.badges.length}/{badges.length}</strong><span>{theme.badges}</span></div>
      </div>

      <h2 className="home-h">Wie willst du heute lernen?</h2>
      <div className="modes">
        <article className="mode mode-grammar">
          <div className="mode-head">
            <span className="mode-icon" aria-hidden>🏁</span>
            <div>
              <p className="eyebrow">Modus 1</p>
              <h3>Grammatik-Strecke</h3>
            </div>
          </div>
          <p className="mode-text">Arbeite dich Lektion für Lektion durch alle Zeitformen. Mit {scoring.unlockStars} Sternen schaltest du die nächste frei.</p>
          <div className="mode-stats">
            <span><strong>{lessonsDone}/{lessons.length}</strong> Lektionen</span>
            <span><strong>{starsGot}/{lessons.length * 3}</strong> ★</span>
          </div>
          <span className="minibar minibar-big"><span style={{ width: `${(lessonsDone / lessons.length) * 100}%` }} /></span>
          {current ? (
            <p className="mode-next">Als Nächstes: <strong>{current.title}</strong> <Stars n={s.progress[current.id]?.bestStars ?? 0} size={14} /></p>
          ) : (
            <p className="mode-next">Alle Lektionen geschafft! 🏆</p>
          )}
          <div className="mode-actions">
            <button className="btn btn-ghost" onClick={() => go('/learn')}>Strecke</button>
            <button className="btn btn-primary" onClick={() => go(current ? `/lesson/${current.id}` : '/learn')}>{current && s.progress[current.id] ? 'Weiterfahren' : 'Starten'}</button>
          </div>
        </article>

        <article className="mode mode-vocab">
          <div className="mode-head">
            <span className="mode-icon" aria-hidden>🃏</span>
            <div>
              <p className="eyebrow">Modus 2</p>
              <h3>Vokabeltrainer</h3>
            </div>
          </div>
          <p className="mode-text">Schnell {vocabConfig.perRound} Karten: Englisch → Deutsch oder Deutsch → Englisch. Alle {vocabConfig.perLevel} richtigen ein Level höher.</p>
          <div className="mode-stats">
            <span><strong>Level {vlvl.level}</strong></span>
            <span><strong>{known}/{words.length}</strong> Wörter</span>
          </div>
          <span className="minibar minibar-big minibar-blue"><span style={{ width: `${vlvl.progress * 100}%` }} /></span>
          <p className="mode-next">Noch <strong>{vocabConfig.perLevel - vlvl.into}</strong> richtige bis Level {vlvl.level + 1}</p>
          <div className="mode-actions">
            <button className="btn btn-ghost" onClick={() => go('/vocab')}>Themen</button>
            <button className="btn btn-primary btn-blue" onClick={() => go('/vocab/run')}>{vocabConfig.perRound} Vokabeln</button>
          </div>
        </article>
      </div>

      <div className="home-grid">
        <section className="panel">
          <h3>Diese Woche</h3>
          <div className="week" role="img" aria-label={`An ${activeDays} von 7 Tagen gelernt`}>
            {week.map((d) => (
              <div key={d.key} className={`week-day ${d.key === today() ? 'week-today' : ''}`} title={`${d.xp} ${theme.xp}`}>
                <span className="week-val">{d.xp || ''}</span>
                <span className="week-bar"><span style={{ height: `${(d.xp / maxXp) * 100}%` }} className={d.xp >= s.settings.dailyGoal ? 'good' : ''} /></span>
                <span className="week-label">{d.label}</span>
              </div>
            ))}
          </div>
          <p className="muted small">An {activeDays} von 7 Tagen gelernt · Rekord-{theme.streak}: {s.streak.longest} {s.streak.longest === 1 ? 'Tag' : 'Tage'}</p>
        </section>

        <section className="panel home-info">
          <h3>Für dich</h3>
          <button className="info-row" onClick={() => go('/practice')}>
            <span className="info-icon">🔧</span>
            <span><strong>Fehlertraining</strong><br /><span className="muted small">{openMistakes ? `${openMistakes} offene Fehler · ${due} heute fällig` : 'Keine offenen Fehler'}</span></span>
            {due > 0 && <span className="info-badge">{due}</span>}
          </button>
          <button className="info-row" onClick={() => go('/reference')}>
            <span className="info-icon">📖</span>
            <span><strong>Nachschlagen</strong><br /><span className="muted small">Merkboxen und unregelmäßige Verben</span></span>
          </button>
          <button className="info-row" onClick={() => go('/profile')}>
            <span className="info-icon">🏅</span>
            <span><strong>{theme.badges}</strong><br /><span className="muted small">{s.badges.length} von {badges.length} gesammelt</span></span>
          </button>
          <div className="info-row info-static">
            <span className="info-icon">⭐</span>
            <span><strong>{lvl.name}</strong><br /><span className="muted small">{lvl.next ? `Noch ${lvl.next.min - s.xp} ${theme.xp} bis ${lvl.next.name}` : 'Höchste Stufe erreicht'}</span></span>
          </div>
        </section>
      </div>
    </div>
  )
}
