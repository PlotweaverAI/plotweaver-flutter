import 'package:http/http.dart' as http;

import 'resources.dart';
import 'transport.dart';

/// The PlotWeaver API client.
///
/// In an app, never ship your API key: your server mints a short-lived token and the app uses it.
///
/// ```dart
/// final client = PlotWeaver(token: () => myBackend.fetchPlotWeaverToken());
/// final speech = await client.speech.create(text: 'Ẹ kú àárọ̀', language: 'yo');
/// ```
///
/// On your server, use the key: `PlotWeaver(apiKey: Platform.environment['PLOTWEAVER_API_KEY'])`.
class PlotWeaver {
  /// [token] is a client token string, or a function that fetches a fresh one from your backend. A function is
  /// called again shortly before each token expires, and once more if a request is refused as expired.
  PlotWeaver({
    String? apiKey,
    Object? token,
    String? baseUrl,
    Duration timeout = const Duration(seconds: 120),
    int maxRetries = 2,
    http.Client? httpClient,
    Map<String, String>? defaultHeaders,
    bool dangerouslyAllowBrowser = false,
  }) : _t = Transport(
          apiKey: apiKey,
          token: token,
          baseUrl: baseUrl,
          timeout: timeout,
          maxRetries: maxRetries,
          httpClient: httpClient,
          defaultHeaders: defaultHeaders,
          dangerouslyAllowBrowser: dangerouslyAllowBrowser,
        ) {
    speech = SpeechResource(_t);
    voices = VoicesResource(_t);
    transcriptions = TranscriptionsResource(_t);
    translations = TranslationsResource(_t);
    languages = LanguagesResource(_t);
    documents = DocumentsResource(_t);
    tokens = TokensResource(_t);
  }

  final Transport _t;

  /// Text to speech: whole files, streaming and one-off cloning.
  late final SpeechResource speech;

  /// Built-in and cloned voices.
  late final VoicesResource voices;

  /// Speech to text: files, subtitles and real time.
  late final TranscriptionsResource transcriptions;

  /// Translation between English, Yorùbá, Hausa, Igbo and Nigerian Pidgin.
  late final TranslationsResource translations;
  late final LanguagesResource languages;

  /// The readable text of web pages and documents.
  late final DocumentsResource documents;

  /// Short-lived tokens for apps (call on your server).
  late final TokensResource tokens;

  String get baseUrl => _t.baseUrl;

  /// Closes the HTTP client, unless you passed your own.
  void close() => _t.close();
}
