import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart' hide Response, FormData, MultipartFile;
import '../constants/api_constants.dart';
import '../constants/api_endpoints.dart';
import '../exceptions/app_exceptions.dart';
import 'api_logger.dart';
import 'storage_service.dart';

class ApiService {
  static final ApiService _instance = ApiService._internal();
  late Dio _dio;

  factory ApiService() => _instance;

  /// Called once when a request made with the user's session token comes
  /// back 401 (or with a JWT error). [AuthController] registers this to clear
  /// the session and return to the sign-in screen.
  static void Function()? onSessionExpired;

  /// Marks a request that carries its own short-lived token (OTP / reset
  /// flows) so a 401 there is not treated as the session expiring.
  static const String _customTokenKey = 'customToken';

  /// Endpoints that never use the session token. A 401 from these means
  /// bad credentials or an expired code, not an expired session.
  static const Set<String> _publicAuthPaths = {
    ApiEndpoints.login,
    ApiEndpoints.register,
    ApiEndpoints.forgotPassword,
    ApiEndpoints.verifyOtp,
    ApiEndpoints.verifyForgotOtp,
    ApiEndpoints.resendOtp,
    ApiEndpoints.resetPassword,
  };

  static final RegExp _subscriptionHint = RegExp(
    r'subscri|plan|premium|upgrade|trial|vip|paywall|purchase',
    caseSensitive: false,
  );

  ApiService._internal() {
    _dio = Dio(
      BaseOptions(
        baseUrl: ApiConstants.baseUrl,
        headers: ApiConstants.defaultHeaders,
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 30),
        // Every status is returned as a Response and classified in
        // [_checkResponse], so 401/403/5xx are handled in one place.
        validateStatus: (status) => status != null,
      ),
    );

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          // Inject the session token unless the caller already set its own
          // Authorization header (OTP / reset-password temp tokens).
          final hasOwnAuth = options.headers.keys
              .any((k) => k.toLowerCase() == 'authorization');
          if (!hasOwnAuth) {
            try {
              final token = Get.find<StorageService>().authToken;
              if (token != null && token.isNotEmpty) {
                options.headers['Authorization'] = 'Bearer $token';
              }
            } catch (_) {
              // StorageService may not be ready during early init – skip
            }
          }

          ApiLogger.request(options);
          return handler.next(options);
        },
        onResponse: (response, handler) {
          ApiLogger.response(response);
          return handler.next(response);
        },
        onError: (error, handler) {
          ApiLogger.error(error);
          return handler.next(error);
        },
      ),
    );
  }

  Dio get dio => _dio;

  bool _sessionExpiryInFlight = false;

  // ─── Helpers ──────────────────────────────────────────────────────────────

  /// Extracts the raw message from a backend error body.
  ///
  /// The backend sends: { success: false, message: "...", errorSources: [...] }
  static String? _rawMessage(dynamic data) {
    try {
      if (data is Map<String, dynamic>) {
        // Detailed validation sources: backend uses errorSources (or errorSoures / errorMessages)
        final sources =
            data['errorSources'] ?? data['errorSoures'] ?? data['errorMessages'];
        if (sources is List && sources.isNotEmpty) {
          final messages = <String>[];
          for (final item in sources) {
            if (item is Map<String, dynamic>) {
              final msg = item['message'];
              if (msg is String && msg.trim().isNotEmpty) {
                messages.add(msg.trim());
              }
            } else if (item is String && item.trim().isNotEmpty) {
              messages.add(item.trim());
            }
          }
          if (messages.isNotEmpty) {
            return messages.toSet().join('. ');
          }
        }

        // Top-level message (most common)
        if (data['message'] is String &&
            (data['message'] as String).trim().isNotEmpty) {
          return (data['message'] as String).trim();
        }
      }
    } catch (_) {}
    return null;
  }

  /// Throws the right [AppException] for a non-2xx/3xx response.
  Response _checkResponse(Response response) {
    final status = response.statusCode ?? 0;
    if (status < 400) return response;

    final request = response.requestOptions;
    final raw = _rawMessage(response.data);
    final usedCustomToken = request.extra[_customTokenKey] == true;
    final isPublicAuth = _publicAuthPaths.contains(request.path);
    final usedSessionToken = !usedCustomToken &&
        !isPublicAuth &&
        request.headers.keys.any((k) => k.toLowerCase() == 'authorization');
    final tokenError = FriendlyErrors.isTokenError(raw);

    // Short-lived OTP / reset token rejected → the code flow has expired.
    if (usedCustomToken && (status == 401 || tokenError)) {
      throw ServerException(FriendlyErrors.expiredCode, status);
    }

    // The user's own session was rejected → sign them out once.
    if (usedSessionToken && (status == 401 || tokenError)) {
      _notifySessionExpired();
      throw UnauthorizedException();
    }

    if (status == 403) {
      if (raw != null && _subscriptionHint.hasMatch(raw)) {
        throw SubscriptionRequiredException(
            FriendlyErrors.forStatus(status, raw));
      }
      throw ForbiddenException(
          raw == null ? null : FriendlyErrors.forStatus(status, raw));
    }

    throw ServerException(FriendlyErrors.forStatus(status, raw), status);
  }

  void _notifySessionExpired() {
    if (_sessionExpiryInFlight) return;
    _sessionExpiryInFlight = true;
    try {
      onSessionExpired?.call();
    } finally {
      // Let parallel requests that fail in the same burst be ignored.
      Future.delayed(const Duration(seconds: 2),
          () => _sessionExpiryInFlight = false);
    }
  }

  AppException _handleDioError(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return TimeoutException('Request timed out. Please try again.');

      case DioExceptionType.connectionError:
        return NoInternetException('No internet connection. Please check your network.');

      case DioExceptionType.badResponse:
        final response = error.response;
        if (response != null) {
          try {
            _checkResponse(response);
          } on AppException catch (e) {
            return e;
          }
        }
        return ServerException(FriendlyErrors.generic, response?.statusCode);

      case DioExceptionType.cancel:
        return UnknownException('Request was cancelled.');

      case DioExceptionType.badCertificate:
        return ServerException(
            'Secure connection failed. Please check your network.', null);

      case DioExceptionType.unknown:
        if (error.message?.contains('SocketException') ?? false) {
          return NoInternetException('No internet connection.');
        }
        return ServerException(FriendlyErrors.generic, null);

      default:
        return ServerException(FriendlyErrors.generic, null);
    }
  }

  /// Runs a Dio call and converts every failure into an [AppException].
  Future<Response> _send(Future<Response> Function() call) async {
    try {
      return _checkResponse(await call());
    } on AppException {
      rethrow;
    } on DioException catch (e) {
      throw _handleDioError(e);
    } catch (e) {
      debugPrint('ApiService unexpected error: $e');
      throw ServerException(FriendlyErrors.generic, null);
    }
  }

  // ─── Public Methods ───────────────────────────────────────────────────────

  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
  }) async {
    return _send(() => _dio.get(
        path,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      ));
  }

  Future<Response> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
  }) async {
    return _send(() => _dio.post(
        path,
        data: data,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      ));
  }

  Future<Response> put(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
  }) async {
    return _send(() => _dio.put(
        path,
        data: data,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      ));
  }

  Future<Response> patch(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
  }) async {
    return _send(() => _dio.patch(
        path,
        data: data,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      ));
  }

  Future<Response> delete(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
  }) async {
    return _send(() => _dio.delete(
        path,
        data: data,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      ));
  }

  /// POST with a custom [Authorization] header (e.g. temporary OTP tokens).
  Future<Response> postWithToken(
    String path, {
    required String token,
    dynamic data,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    return _send(() => _dio.post(
        path,
        data: data,
        queryParameters: queryParameters,
        options: Options(
          headers: {'Authorization': 'Bearer $token'},
          extra: {_customTokenKey: true},
        ),
        cancelToken: cancelToken,
      ));
  }

  Future<Response> uploadFile(
    String path, {
    required MultipartFile file,
    String fieldName = 'file',
    Map<String, dynamic>? data,
    Options? options,
    CancelToken? cancelToken,
  }) async {
    final formData = FormData.fromMap({fieldName: file, ...?data});
    return _send(() => _dio.post(
          path,
          data: formData,
          options: options,
          cancelToken: cancelToken,
        ));
  }

  void dispose() {
    _dio.close();
  }
}
