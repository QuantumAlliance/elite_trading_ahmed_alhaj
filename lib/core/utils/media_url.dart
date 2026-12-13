import 'package:elite_trading/core/constants/api_constants.dart';

/// Turns a media path from the API into a full URL.
///
/// Returns '' for null/empty input, the value unchanged if it is already an
/// absolute URL, otherwise joins it onto [ApiConstants.baseUrl].
String resolveMediaUrl(String? path) {
  final value = path?.trim() ?? '';
  if (value.isEmpty) return '';
  if (value.startsWith('http://') || value.startsWith('https://')) {
    return value;
  }
  final base = ApiConstants.baseUrl.endsWith('/')
      ? ApiConstants.baseUrl.substring(0, ApiConstants.baseUrl.length - 1)
      : ApiConstants.baseUrl;
  final rel = value.startsWith('/') ? value : '/$value';
  return '$base$rel';
}
