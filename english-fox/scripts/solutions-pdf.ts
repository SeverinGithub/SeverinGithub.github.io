// Builds an answer key for all grammar lessons as HTML (dist-solutions/loesungen.html).
// Run: npm run solutions  (then printed to PDF with headless Chrome)
import { readdirSync, readFileSync, mkdirSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import type { Exercise, GridColumn, Item, Lesson, Solution, SolutionMap, Unit } from '../shared/types'
import { canonical } from '../shared/match'

const root = join(import.meta.dirname, '..')
const units: Unit[] = JSON.parse(readFileSync(join(root, 'content/units.json'), 'utf8'))
const lessons: Lesson[] = readdirSync(join(root, 'content/lessons'))
  .map((f) => JSON.parse(readFileSync(join(root, 'content/lessons', f), 'utf8')) as Lesson)
  .sort((a, b) => a.order - b.order)
const solutions = (id: string): SolutionMap => JSON.parse(readFileSync(join(root, 'content/solutions', `${id}.json`), 'utf8'))

const esc = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
const cap = (s: string) => (s ? s[0].toUpperCase() + s.slice(1) : s)
const under = (s: string) => esc(s).replace(/\[\[(.+?)\]\]/g, '<u>$1</u>')

// readable model answer(s): first pattern as the answer, further concrete ones as alternatives
function answers(sol?: Solution, max = 3): { main: string; alt: string[] } {
  const list = [...new Set((sol?.a ?? []).filter((p) => !p.startsWith('re:')).map(canonical).filter(Boolean))]
  return { main: list[0] ?? '', alt: list.slice(1, max) }
}
const AUX = /^(do|does|did|am|is|are|was|were|have|has|had|will|won't|can)\b/i
const QUESTION = /^(what|where|when|why|who|whom|which|how)\b/i
const LOWER = /(?<=\S )(He|She|It|They|We|You|The|My|Our|His|Her|Their|A|An)\b/g
// tidy a model answer for print: capitals, p.m., question mark
function tidy(x: string, end = true): string {
  let t = cap(x).replace(LOWER, (w, _m, i: number, all: string) => (/[.!?] $/.test(all.slice(0, i)) ? w : w.toLowerCase()))
  t = t.replace(/([.!?] )([a-z])/g, (_, a, b) => a + b.toUpperCase()).replace(/\bp m\b/g, 'p.m.').replace(/\bi('m)?\b/g, (w) => 'I' + w.slice(1))
  if (end && !/[.?!]$/.test(t)) t += AUX.test(t) || (QUESTION.test(t) && !t.includes(',')) ? '?' : '.'
  return t
}
function sentence(sol?: Solution): string {
  const { main, alt } = answers(sol)
  if (!main) return sol?.examples?.length ? esc(sol.examples[0]) : sol?.r ? `<em>${esc(sol.r)}</em>` : '–'
  return `<b>${esc(tidy(main))}</b>${alt.length ? `<span class="alt"> · auch: ${alt.map((a) => esc(tidy(a, false))).join(' · ')}</span>` : ''}`
}
// "re:\b(since|for|just)\b" -> "since, for, just" (signal word cells)
function regexWords(sol?: Solution): string {
  const re = sol?.a?.find((p) => p.startsWith('re:'))
  if (!re) return ''
  const words = re.slice(3).replace(/\\b/g, '').replace(/\\d\{4\}/g, '2050').replace(/\[a-z\]\+/g, '…').replace(/[()?]/g, '').split('|')
  return words.length > 1 ? words.join(', ').replace(/\bi('m)?\b/g, (w) => 'I' + w.slice(1)) : ''
}
const note = (sol?: Solution) => (sol?.r ? `<div class="note">${esc(sol.r)}</div>` : '')
const sig = (S: SolutionMap, it: Item) => {
  const w = S[`${it.id}.sig`]?.w
  return w?.length ? `<span class="sig">Signalwort: ${esc(w.join(' '))}</span>` : ''
}

function renderItem(e: Exercise, it: Item, S: SolutionMap, n: number): string {
  const k = (suf: string) => S[`${it.id}.${suf}`]
  switch (e.type) {
    case 'gap_fill': {
      let g = 0
      const text = esc(it.text ?? '').replace(/\{\}/g, () => {
        const sol = k(`g${g++}`)
        const a = answers(sol)
        if (!a.main && sol?.examples?.length) {
          const lead = (it.text ?? '').split('{}')[0].trim()
          const ex = sol.examples[0].replace(new RegExp(`^${lead}\\s*`), '').replace(/\.$/, '')
          return `<b class="gap">${esc(ex)}</b><span class="alt">(Beispiel)</span>`
        }
        return `<b class="gap">${esc(a.main || '…')}</b>${a.alt.length ? `<span class="alt">(${a.alt.map(esc).join(' / ')})</span>` : ''}`
      })
      return `<li>${it.context ? `<span class="ctx">${esc(it.context)}:</span> ` : ''}${text} ${sig(S, it)}</li>`
    }
    case 'multiple_choice': {
      const c = k('mc')?.c
      const idx = Array.isArray(c) ? c : [c ?? 0]
      const opts = idx.map((i) => it.options?.[i] ?? '')
      const gaps = (it.text ?? '').split('___').length - 1
      let text = esc(it.text ?? '')
      if (gaps > 1) {
        // "Did/phone" fills the gaps one after another ("–" = nothing)
        const parts = opts[0].split('/').map((x) => x.trim())
        for (const part of parts) text = text.replace('___', part === '–' ? '' : `<b class="gap">${esc(part)}</b>`)
        text = text.replace(/\s+/g, ' ')
      } else text = text.replace('___', `<b class="gap">${esc(opts[0])}</b>${opts.length > 1 ? `<span class="alt">(auch richtig: ${opts.slice(1).map(esc).join(' / ')})</span>` : ''}`)
      return `<li>${text}</li>`
    }
    case 'error_correction': {
      const w = k('w')?.w ?? []
      const okToo = !w.length || w.includes('-')
      const wrong = new Set(w.filter((x) => x !== '-').map((x) => x.toLowerCase()))
      const marked = esc(it.text ?? '').split(' ').map((t) => (!okToo && wrong.has(t.replace(/[.,!?]/g, '').toLowerCase()) ? `<s>${t}</s>` : t)).join(' ')
      const s2 = k('s')
      if (okToo) {
        const { alt } = answers(s2)
        const other = alt.find((a) => a.toLowerCase() !== (it.text ?? '').replace(/[.?!]$/, '').toLowerCase())
        return `<li><span class="orig">${marked}</span><br>→ <b>Kein Fehler.</b>${wrong.size && other ? `<span class="alt"> · auch richtig: ${esc(tidy(other))}</span>` : ''}${note(s2)}</li>`
      }
      return `<li><span class="orig">${marked}</span><br>→ ${sentence(s2)}${note(s2)}</li>`
    }
    case 'word_order':
      return `<li><span class="orig">${esc((it.words ?? []).join(' / '))}</span><br>→ ${sentence(k('wo'))}</li>`
    case 'table': {
      const cols = (e.columns as string[] | undefined) ?? ['']
      const cells = cols.map((_, c) => `<td><b>${esc(answers(k(`c${c}`)).main || '–')}</b></td>`).join('')
      return `<tr><td class="n">${n}</td><td>${under(it.prompt ?? '')}</td>${cells}</tr>`
    }
    default: {
      // write (one or more lines per item)
      const labels = it.fields ?? e.fields ?? []
      const keys = Object.keys(S).filter((x) => x.startsWith(`${it.id}.f`)).sort()
      if (e.inline) {
        // sentence starter: show the finished sentence once
        const sol = S[keys[0]]
        const a = answers(sol).main || sol?.examples?.[0] || ''
        const p = (it.prompt ?? '').trim()
        const last = p.split(' ').pop()!.toLowerCase()
        const rest = a.split(' ')[0].toLowerCase() === last ? a.split(' ').slice(1).join(' ') : a
        const full = a.toLowerCase().startsWith(p.toLowerCase()) ? a : `${p} ${rest}`
        return `<li><span class="orig">${esc(p)} …</span><br>→ <b>${esc(tidy(full))}</b>${note(sol)}</li>`
      }
      const lines = keys.map((key, j) => `<div class="line">${labels[j] ? `<span class="lbl">${esc(labels[j])}:</span> ` : ''}${sentence(S[key])}${note(S[key])}</div>`)
      return `<li>${it.prompt ? `<span class="orig">${under(it.prompt)}</span>` : ''}${lines.join('')}${sig(S, it)}</li>`
    }
  }
}

function renderGrid(e: Exercise, S: SolutionMap): string {
  const cols = (e.columns ?? []) as GridColumn[]
  const tenses = e.tenses ?? []
  // header with several accepted tenses (columns that may be swapped): the column's own tense = c.tense or, in order, the options
  const used = new Map<string, number>()
  const head = cols.map((c, j) => {
    const h = S[`${e.id}.h${j}`]?.c
    let t: string
    if (h !== undefined) {
      const list = Array.isArray(h) ? h : [h]
      const key = list.join(',')
      const n = used.get(key) ?? 0
      used.set(key, n + 1)
      t = tenses[list[Math.min(n, list.length - 1)]]
    } else t = c.label ?? (c.tense !== undefined ? tenses[c.tense] : '')
    return `<th>${esc(t)}</th>`
  }).join('')
  const rows = e.items.map((it) => {
    const cells = cols.map((_, j) => {
      const given = it.given?.[String(j)]
      if (given) return `<td class="given">${esc(given)}</td>`
      const sol = S[`${it.id}.t${j}`]
      const a = answers(sol, 2)
      return `<td>${a.main ? `<b>${esc(tidy(a.main))}</b>${a.alt.length ? `<span class="alt"><br>auch: ${a.alt.map(esc).join(' · ')}</span>` : ''}` : regexWords(sol) ? `<span class="alt">z. B. ${esc(regexWords(sol))}</span>` : '–'}</td>`
    }).join('')
    return `<tr>${cells}</tr>`
  }).join('')
  return `<div class="gridwrap"><table class="grid"><thead><tr>${head}</tr></thead><tbody>${rows}</tbody></table></div>`
}

function renderExercise(e: Exercise, S: SolutionMap, no: number): string {
  let body: string
  if (e.type === 'picture') {
    const sol = S[`${e.id}.l`]
    body = `<p class="note">${esc(sol?.r ?? 'Freie Antwort.')} Beispiele:</p><ul class="ex">${(sol?.examples ?? []).map((x) => `<li>${esc(x)}</li>`).join('')}</ul>`
  } else if (e.type === 'grid') {
    body = renderGrid(e, S)
  } else if (e.type === 'table') {
    const cols = (e.columns as string[] | undefined) ?? ['']
    const head = cols.some(Boolean) ? `<tr><th></th><th></th>${cols.map((c) => `<th>${esc(c)}</th>`).join('')}</tr>` : ''
    body = `<table class="tbl">${head}${e.items.map((it, i) => renderItem(e, it, S, i + 1)).join('')}</table>`
  } else {
    body = `<ol>${e.items.map((it, i) => renderItem(e, it, S, i + 1)).join('')}</ol>`
  }
  const wb = e.wordbox?.length ? `<p class="wordbox">${e.wordbox.map(esc).join(' · ')}</p>` : ''
  return `<section class="exercise"><h3><span class="no">${no}</span> ${esc(e.title)}</h3>${e.task ? `<p class="task">${esc(e.task)}</p>` : ''}${wb}${body}</section>`
}

const unitOf = (id: number) => units.find((u) => u.id === id)
const toc = lessons.map((l) => `<li><span class="dot" style="background:${unitOf(l.unit)?.color}"></span>${esc(l.id)} · ${esc(l.title)}</li>`).join('')
const pages = lessons.map((l) => {
  const S = solutions(l.id)
  const u = unitOf(l.unit)
  return `<article class="lesson" style="--unit:${u?.color ?? '#ff7a1a'}">
    <header><p class="unit">${esc(u?.title ?? '')} · ${esc(l.id)}</p><h2>${esc(l.title)}</h2><p class="muted">Lösungen</p></header>
    ${l.exercises.map((e, i) => renderExercise(e, S, i + 1)).join('')}
  </article>`
}).join('')

const html = `<!doctype html><html lang="de"><head><meta charset="utf-8"><title>English Fox – Lösungen</title><style>
@page { size: A4; margin: 16mm 15mm 18mm; }
* { box-sizing: border-box; }
body { font: 10.5pt/1.45 -apple-system, "Helvetica Neue", Arial, sans-serif; color: #1d2433; margin: 0; }
.cover { height: 250mm; display: flex; flex-direction: column; justify-content: center; page-break-after: always; }
.cover h1 { font-size: 34pt; margin: 0 0 4mm; } .cover .sub { font-size: 14pt; color: #5b6476; margin: 0 0 14mm; }
.cover ol { columns: 2; padding: 0; list-style: none; } .cover li { margin: 1.5mm 0; break-inside: avoid; }
.dot { display: inline-block; width: 9px; height: 9px; border-radius: 50%; margin-right: 7px; }
.lesson { page-break-before: always; } .lesson:first-of-type { page-break-before: auto; }
.lesson header { border-left: 5px solid var(--unit); padding-left: 4mm; margin-bottom: 6mm; }
.lesson h2 { font-size: 20pt; margin: 0; } .unit { color: var(--unit); font-weight: 700; margin: 0; text-transform: uppercase; font-size: 9pt; letter-spacing: .06em; }
.muted { color: #5b6476; margin: 0; }
.exercise { margin: 0 0 6mm; } .exercise h3 { font-size: 11.5pt; margin: 0 0 2mm; break-after: avoid; }
.no { display: inline-grid; place-items: center; width: 6mm; height: 6mm; border-radius: 50%; background: var(--unit); color: #fff; font-size: 9pt; margin-right: 2mm; }
ol { margin: 0; padding-left: 7mm; } li { margin: 0 0 1.6mm; break-inside: avoid; }
b { color: #0b6b45; } .gap { background: #e8f6ef; padding: 0 3px; border-radius: 3px; }
.alt { color: #6b7385; font-size: 9pt; margin-left: 3px; } .note { color: #6b7385; font-size: 9pt; font-style: italic; margin: 0.5mm 0 0; }
.orig { color: #3d4557; } s { color: #c62f40; text-decoration-thickness: 1.5px; }
.sig { display: inline-block; font-size: 8.5pt; color: #8a5cf6; border: 1px solid #d9ccfb; border-radius: 10px; padding: 0 6px; margin-left: 4px; }
.lbl { color: #6b7385; font-size: 9pt; } .line { margin-top: 0.6mm; } .ctx { font-weight: 600; }
.wordbox { border: 1px dashed #b7bfcc; border-radius: 6px; padding: 1.5mm 3mm; font-size: 9.5pt; color: #3d4557; margin: 0 0 2mm; }
table { border-collapse: collapse; } .tbl td, .tbl th { padding: 1mm 4mm 1mm 0; text-align: left; } .tbl .n { color: #6b7385; width: 7mm; }
.tbl tr { break-inside: avoid; }
.grid { width: 100%; font-size: 8pt; table-layout: fixed; } .grid th, .grid td { border: 1px solid #cfd5df; padding: 1.2mm; vertical-align: top; text-align: left; }
.grid th { background: #f2f4f8; } .grid .given { background: #fff7e0; } .grid tr { break-inside: avoid; }
.task { font-size: 9pt; color: #3d4557; margin: -1mm 0 2mm; padding-left: 8mm; }
.ex { margin: 0; padding-left: 6mm; columns: 2; }
</style></head><body>
<section class="cover"><h1>🦊 English Fox</h1><p class="sub">Lösungsheft · alle ${lessons.length} Grammatik-Lektionen</p><ol>${toc}</ol>
<p class="muted" style="margin-top:10mm;font-size:9pt">Fett = Musterlösung, grau = weitere richtige Varianten. Bei freien Sätzen ist ein Beispiel angegeben; Signalwörter wie <i>often</i> oder <i>every day</i> sind austauschbar.</p></section>
${pages}
</body></html>`

const out = join(root, 'dist-solutions')
mkdirSync(out, { recursive: true })
writeFileSync(join(out, 'loesungen.html'), html)
console.log('written', join(out, 'loesungen.html'))
