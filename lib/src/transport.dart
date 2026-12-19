import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'errors.dart';
import 'version.dart';

const defaultBaseUrl = 'https://api.plotweaver.app/v1';
const _tokenPrefix = 'pw_tmp_';
const _retryStatus = {429, 502, 503, 504};
const _noRetryCodes = {'usage_limit_reached'};
const _refreshEarly = Duration(seconds: 30);
const _maxRetryWait = Duration(seconds: 30);

/// Compiled for the web (Flutter web or dart2js/dart2wasm).
const bool isWeb = bool.fromEnvironment('dart.library.js_interop');

/// An audio or video file to upload.
class AudioFile {
  const AudioFile(this.bytes, {this.filename = 'audio.wav'});

  final Uint8List bytes;
  final String filename;
}

/// When a client token expires, read from its payload; null if it can't be read.
DateTime? tokenExpiry(String token) {
  try {
    final body = token.substring(_tokenPrefix.length).split('.').first;
    final data = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(body))));
    final e = (data as Map)['e'];
    return e is int ? DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true) : null;
  } catch (_) {
    return null;
  }
}

typedef FormBuilder = void Function(http.MultipartRequest request);

/// Sends requests with retries, timeouts and the right credential.
class Transport {
  Transport({
    String? apiKey,
    Object? token,
    String? baseUrl,
    this.timeout = const Duration(seconds: 120),
    this.maxRetries = 2,
    http.Client? httpClient,
    Map<String, String>? defaultHeaders,
    bool dangerouslyAllowBrowser = false,
  })  : baseUrl = (baseUrl ?? defaultBaseUrl).replaceAll(RegExp(r'/+$'), ''),
        _client = httpClient ?? http.Client(),
        _ownsClient = httpClient == null,
        _headers = {'X-PlotWeaver-Client': 'plotweaver-dart/$packageVersion', ...?defaultHeaders} {
    if (token == null && (apiKey == null || apiKey.isEmpty)) {
      throw PlotWeaverException(
          'No credential. Pass apiKey on your server, or token (a short-lived client token from your server) in an app.');
    }
    if (token != null && token is! String && token is! Future<String> Function()) {
      throw PlotWeaverException('token must be a String or a Future<String> Function()');
    }
    final isTokenCred = token != null || (apiKey ?? '').startsWith(_tokenPrefix);
    if (isWeb && !isTokenCred && !dangerouslyAllowBrowser) {
      throw PlotWeaverException('PlotWeaver API keys must not be used in a browser, where anyone can copy them. '
          'Mint a short-lived token on your server (POST /v1/tokens) and pass token here.');
    }
    if (token is Future<String> Function()) {
      _tokenSource = token;
    } else {
      _current = (token as String?) ?? apiKey;
    }
  }

  final String baseUrl;
  final Duration timeout;
  final int maxRetries;
  final http.Client _client;
  final bool _ownsClient;
  final Map<String, String> _headers;
  Future<String> Function()? _tokenSource;
  String? _current;
  DateTime? _currentExpiry;
  Future<String>? _refreshing;

  /// The key or token to send. A token from a token function is refreshed shortly before it expires.
  Future<String> credential({bool forceRefresh = false}) async {
    final source = _tokenSource;
    if (source == null) return _current!;
    final stale = _currentExpiry != null && _currentExpiry!.difference(DateTime.now().toUtc()) < _refreshEarly;
    if (forceRefresh || _current == null || stale) {
      _refreshing ??= () async {
        try {
          final t = await source();
          if (t.isEmpty) throw PlotWeaverException('The token function returned no token');
          _current = t;
          _currentExpiry = tokenExpiry(t);
          return t;
        } finally {
          _refreshing = null;
        }
      }();
      return _refreshing!;
    }
    return _current!;
  }

  bool get hasTokenSource => _tokenSource != null;

  Uri url(String path, [Map<String, Object?>? query]) {
    final q = <String, String>{};
    query?.forEach((k, v) {
      if (v != null) q[k] = '$v';
    });
    final u = Uri.parse(baseUrl + path);
    return q.isEmpty ? u : u.replace(queryParameters: {...u.queryParameters, ...q});
  }

  /// Sends a request; returns a successful response or throws the matching exception.
  /// A multipart body is rebuilt for each attempt with [form].
  Future<http.StreamedResponse> send(
    String method,
    String path, {
    Map<String, Object?>? query,
    Object? json,
    FormBuilder? form,
    Duration? timeout,
  }) async {
    final uri = url(path, query);
    var refreshed = false;
    for (var attempt = 0;; attempt++) {
      final credential = await this.credential();
      final http.BaseRequest req;
      if (form != null) {
        final m = http.MultipartRequest(method, uri);
        form(m);
        req = m;
      } else {
        final r = http.Request(method, uri);
        if (json != null) {
          r.headers['Content-Type'] = 'application/json';
          r.body = jsonEncode(json);
        }
        req = r;
      }
      req.headers.addAll(_headers);
      req.headers['X-API-Key'] = credential;
      http.StreamedResponse res;
      try {
        res = await _client.send(req).timeout(timeout ?? this.timeout);
      } on TimeoutException {
        if (attempt < maxRetries) {
          await Future<void>.delayed(_backoff(attempt, null));
          continue;
        }
        throw RequestTimeoutException('Request timed out: $method $path');
      } on http.ClientException catch (e) {
        if (attempt < maxRetries) {
          await Future<void>.delayed(_backoff(attempt, null));
          continue;
        }
        throw ConnectionException('Could not reach PlotWeaver: ${e.message}');
      }
      if (res.statusCode >= 200 && res.statusCode < 300) return res;
      final text = await res.stream.bytesToString();
      final err = errorFor(res.statusCode, text, res.headers);
      if (res.statusCode == 401 && _tokenSource != null && !refreshed) {
        refreshed = true; // the token ran out: fetch a fresh one once
        await this.credential(forceRefresh: true);
        attempt--;
        continue;
      }
      if (attempt < maxRetries && _retryStatus.contains(res.statusCode) && !_noRetryCodes.contains(err.code)) {
        await Future<void>.delayed(_backoff(attempt, err.retryAfter));
        continue;
      }
      throw err;
    }
  }

  Future<Map<String, dynamic>> json(String method, String path,
      {Map<String, Object?>? query, Object? json, FormBuilder? form}) async {
    final res = await send(method, path, query: query, json: json, form: form);
    return jsonDecode(await res.stream.bytesToString()) as Map<String, dynamic>;
  }

  Future<List<dynamic>> jsonList(String method, String path, {Map<String, Object?>? query}) async {
    final res = await send(method, path, query: query);
    return jsonDecode(await res.stream.bytesToString()) as List<dynamic>;
  }

  Future<(Uint8List, Map<String, String>)> bytes(String method, String path,
      {Object? json, FormBuilder? form, Map<String, Object?>? query}) async {
    final res = await send(method, path, json: json, form: form, query: query);
    return (await res.stream.toBytes(), res.headers);
  }

  Duration _backoff(int attempt, int? retryAfter) {
    if (retryAfter != null) {
      final d = Duration(seconds: retryAfter);
      return d > _maxRetryWait ? _maxRetryWait : d;
    }
    final ms = 500 * pow(2, attempt) + Random().nextInt(250);
    return Duration(milliseconds: min(ms.toInt(), _maxRetryWait.inMilliseconds));
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}

/// Adds a form field, writing booleans as true/false and lists or maps as JSON. Null is skipped.
void addField(http.MultipartRequest r, String name, Object? value) {
  if (value == null) return;
  r.fields[name] =
      value is bool ? (value ? 'true' : 'false') : (value is List || value is Map ? jsonEncode(value) : '$value');
}

void addFile(http.MultipartRequest r, String name, AudioFile file) {
  r.files.add(http.MultipartFile.fromBytes(name, file.bytes, filename: file.filename));
}
