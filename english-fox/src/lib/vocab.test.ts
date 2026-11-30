import { describe, expect, it } from 'vitest'
import { checkAnswer, makeCard, normalize, pickRound, vocabLevel, words } from './vocab'

const w = (en: string) => words.find((x) => x.en[0] === en)!

describe('vocab', () => {
  it('has unique ids and both languages', () => {
    expect(new Set(words.map((x) => x.id)).size).toBe(words.length)
    expect(words.every((x) => x.en.length && x.de.length)).toBe(true)
    expect(words.length).toBeGreaterThan(300)
  })
  it('ignores articles, "to", case and umlaut spelling', () => {
    expect(normalize('Der Käse', 'de')).toBe('kaese')
    expect(checkAnswer(makeCard(w('cheese'), 'en-de'), 'kaese').verdict).toBe('correct')
    expect(checkAnswer(makeCard(w('cheese'), 'en-de'), 'die Käse').verdict).toBe('correct')
    expect(checkAnswer(makeCard(w('to go'), 'de-en'), 'go').verdict).toBe('correct')
    expect(checkAnswer(makeCard(w('to go'), 'de-en'), 'to go').verdict).toBe('correct')
  })
  it('accepts alternatives and words with the same meaning', () => {
    expect(checkAnswer(makeCard(w('mother'), 'de-en'), 'mum').verdict).toBe('correct')
    expect(checkAnswer(makeCard(w('big'), 'de-en'), 'tall').verdict).toBe('correct')
    expect(checkAnswer(makeCard(w('right'), 'en-de'), 'rechts').verdict).toBe('correct')
  })
  it('one typo is "almost", nonsense is wrong', () => {
    expect(checkAnswer(makeCard(w('elephant'), 'de-en'), 'elefant').verdict).toBe('almost')
    expect(checkAnswer(makeCard(w('dog'), 'en-de'), 'Katze').verdict).toBe('wrong')
    expect(checkAnswer(makeCard(w('dog'), 'en-de'), '').verdict).toBe('wrong')
  })
  it('picks 10 different cards, filtered by topic', () => {
    const r = pickRound({}, 'Tiere')
    expect(r).toHaveLength(10)
    expect(new Set(r.map((c) => c.word.id)).size).toBe(10)
    expect(r.every((c) => c.word.cat === 'Tiere')).toBe(true)
  })
  it('levels every 10 correct answers', () => {
    expect(vocabLevel(9).level).toBe(0)
    expect(vocabLevel(10).level).toBe(1)
    expect(vocabLevel(25)).toMatchObject({ level: 2, into: 5 })
  })
})
