import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/model/plan_model.dart';
import '../../data/model/subscription_models.dart';
import '../../data/subscription_rules.dart';
import '../controller/subscriptions_controller.dart';
import '../widget/premium_widgets.dart';
import '../widget/progress_step_header.dart';

/// Badge for the plan the user is on right now, or null. A paid plan is
/// "current" only on the tab of the cycle it was bought on: Forex monthly
/// is not the current plan on the Yearly tab (there it's a billing switch).
/// A trial has no real billing cycle, so its badge shows on both tabs.
String? _currentBadge(PlanAction action, SubscriptionPlan plan) {
  final active = action.active;
  if (active == null || !active.matchesPlan(plan)) return null;
  if (active.isTrial) return 'YOUR FREE TRIAL';
  return active.billingCycle == action.cycle ? 'CURRENT PLAN' : null;
}

class ChoosePlanScreen extends GetView<SubscriptionsController> {
  const ChoosePlanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Premium.bg,
      body: PremiumBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 0),
                child: const ProgressStepHeader(currentStep: 2, totalSteps: 4),
              ),
              Expanded(
                child: CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(20.w, 24.h, 20.w, 0),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('MEMBERSHIP',
                                style: Premium.label(color: Premium.gold)),
                            SizedBox(height: 6.h),
                            Text(
                              'Choose Your Plan',
                              style: GoogleFonts.poppins(
                                fontSize: 26.sp,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                height: 1.2,
                              ),
                            ),
                            SizedBox(height: 6.h),
                            Obx(() => Text(
                                  controller.isTrialEligible.value
                                      ? (controller
                                              .trialDurationShortLabel.isEmpty
                                          ? 'Start with a free trial. Cancel anytime.'
                                          : 'Start with ${controller.trialDurationShortLabel} free. Cancel anytime.')
                                      : 'Professional signals, chosen for how you trade.',
                                  style: GoogleFonts.poppins(
                                    fontSize: 13.sp,
                                    color: Colors.white60,
                                  ),
                                )),
                            SizedBox(height: 10.h),
                          ],
                        ),
                      ),
                    ),

                    // Monthly / Yearly stays on screen while the plans scroll.
                    SliverPersistentHeader(
                      pinned: true,
                      delegate: _PinnedToggle(
                        controller: controller,
                        height: 52.h + 20.h,
                      ),
                    ),

                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(20.w, 16.h, 20.w, 24.h),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // ── Plan cards ───────────────────────────────────────
                            Obx(() {
                              // Also wait for the current plan on the first open,
                              // so the CURRENT PLAN badge and the preselected card
                              // don't jump in after the cards are drawn.
                              if (controller.isPlansLoading.value ||
                                  controller.isSubscriptionLoading.value) {
                                return const _PlansLoader();
                              }
                              if (controller.plansError.value.isNotEmpty) {
                                return _PlansError(
                                  message: controller.plansError.value,
                                  onRetry: controller.loadPlans,
                                );
                              }
                              if (controller.plans.isEmpty) {
                                return _PlansError(
                                  message: 'No plans available right now.',
                                  onRetry: controller.loadPlans,
                                );
                              }
                              // Read so the badges rebuild when these load.
                              controller.currentPurchase.value;
                              controller.purchases.length;
                              final cycle = controller.billingCycle.value;
                              return Column(
                                children: controller.plans
                                    .map(
                                      (plan) => Padding(
                                        padding: EdgeInsets.only(bottom: 18.h),
                                        child: _PlanCard(
                                          plan: plan,
                                          isSelected:
                                              controller.selectedPlanId.value ==
                                                  plan.id,
                                          cycle: cycle,
                                          currentBadge: _currentBadge(
                                              controller.actionFor(plan), plan),
                                          onTap: () =>
                                              controller.selectPlan(plan.id),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              );
                            }),

                            SizedBox(height: 8.h),
                            Text('COMPARE PLANS', style: Premium.label()),
                            SizedBox(height: 10.h),
                            _ComparisonTable(controller: controller),
                            SizedBox(height: 16.h),
                            const _TrustRow(),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // ── Sticky CTA ───────────────────────────────────────────────
              _BottomBar(controller: controller),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Sticky bottom bar ──────────────────────────────────────────────────────

class _BottomBar extends StatelessWidget {
  final SubscriptionsController controller;
  const _BottomBar({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
          20.w, 14.h, 20.w, 14.h + MediaQuery.of(context).padding.bottom),
      decoration: BoxDecoration(
        color: const Color(0xFF110C24).withValues(alpha: 0.96),
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Obx(() {
        final plan = controller.selectedPlan;
        controller.currentPurchase.value;
        controller.purchases.length;
        final cycle = controller.billingCycle.value;
        final action = plan == null ? null : controller.actionFor(plan);
        final cycleBlock =
            plan == null ? null : controller.cycleUnavailableReason(plan);
        final blocked = (action?.isBlocked ?? false) || cycleBlock != null;

        final String text;
        if (plan == null) {
          text = 'Continue';
        } else if (cycleBlock != null) {
          text = 'Not available ${cycle.api}';
        } else if (action!.type == PlanActionType.subscribe &&
            controller.isTrialEligible.value) {
          text = 'Start Free Trial';
        } else {
          text = action.buttonLabel(plan.name);
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (plan != null)
              Padding(
                padding: EdgeInsets.only(bottom: 12.h),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('SELECTED', style: Premium.label()),
                          Text(
                            '${plan.name} Plan',
                            style: GoogleFonts.poppins(
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    GoldText(
                      '\$${_money(plan.priceFor(cycle))}',
                      style: GoogleFonts.poppins(
                        fontSize: 22.sp,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      ' /${cycle.short}',
                      style: GoogleFonts.poppins(
                          fontSize: 12.sp, color: Colors.white54),
                    ),
                  ],
                ),
              ),
            if (blocked)
              Padding(
                padding: EdgeInsets.only(bottom: 10.h),
                child: Text(
                  cycleBlock ??
                      SubscriptionRules.blockedReason(action!.active!),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                      fontSize: 11.5.sp, color: Colors.white54),
                ),
              ),
            PremiumButton(
              text: text,
              icon: cycleBlock != null
                  ? Icons.schedule
                  : blocked
                      ? Icons.check_circle
                      : Icons.arrow_forward_rounded,
              primary: !blocked,
              gold: action?.type != PlanActionType.subscribe,
              loading: controller.isPlansLoading.value ||
                  controller.isSubscriptionLoading.value,
              onTap: blocked ? null : controller.onContinuePressed,
            ),
          ],
        );
      }),
    );
  }
}

String _money(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

// ── Monthly / Yearly toggle ────────────────────────────────────────────────

/// Pins the Monthly / Yearly toggle under the step header. It is clear at
/// rest and gets the page colour once cards scroll beneath it.
class _PinnedToggle extends SliverPersistentHeaderDelegate {
  final SubscriptionsController controller;
  final double height;
  _PinnedToggle({required this.controller, required this.height});

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    // Once the title has scrolled away the header is stuck at the top and the
    // cards pass beneath it (shrinkOffset > 0), so it needs a solid fill.
    final stuck = overlaps || shrinkOffset > 0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 10.h),
      decoration: BoxDecoration(
        color: stuck ? Premium.bg : Premium.bg.withValues(alpha: 0),
        border: Border(
          bottom: BorderSide(
            color: Colors.white.withValues(alpha: stuck ? 0.06 : 0),
          ),
        ),
      ),
      child: _BillingToggle(controller: controller),
    );
  }

  @override
  bool shouldRebuild(_PinnedToggle old) =>
      old.controller != controller || old.height != height;
}

class _BillingToggle extends StatelessWidget {
  final SubscriptionsController controller;
  const _BillingToggle({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final yearly = controller.isYearly;
      final best = controller.bestYearlySavingsPercent;
      // Straight from the API: a saving tag when yearly is offered, "SOON"
      // while no plan offers it.
      final yearlyTag = !controller.anyOffered(BillingCycle.yearly)
          ? 'SOON'
          : best > 0
              ? 'SAVE $best%'
              : null;

      return LayoutBuilder(builder: (context, box) {
        final half = (box.maxWidth - 8.w) / 2;
        return Container(
          height: 52.h,
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(16.r),
            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          ),
          child: Stack(
            children: [
              AnimatedAlign(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
                alignment:
                    yearly ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: half,
                  decoration: BoxDecoration(
                    gradient: Premium.purpleGradient,
                    borderRadius: BorderRadius.circular(12.r),
                    boxShadow: [
                      BoxShadow(
                        color: Premium.purple.withValues(alpha: 0.4),
                        blurRadius: 14,
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  _ToggleOption(
                    label: 'Monthly',
                    selected: !yearly,
                    onTap: () =>
                        controller.setBillingCycle(BillingCycle.monthly),
                  ),
                  _ToggleOption(
                    label: 'Yearly',
                    tag: yearlyTag,
                    selected: yearly,
                    onTap: () =>
                        controller.setBillingCycle(BillingCycle.yearly),
                  ),
                ],
              ),
            ],
          ),
        );
      });
    });
  }
}

class _ToggleOption extends StatelessWidget {
  final String label;
  final String? tag;
  final bool selected;
  final VoidCallback onTap;
  const _ToggleOption({
    required this.label,
    required this.selected,
    required this.onTap,
    this.tag,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: GoogleFonts.poppins(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : Colors.white60,
                ),
              ),
              if (tag != null) ...[
                SizedBox(width: 6.w),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 2.h),
                  decoration: BoxDecoration(
                    gradient: Premium.goldGradient,
                    borderRadius: BorderRadius.circular(8.r),
                  ),
                  child: Text(
                    tag!,
                    style: GoogleFonts.poppins(
                      fontSize: 8.5.sp,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF2A1A00),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ── Loader / error ─────────────────────────────────────────────────────────

class _PlansLoader extends StatelessWidget {
  const _PlansLoader();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List.generate(
        3,
        (i) => Padding(
          padding: EdgeInsets.only(bottom: 18.h),
          child: GlassCard(
            child: SizedBox(
              height: 110.h,
              child: const Center(
                child: CircularProgressIndicator(
                  color: Premium.violet,
                  strokeWidth: 2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlansError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _PlansError({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, color: Colors.redAccent, size: 32.sp),
          SizedBox(height: 10.h),
          Text(
            message,
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(fontSize: 13.sp, color: Colors.white60),
          ),
          SizedBox(height: 14.h),
          PremiumButton(text: 'Retry', onTap: onRetry, primary: false),
        ],
      ),
    );
  }
}

// ── Plan card ──────────────────────────────────────────────────────────────

class _PlanCard extends StatelessWidget {
  final SubscriptionPlan plan;
  final bool isSelected;
  final BillingCycle cycle;
  final String? currentBadge;
  final VoidCallback onTap;

  const _PlanCard({
    required this.plan,
    required this.isSelected,
    required this.cycle,
    this.currentBadge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final borderColor = isSelected
        ? Premium.gold.withValues(alpha: 0.8)
        : Colors.white.withValues(alpha: 0.08);
    final offer = plan.offer(cycle);
    final unavailable = offer == null;
    final priceText = unavailable ? '—' : '\$${_money(offer.price)}';
    final perText =
        unavailable ? 'not offered ${cycle.api}' : 'per ${cycle.unit}';
    final perMonth = offer?.pricePerMonth;
    final saving = offer?.savingsPercent ?? 0;

    return GestureDetector(
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            padding: EdgeInsets.all(18.w),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22.r),
              gradient: LinearGradient(
                // Opaque dark tones on both sides, so the 250 ms blend between
                // selected and unselected never passes through a pale colour
                // (blending into translucent white made both cards flash).
                colors: isSelected
                    ? const [Color(0xFF34196B), Color(0xFF1A1236)]
                    : const [Color(0xFF1C1733), Color(0xFF151127)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              border:
                  Border.all(color: borderColor, width: isSelected ? 1.5 : 1),
              boxShadow: isSelected
                  ? [
                      BoxShadow(
                        color: Premium.purple.withValues(alpha: 0.35),
                        blurRadius: 26,
                        offset: const Offset(0, 10),
                      ),
                    ]
                  : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 46.w,
                      height: 46.w,
                      padding: EdgeInsets.all(8.w),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14.r),
                        color: Colors.white.withValues(alpha: 0.06),
                        border: Border.all(
                            color: Colors.white.withValues(alpha: 0.08)),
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
                          Text(
                            plan.name,
                            style: GoogleFonts.poppins(
                              fontSize: 18.sp,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            plan.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 11.5.sp,
                              color: Colors.white54,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: 8.w),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        isSelected && !unavailable
                            ? GoldText(
                                priceText,
                                style: GoogleFonts.poppins(
                                  fontSize: 24.sp,
                                  fontWeight: FontWeight.w800,
                                ),
                              )
                            : Text(
                                priceText,
                                style: GoogleFonts.poppins(
                                  fontSize: 24.sp,
                                  fontWeight: FontWeight.w800,
                                  color: unavailable
                                      ? Colors.white38
                                      : Colors.white,
                                ),
                              ),
                        Text(
                          perText,
                          style: GoogleFonts.poppins(
                              fontSize: 10.sp,
                              color:
                                  unavailable ? Premium.amber : Colors.white38),
                        ),
                        if (cycle == BillingCycle.yearly &&
                            perMonth != null) ...[
                          SizedBox(height: 2.h),
                          Text(
                            '\$${perMonth.toStringAsFixed(2)}/mo'
                            '${saving > 0 ? ' · save $saving%' : ''}',
                            style: GoogleFonts.poppins(
                              fontSize: 10.sp,
                              fontWeight: FontWeight.w600,
                              color: Premium.green,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
                if (plan.features.isNotEmpty) ...[
                  SizedBox(height: 14.h),
                  Divider(
                      color: Colors.white.withValues(alpha: 0.08), height: 1),
                  SizedBox(height: 14.h),
                  ...plan.features.take(4).map(
                        (f) => Padding(
                          // Leave room for the selection radio.
                          padding: EdgeInsets.only(bottom: 8.h, right: 30.w),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                margin: EdgeInsets.only(top: 2.h),
                                padding: EdgeInsets.all(2.5.w),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient:
                                      isSelected ? Premium.goldGradient : null,
                                  color: isSelected
                                      ? null
                                      : Colors.white.withValues(alpha: 0.1),
                                ),
                                child: Icon(Icons.check,
                                    size: 10.sp,
                                    color: isSelected
                                        ? const Color(0xFF2A1A00)
                                        : Colors.white60),
                              ),
                              SizedBox(width: 10.w),
                              Expanded(
                                child: Text(
                                  f,
                                  style: GoogleFonts.poppins(
                                    fontSize: 12.5.sp,
                                    color: Colors.white.withValues(
                                        alpha: isSelected ? 0.85 : 0.65),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  if (plan.features.length > 4)
                    Text(
                      '+ ${plan.features.length - 4} more',
                      style: GoogleFonts.poppins(
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w500,
                        color: isSelected ? Premium.gold : Colors.white38,
                      ),
                    ),
                ],
              ],
            ),
          ),

          // Badges on the top edge
          Positioned(
            top: -11.h,
            left: 16.w,
            right: 16.w,
            child: Row(
              children: [
                if (currentBadge != null)
                  _Badge(
                    text: currentBadge!,
                    color: Premium.green,
                    filled: false,
                  ),
                const Spacer(),
                if (plan.isPopular)
                  const _Badge(text: 'MOST POPULAR', color: Premium.gold),
              ],
            ),
          ),

          // Selection radio
          Positioned(
            bottom: 16.h,
            right: 16.w,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              width: 24.w,
              height: 24.w,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: isSelected ? Premium.goldGradient : null,
                border: isSelected
                    ? null
                    : Border.all(color: Colors.white24, width: 1.5),
              ),
              child: isSelected
                  ? Icon(Icons.check,
                      size: 15.sp, color: const Color(0xFF2A1A00))
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  final Color color;
  final bool filled;
  const _Badge({required this.text, required this.color, this.filled = true});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
      decoration: BoxDecoration(
        gradient: filled ? Premium.goldGradient : null,
        color: filled ? null : const Color(0xFF0E2A1A),
        borderRadius: BorderRadius.circular(20.r),
        border: filled ? null : Border.all(color: color),
      ),
      child: Text(
        text,
        style: GoogleFonts.poppins(
          fontSize: 9.sp,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: filled ? const Color(0xFF2A1A00) : color,
        ),
      ),
    );
  }
}

// ── Trust row ──────────────────────────────────────────────────────────────

class _TrustRow extends StatelessWidget {
  const _TrustRow();

  @override
  Widget build(BuildContext context) {
    Widget item(IconData icon, String text) => Expanded(
          child: Column(
            children: [
              Icon(icon, size: 18.sp, color: Premium.gold),
              SizedBox(height: 4.h),
              Text(text,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                      fontSize: 10.sp, color: Colors.white54)),
            ],
          ),
        );
    return Row(
      children: [
        item(Icons.lock_outline, 'Secure Stripe\ncheckout'),
        item(Icons.event_busy_outlined, 'Cancel\nanytime'),
        item(Icons.bolt_outlined, 'Instant\naccess'),
      ],
    );
  }
}

// ── Comparison table ───────────────────────────────────────────────────────

class _ComparisonTable extends StatelessWidget {
  final SubscriptionsController controller;
  const _ComparisonTable({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final plans = controller.plans.toList();
      final rows = controller.comparisonRows;
      if (plans.isEmpty || rows.isEmpty) return const SizedBox.shrink();

      final highlightIndex =
          plans.indexWhere((p) => p.id == controller.selectedPlanId.value);

      return GlassCard(
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 16.h),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Text('FEATURES', style: Premium.label()),
                ),
                ...plans.asMap().entries.map(
                      (e) => Expanded(
                        child: Center(
                          child: Text(
                            e.value.name,
                            textAlign: TextAlign.center,
                            style: GoogleFonts.poppins(
                              fontSize: 11.sp,
                              fontWeight: FontWeight.w700,
                              color: e.key == highlightIndex
                                  ? Premium.gold
                                  : Colors.white38,
                            ),
                          ),
                        ),
                      ),
                    ),
              ],
            ),
            SizedBox(height: 10.h),
            ...rows.asMap().entries.map(
                  (entry) => Container(
                    padding: EdgeInsets.symmetric(vertical: 9.h),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: Colors.white.withValues(alpha: 0.05),
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: Text(entry.value.label,
                              style: GoogleFonts.poppins(
                                  fontSize: 12.sp, color: Colors.white70)),
                        ),
                        ...entry.value.cells.asMap().entries.map(
                              (e) => Expanded(
                                child: Center(
                                  child: _ComparisonCell(
                                    cell: e.value,
                                    isHighlighted: e.key == highlightIndex,
                                  ),
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      );
    });
  }
}

class _ComparisonCell extends StatelessWidget {
  final PlanComparisonCell cell;
  final bool isHighlighted;

  const _ComparisonCell({required this.cell, required this.isHighlighted});

  @override
  Widget build(BuildContext context) {
    final activeColor = isHighlighted ? Premium.gold : Premium.green;

    if (cell.text != null) {
      return Text(
        cell.text!,
        textAlign: TextAlign.center,
        style: GoogleFonts.poppins(
          fontSize: 11.sp,
          fontWeight: FontWeight.w600,
          color: cell.included ? activeColor : Colors.white24,
        ),
      );
    }

    return cell.included
        ? Icon(Icons.check_circle_rounded, size: 16.sp, color: activeColor)
        : Icon(Icons.remove, size: 16.sp, color: Colors.white24);
  }
}
