# Reference

Every method of the PlotWeaver Dart and Flutter library. All methods return futures.

File arguments take an `AudioFile(bytes, filename: 'name.wav')`. Read the bytes from a file, a recorder or a picker.

## Client

```dart
final client = PlotWeaver(apiKey: ..., token: ..., baseUrl: ..., timeout: ..., maxRetries: ..., httpClient: ...);
```

| Option | Default | |
|---|---|---|
| `apiKey` | | Your `pw_prod_...` key. On your server only. |
| `token` | | In an app: a client token string, or a `Future<String> Function()` that fetches one from your backend. A function is called again shortly before each token expires, and once more if a request is refused as expired. |
| `baseUrl` | `https://api.plotweaver.app/v1` | |
| `timeout` | 120 seconds | Per request. |
| `maxRetries` | `2` | Retries for busy engines (429, 502, 503, 504) and network errors. |
| `httpClient` | | Your own `http.Client`. |
| `defaultHeaders` | | Extra headers on every request. |
| `dangerouslyAllowBrowser` | `false` | On the web, allow an API key instead of a token. Only behind your own proxy. |

Call `client.close()` when you are done, unless you passed your own `httpClient`.

## Speech

### `speech.create({text, language, voiceId, model, mode, fast, normalize}) -> Speech`

Generate speech as a WAV file.

| Parameter | | |
|---|---|---|
| `text` | required | |
| `language` | required | A code (`yo`, `ha`, `ig`, `pcm`, `en`, `sw`...) or a name. |
| `voiceId` | | A built-in voice (`aderonke`, `maryam`, `chinwe`...) or one of your cloned voices. |
| `model` | | `storm-v1`, `storm-gust`, `storm-v3` or `storm-ensemble`. Normally the API picks. |
| `mode` | | `quality` or `speed`. |
| `fast` | `false` | Skip quality retries for lower latency. |
| `normalize` | `true` | Write numbers, money and dates as words first. |

`Speech` has `data` (WAV bytes), `duration`, `model`, `voice`, `language`, `characters`, `crossLingual`, `overflow` and `requestId`.

### `speech.stream({...}) -> SpeechStream`

The same parameters as `create`, for the five Nigerian languages. `SpeechStream.chunks` is a stream of 24 kHz 16-bit mono PCM; `toWav()` collects it into a WAV file.

### `speech.clone({text, language, referenceAudio, referenceText, model, fast, normalize}) -> Speech`

Speak in a voice cloned from a 4 to 10 second clip, for this one request. `referenceText` is required for languages outside Nigeria. Needs the `voice_cloning` scope with a token.

## Voices

### `voices.list({language, type}) -> List<Voice>`

Voices that can speak `language` (native speakers first), or all. `type` is `builtin` or `cloned`. Each `Voice` has `voiceId`, `name`, `gender`, `nativeLanguages`, `languages`, `crossLingual`, `sampleUrl` and `samples`.

### `voices.get(voiceId) -> Voice`

### `voices.clone({name, language, file, referenceText, description, consentPromptId, rightsConfirmed}) -> ClonedVoice`

Create a saved voice from 5 to 10 seconds of one person. Use `ClonedVoice.id` as `voiceId`. Needs the `voice_cloning` scope with a token.

### `voices.consentPrompt(language) -> ConsentPrompt`

A short consent sentence for the speaker to read as the clip (Nigerian languages). Pass its `promptId` as `consentPromptId`.

## Transcriptions

### `transcriptions.create({file, language, timestamps, keyterms, domain, format}) -> Transcription`

| Parameter | | |
|---|---|---|
| `file` | required | A recording or video. |
| `language` | | Only for the beta languages (`sw`, `zu`, `am`...). The Nigerian languages and mixed speech are detected. |
| `timestamps` | `false` | Return timed `segments`, cut at pauses. |
| `keyterms` | | Strings (`'Lonart\|lo nat'`) or `{'term': ..., 'sounds_like': [...]}` maps. |
| `domain` | | `medical` adds drug names and prescription short forms. |
| `format` | `smart` | `smart` (numbers as digits) or `verbatim` (every word as said). |

`Transcription` has `text`, `rawText`, `detectedLanguage`, `languagesDetected`, `segments`, `audioDuration`, `model` and `requestId`.

### `transcriptions.subtitles({file, format, language, keyterms, domain}) -> String`

An `srt` (default) or `vtt` subtitle file.

### `transcriptions.realtime({sampleRate, encoding, endpointMs, language, domain, format, keyterms, includeHeartbeats}) -> RealtimeConnection`

| Option | Default | |
|---|---|---|
| `sampleRate` | `16000` | 8000 to 48000. |
| `encoding` | `pcm_s16le` | Or `mulaw` for 8-bit phone audio. |
| `endpointMs` | `700` | How long a pause ends a sentence (200 to 5000). |

The connection has `sendAudio(frame)`, `configure(keyterms:, domain:, format:)`, `endUtterance()`, `close()`, `audioSeconds` and `events`, a stream of `RealtimeEvent` (`speech_started`, `partial`, `final`, `configured`, `closed`). After an `error` event the stream ends with a `RealtimeException`; `reconnectable` says whether a new stream can carry on.

## Translations

### `translations.create({text, sourceLanguage, targetLanguage}) -> Translation`

Up to 2,000 characters between `en`, `yo`, `ha`, `ig` and `pcm`. `Translation.translatedText` is the result.

## Languages

### `languages.list({service}) -> List<Language>`

Every language, or those supporting `service`: `tts`, `tts_clone`, `asr` or `translation`.

### `languages.get(code) -> Language`

## Documents

### `documents.text({file, url}) -> DocumentText`

The readable text of a web page, PDF, Word or text file. Not billed. Needs the `documents` scope with a token.

## Tokens

### `tokens.create({scopes, ttlSeconds}) -> ClientToken`

On your server, with your API key. `scopes` is any of `speech`, `transcription`, `translation`, `documents`, `voice_cloning` (default the first three); `ttlSeconds` is 60 to 3600 (default 900). `ClientToken` has `token`, `expiresAt`, `expiresIn` and `scopes`.

## Helpers

- `pcmToWav(pcm, sampleRate: 24000)`: wrap raw PCM in a WAV header.
- `wavDuration(bytes)`: the length of a WAV file in seconds.
- `tokenExpiry(token)`: when a client token expires.

## Errors

See [Errors](README.md#errors) in the README.
