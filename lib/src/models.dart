import 'dart:typed_data';

import 'wav.dart';

T? _as<T>(Object? v) => v is T ? v : null;
double? _num(Object? v) => v is num ? v.toDouble() : null;
List<String> _strings(Object? v) => v is List ? v.map((e) => '$e').toList() : const [];

/// Audio returned by `speech.create` or `speech.clone`.
class Speech {
  Speech(this.data, Map<String, String> headers)
      : requestId = headers['x-request-id'],
        model = headers['x-model'],
        voice = headers['x-voice'],
        language = headers['x-language'],
        characters = int.tryParse(headers['x-characters'] ?? ''),
        crossLingual = headers['x-cross-lingual'] == 'true',
        overflow = headers['x-overflow'] == 'true',
        contentType = headers['content-type'] ?? 'audio/wav';

  /// The WAV file.
  final Uint8List data;
  final String? requestId;

  /// The engine that answered, for example `storm-v1`.
  final String? model;
  final String? voice;
  final String? language;

  /// Billable characters, after normalisation.
  final int? characters;

  /// The voice spoke a language other than its native one.
  final bool crossLingual;

  /// A busy `storm-v1` request was served by `storm-gust` with the same voice.
  final bool overflow;
  final String contentType;

  /// Length in seconds, read from the WAV header.
  double? get duration => wavDuration(data);
}

class VoiceSample {
  VoiceSample.fromJson(Map<String, dynamic> j)
      : language = _as<String>(j['language']),
        url = _as<String>(j['url']) ?? '';
  final String? language;
  final String url;
}

/// A built-in or cloned voice.
class Voice {
  Voice.fromJson(this.raw)
      : voiceId = _as<String>(raw['voice_id']) ?? _as<String>(raw['id']) ?? '',
        name = _as<String>(raw['name']) ?? '',
        type = _as<String>(raw['type']),
        model = _as<String>(raw['model']),
        gender = _as<String>(raw['gender']),
        nativeLanguages = _strings(raw['native_languages']),
        languages = _strings(raw['languages']),
        isNative = _as<bool>(raw['is_native']),
        crossLingual = _as<bool>(raw['cross_lingual']),
        sampleUrl = _as<String>(raw['sample_url']),
        samples = (_as<List<dynamic>>(raw['samples']) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(VoiceSample.fromJson)
            .toList();

  final String voiceId;
  final String name;

  /// `builtin` or `cloned`.
  final String? type;
  final String? model;
  final String? gender;
  final List<String> nativeLanguages;
  final List<String> languages;
  final bool? isNative;
  final bool? crossLingual;

  /// A signed link (valid for an hour) to a short sample.
  final String? sampleUrl;
  final List<VoiceSample> samples;

  /// Every field the API returned.
  final Map<String, dynamic> raw;
}

/// A voice cloned with `voices.clone`.
class ClonedVoice {
  ClonedVoice.fromJson(this.raw)
      : id = _as<String>(raw['id']) ?? '',
        name = _as<String>(raw['name']) ?? '',
        language = _as<String>(raw['language']),
        model = _as<String>(raw['model']),
        description = _as<String>(raw['description']),
        consentVerified = raw['consent_verified'] == true;

  /// Use as `voiceId` when generating speech.
  final String id;
  final String name;
  final String? language;
  final String? model;
  final String? description;
  final bool consentVerified;
  final Map<String, dynamic> raw;
}

class ConsentPrompt {
  ConsentPrompt.fromJson(Map<String, dynamic> j)
      : promptId = _as<String>(j['prompt_id']) ?? '',
        language = _as<String>(j['language']),
        text = _as<String>(j['text']) ?? '',
        expiresIn = _as<int>(j['expires_in']);
  final String promptId;
  final String? language;

  /// The sentence for the speaker to read as the clip.
  final String text;
  final int? expiresIn;
}

class TranscriptionSegment {
  TranscriptionSegment.fromJson(Map<String, dynamic> j)
      : start = _num(j['start']) ?? 0,
        end = _num(j['end']) ?? 0,
        text = _as<String>(j['text']) ?? '',
        language = _as<String>(j['language']),
        languages = _strings(j['languages']);
  final double start;
  final double end;
  final String text;
  final String? language;
  final List<String> languages;
}

/// A transcript from `transcriptions.create`.
class Transcription {
  Transcription.fromJson(this.raw)
      : requestId = _as<String>(raw['request_id']),
        text = _as<String>(raw['text']) ?? '',
        rawText = _as<String>(raw['raw_text']),
        language = _as<String>(raw['language']),
        detectedLanguage = _as<String>(raw['detected_language']),
        languagesDetected = _strings(raw['languages_detected']),
        audioDuration = _num(raw['audio_duration_s']),
        model = _as<String>(raw['model']),
        segments = (_as<List<dynamic>>(raw['segments']) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TranscriptionSegment.fromJson)
            .toList();

  final String? requestId;

  /// The transcript, with numbers as digits by default.
  final String text;

  /// The transcript before smart formatting, with numbers as words.
  final String? rawText;
  final String? language;

  /// The main language heard: `yo`, `ha`, `ig`, `pcm` or `en`.
  final String? detectedLanguage;

  /// Every language heard, in order. More than one means code-switched speech.
  final List<String> languagesDetected;
  final double? audioDuration;
  final String? model;

  /// Timed pieces, when `timestamps` was asked for.
  final List<TranscriptionSegment> segments;
  final Map<String, dynamic> raw;
}

class Translation {
  Translation.fromJson(Map<String, dynamic> j)
      : requestId = _as<String>(j['request_id']),
        sourceLanguage = _as<String>(j['source_language']) ?? '',
        targetLanguage = _as<String>(j['target_language']) ?? '',
        translatedText = _as<String>(j['translated_text']) ?? '',
        model = _as<String>(j['model']);
  final String? requestId;
  final String sourceLanguage;
  final String targetLanguage;
  final String translatedText;
  final String? model;
}

class Language {
  Language.fromJson(this.raw)
      : code = _as<String>(raw['code']) ?? '',
        name = _as<String>(raw['name']) ?? '',
        services = _strings(raw['services']),
        defaultVoiceId = _as<String>(raw['default_voice_id']);
  final String code;
  final String name;

  /// Any of `tts`, `tts_clone`, `asr`, `translation`.
  final List<String> services;
  final String? defaultVoiceId;
  final Map<String, dynamic> raw;
}

/// The readable text of a web page or document.
class DocumentText {
  DocumentText.fromJson(Map<String, dynamic> j)
      : title = _as<String>(j['title']),
        text = _as<String>(j['text']) ?? '',
        characters = _as<int>(j['characters']) ?? 0,
        words = _as<int>(j['words']) ?? 0,
        source = _as<String>(j['source']),
        truncated = j['truncated'] == true,
        warning = _as<String>(j['warning']);
  final String? title;
  final String text;
  final int characters;
  final int words;
  final String? source;
  final bool truncated;
  final String? warning;
}

/// A short-lived token for an app, minted on your server.
class ClientToken {
  ClientToken.fromJson(Map<String, dynamic> j)
      : token = _as<String>(j['token']) ?? '',
        expiresAt = DateTime.tryParse(_as<String>(j['expires_at']) ?? ''),
        expiresIn = _as<int>(j['expires_in']) ?? 0,
        scopes = _strings(j['scopes']);

  /// Give this to your app: `PlotWeaver(token: ...)`.
  final String token;
  final DateTime? expiresAt;
  final int expiresIn;
  final List<String> scopes;
}
