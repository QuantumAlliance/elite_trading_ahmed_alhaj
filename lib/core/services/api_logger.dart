import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Colored request/response logging for [ApiService] (debug builds only).
///
/// ```
/// ┌─ → GET /api/v1/subscription/user/current  #12
/// │  query: {page: 1}
/// │  body: { ... }
/// └─────────
/// ┌─ ← 200 OK GET /api/v1/subscription/user/current  #12  184ms
/// │  { "success": true, ... }
/// └─────────
/// ```
///
/// Colors: requests cyan, 2xx green, 3xx/4xx yellow, 5xx and network errors
/// red. Passwords, OTPs and tokens are masked, so the log is safe to share.
/// Colors show in the `flutter run` terminal, VS Code and Android Studio
/// consoles; pass `--dart-define=API_LOG_COLOR=false` to print plain text.
class ApiLogger {
  ApiLogger._();

  /// Turn the whole logger off with `--dart-define=API_LOG=false`.
  static const bool enabled =
      kDebugMode && bool.fromEnvironment('API_LOG', defaultValue: true);

  static const bool _color = bool.fromEnvironment('API_LOG_COLOR', defaultValue: true);

  /// Longest body printed before it is cut short.
  static const int maxBodyLines = 80;

  static const _reset = '\x1B[0m';
  static const _bold = '\x1B[1m';
  static const _dim = '\x1B[2m';
  static const _red = '\x1B[31m';
  static const _green = '\x1B[32m';
  static const _yellow = '\x1B[33m';
  static const _blue = '\x1B[34m';
  static const _magenta = '\x1B[35m';
  static const _cyan = '\x1B[36m';
  static const _gray = '\x1B[90m';

  static const _startKey = 'apiLogStart';
  static const _idKey = 'apiLogId';
  static int _counter = 0;

  /// Keys whose values are never printed.
  static const Set<String> _secretKeys = {
    'password',
    'confirmpassword',
    'oldpassword',
    'newpassword',
    'otp',
    'token',
    'accesstoken',
    'refreshtoken',
    'authorization',
    'secret',
    'clientsecret',
  };

  static String _c(String code, String text) =>
      _color ? '$code$text$_reset' : text;

  // ── Request ──────────────────────────────────────────────────────────────

  static void request(RequestOptions o) {
    if (!enabled) return;
    final id = ++_counter;
    o.extra[_startKey] = DateTime.now().millisecondsSinceEpoch;
    o.extra[_idKey] = id;

    final lines = <String>[
      _c(_cyan, '┌─ ') +
          _c('$_bold$_cyan', '→ ${o.method}') +
          ' ' +
          _c(_bold, o.path) +
          _c(_gray, '  #$id'),
    ];
    if (o.queryParameters.isNotEmpty) {
      lines.add(_c(_cyan, '│  ') +
          _c(_blue, 'query: ') +
          o.queryParameters.toString());
    }
    final auth = o.headers.entries
        .where((e) => e.key.toLowerCase() == 'authorization')
        .map((e) => e.value?.toString() ?? '')
        .firstOrNull;
    if (auth != null && auth.isNotEmpty) {
      lines.add(_c(_cyan, '│  ') + _c(_gray, 'auth: ${maskToken(auth)}'));
    }
    if (o.data != null) {
      lines.add(_c(_cyan, '│  ') + _c(_blue, 'body:'));
      for (final l in _bodyLines(o.data)) {
        lines.add(_c(_cyan, '│  ') + _c(_magenta, l));
      }
    }
    lines.add(_c(_cyan, '└─────────'));
    _emit(lines);
  }

  // ── Response ─────────────────────────────────────────────────────────────

  static void response(Response r) {
    if (!enabled) return;
    final o = r.requestOptions;
    final status = r.statusCode ?? 0;
    final color = status >= 500
        ? _red
        : status >= 300
            ? _yellow
            : _green;

    final lines = <String>[
      _c(color, '┌─ ') +
          _c('$_bold$color', '← $status ${r.statusMessage ?? ''}'.trimRight()) +
          ' ' +
          _c(_gray, o.method) +
          ' ' +
          _c(_bold, o.path) +
          _c(_gray, '  #${o.extra[_idKey] ?? '?'}  ${_elapsed(o)}'),
    ];
    final message = _messageOf(r.data);
    if (message != null) {
      lines.add(_c(color, '│  ') + _c('$_bold$color', 'message: $message'));
    }
    for (final l in _bodyLines(r.data)) {
      lines.add(_c(color, '│  ') + _c(_dim, l));
    }
    lines.add(_c(color, '└─────────'));
    _emit(lines);
  }

  // ── Error (no response: timeout, DNS, offline…) ──────────────────────────

  static void error(DioException e) {
    if (!enabled) return;
    final o = e.requestOptions;
    if (e.response != null) {
      response(e.response!);
      return;
    }
    _emit([
      _c(_red, '┌─ ') +
          _c('$_bold$_red', '✗ ${e.type.name}') +
          ' ' +
          _c(_gray, o.method) +
          ' ' +
          _c(_bold, o.path) +
          _c(_gray, '  #${o.extra[_idKey] ?? '?'}  ${_elapsed(o)}'),
      _c(_red, '│  ') + _c(_red, e.message ?? e.error?.toString() ?? 'Unknown error'),
      _c(_red, '└─────────'),
    ]);
  }

  // ── Helpers ──────────────────────────────────────────────────────────────

  /// 'Bearer eyJhbGciOi…4f2c' → keeps the scheme, the first 6 and last 4.
  @visibleForTesting
  static String maskToken(String value) {
    final parts = value.split(' ');
    final token = parts.last;
    final masked = token.length <= 12
        ? '***'
        : '${token.substring(0, 6)}…${token.substring(token.length - 4)}';
    return parts.length > 1 ? '${parts.first} $masked' : masked;
  }

  /// Copy of [data] with every secret value replaced by '***'.
  @visibleForTesting
  static dynamic redact(dynamic data) {
    if (data is Map) {
      return data.map((k, v) => MapEntry(
            k,
            _secretKeys.contains(k.toString().toLowerCase())
                ? '***'
                : redact(v),
          ));
    }
    if (data is List) return data.map(redact).toList();
    return data;
  }

  static List<String> _bodyLines(dynamic data) {
    String text;
    if (data is FormData) {
      final fields = data.fields.map((f) =>
          '${f.key}: ${_secretKeys.contains(f.key.toLowerCase()) ? '***' : f.value}');
      final files = data.files.map(
          (f) => '${f.key}: <file ${f.value.filename ?? ''} ${f.value.length} B>');
      text = [...fields, ...files].join('\n');
    } else if (data is Map || data is List) {
      text = const JsonEncoder.withIndent('  ').convert(redact(data));
    } else if (data is String) {
      try {
        text = const JsonEncoder.withIndent('  ')
            .convert(redact(jsonDecode(data)));
      } catch (_) {
        text = data;
      }
    } else {
      text = data?.toString() ?? '';
    }

    final lines = const LineSplitter().convert(text);
    if (lines.length <= maxBodyLines) return lines;
    return [
      ...lines.take(maxBodyLines),
      '… ${lines.length - maxBodyLines} more lines',
    ];
  }

  static String? _messageOf(dynamic data) {
    if (data is Map && data['message'] is String) return data['message'] as String;
    return null;
  }

  static String _elapsed(RequestOptions o) {
    final start = o.extra[_startKey];
    if (start is! int) return '';
    return '${DateTime.now().millisecondsSinceEpoch - start}ms';
  }

  /// One debugPrint per line: Android logcat cuts lines over ~1000 chars.
  static void _emit(List<String> lines) {
    for (final l in lines) {
      debugPrint(l);
    }
  }
}
