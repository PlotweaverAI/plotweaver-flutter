import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'errors.dart';
import 'models.dart';
import 'realtime.dart';
import 'transport.dart';
import 'wav.dart';

Map<String, Object?> _speechBody(
        String text, String language, String? voiceId, String? model, String? mode, bool fast, bool normalize) =>
    {
      'text': text,
      'language': language,
      if (voiceId != null) 'voice_id': voiceId,
      if (model != null) 'model': model,
      if (mode != null) 'mode': mode,
      if (fast) 'fast': true,
      if (!normalize) 'normalize': false,
    };

/// Speech streamed as it is generated: 24 kHz 16-bit mono PCM.
class SpeechStream {
  SpeechStream(this.chunks, Map<String, String> headers)
      : model = headers['x-model'],
        voice = headers['x-voice'],
        requestId = headers['x-request-id'];

  /// Raw PCM chunks, the first arriving in about 0.1 s on the default `speed` mode.
  final Stream<List<int>> chunks;
  final String? model;
  final String? voice;
  final String? requestId;

  /// Waits for the whole stream and returns it as a WAV file.
  Future<Uint8List> toWav() async {
    final b = BytesBuilder(copy: false);
    await for (final c in chunks) {
      b.add(c);
    }
    return pcmToWav(b.takeBytes());
  }
}

/// Text to speech.
class SpeechResource {
  SpeechResource(this._t);
  final Transport _t;

  /// Generates speech as a WAV file. `language` is a code (`yo`, `ha`, `ig`, `pcm`, `en`, `sw`...) or a name.
  Future<Speech> create({
    required String text,
    required String language,
    String? voiceId,
    String? model,
    String? mode,
    bool fast = false,
    bool normalize = true,
  }) async {
    final (data, headers) =
        await _t.bytes('POST', '/speech', json: _speechBody(text, language, voiceId, model, mode, fast, normalize));
    return Speech(data, headers);
  }

  /// Streams speech as it is generated, in the five Nigerian languages. For live calls send one sentence per request.
  Future<SpeechStream> stream({
    required String text,
    required String language,
    String? voiceId,
    String? model,
    String? mode,
    bool fast = false,
    bool normalize = true,
  }) async {
    final res = await _t.send('POST', '/speech/stream',
        json: _speechBody(text, language, voiceId, model, mode, fast, normalize));
    return SpeechStream(res.stream, res.headers);
  }

  /// Speaks in a voice cloned from a 4 to 10 second clip, for this one request. Needs the `voice_cloning` scope with a token.
  Future<Speech> clone({
    required String text,
    required String language,
    required AudioFile referenceAudio,
    String? referenceText,
    String? model,
    bool fast = false,
    bool normalize = true,
  }) async {
    final (data, headers) = await _t.bytes('POST', '/speech/clone', form: (r) {
      addField(r, 'text', text);
      addField(r, 'language', language);
      addField(r, 'reference_text', referenceText);
      addField(r, 'model', model);
      if (fast) addField(r, 'fast', true);
      if (!normalize) addField(r, 'normalize', false);
      addFile(r, 'reference_audio', referenceAudio);
    });
    return Speech(data, headers);
  }
}

/// Built-in and cloned voices.
class VoicesResource {
  VoicesResource(this._t);
  final Transport _t;

  /// Voices that can speak [language] (native speakers first), or all. [type] is `builtin` or `cloned`.
  Future<List<Voice>> list({String? language, String? type}) async =>
      (await _t.jsonList('GET', '/voices', query: {'language': language, 'type': type}))
          .whereType<Map<String, dynamic>>()
          .map(Voice.fromJson)
          .toList();

  Future<Voice> get(String voiceId) async =>
      Voice.fromJson(await _t.json('GET', '/voices/${Uri.encodeComponent(voiceId)}'));

  /// Creates a saved voice from 5 to 10 seconds of one person speaking clearly. Only with the speaker's permission.
  Future<ClonedVoice> clone({
    required String name,
    required String language,
    required AudioFile file,
    String? referenceText,
    String? description,
    String? consentPromptId,
    bool rightsConfirmed = false,
  }) async =>
      ClonedVoice.fromJson(await _t.json('POST', '/voices', form: (r) {
        addField(r, 'name', name);
        addField(r, 'language', language);
        addField(r, 'reference_text', referenceText);
        addField(r, 'description', description);
        addField(r, 'consent_prompt_id', consentPromptId);
        if (rightsConfirmed) addField(r, 'rights_confirmed', true);
        addFile(r, 'file', file);
      }));

  /// A short consent sentence for the speaker to read as the clip (Nigerian languages).
  Future<ConsentPrompt> consentPrompt(String language) async =>
      ConsentPrompt.fromJson(await _t.json('GET', '/voices/consent', query: {'language': language}));
}

List<Object>? _keyterms(List<Object>? terms) => terms;

/// Speech to text.
class TranscriptionsResource {
  TranscriptionsResource(this._t);
  final Transport _t;

  /// Transcribes a recording or video. The Nigerian languages and mixed speech are detected; give [language] only
  /// for the beta languages (`sw`, `zu`, `am`...). [keyterms] are strings (`'Lonart|lo nat'`) or
  /// `{'term': ..., 'sounds_like': [...]}` maps.
  Future<Transcription> create({
    required AudioFile file,
    String? language,
    bool timestamps = false,
    List<Object>? keyterms,
    String? domain,
    String? format,
  }) async =>
      Transcription.fromJson(await _t.json('POST', '/transcriptions', form: (r) {
        addField(r, 'language', language);
        if (timestamps) addField(r, 'timestamps', 'segment');
        addField(r, 'keyterms', _keyterms(keyterms));
        addField(r, 'domain', domain);
        addField(r, 'format', format);
        addFile(r, 'file', file);
      }));

  /// Transcribes and returns the text of an `srt` or `vtt` subtitle file.
  Future<String> subtitles({
    required AudioFile file,
    String format = 'srt',
    String? language,
    List<Object>? keyterms,
    String? domain,
  }) async {
    if (format != 'srt' && format != 'vtt') throw PlotWeaverException("format must be 'srt' or 'vtt'");
    final res = await _t.send('POST', '/transcriptions', timeout: const Duration(minutes: 30), form: (r) {
      addField(r, 'language', language);
      addField(r, 'timestamps', 'segment');
      addField(r, 'response_format', format);
      addField(r, 'keyterms', _keyterms(keyterms));
      addField(r, 'domain', domain);
      addFile(r, 'file', file);
    });
    return utf8.decode(await res.stream.toBytes());
  }

  /// Opens a live transcription stream (Nigerian languages). [encoding] is `pcm_s16le` or `mulaw` for phone audio.
  Future<RealtimeConnection> realtime({
    int sampleRate = 16000,
    String encoding = 'pcm_s16le',
    int? endpointMs,
    String? language,
    String? domain,
    String? format,
    List<Object>? keyterms,
    bool includeHeartbeats = false,
  }) async =>
      RealtimeConnection.connect(_t.baseUrl, await _t.credential(),
          sampleRate: sampleRate,
          encoding: encoding,
          endpointMs: endpointMs,
          language: language,
          domain: domain,
          format: format,
          keyterms: keyterms,
          includeHeartbeats: includeHeartbeats);
}

/// Translation between English, Yorùbá, Hausa, Igbo and Nigerian Pidgin.
class TranslationsResource {
  TranslationsResource(this._t);
  final Transport _t;

  /// Translates up to 2,000 characters. Send whole sentences.
  Future<Translation> create(
          {required String text, required String sourceLanguage, required String targetLanguage}) async =>
      Translation.fromJson(await _t.json('POST', '/translations',
          json: {'text': text, 'source_language': sourceLanguage, 'target_language': targetLanguage}));
}

class LanguagesResource {
  LanguagesResource(this._t);
  final Transport _t;

  /// Every language, or those supporting [service]: `tts`, `tts_clone`, `asr` or `translation`.
  Future<List<Language>> list({String? service}) async =>
      (await _t.jsonList('GET', '/languages', query: {'service': service}))
          .whereType<Map<String, dynamic>>()
          .map(Language.fromJson)
          .toList();

  Future<Language> get(String code) async => Language.fromJson(await _t.json('GET', '/languages/$code'));
}

/// The readable text of web pages and documents, ready to speak. Not billed.
class DocumentsResource {
  DocumentsResource(this._t);
  final Transport _t;

  Future<DocumentText> text({AudioFile? file, String? url}) async {
    if ((file == null) == (url == null)) throw PlotWeaverException('Send either file or url, not both');
    return DocumentText.fromJson(await _t.json('POST', '/documents/text', form: (r) {
      addField(r, 'url', url);
      if (file != null) addFile(r, 'file', file);
    }));
  }
}

/// Short-lived tokens for apps. Call on your server, with your API key.
class TokensResource {
  TokensResource(this._t);
  final Transport _t;

  /// Mints a token that works only for [scopes] (default speech, transcription, translation) for [ttlSeconds]
  /// (60 to 3600, default 900), billed to this key.
  Future<ClientToken> create({List<String>? scopes, int? ttlSeconds}) async =>
      ClientToken.fromJson(await _t.json('POST', '/tokens',
          json: {if (scopes != null) 'scopes': scopes, if (ttlSeconds != null) 'ttl_seconds': ttlSeconds}));
}
