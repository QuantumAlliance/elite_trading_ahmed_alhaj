import 'package:dio/dio.dart';
import 'package:elite_trading/core/services/api_logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('passwords, OTPs and tokens are masked, nested too', () {
    final out = ApiLogger.redact({
      'email': 'a@b.c',
      'password': 'Secret123!',
      'confirmPassword': 'Secret123!',
      'otp': '123456',
      'data': {
        'token': 'eyJhbGciOiJIUzI1NiJ9.payload.sig',
        'user': {'name': 'Rakib'},
        'list': [
          {'accessToken': 'abc'}
        ],
      },
    }) as Map;

    expect(out['email'], 'a@b.c');
    expect(out['password'], '***');
    expect(out['confirmPassword'], '***');
    expect(out['otp'], '***');
    expect(out['data']['token'], '***');
    expect(out['data']['user']['name'], 'Rakib');
    expect(out['data']['list'][0]['accessToken'], '***');
  });

  test('Authorization header keeps only the ends of the token', () {
    expect(ApiLogger.maskToken('Bearer eyJhbGciOiJIUzI1NiJ9.abcdef.wxyz1234'),
        'Bearer eyJhbG…1234');
    expect(ApiLogger.maskToken('Bearer short'), 'Bearer ***');
  });

  test('logs a request/response pair without leaking secrets', () {
    final printed = <String>[];
    final original = debugPrint;
    debugPrint = (String? m, {int? wrapWidth}) => printed.add(m ?? '');
    addTearDown(() => debugPrint = original);

    final req = RequestOptions(
      path: '/api/v1/user/login',
      method: 'POST',
      data: {'email': 'a@b.c', 'password': 'Secret123!'},
      headers: {'Authorization': 'Bearer eyJhbGciOiJIUzI1NiJ9.abcdef.wxyz1234'},
    );
    ApiLogger.request(req);
    ApiLogger.response(Response(
      requestOptions: req,
      statusCode: 200,
      data: {
        'success': true,
        'message': 'Login complete!',
        'data': {'token': 'eyJhbGciOiJIUzI1NiJ9.real.token'},
      },
    ));

    final all = printed.join('\n');
    expect(all, contains('POST'));
    expect(all, contains('/api/v1/user/login'));
    expect(all, contains('200'));
    expect(all, contains('Login complete!'));
    expect(all, isNot(contains('Secret123!')));
    expect(all, isNot(contains('real.token')));
    expect(all, isNot(contains('abcdef.wxyz1234')));
  });
}
