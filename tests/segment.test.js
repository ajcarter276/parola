import assert from 'node:assert/strict';
import test from 'node:test';
import { DELAY_MS, inputReason, jobsFor, segment } from '../js/segment.js';

test('empty text has nothing to translate', () => {
  assert.deepEqual(segment(''), {
    sentence: '',
    word: null,
    phrase: null,
    pausedPhrase: null,
    wordComplete: false,
    sentenceComplete: false,
  });
});

test('a word still being typed is not treated as finished', () => {
  const seg = segment('Hello');
  assert.equal(seg.sentence, 'Hello');
  assert.equal(seg.word, 'Hello');
  assert.equal(seg.phrase, null);
  assert.equal(seg.wordComplete, false);
});

test('a space commits the word', () => {
  const seg = segment('Hello ');
  assert.equal(seg.word, 'Hello');
  assert.equal(seg.wordComplete, true);
  assert.equal(seg.sentenceComplete, false);
});

test('the current sentence stops at the previous terminator', () => {
  const seg = segment('Good morning. How are you');
  assert.equal(seg.sentence, 'How are you');
  assert.equal(seg.word, 'you');
  assert.equal(seg.wordComplete, false);
  assert.equal(seg.phrase, null);
});

test('space after a period keeps the finished sentence on screen', () => {
  const seg = segment('Good morning. ');
  assert.equal(seg.sentence, 'Good morning.');
  assert.equal(seg.sentenceComplete, true);
  assert.equal(seg.word, 'morning');
  assert.equal(seg.wordComplete, true);
});

test('a finished question is its own sentence', () => {
  const seg = segment('How are you?');
  assert.equal(seg.sentence, 'How are you?');
  assert.equal(seg.sentenceComplete, true);
  assert.equal(seg.word, 'you');
  assert.equal(seg.phrase, null);
});

test('caret in the middle uses the sentence under the caret', () => {
  const text = 'Good morning. See you tomorrow.';
  const seg = segment(text, 'Good morning.'.length);
  assert.equal(seg.sentence, 'Good morning.');
});

test('newlines start a new line to translate', () => {
  const seg = segment('Buongiorno\nCome stai');
  assert.equal(seg.sentence, 'Come stai');
});

test('Mr. Smith stays one sentence', () => {
  const seg = segment('Ask Mr. Smith tomorrow.');
  assert.equal(seg.sentence, 'Ask Mr. Smith tomorrow.');
});

test('e.g. does not end the sentence', () => {
  const seg = segment('Bring fruit, e.g. pears.');
  assert.equal(seg.sentence, 'Bring fruit, e.g. pears.');
});

test('a trailing collocation is the phrase, not a weak bigram', () => {
  const seg = segment('I will see you tomorrow ');
  assert.equal(seg.word, 'tomorrow');
  assert.equal(seg.phrase, 'see you tomorrow');
});

test('good morning inside a longer line is the phrase', () => {
  const seg = segment("I'm learning Italian and I said good morning ");
  assert.equal(seg.phrase, 'good morning');
});

test('my family is the phrase on the heritage sentence', () => {
  const seg = segment("I'm learning Italian for my family.");
  assert.equal(seg.sentence, "I'm learning Italian for my family.");
  assert.equal(seg.word, 'family');
  assert.equal(seg.phrase, 'my family');
});

test('a pause can translate the phrase before a trailing space', () => {
  const seg = segment("I'm learning Italian for my family");
  assert.equal(seg.wordComplete, false);
  assert.equal(seg.phrase, null);
  assert.equal(seg.pausedPhrase, 'my family');
  const kinds = jobsFor(seg, 'idle').map((job) => `${job.kind}:${job.text}`);
  assert.ok(kinds.includes('phrase:my family'));
  assert.ok(kinds.includes('word:family'));
});

test('input reason follows the last character', () => {
  assert.equal(inputReason('Hello'), 'idle');
  assert.equal(inputReason('Hello '), 'boundary');
  assert.equal(inputReason('Hello.'), 'sentence');
  assert.equal(inputReason('Hello. '), 'sentence');
  assert.equal(inputReason('Hello\n'), 'sentence');
  assert.equal(inputReason('Hi! How '), 'boundary');
});

test('idle waits longer than a committed word, which waits longer than a finished sentence', () => {
  assert.ok(DELAY_MS.idle > DELAY_MS.boundary);
  assert.ok(DELAY_MS.boundary > DELAY_MS.sentence);
  assert.equal(DELAY_MS.idle, 520);
  assert.equal(DELAY_MS.boundary, 160);
  assert.equal(DELAY_MS.sentence, 100);
});

test('a partial word is not requested until the idle pause', () => {
  const typing = segment('I will see you tomor');
  const idle = jobsFor(typing, 'idle').map((job) => job.kind);
  const boundary = jobsFor(segment('I will see you '), 'boundary').map((job) => job.text);
  assert.ok(idle.includes('word'));
  assert.equal(jobsFor(typing, 'boundary').some((job) => job.text === 'tomor'), false);
  assert.ok(boundary.includes('you'));
  assert.equal(boundary.includes('tomor'), false);
});

test('the word is not requested again when it is the whole sentence', () => {
  const jobs = jobsFor(segment('Hello'), 'idle');
  assert.deepEqual(jobs.map((job) => job.kind), ['sentence']);
});

test('symbols alone are not translated', () => {
  assert.deepEqual(jobsFor(segment('...'), 'sentence'), []);
});
