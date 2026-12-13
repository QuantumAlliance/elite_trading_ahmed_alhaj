/// Form validators shared by the auth and change-password screens.
///
/// New passwords (register, reset, change) must meet [newPassword]. Sign-in
/// only checks that a password was typed, so accounts created before these
/// rules still work.
abstract class AuthValidators {
  AuthValidators._();

  static const int minPasswordLength = 8;
  static const int maxPasswordLength = 64;

  static final RegExp _letter = RegExp(r'[A-Za-z]');
  static final RegExp _digit = RegExp(r'\d');

  static String? newPassword(Object? value) {
    final v = value?.toString() ?? '';
    if (v.isEmpty) return 'Please enter a password';
    if (v.trim() != v) return 'Password cannot start or end with a space';
    if (v.length < minPasswordLength) {
      return 'Password must be at least $minPasswordLength characters';
    }
    if (v.length > maxPasswordLength) {
      return 'Password must be at most $maxPasswordLength characters';
    }
    if (!_letter.hasMatch(v) || !_digit.hasMatch(v)) {
      return 'Password must contain at least one letter and one number';
    }
    return null;
  }

  static String? confirmPassword(Object? value, String password) {
    if (value == null || value.toString().isEmpty) return 'Please confirm your password';
    if (value.toString() != password) return 'Passwords do not match';
    return null;
  }

  static String? requiredName(Object? value, String label) {
    final v = value?.toString().trim() ?? '';
    if (v.isEmpty) return 'Please enter your $label';
    if (v.length > 50) return '$label is too long';
    return null;
  }
}
