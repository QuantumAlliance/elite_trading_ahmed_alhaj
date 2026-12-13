import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:elite_trading/core/constants/api_endpoints.dart';
import 'package:elite_trading/core/exceptions/app_exceptions.dart';
import 'package:elite_trading/core/services/api_service.dart';
import 'package:elite_trading/core/services/storage_service.dart';
import 'package:elite_trading/features/authentication/auth_service.dart';
import 'package:elite_trading/features/authentication/data/auth_validators.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers every request locally; nothing reaches the real backend.
class FakeAdapter implements HttpClientAdapter {
  int status = 200;
  Map<String, dynamic> body = {'success': true};
  RequestOptions? last;

  void reply(int s, Map<String, dynamic> b) {
    status = s;
    body = b;
  }

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    last = options;
    return ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> err(String msg, int code) => {
      'success': false,
      'message': msg,
      'statusCode': code,
      'errorSources': [
        {'path': '', 'message': msg}
      ],
    };

Future<StorageService> freshStorage({
  Map<String, Object> prefs = const {},
  Map<String, String> secure = const {},
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  FlutterSecureStorage.setMockInitialValues(Map.of(secure));
  final s = StorageService();
  await s.init();
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Secure token storage', () {
    test('migrates a legacy SharedPreferences token to secure storage',
        () async {
      final s = await freshStorage(prefs: {'auth_token': 'legacy-jwt'});
      expect(s.authToken, 'legacy-jwt');
      expect(s.getKeys().contains('auth_token'), isFalse,
          reason: 'plain-text copy must be deleted');
      expect(s.getBool(StorageKeys.rememberMe), isTrue);
    });

    test('fresh install ignores a token left in the Keychain', () async {
      final s = await freshStorage(secure: {'auth_token': 'old-install'});
      expect(s.authToken, isNull);
    });

    test('Remember me ON keeps the session across restarts', () async {
      final s = await freshStorage();
      await s.saveAuthToken('jwt-1', persist: true);
      final restarted = StorageService();
      await restarted.init(); // same mock stores
      expect(restarted.authToken, 'jwt-1');
    });

    test('Remember me OFF keeps the token in memory only', () async {
      final s = await freshStorage();
      await s.saveAuthToken('jwt-2', persist: false);
      expect(s.authToken, 'jwt-2');
      final restarted = StorageService();
      await restarted.init();
      expect(restarted.authToken, isNull);
    });

    test('clearAuthToken removes memory and disk copies', () async {
      final s = await freshStorage();
      await s.saveAuthToken('jwt-3', persist: true);
      await s.clearAuthToken();
      expect(s.hasAuthToken, isFalse);
      final restarted = StorageService();
      await restarted.init();
      expect(restarted.authToken, isNull);
    });
  });

  group('ApiService error and session handling', () {
    late FakeAdapter adapter;
    late StorageService storage;
    late int expiredCalls;
    final api = ApiService();
    final auth = AuthService(apiService: api);

    setUp(() async {
      Get.reset();
      storage = await freshStorage();
      Get.put<StorageService>(storage);
      adapter = FakeAdapter();
      api.dio.httpClientAdapter = adapter;
      expiredCalls = 0;
      ApiService.onSessionExpired = () => expiredCalls++;
    });

    test('401 with the session token fires session expiry', () async {
      await storage.saveAuthToken('session', persist: false);
      adapter.reply(401, err('You are not authorized', 401));
      await expectLater(auth.myProfile(), throwsA(isA<UnauthorizedException>()));
      expect(expiredCalls, 1);
      expect(adapter.last!.headers['Authorization'], 'Bearer session');
    });

    test('500 "jwt expired" on a session request is treated as expiry',
        () async {
      await Future.delayed(const Duration(seconds: 2)); // debounce window
      await storage.saveAuthToken('session', persist: false);
      adapter.reply(500, err('jwt expired', 500));
      await expectLater(auth.myProfile(), throwsA(isA<UnauthorizedException>()));
      expect(expiredCalls, 1);
    });

    test('401 on login is a credentials error, not session expiry', () async {
      adapter.reply(401, err('Password is incorrect.', 401));
      await expectLater(
        auth.login(email: 'a@b.co', password: 'x'),
        throwsA(isA<ServerException>()
            .having((e) => e.message, 'message', 'Password is incorrect.')),
      );
      expect(expiredCalls, 0);
    });

    test('OTP request keeps its own temp token and maps jwt errors',
        () async {
      await storage.saveAuthToken('session', persist: false);
      adapter.reply(500, err('jwt malformed', 500));
      await expectLater(
        auth.verifyOtp(otp: '123456', tempToken: 'temp-otp'),
        throwsA(isA<ServerException>().having(
            (e) => e.message, 'message', FriendlyErrors.expiredCode)),
      );
      expect(adapter.last!.headers['Authorization'], 'Bearer temp-otp',
          reason: 'session token must not overwrite the OTP token');
      expect(expiredCalls, 0);
    });

    test('403 about a subscription → SubscriptionRequiredException',
        () async {
      await storage.saveAuthToken('session', persist: false);
      adapter.reply(403, err('Active subscription required', 403));
      await expectLater(api.get(ApiEndpoints.postsApp),
          throwsA(isA<SubscriptionRequiredException>()));
    });

    test('other 403 → ForbiddenException, not a paywall', () async {
      await storage.saveAuthToken('session', persist: false);
      adapter.reply(403, err('Your account has been blocked', 403));
      await expectLater(
        api.get(ApiEndpoints.postsApp),
        throwsA(allOf(isA<ForbiddenException>(),
            isNot(isA<SubscriptionRequiredException>()))),
      );
      expect(expiredCalls, 0);
    });

    test('readable backend messages pass through', () async {
      adapter.reply(404, err('This account does not exist.', 404));
      await expectLater(
        auth.forgotPassword(email: 'nobody@example.invalid'),
        throwsA(isA<ServerException>().having(
            (e) => e.message, 'message', 'This account does not exist.')),
      );
    });

    test('technical backend messages are replaced', () async {
      adapter.reply(
          400, err('Cast to ObjectId failed for value "x" at path "_id"', 400));
      await expectLater(
        api.get(ApiEndpoints.myProfile),
        throwsA(isA<ServerException>().having((e) => e.message, 'message',
            'Please check the information you entered and try again.')),
      );
      adapter.reply(500, err('TypeError: Cannot read properties of undefined', 500));
      await expectLater(
        api.get(ApiEndpoints.myProfile),
        throwsA(isA<ServerException>()
            .having((e) => e.message, 'message', FriendlyErrors.server)),
      );
    });

    test('login parses user and token', () async {
      adapter.reply(200, {
        'success': true,
        'data': {
          'token': 'jwt-ok',
          'user': {
            '_id': 'u1',
            'email': 'a@b.co',
            'firstName': 'A',
            'subscriptionStatus': 'active',
          },
        },
      });
      final r = await auth.login(email: 'a@b.co', password: 'pass1234');
      expect(r.token, 'jwt-ok');
      expect(r.user.id, 'u1');
      expect(adapter.last!.data, {'email': 'a@b.co', 'password': 'pass1234'});
    });

    test('register returns the temp token', () async {
      adapter.reply(201, {
        'success': true,
        'data': {'token': 'reg-temp'}
      });
      final t = await auth.register(
        firstName: 'A',
        lastName: 'B',
        email: 'a@b.co',
        password: 'pass1234',
        confirmPassword: 'pass1234',
      );
      expect(t, 'reg-temp');
    });
  });

  group('Password validation', () {
    test('rejects weak passwords', () {
      expect(AuthValidators.newPassword(''), isNotNull);
      expect(AuthValidators.newPassword('short1'), isNotNull);
      expect(AuthValidators.newPassword('onlyletters'), isNotNull);
      expect(AuthValidators.newPassword('12345678'), isNotNull);
      expect(AuthValidators.newPassword(' pass1234'), isNotNull);
      expect(AuthValidators.newPassword('a1' * 40), isNotNull);
    });

    test('accepts a valid password', () {
      expect(AuthValidators.newPassword('pass1234'), isNull);
    });

    test('confirm must match', () {
      expect(AuthValidators.confirmPassword('pass1234', 'pass1235'), isNotNull);
      expect(AuthValidators.confirmPassword('pass1234', 'pass1234'), isNull);
    });
  });

  group('FriendlyErrors', () {
    test('maps JWT errors and 5xx', () {
      expect(FriendlyErrors.forStatus(500, 'jwt malformed'),
          FriendlyErrors.sessionExpired);
      expect(FriendlyErrors.forStatus(502, 'Bad gateway'), FriendlyErrors.server);
      expect(FriendlyErrors.forStatus(429, null), contains('Too many'));
    });
  });
}
