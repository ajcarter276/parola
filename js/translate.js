/**
 * No-key translation.
 *
 * MyMemory is the primary service: a GET from the browser, CORS open,
 * no account. Anonymous use is about 5,000 characters per day per IP,
 * and each request must stay under 500 bytes.
 *
 * When that daily limit is used up, a second no-key endpoint answers so
 * the prototype still moves. It is an undocumented Google Translate URL
 * that currently sends Access-Control-Allow-Origin: *. It can disappear.
 * Neither service belongs in the real keyboard — see the README.
 */

const MYMEMORY_URL = 'https://api.mymemory.translated.net/get';
const BACKUP_URL = 'https://translate.googleapis.com/translate_a/single';
const CACHE_KEY = 'parola.translations.v1';
const BLOCK_KEY = 'parola.mymemory-block-until';
const MAX_CACHE = 250;
const MAX_BYTES = 450;
const REQUEST_MS = 8000;

export class TranslateError extends Error {
  /**
   * @param {string} message
   * @param {'quota' | 'offline' | 'timeout' | 'network' | 'bad'} code
   */
  constructor(message, code) {
    super(message);
    this.name = 'TranslateError';
    this.code = code;
  }
}

export function createTranslator(options = {}) {
  const fetchImpl = options.fetch ?? globalThis.fetch.bind(globalThis);
  const storage = options.storage ?? safeLocalStorage();
  const now = options.now ?? (() => Date.now());
  const cache = loadCache(storage);

  function persist() {
    try {
      storage.setItem(CACHE_KEY, JSON.stringify([...cache.entries()].slice(-MAX_CACHE)));
    } catch {
      /* Private mode and full disks can refuse. The bar still works. */
    }
  }

  function remember(key, text) {
    if (cache.has(key)) cache.delete(key);
    cache.set(key, text);
    while (cache.size > MAX_CACHE) {
      const oldest = cache.keys().next().value;
      cache.delete(oldest);
    }
    persist();
  }

  function blockedUntil() {
    const raw = Number(storage.getItem(BLOCK_KEY));
    return Number.isFinite(raw) ? raw : 0;
  }

  function blockMyMemory(ms) {
    const until = now() + ms;
    try {
      storage.setItem(BLOCK_KEY, String(until));
    } catch {
      /* Ignore. */
    }
  }

  return {
    peek(text, from, to) {
      const { key } = prepareQuery(text, from, to);
      return cache.get(key) ?? null;
    },

    usingBackup() {
      return now() < blockedUntil();
    },

    /**
     * @param {string} text
     * @param {'en' | 'it'} from
     * @param {'en' | 'it'} to
     * @param {AbortSignal} [signal]
     */
    async translate(text, from, to, signal) {
      const prepared = prepareQuery(text, from, to);
      if (!prepared.query || !/\p{L}/u.test(prepared.query)) {
        throw new TranslateError("That line couldn't be translated.", 'bad');
      }
      const hit = cache.get(prepared.key);
      if (hit) {
        return {
          text: hit,
          cached: true,
          provider: 'memory',
          truncated: prepared.truncated,
          ms: 0,
        };
      }

      if (typeof navigator !== 'undefined' && navigator.onLine === false) {
        throw new TranslateError("You're offline, so new translations can't load.", 'offline');
      }

      const started = now();
      /** @type {'mymemory' | 'backup'} */
      let provider = 'mymemory';
      let raw;

      const skipPrimary = now() < blockedUntil();
      if (!skipPrimary) {
        try {
          raw = await fromMyMemory(fetchImpl, prepared.query, from, to, signal);
          provider = 'mymemory';
        } catch (error) {
          if (isAbort(error, signal)) throw error;
          if (error instanceof TranslateError && error.code === 'quota') {
            blockMyMemory(error.retryAfterMs ?? 30 * 60 * 1000);
            raw = await fromBackup(fetchImpl, prepared.query, from, to, signal);
            provider = 'backup';
          } else if (error instanceof TranslateError && (error.code === 'network' || error.code === 'timeout')) {
            raw = await fromBackup(fetchImpl, prepared.query, from, to, signal);
            provider = 'backup';
          } else {
            throw error;
          }
        }
      } else {
        raw = await fromBackup(fetchImpl, prepared.query, from, to, signal);
        provider = 'backup';
      }

      // A service sometimes echoes the source. That must not be shown as
      // the other language. Try the service we have not used yet.
      if (sameMeaning(raw, prepared.query)) {
        if (provider === 'mymemory') {
          raw = await fromBackup(fetchImpl, prepared.query, from, to, signal);
          provider = 'backup';
        }
        if (sameMeaning(raw, prepared.query)) {
          throw new TranslateError("That line couldn't be translated.", 'bad');
        }
      }

      const display = matchLeadingCase(prepared.query, raw);
      remember(prepared.key, display);
      return {
        text: display,
        cached: false,
        provider,
        truncated: prepared.truncated,
        ms: Math.max(0, now() - started),
      };
    },
  };
}

export function prepareQuery(text, from, to) {
  const normalized = String(text ?? '').replace(/\s+/g, ' ').trim();
  const clipped = clipTail(normalized, MAX_BYTES);
  return {
    key: `${from}|${to}|${clipped.text}`,
    query: clipped.text,
    truncated: clipped.truncated,
  };
}

/**
 * Keep the tail of a long line. The bytes the person just typed matter
 * more than the start, and MyMemory rejects anything over 500 bytes.
 * @param {string} text
 * @param {number} maxBytes
 */
export function clipTail(text, maxBytes) {
  const enc = new TextEncoder();
  if (enc.encode(text).length <= maxBytes) return { text, truncated: false };

  let lo = 0;
  let hi = text.length;
  while (lo < hi) {
    const mid = (lo + hi) >>> 1;
    if (enc.encode(text.slice(mid)).length > maxBytes) lo = mid + 1;
    else hi = mid;
  }
  let cut = lo;
  if (cut < text.length && /[\uDC00-\uDFFF]/.test(text[cut])) cut += 1;
  const nextSpace = text.indexOf(' ', cut);
  if (nextSpace !== -1 && nextSpace - cut <= 24) {
    const tail = text.slice(nextSpace + 1);
    if (enc.encode(tail).length >= 8) cut = nextSpace + 1;
  }
  return { text: text.slice(cut), truncated: true };
}

/** Mirror the user's capitalization so a gloss matches the message. */
export function matchLeadingCase(source, translated) {
  if (!source || !translated) return translated;
  const first = source.trim()[0];
  if (!first || !/\p{L}/u.test(first)) return translated;
  const head = first === first.toLowerCase()
    ? translated[0].toLowerCase()
    : translated[0].toUpperCase();
  return head + translated.slice(1);
}

export function decodeEntities(value) {
  return String(value).replace(/&(#x?[0-9a-fA-F]+|[a-zA-Z]+);/g, (match, entity) => {
    if (entity[0] === '#') {
      const code = entity[1] === 'x' || entity[1] === 'X'
        ? Number.parseInt(entity.slice(2), 16)
        : Number.parseInt(entity.slice(1), 10);
      return Number.isFinite(code) ? String.fromCodePoint(code) : match;
    }
    const named = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ' };
    return named[entity] ?? match;
  });
}

/**
 * MyMemory's crowd memory sometimes ranks an unrelated public segment
 * above the machine translation. "my family" came back as
 * "intelligente e divertente", with "La mia famiglia" sitting in the
 * matches at quality 0. For a short gloss, that machine candidate is
 * the one a learner should see.
 */
export function readMyMemory(data, query = '') {
  const status = Number(data?.responseStatus);
  const translated = decodeEntities(String(data?.responseData?.translatedText ?? '')).trim();
  const quota = data?.quotaFinished === true
    || status === 429
    || status === 403
    || /MYMEMORY WARNING/i.test(translated)
    || /USED ALL AVAILABLE FREE/i.test(translated);
  if (quota) return new TranslateError('MyMemory limit reached.', 'quota');

  const machine = machineGloss(data, query);
  const text = machine || translated;
  if (!text || /QUERY LENGTH LIMIT EXCEEDED/i.test(text) || (Number.isFinite(status) && status >= 400)) {
    return new TranslateError("That line couldn't be translated.", 'bad');
  }
  return text;
}

function machineGloss(data, query) {
  const wanted = String(query ?? '').trim().toLowerCase();
  const words = wanted.split(/\s+/).filter(Boolean);
  if (!wanted || words.length > 4) return '';
  const matches = Array.isArray(data?.matches) ? data.matches : [];
  const machine = matches.find((match) => {
    const segment = String(match?.segment ?? '').trim().toLowerCase();
    const translation = String(match?.translation ?? '').trim();
    return segment === wanted
      && translation
      && Number(match.quality) === 0
      && Number(match.match) >= 0.8;
  });
  return machine ? decodeEntities(machine.translation).trim() : '';
}

export function readBackup(data) {
  if (!Array.isArray(data) || !Array.isArray(data[0])) {
    throw new TranslateError("That line couldn't be translated.", 'bad');
  }
  const text = data[0]
    .map((part) => (Array.isArray(part) ? String(part[0] ?? '') : ''))
    .join('')
    .trim();
  if (!text) throw new TranslateError("That line couldn't be translated.", 'bad');
  return decodeEntities(text);
}

async function fromMyMemory(fetchImpl, query, from, to, signal) {
  const url = new URL(MYMEMORY_URL);
  url.searchParams.set('q', query);
  url.searchParams.set('langpair', `${from}|${to}`);
  let response;
  try {
    response = await request(fetchImpl, url, signal);
  } catch (error) {
    if (error instanceof TranslateError) throw error;
    throw networkError(error);
  }
  let data = null;
  try {
    data = await response.json();
  } catch {
    data = null;
  }
  const parsed = readMyMemory(data, query);
  if (parsed instanceof TranslateError) {
    if (parsed.code === 'quota') parsed.retryAfterMs = retryAfterMs(response);
    if (!response.ok && parsed.code === 'bad') {
      throw new TranslateError("Couldn't reach the translator. Try again in a moment.", 'network');
    }
    throw parsed;
  }
  if (!response.ok) {
    throw new TranslateError("Couldn't reach the translator. Try again in a moment.", 'network');
  }
  return parsed;
}

async function fromBackup(fetchImpl, query, from, to, signal) {
  const url = new URL(BACKUP_URL);
  url.searchParams.set('client', 'gtx');
  url.searchParams.set('sl', from);
  url.searchParams.set('tl', to);
  url.searchParams.set('dt', 't');
  url.searchParams.set('q', query);
  let response;
  try {
    response = await request(fetchImpl, url, signal);
  } catch (error) {
    if (error instanceof TranslateError) throw error;
    throw networkError(error);
  }
  if (!response.ok) {
    throw new TranslateError("Couldn't reach the translator. Try again in a moment.", 'network');
  }
  let data = null;
  try {
    data = await response.json();
  } catch {
    throw new TranslateError("That line couldn't be translated.", 'bad');
  }
  return readBackup(data);
}

async function request(fetchImpl, url, signal) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort('timeout'), REQUEST_MS);
  const onAbort = () => controller.abort(signal?.reason ?? 'abort');
  if (signal) {
    if (signal.aborted) controller.abort(signal.reason ?? 'abort');
    else signal.addEventListener('abort', onAbort, { once: true });
  }
  try {
    return await fetchImpl(url, {
      signal: controller.signal,
      headers: { Accept: 'application/json' },
    });
  } catch (error) {
    if (signal?.aborted) {
      const abort = new DOMException('Aborted', 'AbortError');
      throw abort;
    }
    if (controller.signal.aborted) {
      throw new TranslateError('The translator is taking too long. Try again in a moment.', 'timeout');
    }
    throw error;
  } finally {
    clearTimeout(timer);
  }
}

function retryAfterMs(response) {
  const header = Number(response.headers?.get?.('retry-after'));
  if (Number.isFinite(header) && header > 0) {
    return Math.min(Math.max(header, 30) * 1000, 24 * 60 * 60 * 1000);
  }
  return 30 * 60 * 1000;
}

function networkError(error) {
  if (typeof navigator !== 'undefined' && navigator.onLine === false) {
    return new TranslateError("You're offline, so new translations can't load.", 'offline');
  }
  if (error instanceof TranslateError) return error;
  return new TranslateError("Couldn't reach the translator. Try again in a moment.", 'network');
}

function sameMeaning(a, b) {
  const norm = (value) => String(value).toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').replace(/\s+/g, ' ').trim();
  const left = norm(a);
  const right = norm(b);
  return Boolean(left) && left === right;
}

function isAbort(error, signal) {
  return signal?.aborted || error?.name === 'AbortError';
}

function loadCache(storage) {
  try {
    const raw = storage.getItem(CACHE_KEY);
    const parsed = raw ? JSON.parse(raw) : [];
    if (!Array.isArray(parsed)) return new Map();
    return new Map(parsed.filter((entry) => Array.isArray(entry) && entry.length === 2).slice(-MAX_CACHE));
  } catch {
    return new Map();
  }
}

function safeLocalStorage() {
  try {
    if (typeof localStorage !== 'undefined') return localStorage;
  } catch {
    /* Ignore. */
  }
  return memoryStorage();
}

function memoryStorage() {
  const data = new Map();
  return {
    getItem: (key) => (data.has(key) ? data.get(key) : null),
    setItem: (key, value) => data.set(key, String(value)),
    removeItem: (key) => data.delete(key),
  };
}
