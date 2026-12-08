import assert from 'node:assert/strict';
import test from 'node:test';
import {
  clipTail,
  createTranslator,
  decodeEntities,
  matchLeadingCase,
  readBackup,
  readMyMemory,
} from '../js/translate.js';

function memoryStorage() {
  const data = new Map();
  return {
    getItem: (key) => (data.has(key) ? data.get(key) : null),
    setItem: (key, value) => data.set(key, String(value)),
    removeItem: (key) => data.delete(key),
  };
}

function jsonResponse(body, status = 200, headers = {}) {
  return {
    ok: status >= 200 && status < 300,
    status,
    headers: { get: (name) => headers[name.toLowerCase()] ?? null },
    json: async () => body,
  };
}

test('html entities from MyMemory become characters', () => {
  assert.equal(decodeEntities("l&#39;italiano"), "l'italiano");
  assert.equal(readMyMemory({
    responseStatus: 200,
    responseData: { translatedText: 'l&#39;italiano' },
  }), "l'italiano");
});

test('a short gloss prefers the machine candidate over a bad public memory hit', () => {
  const text = readMyMemory({
    responseStatus: 200,
    responseData: { translatedText: 'intelligente e divertente', match: 1 },
    matches: [
      { segment: 'my family', translation: 'intelligente e divertente', quality: 74, match: 1 },
      { segment: 'my family', translation: 'Noj ho animali domestici ma ne vorrei tanto uno', quality: '100', match: 0.98 },
      { segment: 'My family', translation: 'La mia famiglia', quality: 0, match: 0.98 },
    ],
  }, 'my family');
  assert.equal(text, 'La mia famiglia');
});

test('a longer sentence keeps MyMemory’s top translation', () => {
  const text = readMyMemory({
    responseStatus: 200,
    responseData: { translatedText: "Sto imparando l'italiano per la mia famiglia", match: 0.85 },
    matches: [
      { segment: "I'm learning Italian for my family", translation: 'Qualcosa di sbagliato', quality: 0, match: 1 },
    ],
  }, "I'm learning Italian for my family");
  assert.equal(text, "Sto imparando l'italiano per la mia famiglia");
});

test('a quota warning is not treated as a translation', () => {
  const result = readMyMemory({
    responseStatus: 429,
    quotaFinished: true,
    responseData: {
      translatedText: 'MYMEMORY WARNING: YOU USED ALL AVAILABLE FREE TRANSLATIONS FOR TODAY.',
    },
  });
  assert.equal(result.code, 'quota');
});

test('backup payload joins sentence parts', () => {
  const text = readBackup([[
    ["Sto imparando l'italiano", "I am learning Italian", null],
    [' per la mia famiglia', ' for my family', null],
  ]]);
  assert.equal(text, "Sto imparando l'italiano per la mia famiglia");
});

test('leading case follows the source', () => {
  assert.equal(matchLeadingCase('morning', 'Mattina'), 'mattina');
  assert.equal(matchLeadingCase('Good morning', 'buongiorno'), 'Buongiorno');
  assert.equal(matchLeadingCase('I am', 'sto'), 'Sto');
});

test('long lines keep the tail and do not split a word when one is close', () => {
  const text = `${'a'.repeat(20)} ${'b'.repeat(500)}`;
  const clipped = clipTail(text, 40);
  assert.equal(clipped.truncated, true);
  assert.ok(clipped.text.startsWith('b'));
  assert.ok(new TextEncoder().encode(clipped.text).length <= 40);
});

test('MyMemory result is cached and a warning falls back without showing the warning', async () => {
  const calls = [];
  const storage = memoryStorage();
  const fetchImpl = async (url) => {
    const href = String(url);
    calls.push(href);
    if (href.includes('mymemory')) {
      return jsonResponse({
        responseStatus: 429,
        quotaFinished: true,
        responseData: { translatedText: 'MYMEMORY WARNING: YOU USED ALL AVAILABLE FREE TRANSLATIONS FOR TODAY.' },
      }, 429, { 'retry-after': '120' });
    }
    return jsonResponse([[['Ciao', 'Hello']]]);
  };

  const translator = createTranslator({ fetch: fetchImpl, storage, now: () => 1_000 });
  const first = await translator.translate('Hello', 'en', 'it');
  assert.equal(first.text, 'Ciao');
  assert.equal(first.provider, 'backup');
  assert.equal(calls.length, 2);

  calls.length = 0;
  const second = await translator.translate('Hello', 'en', 'it');
  assert.equal(second.cached, true);
  assert.equal(second.provider, 'memory');
  assert.equal(calls.length, 0);

  const again = createTranslator({ fetch: fetchImpl, storage, now: () => 2_000 });
  calls.length = 0;
  const third = await again.translate('morning', 'en', 'it');
  assert.equal(third.text, 'ciao');
  assert.equal(third.provider, 'backup');
  assert.equal(calls.some((href) => href.includes('mymemory')), false);
  assert.equal(calls.length, 1);
});

test('an echoed source is not shown as the translation', async () => {
  const calls = [];
  const fetchImpl = async (url) => {
    const href = String(url);
    calls.push(href);
    if (href.includes('mymemory')) {
      return jsonResponse({
        responseStatus: 200,
        responseData: { translatedText: 'Come stai?', match: 1 },
      });
    }
    return jsonResponse([[['How are you?', 'Come stai?']]]);
  };
  const translator = createTranslator({ fetch: fetchImpl, storage: memoryStorage(), now: () => 0 });
  const result = await translator.translate('Come stai?', 'it', 'en');
  assert.equal(result.text, 'How are you?');
  assert.equal(result.provider, 'backup');
  assert.equal(calls.length, 2);
});

test('a normal MyMemory translation is used and cased', async () => {
  const fetchImpl = async (url) => {
    assert.match(String(url), /langpair=en%7Cit|langpair=en\|it/);
    return jsonResponse({
      responseStatus: 200,
      quotaFinished: false,
      responseData: { translatedText: 'Mattina', match: 1 },
    });
  };
  const translator = createTranslator({
    fetch: fetchImpl,
    storage: memoryStorage(),
    now: () => 0,
  });
  const result = await translator.translate('morning', 'en', 'it');
  assert.equal(result.text, 'mattina');
  assert.equal(result.provider, 'mymemory');
});
