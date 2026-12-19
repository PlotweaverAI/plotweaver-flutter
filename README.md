# PlotWeaver Flutter and Dart SDK

<p align="center"><img src="https://raw.githubusercontent.com/PlotweaverAI/plotweaver-flutter/main/assets/banner.png" alt="PlotWeaver Flutter and Dart SDK" width="100%"></p>

[![pub](https://img.shields.io/pub/v/plotweaver?style=flat&labelColor=001F22&color=C5FF00)](https://pub.dev/packages/plotweaver)
[![License](https://img.shields.io/badge/license-Apache%202.0-C5FF00?labelColor=001F22)](https://github.com/PlotweaverAI/plotweaver-flutter/blob/main/LICENSE)
[![X](https://img.shields.io/badge/X-plotweaverapp-C5FF00?labelColor=001F22)](https://x.com/plotweaverapp)

The official Dart and Flutter library for the [PlotWeaver](https://www.plotweaver.app) API: speech AI for African languages.

Text to speech, voice cloning, speech to text (files and live), and translation in Yorùbá, Hausa, Igbo, Nigerian Pidgin, Nigerian English and many more African languages. Works in Flutter apps on Android, iOS, web, desktop, and in server-side Dart.

Full guide and reference: **[www.plotweaver.app/docs/sdks/flutter](https://www.plotweaver.app/docs/sdks/flutter)**

## Install

```bash
flutter pub add plotweaver
```

Or `dart pub add plotweaver` for a Dart project. Dart 3.4 or newer.

## Keys and tokens

Create an API key in the [PlotWeaver app](https://app.plotweaver.app) under **API Keys**. The key stays on your server: anyone can pull a key out of an app.

Your app uses a **short-lived client token** instead. Your server mints one with its key and hands it to your signed-in user:

```dart
// On your server (Dart, or any of the other PlotWeaver SDKs)
final server = PlotWeaver(apiKey: Platform.environment['PLOTWEAVER_API_KEY']);
final token = await server.tokens.create(scopes: ['speech', 'transcription'], ttlSeconds: 900);
// return token.token from your own endpoint
```

In the app, pass a function that fetches a token from your backend. The library calls it again shortly before each token expires:

```dart
import 'package:plotweaver/plotweaver.dart';

final client = PlotWeaver(token: () async {
  final res = await http.get(Uri.parse('https://your-backend.com/plotweaver-token'));
  return jsonDecode(res.body)['token'] as String;
});
```

A token works only for its scopes (`speech`, `transcription`, `translation`, `documents`, `voice_cloning`), lasts up to an hour, and is billed to the key that minted it. Revoking the key stops all of its tokens. On the web, the library refuses an API key and accepts only tokens.

## Models

You rarely need to choose a model: send a language and, if you like, a voice, and the API picks the right one. Pin one with `model` when you need to.

| Model | ID | Best for |
|---|---|---|
| STORM v1.5 | `storm-v1` | Built-in voices for Yorùbá, Hausa, Igbo, Nigerian Pidgin and Nigerian English |
| STORM Gust 1.0 | `storm-gust` | Voice cloning and the fastest streaming in the five Nigerian languages, for voice agents and calls |
| STORM Ensemble 3.0 | `storm-ensemble` | Built-in voices for 57 African languages outside Nigeria |
| STORM v3 | `storm-v3` | 70 African languages, with a preset or cloned voice |
| STORM ASR 2.0 | | Speech to text for the five Nigerian languages and speech that mixes them |
| STORM ASR 3.0 (beta) | | Speech to text for 20 more African languages, such as Swahili, Zulu and Amharic |
| STORM MT 2.0 | | Translation in all 20 directions between `en`, `yo`, `ha`, `ig` and `pcm` |

## Text to speech

```dart
final speech = await client.speech.create(
  text: 'Ẹ kú àárọ̀, ẹ káàbọ̀ sí PlotWeaver.',
  language: 'yo',
  voiceId: 'aderonke',
);
// speech.data is a WAV file: play it with any audio package, for example audioplayers
await player.play(BytesSource(speech.data));
print('${speech.voice} on ${speech.model}, ${speech.duration} s');
```

Numbers, money and dates are read as words for you (`₦25,000` becomes "twenty-five thousand naira").

### Streaming

For live conversations in the five Nigerian languages, audio starts in about 0.1 seconds:

```dart
final stream = await client.speech.stream(text: 'Báwo ni', language: 'yo');
await for (final chunk in stream.chunks) {
  pcmPlayer.feed(chunk); // 24 kHz, 16-bit, mono PCM
}
```

`stream.toWav()` collects the whole stream into a WAV file instead.

## Voices

```dart
final voices = await client.voices.list(language: 'ha'); // native speakers first
for (final v in voices) {
  print('${v.voiceId} ${v.name} ${v.sampleUrl}');
}
```

### Clone a voice

With a token, this needs the `voice_cloning` scope. Only with the speaker's permission.

```dart
final voice = await client.voices.clone(
  name: 'Narrator',
  language: 'yo',
  file: AudioFile(recordingBytes, filename: 'voice.wav'), // 5 to 10 seconds, one speaker, quiet room
  rightsConfirmed: true,
);
final speech = await client.speech.create(text: 'Ẹ kú àárọ̀.', language: 'yo', voiceId: voice.id);
```

## Speech to text

The five Nigerian languages and speech that mixes them are detected for you. Numbers come back as digits.

```dart
final t = await client.transcriptions.create(file: AudioFile(bytes, filename: 'note.m4a'));
print(t.text);              // the transcript
print(t.detectedLanguage);  // yo, ha, ig, pcm or en
print(t.languagesDetected); // every language heard, for code-switched speech
```

Add `timestamps: true` for timed segments, `keyterms` for names and specialist words, `domain: 'medical'` for drug names and prescription short forms, or call `subtitles()` for an SRT or VTT file. For the 20 beta languages, give `language` (for example `sw`).

### Live

For voice agents and calls: send microphone audio as it is captured, and read sentences as people finish them.

```dart
final conn = await client.transcriptions.realtime(sampleRate: 16000);

recorder.onFrame((Uint8List frame) => conn.sendAudio(frame)); // 16-bit PCM, 20 to 100 ms each

try {
  await for (final event in conn.events) {
    if (event.event == 'speech_started') agent.stopSpeaking();
    if (event.event == 'final') print('${event.text} ${event.languages}');
  }
} on RealtimeException catch (e) {
  if (e.reconnectable) {
    // open a new stream and send the audio after the last final again
  }
}
```

For 8 kHz phone audio from a telephony provider, use `sampleRate: 8000, encoding: 'mulaw'`.

## Translation

```dart
final t = await client.translations.create(
  text: 'How are you doing today?',
  sourceLanguage: 'en',
  targetLanguage: 'ha',
);
print(t.translatedText);
```

## Documents

The readable text of a web page, PDF or Word file, ready to speak. Not billed.

```dart
final doc = await client.documents.text(url: 'https://example.com/news/story');
```

## Errors

Every failure is a `PlotWeaverException`. Errors from the API are an `ApiException` with `statusCode`, `code` and `requestId`:

| Exception | Status | When |
|---|---|---|
| `BadRequestException` | 400, 413, 422 | Something in the request is not valid |
| `AuthenticationException` | 401 | Missing, invalid, revoked or expired key or token |
| `PaymentRequiredException` | 402 | No active plan or balance (`billing_setup_required`), or a payment is overdue |
| `PermissionDeniedException` | 403 | Not allowed, for example a token used outside its scopes (`token_scope`) |
| `NotFoundException` | 404 | For example an unknown voice |
| `RateLimitException` | 429 | Rate limit, this month's allowance (`usage_limit_reached`) or an engine at capacity; see `retryAfter` |
| `ServerException` | 5xx | Something failed on our side; quote `requestId` to support |
| `ConnectionException`, `RequestTimeoutException` | | The API could not be reached in time |

Busy engines (429, 502, 503, 504) and network errors are retried twice with backoff, honouring `Retry-After`. A used-up allowance is not retried. Set `maxRetries` and `timeout` on the client to change this.

## Links

- [Reference](https://github.com/PlotweaverAI/plotweaver-flutter/blob/main/reference.md): every method and parameter
- [API documentation](https://github.com/PlotweaverAI/Plotweaver-api-docs)
- [Pricing](https://www.plotweaver.app/pricing)
- [PlotWeaver app](https://app.plotweaver.app)
- Other SDKs: [Python](https://github.com/PlotweaverAI/plotweaver-python), [JavaScript and TypeScript](https://github.com/PlotweaverAI/plotweaver-js)

## Contributing

Issues and pull requests are welcome. For anything larger than a small fix, open an issue first so we can agree on the approach. Run the checks before you send a change:

```bash
dart pub get && dart analyze && dart test
```

## Support

Write to [info@plotweaver.app](mailto:info@plotweaver.app) and include the request id from the error or response you are asking about. Report security issues to the same address.

## License

Apache 2.0. See [LICENSE](https://github.com/PlotweaverAI/plotweaver-flutter/blob/main/LICENSE).
