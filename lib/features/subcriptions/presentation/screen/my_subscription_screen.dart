import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/model/subscription_models.dart';
import '../../data/subscription_rules.dart';
import '../controller/subscriptions_controller.dart';
import '../widget/premium_widgets.dart';

/// Current plan, what it includes, what the user can do next, and the
/// purchase history.
///
/// Data: GET /subscription/user/current, /user/purchases, /user/my-profile
/// and /subscription/:id.
class MySubscriptionScreen extends StatefulWidget {
  const MySubscriptionScreen({super.key});

  @override
  State<MySubscriptionScreen> createState() => _MySubscriptionScreenState();
}

class _MySubscriptionScreenState extends State<MySubscriptionScreen> {
  final controller = Get.find<SubscriptionsController>();

  static const _card = Color(0xFF1B1830);
  static const _purple = Color(0xFF7B1FE0);
  static const _green = Color(0xFF2ECC71);
  static const _amber = Color(0xFFE0A11F);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Premium.bg,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(
          'My Subscription',
          style: GoogleFonts.poppins(
            fontSize: 17.sp,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
        centerTitle: true,
      ),
      body: PremiumBackground(
        child: SafeArea(
          child: RefreshIndicator(
            color: _purple,
            onRefresh: controller.refreshMySubscription,
            child: Obx(() {
              final active = controller.activeSubscription;
              final history = controller.purchases.toList();
              final abandoned = controller.abandonedCheckout;
              final now = DateTime.now();

              // Wait for /user/current before drawing anything: the history
              // can arrive first, and drawing then would flash "No active
              // subscription" for a user who has one.
              if (controller.isSubscriptionLoading.value && active == null) {
                return const Center(
                  child:
                      CircularProgressIndicator(color: _purple, strokeWidth: 2),
                );
              }

              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(20.w, 8.h, 20.w, 32.h),
                children: [
                  if (active == null)
                    _NoPlanCard(onChoose: () => controller.openPlanList())
                  else ...[
                    MembershipCard(
                      planName: active.planName,
                      memberName: controller.memberName,
                      statusLabel: active.isTrial ? 'FREE TRIAL' : 'ACTIVE',
                      validThrough:
                          SubscriptionRules.formatDate(active.endDate),
                      priceLabel: active.isTrial
                          ? 'Free trial · no charge'
                          : '\$${active.amount.toStringAsFixed(2)} / '
                              '${active.billingCycle.unit}',
                      assetPath: controller.activePlan?.localEmojiAsset,
                    ),
                    SizedBox(height: 16.h),
                    _ActivePlanCard(
                      active: active,
                      plan: controller.activePlan,
                      now: now,
                    ),
                  ],
                  SizedBox(height: 16.h),
                  if (active != null) ..._actions(active, now),
                  if (abandoned != null) ...[
                    SizedBox(height: 16.h),
                    _Notice(
                      icon: Icons.info_outline,
                      color: _amber,
                      text:
                          'Your ${abandoned.subscriptionName} checkout is not '
                          'confirmed yet. If you completed the payment, it '
                          'activates as soon as it is confirmed, so please '
                          'don\'t pay again. If you left checkout early, '
                          'nothing was charged.',
                    ),
                  ],
                  if (controller.subscriptionError.value.isNotEmpty) ...[
                    SizedBox(height: 16.h),
                    _Notice(
                      icon: Icons.error_outline,
                      color: Colors.redAccent,
                      text: controller.subscriptionError.value,
                    ),
                  ],
                  SizedBox(height: 26.h),
                  Text(
                    'PURCHASE HISTORY',
                    style: GoogleFonts.poppins(
                      fontSize: 11.sp,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.2,
                      color: Colors.white38,
                    ),
                  ),
                  SizedBox(height: 10.h),
                  if (history.isEmpty)
                    Text(
                      'No purchases yet.',
                      style: GoogleFonts.poppins(
                          fontSize: 13.sp, color: Colors.white54),
                    )
                  else
                    ...history.map((p) => _HistoryTile(purchase: p, now: now)),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }

  List<Widget> _actions(ActiveSubscription active, DateTime now) {
    final plan =
        controller.plans.firstWhereOrNull((p) => active.matchesPlan(p));
    final action = plan == null ? null : controller.actionFor(plan);

    return [
      if (active.isTrial && plan != null)
        Padding(
          padding: EdgeInsets.only(bottom: 12.h),
          child: PremiumButton(
            text: 'Upgrade to paid ${plan.name}',
            icon: Icons.workspace_premium_outlined,
            gold: true,
            onTap: () => controller.openPlanList(planId: plan.id),
          ),
        ),
      if (action?.type == PlanActionType.renew)
        Padding(
          padding: EdgeInsets.only(bottom: 12.h),
          child: PremiumButton(
            text: 'Renew ${plan!.name}',
            icon: Icons.autorenew_rounded,
            gold: true,
            onTap: () => controller.openPlanList(planId: plan.id),
          ),
        ),
      PremiumButton(
        text: 'Change Plan',
        icon: Icons.swap_horiz_rounded,
        primary: false,
        onTap: () => controller.openPlanList(),
      ),
      if (action?.type == PlanActionType.currentPlan) ...[
        SizedBox(height: 10.h),
        Text(
          SubscriptionRules.blockedReason(active),
          textAlign: TextAlign.center,
          style: GoogleFonts.poppins(fontSize: 11.sp, color: Colors.white38),
        ),
      ],
    ];
  }
}

class _ActivePlanCard extends StatelessWidget {
  final ActiveSubscription active;
  final SubscriptionPlan? plan;
  final DateTime now;

  const _ActivePlanCard({
    required this.active,
    required this.plan,
    required this.now,
  });

  @override
  Widget build(BuildContext context) {
    final daysLeft = active.daysLeftAt(now);
    final progress = active.progressAt(now);
    final features =
        active.features.isNotEmpty ? active.features : plan?.features ?? [];
    final color = active.isTrial
        ? const Color(0xFF9B6BFF)
        : _MySubscriptionScreenState._green;
    final ending = daysLeft <= 3;

    return GlassCard(
      borderColor: color.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('PLAN USAGE', style: Premium.label()),
              const Spacer(),
              Icon(active.isTrial ? Icons.card_giftcard : Icons.verified,
                  size: 16.sp, color: color),
            ],
          ),
          ...[
            SizedBox(height: 12.h),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  daysLeft == 0
                      ? 'Ends today'
                      : '$daysLeft ${daysLeft == 1 ? 'day' : 'days'} left',
                  style: GoogleFonts.poppins(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w600,
                    color: ending
                        ? _MySubscriptionScreenState._amber
                        : Colors.white,
                  ),
                ),
                Text(
                  '${active.isTrial ? 'Trial ends' : 'Valid until'} '
                  '${SubscriptionRules.formatDate(active.endDate)}',
                  style: GoogleFonts.poppins(
                      fontSize: 11.sp, color: Colors.white54),
                ),
              ],
            ),
            if (progress != null) ...[
              SizedBox(height: 8.h),
              ClipRRect(
                borderRadius: BorderRadius.circular(6.r),
                child: LinearProgressIndicator(
                  value: 1 - progress,
                  minHeight: 6.h,
                  backgroundColor: Colors.white.withValues(alpha: 0.08),
                  color: ending ? _MySubscriptionScreenState._amber : color,
                ),
              ),
            ],
          ],
          SizedBox(height: 14.h),
          _Row(
              'Price',
              active.isTrial
                  ? 'Free'
                  : '\$${active.amount.toStringAsFixed(2)}'),
          _Row(
              'Billing',
              active.billingCycle == BillingCycle.yearly
                  ? 'Yearly'
                  : 'Monthly'),
          _Row('Started', SubscriptionRules.formatDate(active.startDate)),
          if (features.isNotEmpty) ...[
            Divider(color: Colors.white.withValues(alpha: 0.1), height: 22.h),
            ...features.map(
              (f) => Padding(
                padding: EdgeInsets.only(bottom: 6.h),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.check_circle,
                        size: 14.sp, color: _MySubscriptionScreenState._green),
                    SizedBox(width: 8.w),
                    Expanded(
                      child: Text(f,
                          style: GoogleFonts.poppins(
                              fontSize: 12.sp, color: Colors.white70)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _NoPlanCard extends StatelessWidget {
  final VoidCallback onChoose;
  const _NoPlanCard({required this.onChoose});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(20.w),
      decoration: BoxDecoration(
        color: _MySubscriptionScreenState._card,
        borderRadius: BorderRadius.circular(18.r),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        children: [
          Icon(Icons.lock_outline,
              size: 36.sp, color: _MySubscriptionScreenState._amber),
          SizedBox(height: 10.h),
          Text(
            'No active subscription',
            style: GoogleFonts.poppins(
              fontSize: 16.sp,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          SizedBox(height: 6.h),
          Text(
            'Choose a plan to unlock live signals and analysis.',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(fontSize: 12.sp, color: Colors.white54),
          ),
          SizedBox(height: 16.h),
          PremiumButton(
            text: 'Choose a Plan',
            icon: Icons.arrow_forward_rounded,
            onTap: onChoose,
          ),
        ],
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  final PurchaseModel purchase;
  final DateTime now;
  const _HistoryTile({required this.purchase, required this.now});

  @override
  Widget build(BuildContext context) {
    final status = purchase.statusLabelAt(now);
    final live = purchase.grantsAccessAt(now);
    final color = live
        ? _MySubscriptionScreenState._green
        : purchase.isPending
            ? _MySubscriptionScreenState._amber
            : Colors.white38;
    final date = purchase.updatedAt ?? purchase.startDate;

    return Container(
      margin: EdgeInsets.only(bottom: 10.h),
      padding: EdgeInsets.all(14.w),
      decoration: BoxDecoration(
        color: _MySubscriptionScreenState._card,
        borderRadius: BorderRadius.circular(14.r),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Row(
        children: [
          Icon(
            purchase.isFreeTrial
                ? Icons.card_giftcard_outlined
                : Icons.receipt_long_outlined,
            color: Colors.white54,
            size: 22.sp,
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${purchase.subscriptionName}'
                  '${purchase.isFreeTrial ? ' (trial)' : ''}',
                  style: GoogleFonts.poppins(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                Text(
                  purchase.isPending
                      ? 'Started ${SubscriptionRules.formatDate(date)}'
                      : '${SubscriptionRules.formatDate(purchase.startDate)} – '
                          '${SubscriptionRules.formatDate(purchase.endDate)}',
                  style: GoogleFonts.poppins(
                      fontSize: 11.sp, color: Colors.white54),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                purchase.isFreeTrial
                    ? 'Free'
                    : '\$${purchase.amount.toStringAsFixed(2)}',
                style: GoogleFonts.poppins(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
              Text(
                status,
                style: GoogleFonts.poppins(
                  fontSize: 10.sp,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  const _Notice({required this.icon, required this.color, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(12.w),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16.sp, color: color),
          SizedBox(width: 8.w),
          Expanded(
            child: Text(text,
                style: GoogleFonts.poppins(
                    fontSize: 12.sp, color: Colors.white70, height: 1.4)),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  const _Row(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 6.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style:
                  GoogleFonts.poppins(fontSize: 12.sp, color: Colors.white54)),
          Text(value,
              style: GoogleFonts.poppins(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w600,
                  color: Colors.white)),
        ],
      ),
    );
  }
}
