import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/model/subscription_models.dart';
import '../../data/subscription_rules.dart';
import '../controller/subscriptions_controller.dart';
import '../widget/premium_widgets.dart';
import '../widget/progress_step_header.dart';

/// Step 3: review the plan, apply a coupon, then start the trial or go to
/// Stripe checkout.
class AddPrementScreen extends GetView<SubscriptionsController> {
  const AddPrementScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Premium.bg,
      resizeToAvoidBottomInset: true,
      body: PremiumBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 0),
                child: const ProgressStepHeader(currentStep: 3, totalSteps: 4),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(20.w, 24.h, 20.w, 24.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('CHECKOUT', style: Premium.label(color: Premium.gold)),
                      SizedBox(height: 6.h),
                      Text(
                        'Confirm Your Plan',
                        style: GoogleFonts.poppins(
                          fontSize: 26.sp,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      SizedBox(height: 6.h),
                      Obx(() => Text(
                            controller.isTrialEligible.value
                                ? "Start free today. You won't be charged until your trial ends."
                                : 'Review your plan, then continue to secure checkout.',
                            style: GoogleFonts.poppins(
                                fontSize: 13.sp, color: Colors.white60),
                          )),
                      SizedBox(height: 22.h),

                      // ── Selected plan ──────────────────────────────────
                      Obx(() {
                        final plan = controller.selectedPlan;
                        if (plan == null) {
                          return const _Notice(
                            icon: Icons.error_outline,
                            color: Colors.redAccent,
                            title: 'No plan selected',
                            message:
                                'Go back and choose a subscription plan to continue.',
                          );
                        }
                        return _PlanSummaryCard(
                          plan: plan,
                          cycle: controller.billingCycle.value,
                        );
                      }),
                      SizedBox(height: 20.h),

                      // ── Switching / renewing notice ────────────────────
                      Obx(() {
                        final plan = controller.selectedPlan;
                        controller.currentPurchase.value;
                        if (plan == null) return const SizedBox.shrink();
                        final action = controller.actionFor(plan);
                        if (!action.needsConfirmation) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: EdgeInsets.only(bottom: 20.h),
                          child: _Notice(
                            icon: Icons.swap_horiz_rounded,
                            color: Premium.violet,
                            title: action.buttonLabel(plan.name),
                            message: SubscriptionRules.confirmationMessage(
                                action, plan, DateTime.now()),
                          ),
                        );
                      }),

                      // ── Coupon ─────────────────────────────────────────
                      _CouponBox(controller: controller),
                      SizedBox(height: 20.h),

                      // ── Trial availability ─────────────────────────────
                      Obx(() {
                        if (controller.isTrialEligible.value) {
                          final isPromo = controller.isPromoTrial;
                          final chargeDate = controller.firstChargeDate;
                          return _Notice(
                            icon: isPromo
                                ? Icons.card_giftcard_outlined
                                : Icons.verified_outlined,
                            color: isPromo ? Premium.gold : Premium.violet,
                            title: controller.trialOfferHeadline,
                            message: controller.trialOfferDetail,
                            footnote: chargeDate.isEmpty
                                ? 'No credit card required to start'
                                : 'No credit card required · First charge on $chargeDate',
                          );
                        }
                        return _Notice(
                          icon: Icons.lock_clock,
                          color: Premium.amber,
                          title: 'Free Trial Unavailable',
                          message: controller.trialUnavailableReason,
                        );
                      }),
                      SizedBox(height: 20.h),

                      // ── Order summary ──────────────────────────────────
                      _OrderSummary(controller: controller),
                    ],
                  ),
                ),
              ),
              _CheckoutBar(controller: controller),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Sticky checkout bar ────────────────────────────────────────────────────

class _CheckoutBar extends StatelessWidget {
  final SubscriptionsController controller;
  const _CheckoutBar({required this.controller});

  String _paidLabel() {
    final plan = controller.selectedPlan;
    if (plan == null) return 'Continue to Payment';
    final action = controller.actionFor(plan);
    if (action.type == PlanActionType.subscribe) return 'Continue to Payment';
    return action.buttonLabel(plan.name);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
          20.w, 14.h, 20.w, 12.h + MediaQuery.of(context).padding.bottom),
      decoration: BoxDecoration(
        color: const Color(0xFF110C24).withValues(alpha: 0.96),
        border: Border(
            top: BorderSide(color: Colors.white.withValues(alpha: 0.08))),
      ),
      child: Obx(() {
        controller.currentPurchase.value;
        controller.appliedCoupon.value;
        final trial = controller.isTrialEligible.value;
        final loading = controller.isPurchaseLoading.value;
        final trialLabel = controller.trialDurationShortLabel.isEmpty
            ? 'Start Free Trial'
            : 'Start ${controller.trialDurationShortLabel} Free Trial';

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                    trial
                        ? 'Due today'
                        : controller.isYearly
                            ? 'Total due · billed yearly'
                            : 'Total due · billed monthly',
                    style: GoogleFonts.poppins(
                        fontSize: 13.sp, color: Colors.white60)),
                const Spacer(),
                GoldText(
                  '\$${(trial ? 0.0 : controller.dueToday).toStringAsFixed(2)}',
                  style: GoogleFonts.poppins(
                    fontSize: 22.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            SizedBox(height: 12.h),
            if (trial) ...[
              PremiumButton(
                text: trialLabel,
                icon: Icons.arrow_forward_rounded,
                gold: true,
                loading: loading,
                onTap: controller.onStartFreeTrialPressed,
              ),
              SizedBox(height: 10.h),
            ],
            PremiumButton(
              text: _paidLabel(),
              icon: Icons.lock_outline,
              primary: !trial,
              loading: loading && !trial,
              onTap: controller.onPaidPurchasePressed,
            ),
            SizedBox(height: 10.h),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.verified_user_outlined,
                    size: 12.sp, color: Colors.white38),
                SizedBox(width: 6.w),
                Text(
                  'Card details are entered on Stripe secure checkout',
                  style: GoogleFonts.poppins(
                      fontSize: 10.5.sp, color: Colors.white38),
                ),
              ],
            ),
          ],
        );
      }),
    );
  }
}

// ── Plan summary ───────────────────────────────────────────────────────────

class _PlanSummaryCard extends StatelessWidget {
  final SubscriptionPlan plan;
  final String cycle;
  const _PlanSummaryCard({required this.plan, required this.cycle});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22.r),
        gradient: const LinearGradient(
          colors: [Color(0xFF3B1F7A), Color(0xFF1E1244), Color(0xFF140D2D)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: Premium.gold.withValues(alpha: 0.5)),
        boxShadow: [
          BoxShadow(
            color: Premium.purple.withValues(alpha: 0.3),
            blurRadius: 26,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.all(20.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 48.w,
                  height: 48.w,
                  padding: EdgeInsets.all(8.w),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14.r),
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                  child: Image.asset(plan.localEmojiAsset,
                      errorBuilder: (_, __, ___) => Icon(
                          Icons.workspace_premium,
                          color: Premium.gold,
                          size: 24.sp)),
                ),
                SizedBox(width: 12.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('YOUR SELECTION', style: Premium.label()),
                      GoldText(
                        '${plan.name} Plan',
                        style: GoogleFonts.poppins(
                          fontSize: 20.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '\$${plan.priceFor(cycle).toStringAsFixed(2)}',
                      style: GoogleFonts.poppins(
                        fontSize: 20.sp,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                        cycle == 'yearly' && plan.hasYearly
                            ? 'per year'
                            : 'per month',
                        style: GoogleFonts.poppins(
                            fontSize: 10.sp, color: Colors.white38)),
                  ],
                ),
              ],
            ),
            if (plan.description.isNotEmpty) ...[
              SizedBox(height: 10.h),
              Text(plan.description,
                  style: GoogleFonts.poppins(
                      fontSize: 12.sp, color: Colors.white60)),
            ],
            SizedBox(height: 16.h),
            Text("WHAT'S INCLUDED", style: Premium.label()),
            SizedBox(height: 12.h),
            ...plan.features.map(
              (feature) => Padding(
                padding: EdgeInsets.only(bottom: 9.h),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      margin: EdgeInsets.only(top: 2.h),
                      padding: EdgeInsets.all(2.5.w),
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: Premium.goldGradient,
                      ),
                      child: Icon(Icons.check,
                          size: 10.sp, color: const Color(0xFF2A1A00)),
                    ),
                    SizedBox(width: 10.w),
                    Expanded(
                      child: Text(
                        feature,
                        style: GoogleFonts.poppins(
                          fontSize: 12.5.sp,
                          color: Colors.white.withValues(alpha: 0.85),
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: 6.h),
            Wrap(
              spacing: 8.w,
              runSpacing: 8.h,
              children: [
                _Chip('${plan.maxSignalsPerDay} signals / day'),
                _Chip('${plan.support} support'),
                if (plan.includesGoldSignals) const _Chip('Gold signals'),
                if (plan.includesTechnicalAnalysis)
                  const _Chip('Technical analysis'),
                if (plan.includesMarketSentiment)
                  const _Chip('Market sentiment'),
                if (plan.includesEconomicCalendar)
                  const _Chip('Economic calendar'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  const _Chip(this.label);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
      decoration: BoxDecoration(
        color: Premium.gold.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20.r),
        border: Border.all(color: Premium.gold.withValues(alpha: 0.25)),
      ),
      child: Text(
        label,
        style: GoogleFonts.poppins(
            fontSize: 10.sp, color: Premium.gold.withValues(alpha: 0.9)),
      ),
    );
  }
}

// ── Coupon ─────────────────────────────────────────────────────────────────

class _CouponBox extends StatelessWidget {
  final SubscriptionsController controller;
  const _CouponBox({required this.controller});

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: EdgeInsets.all(16.w),
      child: Obx(() {
        final coupon = controller.appliedCoupon.value;
        final error = controller.couponError.value;
        final loading = controller.isCouponLoading.value;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.local_offer_outlined,
                    size: 16.sp, color: Premium.gold),
                SizedBox(width: 8.w),
                Text('Have a coupon?',
                    style: GoogleFonts.poppins(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w600,
                        color: Colors.white)),
              ],
            ),
            SizedBox(height: 12.h),
            if (coupon != null)
              Container(
                padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 12.h),
                decoration: BoxDecoration(
                  color: Premium.green.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12.r),
                  border: Border.all(
                      color: Premium.green.withValues(alpha: 0.4)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.check_circle,
                        size: 18.sp, color: Premium.green),
                    SizedBox(width: 10.w),
                    Expanded(
                      child: Text(
                        '${coupon.code} · ${coupon.discountLabel}',
                        style: GoogleFonts.poppins(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w600,
                          color: Premium.green,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: controller.clearCoupon,
                      child: Text('Remove',
                          style: GoogleFonts.poppins(
                              fontSize: 12.sp, color: Colors.white54)),
                    ),
                  ],
                ),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 48.h,
                      padding: EdgeInsets.symmetric(horizontal: 14.w),
                      alignment: Alignment.centerLeft,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(12.r),
                        border: Border.all(
                          color: error.isNotEmpty
                              ? Colors.redAccent.withValues(alpha: 0.6)
                              : Colors.white.withValues(alpha: 0.1),
                        ),
                      ),
                      child: TextField(
                        controller: controller.couponController,
                        textCapitalization: TextCapitalization.characters,
                        cursorColor: Premium.gold,
                        style: GoogleFonts.poppins(
                          fontSize: 14.sp,
                          letterSpacing: 1.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                        decoration: InputDecoration(
                          isCollapsed: true,
                          border: InputBorder.none,
                          hintText: 'ENTER CODE',
                          hintStyle: GoogleFonts.poppins(
                            fontSize: 13.sp,
                            letterSpacing: 1.5,
                            color: Colors.white30,
                          ),
                        ),
                        onSubmitted: (_) => controller.applyCoupon(),
                      ),
                    ),
                  ),
                  SizedBox(width: 10.w),
                  GestureDetector(
                    onTap: loading ? null : controller.applyCoupon,
                    child: Container(
                      height: 48.h,
                      width: 84.w,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: Premium.purpleGradient,
                        borderRadius: BorderRadius.circular(12.r),
                      ),
                      child: loading
                          ? SizedBox(
                              width: 18.w,
                              height: 18.w,
                              child: const CircularProgressIndicator(
                                  color: Colors.white, strokeWidth: 2),
                            )
                          : Text('Apply',
                              style: GoogleFonts.poppins(
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white)),
                    ),
                  ),
                ],
              ),
            if (error.isNotEmpty) ...[
              SizedBox(height: 8.h),
              Text(error,
                  style: GoogleFonts.poppins(
                      fontSize: 12.sp, color: Colors.redAccent)),
            ],
          ],
        );
      }),
    );
  }
}

// ── Order summary ──────────────────────────────────────────────────────────

class _OrderSummary extends StatelessWidget {
  final SubscriptionsController controller;
  const _OrderSummary({required this.controller});

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      child: Obx(() {
        final plan = controller.selectedPlan;
        final coupon = controller.appliedCoupon.value;
        final trial = controller.isTrialEligible.value;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('ORDER SUMMARY', style: Premium.label()),
            SizedBox(height: 14.h),
            _Line(
              label: plan != null
                  ? '${plan.name} · ${controller.billingCycle.value}'
                  : 'Plan',
              value: plan != null
                  ? '\$${controller.planPrice.toStringAsFixed(2)}'
                  : '—',
            ),
            if (coupon != null)
              _Line(
                label: 'Coupon ${coupon.code}',
                value: '-\$${controller.couponDiscount.toStringAsFixed(2)}',
                valueColor: Premium.green,
              ),
            _Line(
              label: 'Free trial',
              value: trial ? controller.trialShortLabel : 'Not available',
              valueColor: trial
                  ? (controller.isPromoTrial ? Premium.gold : Premium.violet)
                  : Colors.white38,
            ),
            if (trial && controller.firstChargeDate.isNotEmpty)
              _Line(
                label: 'Billing starts',
                value: controller.firstChargeDate,
              ),
            Padding(
              padding: EdgeInsets.symmetric(vertical: 8.h),
              child: Divider(
                  color: Colors.white.withValues(alpha: 0.1), height: 1),
            ),
            Row(
              children: [
                Text('Due on purchase',
                    style: GoogleFonts.poppins(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w600,
                        color: Colors.white)),
                const Spacer(),
                GoldText(
                  '\$${controller.dueToday.toStringAsFixed(2)}',
                  style: GoogleFonts.poppins(
                    fontSize: 18.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ],
        );
      }),
    );
  }
}

class _Line extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;
  const _Line({
    required this.label,
    required this.value,
    this.valueColor = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 10.h),
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                style: GoogleFonts.poppins(
                    fontSize: 13.sp, color: Colors.white60)),
          ),
          Text(value,
              style: GoogleFonts.poppins(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w600,
                  color: valueColor)),
        ],
      ),
    );
  }
}

// ── Notice card ────────────────────────────────────────────────────────────

class _Notice extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String message;
  final String? footnote;

  const _Notice({
    required this.icon,
    required this.color,
    required this.title,
    required this.message,
    this.footnote,
  });

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      borderColor: color.withValues(alpha: 0.35),
      padding: EdgeInsets.all(16.w),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.all(8.w),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: 0.15),
            ),
            child: Icon(icon, size: 18.sp, color: color),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: GoogleFonts.poppins(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w600,
                        color: Colors.white)),
                SizedBox(height: 4.h),
                Text(message,
                    style: GoogleFonts.poppins(
                        fontSize: 12.sp, color: Colors.white70, height: 1.5)),
                if (footnote != null) ...[
                  SizedBox(height: 8.h),
                  Text(footnote!,
                      style: GoogleFonts.poppins(
                          fontSize: 11.sp, color: Colors.white38)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
