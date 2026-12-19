import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'errors.dart';

/// One message from the real-time transcription stream.
class RealtimeEvent {
  RealtimeEvent.fromJson(this.raw)
      : event = '${raw['event'] ?? ''}',
        text = raw['text'] is String ? raw['text'] as String : null,
        utteranceId = raw['utterance_id'] is int ? raw['utterance_id'] as int : null,
        start = raw['start_s'] is num ? (raw['start_s'] as num).toDouble() : null,
        end = raw['end_s'] is num ? (raw['end_s'] as num).toDouble() : null,
        language = raw['language'] is String ? raw['language'] as String : null,
        languages = raw['languages'] is List ? (raw['languages'] as List).map((e) => '$e').toList() : const [];

  /// `speech_started`, `partial`, `final`, `configured`, `heartbeat`, `error` or `closed`.
  final String event;
  final String? text;
  final int? utteranceId;
  final double? start;
  final double? end;
  final String? language;
  final List<String> languages;
  final Map<String, dynamic> raw;
}

/// The stream stopped. [reconnectable] means a new stream can carry on (send the audio after the last final again).
class RealtimeException extends PlotWeaverException {
  RealtimeException(super.message, {this.status});

  final int? status;

  bool get reconnectable => status == null || const {408, 413, 502, 504}.contains(status);

  @override
  String toString() => 'RealtimeException(${status ?? 'network'}): $message';
}

/// A live transcription stream for calls and voice agents.
///
/// Send 16-bit PCM (or 8-bit mu-law) frames of 20 to 100 ms with [sendAudio], and listen to [events].
class RealtimeConnection {
  RealtimeConnection._(this._channel, bool includeHeartbeats) {
    _sub = _channel.stream.listen((message) {
      if (message is! String) return;
      final Map<String, dynamic> data;
      try {
        data = jsonDecode(message) as Map<String, dynamic>;
      } catch (_) {
        return;
      }
      final ev = RealtimeEvent.fromJson(data);
      if (ev.event == 'closed' && data['audio_seconds'] is num) {
        audioSeconds = (data['audio_seconds'] as num).toDouble();
      }
      if (ev.event == 'heartbeat' && !includeHeartbeats) return;
      if (ev.event == 'error') {
        _error = RealtimeException('${data['detail'] ?? 'The stream stopped'}',
            status: data['status'] is int ? data['status'] as int : null);
      }
      _events.add(ev);
    }, onError: (Object e) {
      _error ??= RealtimeException('Connection lost: $e');
      _events.addError(_error!);
    }, onDone: () {
      if (_error != null && !_events.isClosed) _events.addError(_error!);
      _events.close();
    });
  }

  final WebSocketChannel _channel;
  final _events = StreamController<RealtimeEvent>();
  late final StreamSubscription<dynamic> _sub;
  RealtimeException? _error;

  /// Seconds of audio sent, as billed (set when the stream closes).
  double? audioSeconds;

  /// Events in order. After an `error` event the stream ends with a [RealtimeException].
  Stream<RealtimeEvent> get events => _events.stream;

  /// Connects. The credential goes in the query string, which works on every platform (use a client token in apps).
  static Future<RealtimeConnection> connect(
    String baseUrl,
    String credential, {
    int sampleRate = 16000,
    String encoding = 'pcm_s16le',
    int? endpointMs,
    String? language,
    String? domain,
    String? format,
    List<Object>? keyterms,
    bool includeHeartbeats = false,
  }) async {
    if (encoding != 'pcm_s16le' && encoding != 'mulaw') {
      throw PlotWeaverException("encoding must be 'pcm_s16le' or 'mulaw'");
    }
    final base = Uri.parse('${baseUrl.replaceFirst(RegExp(r'^http'), 'ws')}/transcriptions/stream');
    final q = <String, String>{
      'sample_rate': '$sampleRate',
      'encoding': encoding,
      if (endpointMs != null) 'endpoint_ms': '$endpointMs',
      if (language != null) 'language': language,
      if (domain != null) 'domain': domain,
      if (format != null) 'format': format,
      'api_key': credential,
    };
    final channel = WebSocketChannel.connect(base.replace(queryParameters: q));
    try {
      await channel.ready;
    } catch (e) {
      throw RealtimeException('Could not open the stream: $e');
    }
    final conn = RealtimeConnection._(channel, includeHeartbeats);
    if (keyterms != null && keyterms.isNotEmpty) conn.configure(keyterms: keyterms);
    return conn;
  }

  /// Sends one audio frame.
  void sendAudio(Uint8List frame) => _channel.sink.add(frame);

  /// Sets the word list, domain and format for the sentences that follow.
  void configure({List<Object>? keyterms, String? domain, String? format}) {
    _channel.sink.add(jsonEncode({
      'event': 'configure',
      if (keyterms != null) 'keyterms': keyterms,
      if (domain != null) 'domain': domain,
      if (format != null) 'format': format,
    }));
  }

  /// Finishes the current sentence now instead of waiting for the pause.
  void endUtterance() => _channel.sink.add(jsonEncode({'event': 'end'}));

  Future<void> close() async {
    await _channel.sink.close();
    await _sub.cancel();
    if (!_events.isClosed) await _events.close();
  }
}
