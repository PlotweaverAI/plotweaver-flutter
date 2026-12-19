import 'dart:convert';

/// Any error from the PlotWeaver library.
class PlotWeaverException implements Exception {
  PlotWeaverException(this.message);

  final String message;

  @override
  String toString() => 'PlotWeaverException: $message';
}

/// The API answered with an error status.
class ApiException extends PlotWeaverException {
  ApiException(
    super.message, {
    required this.statusCode,
    this.code,
    this.requestId,
    this.retryAfter,
    this.body,
  });

  /// The HTTP status, for example 402.
  final int statusCode;

  /// `detail.code` when the API gives one, for example `usage_limit_reached` or `token_scope`.
  final String? code;

  /// Quote this when contacting support.
  final String? requestId;

  /// Seconds to wait before retrying, from the `Retry-After` header.
  final int? retryAfter;

  /// The parsed response body.
  final Object? body;

  @override
  String toString() => '${runtimeType.toString()} ($statusCode${code != null ? ' $code' : ''}): $message'
      '${requestId != null ? ' [request $requestId]' : ''}';
}

/// 400, 413 or 422: the request was not valid.
class BadRequestException extends ApiException {
  BadRequestException(super.message,
      {required super.statusCode, super.code, super.requestId, super.retryAfter, super.body});
}

/// 401: missing, invalid, revoked or expired key or token.
class AuthenticationException extends ApiException {
  AuthenticationException(super.message,
      {required super.statusCode, super.code, super.requestId, super.retryAfter, super.body});
}

/// 402: no active plan or prepaid balance, or a payment is overdue.
class PaymentRequiredException extends ApiException {
  PaymentRequiredException(super.message,
      {required super.statusCode, super.code, super.requestId, super.retryAfter, super.body});
}

/// 403: not allowed (for example a token used outside its scopes, or a suspended account).
class PermissionDeniedException extends ApiException {
  PermissionDeniedException(super.message,
      {required super.statusCode, super.code, super.requestId, super.retryAfter, super.body});
}

/// 404: not found, for example an unknown voice.
class NotFoundException extends ApiException {
  NotFoundException(super.message,
      {required super.statusCode, super.code, super.requestId, super.retryAfter, super.body});
}

/// 429: a rate limit, this month's allowance, or an engine at capacity. See [retryAfter] and [code].
class RateLimitException extends ApiException {
  RateLimitException(super.message,
      {required super.statusCode, super.code, super.requestId, super.retryAfter, super.body});
}

/// 5xx: something failed on PlotWeaver's side.
class ServerException extends ApiException {
  ServerException(super.message,
      {required super.statusCode, super.code, super.requestId, super.retryAfter, super.body});
}

/// The API could not be reached.
class ConnectionException extends PlotWeaverException {
  ConnectionException(super.message);
}

/// The request took longer than the timeout.
class RequestTimeoutException extends PlotWeaverException {
  RequestTimeoutException(super.message);
}

/// Builds the right exception for an error response.
ApiException errorFor(int status, String bodyText, Map<String, String> headers) {
  Object? body;
  try {
    body = jsonDecode(bodyText);
  } catch (_) {
    body = bodyText.isEmpty ? null : bodyText;
  }
  final detail = body is Map && body.containsKey('detail') ? body['detail'] : body;
  String? code;
  String message;
  if (detail is Map) {
    code = detail['code'] is String ? detail['code'] as String : null;
    message = '${detail['message'] ?? detail['detail'] ?? code ?? 'Request failed'}';
  } else if (detail is List) {
    message = detail.map((item) {
      if (item is! Map) return '$item';
      final loc = ((item['loc'] as List?) ?? const []).where((p) => p != 'body').join('.');
      return loc.isEmpty ? '${item['msg']}' : '$loc: ${item['msg']}';
    }).join('; ');
    if (message.isEmpty) message = 'Validation failed';
  } else if (detail != null) {
    message = '$detail';
  } else {
    message = 'HTTP $status';
  }
  final retryAfter = int.tryParse(headers['retry-after'] ?? '');
  final requestId = headers['x-request-id'];
  switch (status) {
    case 400:
    case 413:
    case 422:
      return BadRequestException(message,
          statusCode: status, code: code, requestId: requestId, retryAfter: retryAfter, body: body);
    case 401:
      return AuthenticationException(message,
          statusCode: status, code: code, requestId: requestId, retryAfter: retryAfter, body: body);
    case 402:
      return PaymentRequiredException(message,
          statusCode: status, code: code, requestId: requestId, retryAfter: retryAfter, body: body);
    case 403:
      return PermissionDeniedException(message,
          statusCode: status, code: code, requestId: requestId, retryAfter: retryAfter, body: body);
    case 404:
      return NotFoundException(message,
          statusCode: status, code: code, requestId: requestId, retryAfter: retryAfter, body: body);
    case 429:
      return RateLimitException(message,
          statusCode: status, code: code, requestId: requestId, retryAfter: retryAfter, body: body);
  }
  if (status >= 500) {
    return ServerException(message,
        statusCode: status, code: code, requestId: requestId, retryAfter: retryAfter, body: body);
  }
  return ApiException(message,
      statusCode: status, code: code, requestId: requestId, retryAfter: retryAfter, body: body);
}
