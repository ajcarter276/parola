# Parola

A phone-browser prototype of an iOS keyboard that shows Italian above the keys while you type. It is here so the interaction can be tried in Safari on an iPhone before anyone commits to an iOS build.

The bar sits where a keyboard's suggestions would: the sentence you're in, the latest word, and a short phrase. Tap the Italian to copy it. The **EN → IT** control swaps the direction.

![Parola on a phone-sized screen, translating “I’m learning Italian for my family” into “Sto imparando l’italiano per la mia famiglia,” with chips for famiglia and la mia famiglia. The bar reports 1.3 seconds.](docs/preview-mobile.png)

## Run it

Any static file server works. Opening `index.html` as a file does not: the page is an ES module, and copy-to-clipboard needs a real origin.

```bash
python3 -m http.server 4173
```

Then open `http://127.0.0.1:4173` and narrow the window to a phone width, or use a phone on the same network.

```bash
npm test
```

`npm test` runs `node --test`. Nothing needs to be installed to use the page.

## Put it on a phone

Deploy it (below), open the URL in Safari, and type the way you would in Messages. Optional: Share → Add to Home Screen. The page uses the safe areas, keeps the type at 17px so focusing the field does not zoom the page, and follows the system light or dark appearance.

Give each line a beat. The bar is not supposed to translate every letter.

## Host it on GitHub Pages

The site is the files at the root of the repository. GitHub Pages publishes the `main` branch, so a push updates the phone URL.

The site is published from this repository:

[https://ajcarter276.github.io/parola/](https://ajcarter276.github.io/parola/)

Source: [github.com/ajcarter276/parola](https://github.com/ajcarter276/parola)

Paths in the page are relative, so it also works in that subpath.

### Deploy on Vercel instead

1. From this folder, run `npx vercel`.
2. When it asks, set the framework to **Other**, leave the build command empty, and use the project root as the output.
3. Open the URL it prints on the iPhone.

`vercel.json` already says there is nothing to install or build.

## How translation works

The browser calls [MyMemory](https://mymemory.translated.net/doc/spec.php) directly. No account and no API key. MyMemory sends `Access-Control-Allow-Origin: *`, so a static page can call it.

Limits that matter here:

- About **5,000 characters per day per network**, counted by IP. A contact email in their `de` parameter raises that to 50,000, but every visitor would then share one pool, so this prototype does not send one.
- **500 bytes per request.** A longer line is clipped to the end, which is the part just typed, and the bar says so.
- This network hit **HTTP 429** during testing (`MYMEMORY WARNING: YOU USED ALL AVAILABLE FREE TRANSLATIONS FOR TODAY`). The page remembers that and, until the retry window passes, asks a second no-key endpoint instead: Google's undocumented `translate.googleapis.com/translate_a/single?client=gtx` URL, which currently allows browser calls. It can disappear or start refusing. When it is in use, the page says the daily limit was used up on this network. On a phone, MyMemory's quota is that phone's network, not the quota of whoever hosted the page.

MyMemory mixes a public translation memory with machine translation, and the memory can be wrong. For **my family** the top hit was **intelligente e divertente**, while **La mia famiglia** was sitting further down the list as the machine candidate. For a gloss of four words or fewer, Parola prefers that machine candidate when it is present. Longer lines keep MyMemory's top result. The backup translator is used when MyMemory is out of quota, unreachable, or only echoes the line you typed. An echoed line is not shown as the other language.

Repeats are saved in `localStorage` on the phone (a few hundred recent lines). The bar then says **Already translated** and does not spend quota.

What you type leaves the phone. Nothing is stored on a server this project runs, because it doesn't run one.

## What this is worth knowing for the iOS keyboard

These are the things the prototype made obvious. The timings below are from a desktop Chrome window at 390×844, not from an iPhone.

**A pause, not every letter.** Translating `morn` on the way to `morning` is noise, and it spends the daily quota. Parola waits **520ms** after the last letter inside a word, **160ms** after a space, and **100ms** after `.`, `!`, `?`, or a newline. Typing `Good morning` at a normal pace sent **no requests while the keys were going down**, then two after the pause: the whole line, and `morning`. A third request goes out for a short trailing phrase when there is one (`my family` on the line in the screenshot).

**The wait is the network, plus that pause.** Tapping the sample line (no typing delay) came back in about **0.4s to 1.6s** depending on whether MyMemory answered or had to fail over. A line you actually type adds the 520ms on top, so the Italian often arrives around one to two seconds after the last key. A suggestion bar wants to feel closer to a tenth of a second. On-device translation is the architecture that can get there. A server round trip will not.

**Do not leave the previous Italian on screen.** When the English changes, the bar echoes what you just typed, in the quieter color, until the new translation arrives. Showing the old Italian next to the new English teaches the wrong pair. Once a line is cached, the swap is immediate, which is the feeling the real bar should have for anything said often (`buongiorno`, `come stai`).

**The bar in this prototype is too tall to ship.** Language label, up to two lines of the sentence, and two chips is enough to learn from, and it is much taller than the single row iOS puts above the keys. Decide after using it: one line for the sentence, with the latest word drawn so it can be read on its own, is probably the version that can live above a keyboard. The separate phrase chip is the part to drop first if the row has to get short. `la mia famiglia` under `famiglia` was the useful extra; a third chip would not be.

**Tap means copy here, and insert there.** Safari cannot inject text into Messages. The keyboard should insert the Italian, or replace the last word or phrase, on the same tap.

**Trust the input event, including autocorrect.** iOS often rewrites the last word after the space. Parola listens to `input`, not `keydown`, and it ignores a composition session until the accented character is committed. The real keyboard should do the same, or it will translate the spelling from before the correction.

**Sentence boundaries are naive.** Split on `.` `!` `?` and newlines, with a small abbreviation list (`Mr.`, `e.g.`, `sig.`). `3.14`, ellipses, and Italian quotations will still split in the wrong place. Worth a real segmenter before the keyboard ships. The bar translates the sentence at the caret, not the whole message.

**Quota makes a hosted translator a bad daily driver.** Three short strings per pause, a few hundred words of curious typing, and a household on one Wi-Fi is sharing 5,000 characters. Fine for an afternoon of trying the idea. Not fine for family messages.

**The real path is Apple's on-device Translation framework.** `TranslationSession` (iOS 18 and later) translates on the phone. Apple's documentation says the text stays on device; what they collect is usage such as the app id and the language pair, not the words. For a keyboard extension, which does not have a SwiftUI screen of its own to host the download sheet, the call that fits is `TranslationSession(installedSource:target:)` once English and Italian are installed. The containing app should request the download with `translationTask`, and the keyboard should say so if the languages are missing. On newer SDKs (iOS 26.4) the session can prefer `lowLatency` over `highFidelity`. A suggestion bar wants the low-latency strategy. Keyboard extensions also get a much smaller memory budget than an app and cannot use the network unless the person turns on Full Access, which is the wrong trade for family messages. Use the system model. Do not ship one, and do not send the message to MyMemory.

This was not run on a device. There is no Mac in this setup, which is the point of the prototype.

## Native iOS proof of concept

The Xcode project lives in [`ios/`](ios/). It is a host app plus a custom keyboard extension. The web prototype above is unchanged.

See [`ios/README.md`](ios/README.md) for how translation works in the keyboard, Simulator limits, and TestFlight steps.

## Layout

| File | Role |
| --- | --- |
| `index.html` | The page |
| `styles.css` | iOS-ish light and dark UI |
| `js/app.js` | The bar, debounce, copy, direction swap |
| `js/segment.js` | Current sentence, word, and phrase |
| `js/translate.js` | MyMemory, the backup, and the on-phone cache |
| `tests/` | The segmenter and the translator, without a network |
