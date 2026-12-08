/**
 * What the suggestion bar should translate, given the text and caret.
 * Sentence boundaries are the simple keyboard kind: . ! ? and newlines,
 * with a short list of abbreviations so "Mr. Smith" stays one sentence.
 */

export const DELAY_MS = Object.freeze({
  /** Mid-word pause. Long enough to skip "mor" / "morn" while typing. */
  idle: 520,
  /** Space. The word is committed, so the bar can update quickly. */
  boundary: 160,
  /** . ! ? or a line break. The sentence is done. */
  sentence: 100,
});

const ABBREVIATIONS = new Set([
  'mr', 'mrs', 'ms', 'dr', 'prof', 'sr', 'jr', 'st',
  'eg', 'ie', 'sig', 'ecc', 'vs', 'etc',
]);

const WEAK_START = new Set(['you', 'a', 'an', 'the', 'to', 'of', 'for']);

const EMPTY = Object.freeze({
  sentence: '',
  word: null,
  phrase: null,
  pausedPhrase: null,
  wordComplete: false,
  sentenceComplete: false,
});

/**
 * @param {string} text
 * @param {number} [cursor]
 */
export function segment(text, cursor = text.length) {
  const source = String(text ?? '');
  const end = Math.max(0, Math.min(cursor ?? source.length, source.length));
  const upto = source.slice(0, end);
  const parts = splitChunks(upto);
  if (parts.length === 0) return { ...EMPTY };

  let current = parts[parts.length - 1];
  let usedPrevious = false;
  if (!current.trim() && parts.length >= 2) {
    current = parts[parts.length - 2];
    usedPrevious = true;
  }
  if (!current.trim()) return { ...EMPTY };

  const sentence = current.trim().replace(/\s+/g, ' ');
  const sentenceComplete = usedPrevious || /[.!?]\s*$/.test(current);
  const core = sentence.replace(/[.!?]+$/g, '').trim();
  const words = core ? core.split(/\s+/) : [];
  const word = words.length ? words[words.length - 1] : null;
  const wordComplete = Boolean(word) && (usedPrevious || /[\s.!?]$/.test(current));
  const pausedPhrase = pickPhrase(words, core);

  return {
    sentence,
    word,
    phrase: wordComplete ? pausedPhrase : null,
    pausedPhrase,
    wordComplete,
    sentenceComplete,
  };
}

/**
 * Why the latest edit should schedule a translation.
 * `beforeCursor` is the text from the start through the caret.
 * @param {string} beforeCursor
 * @returns {'idle' | 'boundary' | 'sentence'}
 */
export function inputReason(beforeCursor) {
  const value = String(beforeCursor ?? '');
  if (/[.!?\n]\s*$/.test(value)) return 'sentence';
  if (/\s$/.test(value)) return 'boundary';
  return 'idle';
}

/**
 * Requests to send for this pause. Part-words are included only after
 * the idle delay — a space or a period should not translate "morn".
 * @param {ReturnType<typeof segment>} seg
 * @param {'idle' | 'boundary' | 'sentence'} reason
 */
export function jobsFor(seg, reason) {
  const jobs = [];
  const sentence = (seg.sentence || '').trim();
  const core = sentence.replace(/[.!?…]+$/u, '').trim();

  if (isTranslatable(sentence)) {
    jobs.push({ kind: 'sentence', text: sentence });
  }

  const partialOk = reason === 'idle';
  const word = seg.word || '';
  if (
    word &&
    (seg.wordComplete || partialOk) &&
    isTranslatable(word) &&
    word.toLowerCase() !== core.toLowerCase()
  ) {
    jobs.push({ kind: 'word', text: word });
  }

  const phrase = (reason === 'idle' ? seg.pausedPhrase : seg.phrase) || '';
  if (phrase && isTranslatable(phrase) && phrase.toLowerCase() !== core.toLowerCase()) {
    jobs.push({ kind: 'phrase', text: phrase });
  }

  const seen = new Set();
  return jobs.filter((job) => {
    const key = job.text.toLowerCase();
    if (seen.has(key)) return false;
    seen.add(key);
    return true;
  });
}

export function isTranslatable(text) {
  return /\p{L}/u.test(String(text ?? ''));
}

function pickPhrase(words, core) {
  if (words.length < 2) return null;
  let chosen = words.slice(-2);
  if (WEAK_START.has(chosen[0].toLowerCase()) && words.length >= 3) {
    const trigram = words.slice(-3);
    if (trigram.join(' ').length <= 36) chosen = trigram;
  }
  const phrase = chosen.join(' ');
  if (phrase.length > 36) return null;
  if (phrase.toLowerCase() === core.toLowerCase()) return null;
  const sentenceWords = core ? core.split(/\s+/).length : 0;
  if (sentenceWords <= 4 && phrase.split(/\s+/).length >= sentenceWords - 1) return null;
  return phrase;
}

function splitChunks(upto) {
  /** @type {string[]} */
  const parts = [];
  let start = 0;
  for (let i = 0; i < upto.length; i++) {
    const ch = upto[i];
    if (ch === '\n') {
      parts.push(upto.slice(start, i + 1));
      start = i + 1;
      continue;
    }
    if (ch !== '.' && ch !== '!' && ch !== '?') continue;
    if (ch === '.' && isAbbreviationDot(upto.slice(start, i), upto.slice(i))) continue;

    let j = i + 1;
    while (j < upto.length && '.!?'.includes(upto[j])) j++;
    parts.push(upto.slice(start, j));
    start = j;
    i = j - 1;
  }
  if (start < upto.length) parts.push(upto.slice(start));
  return parts;
}

function isAbbreviationDot(before, rest) {
  if (/(?:^|\s)e$/i.test(before) && /^\.g\b/i.test(rest)) return true;
  if (/(?:^|\s)i$/i.test(before) && /^\.e\b/i.test(rest)) return true;
  const token = (before.match(/(\S+)$/)?.[1] || '').replace(/\./g, '').toLowerCase();
  return ABBREVIATIONS.has(token);
}
