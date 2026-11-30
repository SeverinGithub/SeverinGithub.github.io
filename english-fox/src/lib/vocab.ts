import vocabJson from '../../content/vocab.json'

// Vocabulary trainer: cards from content/vocab.json, answers checked with some tolerance
// (articles, "to" before verbs, umlauts typed as ae/oe/ue, one typo).
export interface Word {
  id: string
  en: string[]
  de: string[]
  cat: string
}
export type Direction = 'en-de' | 'de-en'
export interface Card {
  word: Word
  dir: Direction
  prompt: string
  accepted: string[] // display forms, normalized when checked
}

export const words: Word[] = (vocabJson as Omit<Word, 'id'>[]).map((w) => ({ ...w, id: `${w.cat}:${w.en[0]}` }))
export const categories = [...new Set(words.map((w) => w.cat))]

export const vocabConfig = {
  perRound: 10,
  perLevel: 10, // correct answers per level
  xpPerCorrect: 2,
  xpPerRound: 5,
}

export function vocabLevel(correct: number) {
  const level = Math.floor(correct / vocabConfig.perLevel)
  return { level, into: correct % vocabConfig.perLevel, progress: (correct % vocabConfig.perLevel) / vocabConfig.perLevel }
}

const ARTICLES: Record<'en' | 'de', RegExp> = {
  en: /^(the|a|an|to) /,
  de: /^(der|die|das|den|dem|des|ein|eine|einen|sich) /,
}
export function normalize(s: string, lang: 'en' | 'de') {
  let t = s.toLowerCase().normalize('NFC').replace(/[.,!?;:"“”„]/g, ' ').replace(/[’']/g, "'").replace(/\s+/g, ' ').trim()
  t = t.replace(ARTICLES[lang], '')
  t = t.replace(/ß/g, 'ss').replace(/ä/g, 'ae').replace(/ö/g, 'oe').replace(/ü/g, 'ue').replace(/-$/, '')
  return t
}

function distance(a: string, b: string) {
  const d = Array.from({ length: a.length + 1 }, (_, i) => [i, ...Array(b.length).fill(0)])
  for (let j = 1; j <= b.length; j++) d[0][j] = j
  for (let i = 1; i <= a.length; i++)
    for (let j = 1; j <= b.length; j++)
      d[i][j] = Math.min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1))
  return d[a.length][b.length]
}

const byDe = new Map<string, Word[]>()
const byEn = new Map<string, Word[]>()
for (const w of words) {
  for (const x of w.de) { const k = normalize(x, 'de'); byDe.set(k, [...(byDe.get(k) ?? []), w]) }
  for (const x of w.en) { const k = normalize(x, 'en'); byEn.set(k, [...(byEn.get(k) ?? []), w]) }
}

// All answers that fit the prompt – also those of other words with the same meaning ("groß" → big, tall).
export function makeCard(word: Word, dir: Direction): Card {
  if (dir === 'en-de') {
    const same = byEn.get(normalize(word.en[0], 'en')) ?? [word]
    return { word, dir, prompt: word.en[0], accepted: [...new Set(same.flatMap((w) => w.de))] }
  }
  const same = byDe.get(normalize(word.de[0], 'de')) ?? [word]
  return { word, dir, prompt: word.de[0], accepted: [...new Set(same.flatMap((w) => w.en))] }
}

export type VocabVerdict = 'correct' | 'almost' | 'wrong'
export function checkAnswer(card: Card, answer: string): { verdict: VocabVerdict; match?: string } {
  const lang = card.dir === 'en-de' ? 'de' : 'en'
  const a = normalize(answer, lang)
  if (!a) return { verdict: 'wrong' }
  for (const x of card.accepted) if (normalize(x, lang) === a) return { verdict: 'correct', match: x }
  for (const x of card.accepted) {
    const n = normalize(x, lang)
    if (n.length >= 4 && distance(n, a) <= (n.length >= 7 ? 2 : 1)) return { verdict: 'almost', match: x }
  }
  return { verdict: 'wrong' }
}

export interface WordStat {
  right: number
  wrong: number
  last?: string
}

// New and often-missed words come up more often; words known well rarely.
export function pickRound(stats: Record<string, WordStat>, cat?: string, n = vocabConfig.perRound, rnd = Math.random): Card[] {
  const pool = words.filter((w) => !cat || w.cat === cat)
  const weight = (w: Word) => {
    const s = stats[w.id]
    if (!s) return 3
    if (s.wrong > s.right) return 6
    if (s.right >= 3 && s.right > s.wrong * 2) return 0.6
    return 2
  }
  const chosen: Word[] = []
  const left = [...pool]
  while (chosen.length < n && left.length) {
    const total = left.reduce((a, w) => a + weight(w), 0)
    let r = rnd() * total
    let i = 0
    for (; i < left.length - 1; i++) { r -= weight(left[i]); if (r <= 0) break }
    chosen.push(left.splice(i, 1)[0])
  }
  return chosen.map((w) => makeCard(w, rnd() < 0.5 ? 'en-de' : 'de-en'))
}
