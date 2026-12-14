import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/subscription_rules.dart';
import '../controller/subscriptions_controller.dart';
import '../widget/premium_widgets.dart';

/// Shown after Stripe checkout (and after a free trial starts).
///
/// While verifying, it waits for the Stripe webhook to activate the plan on
/// the backend. Once activated it shows a membership card for the plan that
/// was bought. If the webhook takes too long, it says so and offers to check
/// again.
class PaymentStatusScreen extends GetView<SubscriptionsController> {
  const PaymentStatusScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Leaving mid-check must go through finishActivation so polling stops
      // and the stack is reset cleanly.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop &&
            controller.activationState.value != ActivationState.verifying) {
          controller.finishActivation();
        }
      },
      child: Scaffold(
        backgroundColor: Premium.bg,
        body: Obx(() {
          final state = controller.activationState.value;
          final glow = switch (state) {
            ActivationState.success => Premium.gold,
            ActivationState.delayed => Premium.amber,
            ActivationState.failed => Colors.redAccent,
            _ => Premium.purple,
          };
          final child = switch (state) {
            ActivationState.success => _Success(controller: controller),
            ActivationState.delayed => _Delayed(controller: controller),
            ActivationState.failed =>
              _Delayed(controller: controller, failed: true),
            _ => _Verifying(controller: controller),
          };
          return PremiumBackground(
            glow: glow,
            child: SafeArea(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 450),
                switchInCurve: Curves.easeOut,
                child: KeyedSubtree(key: ValueKey(state), child: child),
              ),
            ),
          );
        }),
      ),
    );
  }
}

// ── Verifying ──────────────────────────────────────────────────────────────

class _Verifying extends StatelessWidget {
  final SubscriptionsController controller;
  const _Verifying({required this.controller});

  @override
  Widget build(BuildContext context) {
    final plan = controller.activationPlan.value;
    final planName = plan?.name ?? 'your plan';
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: 24.w),
      child: Column(
        children: [
          SizedBox(height: 56.h),
          SpinningRing(
            size: 150.w,
            child: Container(
              width: 100.w,
              height: 100.w,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: Premium.purpleGradient,
                boxShadow: [
                  BoxShadow(
                    color: Premium.purple.withValues(alpha: 0.5),
                    blurRadius: 30,
                  ),
                ],
              ),
              child: Icon(Icons.shield_moon_outlined,
                  size: 44.sp, color: Colors.white),
            ),
          ),
          SizedBox(height: 30.h),
          Text('SECURE PAYMENT', style: Premium.label(color: Premium.violet)),
          SizedBox(height: 8.h),
          Text(
            'Confirming your payment',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 24.sp,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          SizedBox(height: 10.h),
          Text(
            'Stripe has accepted your payment. We are unlocking $planName '
            'for you. This usually takes a few seconds.',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 13.sp,
              color: Colors.white60,
              height: 1.6,
            ),
          ),
          SizedBox(height: 30.h),
          GlassCard(
            padding: EdgeInsets.symmetric(horizontal: 18.w, vertical: 20.h),
            child: Column(
              children: [
                const _Step(
                  title: 'Payment received',
                  subtitle: 'Charged securely by Stripe',
                  state: 2,
                ),
                const _Step(
                  title: 'Verifying with Elite Trading',
                  subtitle: 'Waiting for payment confirmation',
                  state: 1,
                ),
                _Step(
                  title: 'Activating $planName',
                  subtitle: 'Signals and features unlock',
                  state: 0,
                  isLast: true,
                ),
              ],
            ),
          ),
          SizedBox(height: 22.h),
          Obx(() {
            final s = controller.activationElapsed.value;
            return Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.lock_outline, size: 13.sp, color: Colors.white38),
                SizedBox(width: 6.w),
                Text(
                  s < 5
                      ? 'Please keep the app open'
                      : 'Still verifying · ${s}s',
                  style: GoogleFonts.poppins(
                      fontSize: 12.sp, color: Colors.white38),
                ),
              ],
            );
          }),
          SizedBox(height: 24.h),
        ],
      ),
    );
  }
}

/// 0 = waiting, 1 = in progress, 2 = done. Drawn as a vertical timeline.
class _Step extends StatelessWidget {
  final String title;
  final String subtitle;
  final int state;
  final bool isLast;
  const _Step({
    required this.title,
    required this.subtitle,
    required this.state,
    this.isLast = false,
  });

  @override
  Widget build(BuildContext context) {
    final Widget dot = switch (state) {
      2 => Container(
          width: 26.w,
          height: 26.w,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Premium.green,
          ),
          child: Icon(Icons.check, size: 16.sp, color: Colors.white),
        ),
      1 => Container(
          width: 26.w,
          height: 26.w,
          padding: EdgeInsets.all(5.w),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Premium.purple.withValues(alpha: 0.2),
            border: Border.all(color: Premium.violet),
          ),
          child: const CircularProgressIndicator(
            strokeWidth: 2,
            color: Premium.violet,
          ),
        ),
      _ => Container(
          width: 26.w,
          height: 26.w,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white24),
          ),
        ),
    };

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              dot,
              if (!isLast)
                Expanded(
                  child: Container(
                    width: 2,
                    margin: EdgeInsets.symmetric(vertical: 4.h),
                    color: state == 2
                        ? Premium.green.withValues(alpha: 0.6)
                        : Colors.white12,
                  ),
                ),
            ],
          ),
          SizedBox(width: 14.w),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 18.h, top: 2.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.poppins(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w600,
                      color: state == 0 ? Colors.white38 : Colors.white,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: GoogleFonts.poppins(
                      fontSize: 11.sp,
                      color: state == 0 ? Colors.white24 : Colors.white54,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Success ────────────────────────────────────────────────────────────────

class _Success extends StatelessWidget {
  final SubscriptionsController controller;
  const _Success({required this.controller});

  @override
  Widget build(BuildContext context) {
    final plan = controller.activationPlan.value;
    final purchase = controller.activatedPurchase.value;
    final isTrial = controller.activationIsTrial.value;
    final active = controller.activeSubscription;

    final endDate = purchase?.endDate ??
        (active != null && plan != null && active.matchesPlan(plan)
            ? active.endDate
            : null);
    final features = (purchase?.features.isNotEmpty ?? false)
        ? purchase!.features
        : plan?.features ?? const <String>[];
    final amount = controller.activationAmount.value;
    final cycle =
        (purchase?.billingCycle ?? controller.activationCycle.value).unit;

    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: 22.w),
      child: Column(
        children: [
          SizedBox(height: 34.h),
          PopIn(
            child: Container(
              width: 84.w,
              height: 84.w,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: Premium.goldGradient,
                boxShadow: [
                  BoxShadow(
                    color: Premium.gold.withValues(alpha: 0.45),
                    blurRadius: 34,
                  ),
                ],
              ),
              child: Icon(Icons.check_rounded,
                  size: 48.sp, color: const Color(0xFF2A1A00)),
            ),
          ),
          SizedBox(height: 20.h),
          Text(isTrial ? 'FREE TRIAL ACTIVATED' : 'PAYMENT CONFIRMED',
              style: Premium.label(color: Premium.gold)),
          SizedBox(height: 6.h),
          GoldText(
            'Welcome to ${plan?.name ?? 'Premium'}',
            align: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 26.sp,
              fontWeight: FontWeight.w800,
            ),
          ),
          SizedBox(height: 8.h),
          Text(
            isTrial
                ? 'No payment was taken. Your full access starts now.'
                : 'Your membership is active. Every ${plan?.name ?? ''} '
                    'feature is now unlocked.',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
                fontSize: 13.sp, color: Colors.white60, height: 1.5),
          ),
          SizedBox(height: 24.h),
          if (plan != null)
            PopIn(
              delayMs: 150,
              child: MembershipCard(
                planName: plan.name,
                memberName: controller.memberName,
                statusLabel: isTrial ? 'TRIAL' : 'ACTIVE',
                validThrough: endDate == null
                    ? null
                    : SubscriptionRules.formatDate(endDate),
                priceLabel: isTrial
                    ? 'Free trial · no charge today'
                    : 'Paid \$${amount.toStringAsFixed(2)} · billed per $cycle',
                assetPath: plan.localEmojiAsset,
              ),
            ),
          if (features.isNotEmpty) ...[
            SizedBox(height: 18.h),
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('NOW UNLOCKED', style: Premium.label()),
                  SizedBox(height: 12.h),
                  ...features.take(5).map(
                        (f) => Padding(
                          padding: EdgeInsets.only(bottom: 10.h),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: EdgeInsets.all(3.w),
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: Premium.goldGradient,
                                ),
                                child: Icon(Icons.check,
                                    size: 10.sp,
                                    color: const Color(0xFF2A1A00)),
                              ),
                              SizedBox(width: 10.w),
                              Expanded(
                                child: Text(f,
                                    style: GoogleFonts.poppins(
                                        fontSize: 12.5.sp,
                                        color: Colors.white
                                            .withValues(alpha: 0.85))),
                              ),
                            ],
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ],
          SizedBox(height: 24.h),
          PremiumButton(
            text: 'Start Exploring Signals',
            icon: Icons.arrow_forward_rounded,
            gold: true,
            onTap: () => controller.finishActivation(),
          ),
          SizedBox(height: 12.h),
          PremiumButton(
            text: 'View My Subscription',
            primary: false,
            onTap: () => controller.finishActivation(openMySubscription: true),
          ),
          SizedBox(height: 28.h),
        ],
      ),
    );
  }
}

// ── Delayed ────────────────────────────────────────────────────────────────

class _Delayed extends StatelessWidget {
  final SubscriptionsController controller;

  /// The checkout failed or expired instead of just taking long.
  final bool failed;
  const _Delayed({required this.controller, this.failed = false});

  @override
  Widget build(BuildContext context) {
    final planName = controller.activationPlan.value?.name ?? 'your plan';
    final tone = failed ? Colors.redAccent : Premium.amber;
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: 24.w),
      child: Column(
        children: [
          SizedBox(height: 60.h),
          PopIn(
            child: Container(
              width: 92.w,
              height: 92.w,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tone.withValues(alpha: 0.12),
                border:
                    Border.all(color: tone.withValues(alpha: 0.5), width: 1.5),
              ),
              child: Icon(
                  failed ? Icons.close_rounded : Icons.hourglass_top_rounded,
                  size: 42.sp,
                  color: tone),
            ),
          ),
          SizedBox(height: 24.h),
          Text(failed ? 'NOT COMPLETED' : 'ALMOST THERE',
              style: Premium.label(color: tone)),
          SizedBox(height: 8.h),
          Text(
            failed
                ? 'The payment did not go through'
                : 'Activation is taking longer than usual',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 21.sp,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          SizedBox(height: 22.h),
          GlassCard(
            borderColor: tone.withValues(alpha: 0.3),
            child: Column(
              children: failed
                  ? [
                      _InfoLine(
                        icon: Icons.credit_card_off_outlined,
                        color: Colors.redAccent,
                        text: 'Stripe reports this checkout as failed or '
                            'expired. $planName was not activated.',
                      ),
                      _InfoLine(
                        icon: Icons.verified_user_outlined,
                        color: Premium.green,
                        text: 'Your current access is unchanged.',
                        isLast: true,
                      ),
                    ]
                  : [
                      _InfoLine(
                        icon: Icons.verified_outlined,
                        color: Premium.green,
                        text: 'Stripe accepted your payment.',
                      ),
                      _InfoLine(
                        icon: Icons.sync,
                        color: Premium.amber,
                        text: 'Our server has not confirmed it yet. $planName '
                            'activates on its own as soon as it does.',
                      ),
                      _InfoLine(
                        icon: Icons.do_not_disturb_on_outlined,
                        color: Colors.redAccent,
                        text: 'Please don\'t pay again.',
                        isLast: true,
                      ),
                    ],
            ),
          ),
          SizedBox(height: 28.h),
          if (!failed) ...[
            PremiumButton(
              text: 'Check Again',
              icon: Icons.refresh_rounded,
              onTap: controller.pollActivation,
            ),
            SizedBox(height: 12.h),
          ],
          PremiumButton(
            text: 'Go to Home',
            primary: false,
            onTap: () => controller.finishActivation(),
          ),
          SizedBox(height: 16.h),
          Text(
            'Still not active after a few minutes? Contact support from '
            'your profile.',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(fontSize: 11.sp, color: Colors.white38),
          ),
          SizedBox(height: 24.h),
        ],
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  final bool isLast;
  const _InfoLine({
    required this.icon,
    required this.color,
    required this.text,
    this.isLast = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 14.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18.sp, color: color),
          SizedBox(width: 12.w),
          Expanded(
            child: Text(text,
                style: GoogleFonts.poppins(
                    fontSize: 13.sp, color: Colors.white70, height: 1.45)),
          ),
        ],
      ),
    );
  }
}
