import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/di/dependency_injection.dart';
import '../../../../core/exceptions/app_exceptions.dart';
import '../../../../core/routes/app_routes.dart';
import '../../../../core/services/api_service.dart';
import '../../../../core/services/storage_service.dart';
import '../../auth_service.dart';
import '../../data/user_model.dart';

/// AuthController wires every authentication screen to the real backend.
///
/// Flow overview
/// ─────────────
/// Register  → verifyOtp(register) → Login → [subscripFirstPage]
/// ForgotPW  → verifyOtp(forgot)   → ResetPassword → [signInScreen]
class AuthController extends GetxController {
  // ─── Dependencies ────────────────────────────────────────────────────────

  final AuthService _authService = AuthService();
  late final StorageService _storage;

  @override
  void onInit() {
    super.onInit();
    _storage = Get.find<StorageService>();
    ApiService.onSessionExpired = _handleSessionExpired;

    rememberMe.value = _storage.getBool(StorageKeys.rememberMe) ?? false;
    final savedEmail = _storage.getString(StorageKeys.rememberedEmail);
    if (rememberMe.value && savedEmail != null) {
      signInEmailController.text = savedEmail;
    }
  }

  // ─── Shared ──────────────────────────────────────────────────────────────

  /// Temporary token passed between steps (register → OTP, forgot → OTP etc.)
  final RxString _tempToken = ''.obs;

  String get tempToken => _tempToken.value;

  /// Email the current OTP was sent to (shown on the verification screen).
  final RxString pendingEmail = ''.obs;

  // Stores the currently authenticated user after login
  final Rx<UserModel?> currentUser = Rx<UserModel?>(null);

  // ─── Error Banner ─────────────────────────────────────────────────────────

  /// Set by each action; shown as a SnackBar and cleared before next attempt.
  final RxString errorMessage = ''.obs;

  void _showError(String msg) {
    errorMessage.value = msg;
    if (Get.isSnackbarOpen) Get.closeAllSnackbars();
    Get.snackbar(
      'Error',
      msg,
      backgroundColor: const Color(0xFF3A1010),
      colorText: Colors.white,
      snackPosition: SnackPosition.TOP,
      margin: const EdgeInsets.all(16),
      borderRadius: 12,
      duration: const Duration(seconds: 4),
      icon: const Icon(Icons.error_outline, color: Colors.redAccent),
    );
  }

  void _showSuccess(String msg) {
    if (Get.isSnackbarOpen) Get.closeAllSnackbars();
    Get.snackbar(
      'Success',
      msg,
      backgroundColor: const Color(0xFF0F3A1A),
      colorText: Colors.white,
      snackPosition: SnackPosition.TOP,
      margin: const EdgeInsets.all(16),
      borderRadius: 12,
      duration: const Duration(seconds: 3),
      icon: const Icon(Icons.check_circle_outline, color: Colors.greenAccent),
    );
  }

  String _friendlyError(AppException e) {
    if (e is NoInternetException)
      return 'No internet. Please check your connection.';
    if (e is TimeoutException) return 'Request timed out. Try again.';
    if (e is ServerException) return e.message; // already user-facing
    return FriendlyErrors.generic;
  }

  // ─── Form Keys ────────────────────────────────────────────────────────────

  final formKey = GlobalKey<FormState>();
  final verificationFormKey = GlobalKey<FormState>();
  final GlobalKey<FormState> registerFormKey = GlobalKey<FormState>();

  // ─── REGISTER ─────────────────────────────────────────────────────────────

  final TextEditingController firstNameController = TextEditingController();
  final TextEditingController lastNameController = TextEditingController();
  final TextEditingController registerEmailController = TextEditingController();
  final TextEditingController registerPasswordController =
      TextEditingController();
  final TextEditingController confirmPasswordController =
      TextEditingController();
  final RxBool isRegisterLoading = false.obs;

  Future<void> onRegisterPressed() async {
    if (!registerFormKey.currentState!.validate()) return;
    errorMessage.value = '';
    isRegisterLoading.value = true;

    try {
      final token = await _authService.register(
        firstName: firstNameController.text.trim(),
        lastName: lastNameController.text.trim(),
        email: registerEmailController.text.trim(),
        password: registerPasswordController.text,
        confirmPassword: confirmPasswordController.text,
      );
      _tempToken.value = token;
      pendingEmail.value = registerEmailController.text.trim();
      otpController.clear();
      otpErrorText.value = '';
      // Navigate to OTP screen for registration verification
      Get.toNamed(AppRoutes.verificationScreen,
          arguments: {'flow': 'register'});
    } on AppException catch (e) {
      _showError(_friendlyError(e));
    } catch (e) {
      _showError('Unexpected error. Please try again.');
    } finally {
      isRegisterLoading.value = false;
    }
  }

  // ─── SIGN IN ──────────────────────────────────────────────────────────────

  final TextEditingController signInEmailController = TextEditingController();
  final TextEditingController signInPasswordController =
      TextEditingController();
  final RxBool rememberMe = false.obs;
  final RxBool isSignInLoading = false.obs;

  void toggleRememberMe(bool? value) => rememberMe.value = value ?? false;

  Future<void> onSignInPressed(GlobalKey<FormState> signInFormKey) async {
    if (!signInFormKey.currentState!.validate()) return;
    errorMessage.value = '';
    isSignInLoading.value = true;

    try {
      final result = await _authService.login(
        email: signInEmailController.text.trim(),
        password: signInPasswordController.text,
      );

      // Persist credentials. The token goes to secure storage only when
      // "Remember me" is ticked; otherwise it lives for this app run only.
      final remember = rememberMe.value;
      await _storage.saveAuthToken(result.token, persist: remember);
      await _storage.setBool(StorageKeys.isLoggedIn, remember);
      await _storage.setBool(StorageKeys.rememberMe, remember);
      if (remember) {
        await _storage.setString(
            StorageKeys.rememberedEmail, signInEmailController.text.trim());
      } else {
        await _storage.remove(StorageKeys.rememberedEmail);
      }
      await _storage.setString(StorageKeys.userId, result.user.id);
      await _storage.setString(StorageKeys.userEmail, result.user.email);
      await _storage.setString(StorageKeys.userName, result.user.displayName);

      currentUser.value = result.user;

      _showSuccess('Welcome back, ${result.user.displayName}!');

      // Skip subscription gate when user already has an active/trial plan
      final hasActiveSub = result.user.isSubscriptionActive;
      // The sign-in screen stays in its loading state while the next screen
      // slides in: clearing the password or the spinner here would redraw
      // the form for a frame (a visible flicker). Both reset on sign-out.
      Get.offAllNamed(
        hasActiveSub ? AppRoutes.bottomNavScreen : AppRoutes.choosePlanScreen,
      );
    } on AppException catch (e) {
      isSignInLoading.value = false;
      _showError(_friendlyError(e));
    } catch (e) {
      isSignInLoading.value = false;
      _showError('Unexpected error. Please try again.');
    }
  }

  /// Google / Apple sign-in buttons stay hidden until the backend exposes a
  /// social-login endpoint (none exists under /api/v1/user as of 2026-12-12).
  static const bool socialLoginEnabled = false;

  // ─── FORGOT PASSWORD ──────────────────────────────────────────────────────

  final TextEditingController emailController = TextEditingController();
  final RxBool isLoading = false.obs;

  Future<void> onContinuePressed() async {
    if (!formKey.currentState!.validate()) return;
    errorMessage.value = '';
    isLoading.value = true;

    try {
      final token = await _authService.forgotPassword(
        email: emailController.text.trim(),
      );
      _tempToken.value = token;
      pendingEmail.value = emailController.text.trim();
      otpController.clear();
      otpErrorText.value = '';
      _showSuccess('OTP sent to your email!');
      Get.toNamed(AppRoutes.verificationScreen, arguments: {'flow': 'forgot'});
    } on AppException catch (e) {
      _showError(_friendlyError(e));
    } catch (e) {
      _showError('Unexpected error. Please try again.');
    } finally {
      isLoading.value = false;
    }
  }

  // ─── VERIFICATION (OTP) ───────────────────────────────────────────────────

  final TextEditingController otpController = TextEditingController();
  final RxString otpErrorText = ''.obs;
  final RxBool isVerifying = false.obs;

  Future<void> verificationCode(String code) async {
    if (code.trim().isEmpty) {
      otpErrorText.value = 'Please enter the verification code';
      return;
    }
    if (code.trim().length < 6) {
      otpErrorText.value = 'Please enter all 6 digits';
      return;
    }
    otpErrorText.value = '';
    isVerifying.value = true;

    // Determine which OTP flow we are in (register vs forgot-password)
    final args = Get.arguments as Map<String, dynamic>?;
    final flow = args?['flow'] as String? ?? 'register';

    try {
      if (flow == 'forgot') {
        // Verify forgot-password OTP → get verifyForgot token
        final verifyToken = await _authService.verifyForgotOtp(
          otp: code.trim(),
          forgotToken: _tempToken.value,
        );
        _tempToken.value = verifyToken;
        otpController.clear();
        Get.toNamed(AppRoutes.resetPassScreen);
      } else {
        // Verify registration OTP
        await _authService.verifyOtp(
          otp: code.trim(),
          tempToken: _tempToken.value,
        );
        otpController.clear();
        _tempToken.value = '';
        _showSuccess('Email verified! Please log in.');
        Get.offAllNamed(AppRoutes.signInScreen);
      }
    } on AppException catch (e) {
      otpErrorText.value = _friendlyError(e);
    } catch (e) {
      otpErrorText.value = 'Unexpected error. Please try again.';
    } finally {
      isVerifying.value = false;
    }
  }

  Future<void> resendCode() async {
    if (_tempToken.value.isEmpty) {
      _showError('Session expired. Please start again.');
      return;
    }
    otpController.clear();
    otpErrorText.value = '';

    try {
      final newToken =
          await _authService.resendOtp(tempToken: _tempToken.value);
      _tempToken.value = newToken;
      _showSuccess('A new OTP has been sent to your email.');
    } on AppException catch (e) {
      _showError(_friendlyError(e));
    } catch (e) {
      _showError('Failed to resend OTP. Please try again.');
    }
  }

  // ─── RESET PASSWORD ───────────────────────────────────────────────────────

  final TextEditingController resetPass = TextEditingController();
  final TextEditingController resetConformPass = TextEditingController();
  final RxBool isResetLoading = false.obs;

  Future<void> resetPassword(GlobalKey<FormState> resetPassFormKey) async {
    if (!resetPassFormKey.currentState!.validate()) return;
    errorMessage.value = '';
    isResetLoading.value = true;

    try {
      await _authService.resetPassword(
        password: resetPass.text,
        confirmPassword: resetConformPass.text,
        verifyForgotToken: _tempToken.value,
      );
      _tempToken.value = '';
      resetPass.clear();
      resetConformPass.clear();
      // A signed-in user who reset from Profile must log in with the new
      // password, so drop the old session.
      if (_storage.hasAuthToken) await _clearSession();
      _showSuccess('Password reset successfully! Please log in.');
      Get.offAllNamed(AppRoutes.signInScreen);
    } on AppException catch (e) {
      _showError(_friendlyError(e));
    } catch (e) {
      _showError('Unexpected error. Please try again.');
    } finally {
      isResetLoading.value = false;
    }
  }

  // ─── SIGN OUT ─────────────────────────────────────────────────────────────

  Future<void> signOut() async {
    await _clearSession();
    Get.offAllNamed(AppRoutes.signInScreen);
    _dropSessionControllers();
  }

  Future<void> _clearSession() async {
    await _storage.clearAuthToken();
    await _storage.setBool(StorageKeys.isLoggedIn, false);
    await _storage.remove(StorageKeys.userId);
    await _storage.remove(StorageKeys.userName);
    await _storage.remove(StorageKeys.userEmail);
    currentUser.value = null;
    _tempToken.value = '';
    // The sign-in form was left loading with the password in it (see
    // onSignInPressed); reset it before anyone sees it again.
    signInPasswordController.clear();
    isSignInLoading.value = false;
  }

  void _dropSessionControllers() {
    // Deferred so the tab widgets are unmounted before their controllers go.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      DependencyInjection.clearSessionControllers();
    });
  }

  static const Set<String> _signedOutRoutes = {
    AppRoutes.splash,
    AppRoutes.signInScreen,
    AppRoutes.registerScreen,
    AppRoutes.forgotPasswordScreen,
    AppRoutes.verificationScreen,
    AppRoutes.resetPassScreen,
  };

  /// Called by [ApiService] when the session token is rejected (401 / JWT
  /// error). Clears the session and returns to sign-in once.
  Future<void> _handleSessionExpired() async {
    if (!_storage.hasAuthToken) return;
    await _clearSession();
    if (_signedOutRoutes.contains(Get.currentRoute)) return;
    Get.offAllNamed(AppRoutes.signInScreen);
    _dropSessionControllers();
    _showError('Your session has expired. Please log in again.');
  }

  /// Checks the stored session with the server at launch.
  ///
  /// Returns false only when the server rejects the token (it is then
  /// cleared). Network problems return true so offline users still get in.
  Future<bool> validateStoredSession() async {
    if (!_storage.hasAuthToken) return false;
    try {
      final user =
          await _authService.myProfile().timeout(const Duration(seconds: 8));
      currentUser.value = user;
      return true;
    } on UnauthorizedException {
      await _clearSession();
      return false;
    } catch (_) {
      return _storage.hasAuthToken;
    }
  }

  // ─── HELPERS ──────────────────────────────────────────────────────────────

  bool get isLoggedIn => _storage.hasAuthToken;

  String? get authToken => _storage.authToken;

  /// Reloads profile from the server to refresh subscription status & user details.
  Future<UserModel?> refreshCurrentUser() async {
    try {
      final user = await _authService.myProfile();
      currentUser.value = user;
      await _storage.setString(StorageKeys.userId, user.id);
      await _storage.setString(StorageKeys.userEmail, user.email);
      await _storage.setString(StorageKeys.userName, user.displayName);
      return user;
    } catch (_) {
      return null;
    }
  }

  // ─── DISPOSE ──────────────────────────────────────────────────────────────

  @override
  void onClose() {
    emailController.dispose();
    resetPass.dispose();
    resetConformPass.dispose();
    otpController.dispose();
    firstNameController.dispose();
    lastNameController.dispose();
    registerEmailController.dispose();
    registerPasswordController.dispose();
    confirmPasswordController.dispose();
    signInEmailController.dispose();
    signInPasswordController.dispose();
    super.onClose();
  }
}
