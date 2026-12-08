import { DELAY_MS, inputReason, jobsFor, segment } from './segment.js';
import { TranslateError, createTranslator } from './translate.js';

const translator = createTranslator();
const DIR_KEY = 'parola.dir';
const DRAFT_KEY = 'parola.draft';

const EXAMPLES = {
  'en-it': [
    'Good morning',
    'See you tomorrow',
    'How are you?',
    "I'm learning Italian for my family",
  ],
  'it-en': [
    'Buongiorno',
    'Ci vediamo domani',
    'Come stai?',
    "Sto imparando l'italiano per la mia famiglia",
  ],
};

const COPY = {
  'en-it': {
    headline: 'Italian as you type',
    lede: 'Type the way you would in a message. The bar above the field is where a keyboard puts suggestions: the sentence you’re on, the latest word, and a short phrase. Tap the Italian to copy it.',
    placeholder: 'Type in English',
    empty: 'Italian shows up here',
    fieldLabel: 'Message in English',
    sourceName: 'English',
    targetName: 'Italian',
    swap: 'EN → IT',
    swapLabel: 'Translation direction, English to Italian. Activate to swap.',
    note: 'What you type is sent to MyMemory, a free translator with no account. Each network gets about 5,000 characters a day. If that runs out, a backup translator answers. A finished keyboard can translate on the iPhone and keep the words there.',
    noteBackup: 'MyMemory’s daily limit is used up on this network, so a backup translator is answering. On a phone, that limit is counted separately. The real keyboard should still translate on the device.',
    wordLegend: 'Latest word',
    phraseLegend: 'Latest phrase',
  },
  'it-en': {
    headline: 'English as you type',
    lede: 'Type in Italian. The bar above the field shows English for the sentence you’re on, the latest word, and a short phrase. Tap the English to copy it.',
    placeholder: 'Scrivi in italiano',
    empty: 'English shows up here',
    fieldLabel: 'Messaggio in italiano',
    sourceName: 'Italian',
    targetName: 'English',
    swap: 'IT → EN',
    swapLabel: 'Translation direction, Italian to English. Activate to swap.',
    note: 'What you type is sent to MyMemory, a free translator with no account. Each network gets about 5,000 characters a day. If that runs out, a backup translator answers. A finished keyboard can translate on the iPhone and keep the words there.',
    noteBackup: 'MyMemory’s daily limit is used up on this network, so a backup translator is answering. On a phone, that limit is counted separately. The real keyboard should still translate on the device.',
    wordLegend: 'Ultima parola',
    phraseLegend: 'Ultima frase',
  },
};

const nav = document.querySelector('#nav');
const main = document.querySelector('#main');
const headline = document.querySelector('#headline');
const lede = document.querySelector('#lede');
const note = document.querySelector('#note');
const examples = document.querySelector('#examples');
const swapBtn = document.querySelector('#swap');
const langLabel = document.querySelector('#lang-label');
const sentenceBtn = document.querySelector('#sentence-btn');
const sentenceText = document.querySelector('#sentence-text');
const copySlot = document.querySelector('#copy-slot');
const statusEl = document.querySelector('#status');
const candidates = document.querySelector('#candidates');
const wordBtn = document.querySelector('#word-btn');
const wordTarget = document.querySelector('#word-target');
const wordSource = document.querySelector('#word-source');
const phraseBtn = document.querySelector('#phrase-btn');
const phraseTarget = document.querySelector('#phrase-target');
const phraseSource = document.querySelector('#phrase-source');
const fieldLabel = document.querySelector('#field-label');
const field = document.querySelector('#field');
const live = document.querySelector('#live');

let dir = 'en-it';
let generation = 0;
let controller = null;
let timer = 0;
let ignoreCaretUntil = 0;
let lastValue = '';
let composing = false;
let currentSeg = segment('');
let announced = '';
let pendingPhrase = null;
const copied = { slot: '', text: '', until: 0 };
const translations = { sentence: null, word: null, phrase: null };
let status = { text: '', error: false };

swapBtn.addEventListener('click', () => {
  dir = dir === 'en-it' ? 'it-en' : 'en-it';
  try {
    localStorage.setItem(DIR_KEY, dir);
  } catch {
    /* Ignore. */
  }
  translations.sentence = null;
  translations.word = null;
  translations.phrase = null;
  renderExamples();
  const before = field.value.slice(0, field.selectionStart ?? field.value.length);
  schedule(inputReason(before), 0);
});

sentenceBtn.addEventListener('click', () => {
  const text = copyableText('sentence');
  if (text) void copyText(text, 'sentence');
});
wordBtn.addEventListener('click', () => {
  const text = copyableText('word');
  if (text) void copyText(text, 'word');
});
phraseBtn.addEventListener('click', () => {
  const text = copyableText('phrase');
  if (text) void copyText(text, 'phrase');
});

field.addEventListener('compositionstart', () => {
  composing = true;
  window.clearTimeout(timer);
});

field.addEventListener('compositionend', () => {
  composing = false;
  handleEdit();
});

field.addEventListener('input', () => {
  if (composing) {
    currentSeg = segment(field.value, caret());
    render();
    return;
  }
  handleEdit();
});

document.addEventListener('selectionchange', () => {
  if (document.activeElement !== field) return;
  if (Date.now() < ignoreCaretUntil) return;
  if (field.value !== lastValue) return;
  schedule('idle');
});

main.addEventListener('scroll', () => {
  nav.classList.toggle('is-scrolled', main.scrollTop > 2);
}, { passive: true });

bindViewport();
restore();
renderExamples();
autosize();
if (field.value.trim()) schedule(inputReason(field.value), 0);
else render();

function handleEdit() {
  ignoreCaretUntil = Date.now() + 80;
  lastValue = field.value;
  persistDraft();
  autosize();
  schedule(inputReason(field.value.slice(0, caret())));
}

function schedule(reason, delay = DELAY_MS[reason] ?? DELAY_MS.idle) {
  window.clearTimeout(timer);
  controller?.abort();
  generation += 1;
  const scheduledGen = generation;
  currentSeg = segment(field.value, caret());
  pendingPhrase = null;
  if (translations.sentence?.query !== currentSeg.sentence) translations.sentence = null;
  if (translations.word?.query !== currentSeg.word) translations.word = null;
  const phraseShown = currentSeg.phrase || currentSeg.pausedPhrase;
  if (translations.phrase?.query !== phraseShown) translations.phrase = null;
  status = { text: '', error: false };
  render();
  timer = window.setTimeout(() => {
    if (scheduledGen !== generation) return;
    void run(reason, scheduledGen);
  }, delay);
}

async function run(reason, gen) {
  controller?.abort();
  controller = new AbortController();
  const { signal } = controller;
  const seg = segment(field.value, caret());
  currentSeg = seg;
  const { from, to } = languages();
  const needed = jobsFor(seg, reason);
  pendingPhrase = needed.find((job) => job.kind === 'phrase')?.text ?? null;
  const jobs = needed.filter((job) => !translator.peek(job.text, from, to));
  if (jobs.length === 0) {
    status = needed.length
      ? { text: 'Already translated', error: false }
      : { text: '', error: false };
    render();
    return;
  }

  status = { text: 'Translating…', error: false };
  render();

  const settled = await Promise.all(jobs.map(async (job) => {
    try {
      const result = await translator.translate(job.text, from, to, signal);
      if (gen !== generation) return null;
      translations[job.kind] = { query: job.text, ...result };
      if (job.kind === 'sentence') {
        status = { text: timingLine([{ ...result, kind: 'sentence' }]), error: false };
      }
      render();
      return { kind: job.kind, ...result };
    } catch (error) {
      if (gen !== generation || signal.aborted || error?.name === 'AbortError') return null;
      return { error };
    }
  }));

  if (gen !== generation) return;
  const errors = settled.filter((item) => item?.error);
  const oks = settled.filter((item) => item && !item.error);
  if (errors.length && oks.length === 0) {
    status = { text: messageFor(errors[0].error), error: true };
  } else if (oks.length) {
    status = { text: timingLine(oks), error: false };
  } else {
    status = { text: '', error: false };
  }
  render();
}

function render() {
  const ui = COPY[dir];
  const { from, to } = languages();
  headline.textContent = ui.headline;
  lede.textContent = ui.lede;
  note.textContent = translator.usingBackup() ? ui.noteBackup : ui.note;
  field.placeholder = ui.placeholder;
  field.lang = from === 'it' ? 'it' : 'en';
  fieldLabel.textContent = ui.fieldLabel;
  swapBtn.textContent = ui.swap;
  swapBtn.setAttribute('aria-label', ui.swapLabel);

  const sentenceQuery = currentSeg.sentence;
  const sentenceReady = readyText('sentence', sentenceQuery);
  if (!sentenceQuery) {
    setSentence(ui.empty, true, '');
    langLabel.textContent = ui.targetName;
  } else if (sentenceReady) {
    setSentence(sentenceReady, false, sentenceReady);
    langLabel.textContent = ui.targetName;
    if (sentenceReady !== announced) {
      announced = sentenceReady;
      live.textContent = `${ui.targetName}: ${sentenceReady}`;
    }
  } else {
    setSentence(sentenceQuery, true, '');
    langLabel.textContent = ui.sourceName;
  }

  const word = distinctWord();
  const phrase = phraseQuery();
  const legend = !currentSeg.sentence;
  const showWord = legend || Boolean(word);
  const showPhrase = legend || Boolean(phrase);
  candidates.hidden = !showWord && !showPhrase;
  candidates.classList.toggle('is-single', showWord !== showPhrase);
  wordBtn.hidden = !showWord;
  phraseBtn.hidden = !showPhrase;
  if (showWord) {
    renderChip('word', word, wordBtn, wordTarget, wordSource, ui.wordLegend, to, from);
  }
  if (showPhrase) {
    renderChip('phrase', phrase, phraseBtn, phraseTarget, phraseSource, ui.phraseLegend, to, from);
  }

  statusEl.hidden = !status.text;
  statusEl.textContent = status.text;
  statusEl.classList.toggle('is-error', status.error);
}

function renderChip(kind, source, button, targetEl, sourceEl, legend, to, from) {
  const ready = readyText(kind, source);
  const copied = Boolean(ready) && justCopied(kind, ready);
  button.classList.toggle('is-copied', Boolean(copied));
  button.classList.toggle('is-waiting', Boolean(source) && !ready);
  if (!source) {
    targetEl.textContent = '—';
    sourceEl.textContent = legend;
    button.lang = to;
    button.setAttribute('aria-disabled', 'true');
    button.setAttribute('aria-label', legend);
    return;
  }
  sourceEl.textContent = copied ? 'Copied' : source;
  if (ready) {
    targetEl.textContent = ready;
    button.lang = to;
    button.setAttribute('aria-disabled', 'false');
    button.setAttribute('aria-label', `Copy translation for ${source}: ${ready}`);
    return;
  }
  targetEl.textContent = '…';
  button.lang = from;
  button.setAttribute('aria-disabled', 'true');
  button.setAttribute('aria-label', `Waiting to translate ${source}`);
}

function setSentence(text, echo, copyText) {
  const copied = Boolean(copyText) && justCopied('sentence', copyText);
  sentenceText.textContent = text;
  sentenceText.lang = echo ? languages().from : languages().to;
  sentenceBtn.classList.toggle('is-echo', echo);
  sentenceBtn.classList.toggle('is-empty', !currentSeg.sentence);
  sentenceBtn.classList.toggle('is-copied', copied);
  copySlot.hidden = !copyText;
  if (copyText) {
    sentenceBtn.setAttribute('aria-disabled', 'false');
    sentenceBtn.setAttribute('aria-label', copied ? 'Copied' : `Copy translation: ${copyText}`);
    return;
  }
  sentenceBtn.setAttribute('aria-disabled', 'true');
  sentenceBtn.setAttribute('aria-label', currentSeg.sentence ? 'Waiting for translation' : 'Translation');
}

function distinctWord() {
  if (!currentSeg.word) return null;
  const core = currentSeg.sentence.replace(/[.!?…]+$/gu, '').trim();
  if (currentSeg.word.toLowerCase() === core.toLowerCase()) return null;
  return currentSeg.word;
}

function phraseQuery() {
  if (currentSeg.phrase) return currentSeg.phrase;
  const paused = currentSeg.pausedPhrase;
  if (!paused) return null;
  if (pendingPhrase === paused || translations.phrase?.query === paused) return paused;
  const { from, to } = languages();
  if (translator.peek(paused, from, to)) return paused;
  return null;
}

function readyText(kind, query) {
  if (!query) return null;
  const { from, to } = languages();
  return translator.peek(query, from, to)
    || (translations[kind]?.query === query ? translations[kind].text : null);
}

function copyableText(kind) {
  if (kind === 'sentence') return currentSeg.sentence ? readyText('sentence', currentSeg.sentence) : null;
  if (kind === 'word') {
    const word = distinctWord();
    return word ? readyText('word', word) : null;
  }
  return currentSeg.phrase ? readyText('phrase', currentSeg.phrase) : null;
}

function timingLine(oks) {
  const slowest = Math.max(...oks.map((item) => item.ms || 0));
  const backup = oks.some((item) => item.provider === 'backup') || translator.usingBackup();
  const parts = [];
  if (backup) parts.push('Backup translator');
  if (translations.sentence?.truncated && translations.sentence.query === currentSeg.sentence) {
    parts.push('End of a long line');
  }
  if (slowest >= 100) parts.push(`${(slowest / 1000).toFixed(1)}s`);
  return parts.join(' · ');
}

function messageFor(error) {
  if (error instanceof TranslateError) {
    if (error.code === 'offline') return "You're offline, so new translations can't load.";
    if (error.code === 'timeout') return 'The translator is taking too long. Try again in a moment.';
    if (error.code === 'quota') return 'The free translation limit is used up for today.';
    if (error.code === 'bad') return "That line couldn't be translated.";
  }
  return "Couldn't reach the translator. Try again in a moment.";
}

async function copyText(text, which) {
  try {
    if (navigator.clipboard?.writeText) await navigator.clipboard.writeText(text);
    else fallbackCopy(text);
  } catch {
    try {
      fallbackCopy(text);
    } catch {
      status = { text: 'Couldn’t copy. Select the text and copy it.', error: true };
      render();
      return;
    }
  }
  copied.slot = which;
  copied.text = text;
  copied.until = Date.now() + 1400;
  render();
  window.setTimeout(render, 1450);
}

function justCopied(slot, text) {
  return copied.slot === slot && copied.text === text && Date.now() < copied.until;
}

function fallbackCopy(text) {
  const area = document.createElement('textarea');
  area.value = text;
  area.setAttribute('readonly', '');
  area.style.position = 'fixed';
  area.style.top = '0';
  area.style.left = '0';
  area.style.fontSize = '16px';
  document.body.appendChild(area);
  area.focus();
  area.select();
  area.setSelectionRange(0, text.length);
  const ok = document.execCommand('copy');
  area.remove();
  if (!ok) throw new Error('copy');
}

function renderExamples() {
  examples.replaceChildren();
  for (const line of EXAMPLES[dir]) {
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = line;
    button.addEventListener('click', () => {
      field.value = line;
      field.selectionStart = field.selectionEnd = line.length;
      lastValue = line;
      persistDraft();
      autosize();
      ignoreCaretUntil = Date.now() + 80;
      schedule(inputReason(line), 0);
    });
    examples.appendChild(button);
  }
}

function restore() {
  try {
    const savedDir = localStorage.getItem(DIR_KEY);
    if (savedDir === 'en-it' || savedDir === 'it-en') dir = savedDir;
    const draft = localStorage.getItem(DRAFT_KEY);
    if (draft) {
      field.value = draft;
      lastValue = draft;
    }
  } catch {
    /* Ignore. */
  }
}

function persistDraft() {
  try {
    localStorage.setItem(DRAFT_KEY, field.value.slice(0, 4000));
  } catch {
    /* Ignore. */
  }
}

function autosize() {
  field.style.height = 'auto';
  field.style.height = `${Math.min(field.scrollHeight, 120)}px`;
}

function caret() {
  return field.selectionStart ?? field.value.length;
}

function languages() {
  const [from, to] = dir.split('-');
  return { from, to };
}

function bindViewport() {
  const viewport = window.visualViewport;
  if (!viewport) return;
  const sync = () => {
    document.documentElement.style.setProperty('--vv-top', `${viewport.offsetTop}px`);
    document.documentElement.style.setProperty('--vv-height', `${viewport.height}px`);
  };
  viewport.addEventListener('resize', sync);
  viewport.addEventListener('scroll', sync);
  sync();
}
