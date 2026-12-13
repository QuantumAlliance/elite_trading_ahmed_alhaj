abstract class AppException implements Exception {
  final String message;

  final String? details;

  AppException(this.message, [this.details]);

  @override
  String toString() {
    if (details != null) {
      return '$message: $details';
    }
    return message;
  }
}

class NoInternetException extends AppException {
  NoInternetException([String? details])
      : super('No internet connection', details);
}

class TimeoutException extends AppException {
  TimeoutException([String? details])
      : super('Request timeout', details);
}

class ServerException extends AppException {
  /// HTTP status code (e.g., 404, 500)
  final int? statusCode;

  /// Creates a [ServerException] with a [message], optional [statusCode], and [details].
  ServerException(super.message, [this.statusCode, super.details]);

  @override
  String toString() {
    if (statusCode != null) {
      return 'ServerException ($statusCode): $message${details != null ? ' - $details' : ''}';
    }
    return super.toString();
  }
}

class ParsingException extends AppException {
  ParsingException([String? details])
      : super('Failed to parse data', details);
}

class CacheException extends AppException {
  CacheException([String? details])
      : super('Cache operation failed', details);
}

class NotFoundException extends AppException {
  NotFoundException([String? details])
      : super('Data not found', details);
}

class UnknownException extends AppException {
  UnknownException([String? details])
      : super('An unknown error occurred', details);
}

class SubscriptionRequiredException extends ServerException {
  SubscriptionRequiredException([String? msg])
      : super(
          msg ?? 'An active subscription is required to view this content.',
          403,
        );
}

/// 401 on a request made with the user's own session token: the session has
/// expired or was revoked. [ApiService] also fires its session-expired hook.
class UnauthorizedException extends ServerException {
  UnauthorizedException([String? msg])
      : super(msg ?? 'Your session has expired. Please log in again.', 401);
}

/// 403 that is *not* about a missing subscription (e.g. a blocked account or
/// a role check). Kept separate so it is never mistaken for a paywall.
class ForbiddenException extends ServerException {
  ForbiddenException([String? msg])
      : super(msg ?? "You don't have permission to do that.", 403);
}

/// Turns raw backend / transport errors into text that is safe to show users.
///
/// Backend validation messages such as "This account does not exist." are
/// already readable and pass through. Library internals (JWT errors, Mongo
/// errors, stack traces, route errors) are replaced with a plain message.
abstract class FriendlyErrors {
  FriendlyErrors._();

  static const String generic = 'Something went wrong. Please try again.';
  static const String server =
      'Our server is having trouble right now. Please try again shortly.';
  static const String expiredCode =
      'This verification session has expired. Please request a new code.';
  static const String sessionExpired =
      'Your session has expired. Please log in again.';

  static final RegExp _jwt = RegExp(
    r'jwt|jsonwebtoken|invalid signature|invalid token|token expired|'
    r'expired token|TokenExpiredError|JsonWebTokenError',
    caseSensitive: false,
  );

  static final RegExp _technical = RegExp(
    r'Cast to ObjectId|E11000|MongoServerError|MongoError|ValidationError:|'
    r'TypeError|ReferenceError|SyntaxError|Cannot read propert|undefined|'
    r'null is not|Route Not Found|ECONNREFUSED|ENOTFOUND|stack|at Object\.|'
    r'Unexpected token|Internal Server Error|DioException|SocketException|'
    r'HandshakeException|XMLHttpRequest|<html',
    caseSensitive: false,
  );

  /// True when [message] is a JWT/token error coming from the backend.
  static bool isTokenError(String? message) =>
      message != null && _jwt.hasMatch(message);

  /// Maps an HTTP [status] and raw backend [message] to user-facing text.
  static String forStatus(int? status, String? message) {
    final raw = message?.trim() ?? '';

    if (isTokenError(raw)) return sessionExpired;

    if (status != null && status >= 500) return server;

    final readable = raw.isNotEmpty &&
        raw.length <= 200 &&
        !_technical.hasMatch(raw);
    if (readable) return raw;

    switch (status) {
      case 400:
      case 422:
        return 'Please check the information you entered and try again.';
      case 401:
        return sessionExpired;
      case 403:
        return "You don't have permission to do that.";
      case 404:
        return "We couldn't find what you were looking for.";
      case 409:
        return 'This already exists.';
      case 429:
        return 'Too many attempts. Please wait a moment and try again.';
      default:
        return generic;
    }
  }
}
