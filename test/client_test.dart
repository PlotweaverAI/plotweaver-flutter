import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plotweaver/plotweaver.dart';
import 'package:test/test.dart';

const base = 'https://api.test/v1';

String tok(int secondsLeft, [String n = 'a']) {
  final body = base64Url
      .encode(utf8.encode(jsonEncode({
        'k': 'x',
        's': ['speech'],
        'e': DateTime.now().millisecondsSinceEpoch ~/ 1000 + secondsLeft,
        'n': n
      })))
      .replaceAll('=', '');
  return 'pw_tmp_$body.sig';
}

http.Response jsonRes(int status, Object body, [Map<String, String> headers = const {}]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json', ...headers});

({PlotWeaver client, List<http.Request> seen}) make(http.Response Function(http.Request) handler,
    {String? apiKey = 'pw_prod_k', Object? token, int maxRetries = 2}) {
  final seen = <http.Request>[];
  final mock = MockClient((req) async {
    seen.add(req);
    return handler(req);
  });
  return (
    client: PlotWeaver(
        apiKey: token == null ? apiKey : null, token: token, baseUrl: base, httpClient: mock, maxRetries: maxRetries),
    seen: seen,
  );
}

void main() {
  test('needs a credential', () {
    expect(() => PlotWeaver(), throwsA(isA<PlotWeaverException>()));
  });

  test('speech.create sends the body and reads the headers', () async {
    final wav = pcmToWav(Uint8List(48000)); // 1 s
    final m = make((req) => http.Response.bytes(wav, 200, headers: {
          'content-type': 'audio/wav',
          'x-model': 'storm-v1',
          'x-voice': 'aderonke',
          'x-characters': '9',
          'x-cross-lingual': 'false',
        }));
    final s = await m.client.speech.create(text: 'Ẹ kú àárọ̀', language: 'yo', voiceId: 'aderonke');
    expect(m.seen.single.url.toString(), '$base/speech');
    expect(m.seen.single.headers['X-API-Key'], 'pw_prod_k');
    expect(jsonDecode(m.seen.single.body), {'text': 'Ẹ kú àárọ̀', 'language': 'yo', 'voice_id': 'aderonke'});
    expect(s.model, 'storm-v1');
    expect(s.voice, 'aderonke');
    expect(s.characters, 9);
    expect(s.duration, closeTo(1.0, 0.001));
  });

  test('typed errors carry the code and request id', () async {
    final m = make((req) => jsonRes(402, {
          'detail': {'code': 'billing_setup_required', 'message': 'Choose a plan'}
        }, {
          'x-request-id': 'r1'
        }));
    expect(
      () => m.client.translations.create(text: 'Hi', sourceLanguage: 'en', targetLanguage: 'ha'),
      throwsA(isA<PaymentRequiredException>()
          .having((e) => e.code, 'code', 'billing_setup_required')
          .having((e) => e.requestId, 'requestId', 'r1')
          .having((e) => e.message, 'message', 'Choose a plan')),
    );
  });

  test('validation errors are readable', () async {
    final m = make((req) => jsonRes(422, {
          'detail': [
            {
              'loc': ['body', 'text'],
              'msg': 'field required'
            }
          ]
        }));
    expect(() => m.client.speech.create(text: '', language: 'yo'),
        throwsA(isA<BadRequestException>().having((e) => e.message, 'message', 'text: field required')));
  });

  test('retries busy engines and honours Retry-After', () async {
    var n = 0;
    final m = make((req) => ++n < 3
        ? jsonRes(503, {'detail': 'busy'}, {'retry-after': '0'})
        : jsonRes(200, {'source_language': 'en', 'target_language': 'ha', 'translated_text': 'Sannu'}));
    final t = await m.client.translations.create(text: 'Hello', sourceLanguage: 'en', targetLanguage: 'ha');
    expect(t.translatedText, 'Sannu');
    expect(m.seen, hasLength(3));
  });

  test('does not retry a used-up allowance', () async {
    final m = make((req) => jsonRes(429, {
          'detail': {'code': 'usage_limit_reached', 'message': 'used up'}
        }, {
          'retry-after': '0'
        }));
    await expectLater(m.client.translations.create(text: 'Hi', sourceLanguage: 'en', targetLanguage: 'ha'),
        throwsA(isA<RateLimitException>()));
    expect(m.seen, hasLength(1));
  });

  test('transcription uploads a form with keyterms as JSON', () async {
    final m = make((req) => jsonRes(200, {
          'text': 'Tab Coartem 4 tablets BD',
          'detected_language': 'en',
          'languages_detected': ['en'],
          'segments': [
            {'start': 0.0, 'end': 1.5, 'text': 'Tab Coartem', 'language': 'en'}
          ],
        }));
    final t = await m.client.transcriptions.create(
        file: AudioFile(Uint8List.fromList([1, 2, 3]), filename: 'rx.wav'),
        timestamps: true,
        keyterms: [
          'Coartem',
          {
            'term': 'Lonart',
            'sounds_like': ['lo nat']
          }
        ],
        domain: 'medical');
    final body = utf8.decode(m.seen.single.bodyBytes);
    expect(body, contains('name="timestamps"\r\n\r\nsegment'));
    expect(body, contains('["Coartem",{"term":"Lonart","sounds_like":["lo nat"]}]'));
    expect(body, contains('filename="rx.wav"'));
    expect(t.detectedLanguage, 'en');
    expect(t.segments.single.end, 1.5);
  });

  test('tokens.create mints with the key', () async {
    final m = make((req) => jsonRes(201, {
          'token': 'pw_tmp_a.b',
          'expires_at': '2026-12-19T10:00:00Z',
          'expires_in': 600,
          'scopes': ['speech']
        }));
    final t = await m.client.tokens.create(scopes: ['speech'], ttlSeconds: 600);
    expect(t.token, 'pw_tmp_a.b');
    expect(jsonDecode(m.seen.single.body), {
      'scopes': ['speech'],
      'ttl_seconds': 600
    });
  });

  test('reads a token expiry', () {
    final e = tokenExpiry(tok(600))!;
    expect(e.difference(DateTime.now().toUtc()).inSeconds, inInclusiveRange(595, 601));
    expect(tokenExpiry('pw_tmp_garbage'), isNull);
  });

  test('token function refreshes before expiry and once after a 401', () async {
    var n = 0;
    Future<String> source() async => tok(n++ == 0 ? 10 : 600, '$n');
    final m = make((req) => jsonRes(200, {'source_language': 'en', 'target_language': 'ha', 'translated_text': 'x'}),
        token: source);
    await m.client.translations.create(text: 'Hi', sourceLanguage: 'en', targetLanguage: 'ha');
    await m.client.translations.create(text: 'Hi', sourceLanguage: 'en', targetLanguage: 'ha');
    expect(n, 2); // the first token had 10 s left
    expect(m.seen[0].headers['X-API-Key'], isNot(m.seen[1].headers['X-API-Key']));

    var calls = 0;
    Future<String> s2() async => calls++ == 0 ? 'expired' : tok(600);
    final m2 = make(
        (req) => req.headers['X-API-Key'] == 'expired'
            ? jsonRes(401, {'detail': 'expired'})
            : jsonRes(200, {'source_language': 'en', 'target_language': 'ha', 'translated_text': 'x'}),
        token: s2);
    await m2.client.translations.create(text: 'Hi', sourceLanguage: 'en', targetLanguage: 'ha');
    expect(calls, 2);
    expect(m2.seen, hasLength(2));
  });

  test('a refused token is not retried forever', () async {
    final m = make((req) => jsonRes(401, {'detail': 'Invalid API key'}), token: () async => tok(600));
    await expectLater(m.client.translations.create(text: 'Hi', sourceLanguage: 'en', targetLanguage: 'ha'),
        throwsA(isA<AuthenticationException>()));
    expect(m.seen, hasLength(2));
  });

  test('speech stream returns PCM chunks and a WAV', () async {
    final pcm = Uint8List(4800);
    final mock = MockClient.streaming((req, body) async => http.StreamedResponse(
        Stream.fromIterable([pcm.sublist(0, 2400), pcm.sublist(2400)]), 200,
        headers: {'x-model': 'storm-gust'}));
    final client = PlotWeaver(apiKey: 'pw_prod_k', baseUrl: base, httpClient: mock);
    final s = await client.speech.stream(text: 'Báwo ni', language: 'yo');
    expect(s.model, 'storm-gust');
    final wav = await s.toWav();
    expect(wavDuration(wav), closeTo(0.1, 0.001));
  });

  test('realtime stream sends audio and reads finals', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    Uri? seenUri;
    final got = <Object>[];
    server.listen((req) async {
      seenUri = req.uri;
      final ws = await WebSocketTransformer.upgrade(req);
      ws.listen((m) {
        got.add(m as Object);
        if (m is String && m.contains('"end"')) {
          ws.add(jsonEncode({
            'event': 'final',
            'text': 'Ẹ kú àárọ̀',
            'utterance_id': 1,
            'language': 'yo',
            'languages': ['yo']
          }));
          ws.add(jsonEncode({'event': 'closed', 'reason': 'done', 'audio_seconds': 0.1}));
          ws.close();
        }
      });
    });
    final client = PlotWeaver(token: tok(600), baseUrl: 'http://127.0.0.1:${server.port}/v1');
    final conn = await client.transcriptions.realtime(sampleRate: 8000, encoding: 'mulaw');
    conn.sendAudio(Uint8List(800));
    conn.endUtterance();
    final events = await conn.events.toList();
    expect(events.map((e) => e.event), ['final', 'closed']);
    expect(events.first.text, 'Ẹ kú àárọ̀');
    expect(conn.audioSeconds, 0.1);
    expect(seenUri!.queryParameters['encoding'], 'mulaw');
    expect(seenUri!.queryParameters['api_key'], startsWith('pw_tmp_'));
    expect(got.first, isA<List<int>>());
    await server.close(force: true);
  });

  test('realtime error ends the stream with a RealtimeException', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final ws = await WebSocketTransformer.upgrade(req);
      ws.add(jsonEncode({'event': 'error', 'status': 502, 'detail': 'dropped'}));
      ws.add(jsonEncode({'event': 'closed', 'reason': 'error'}));
      await ws.close(4502);
    });
    final client = PlotWeaver(apiKey: 'pw_prod_k', baseUrl: 'http://127.0.0.1:${server.port}/v1');
    final conn = await client.transcriptions.realtime();
    final seen = <String>[];
    await expectLater(
        conn.events.map((e) {
          seen.add(e.event);
          return e;
        }).drain<void>(),
        throwsA(isA<RealtimeException>()
            .having((e) => e.status, 'status', 502)
            .having((e) => e.reconnectable, 'reconnectable', true)));
    expect(seen, ['error', 'closed']);
    await server.close(force: true);
  });
}
