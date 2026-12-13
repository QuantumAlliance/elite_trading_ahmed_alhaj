import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import 'premium_widgets.dart';

/// Back button, segmented progress bar and "2/4" counter used across the
/// subscription steps.
class ProgressStepHeader extends StatelessWidget {
  final int currentStep;
  final int totalSteps;
  final VoidCallback? onBackTap;

  const ProgressStepHeader({
    super.key,
    required this.currentStep,
    required this.totalSteps,
    this.onBackTap,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        GestureDetector(
          onTap: onBackTap ?? () => Get.back(),
          child: Container(
            width: 40.w,
            height: 40.w,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.06),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
            child: Icon(Icons.chevron_left, color: Colors.white, size: 22.sp),
          ),
        ),
        SizedBox(width: 14.w),
        Expanded(
          child: Row(
            children: List.generate(
              totalSteps,
              (index) {
                final done = index < currentStep;
                return Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 400),
                    margin: EdgeInsets.symmetric(horizontal: 3.w),
                    height: 5.h,
                    decoration: BoxDecoration(
                      gradient: done
                          ? (index == currentStep - 1
                              ? const LinearGradient(
                                  colors: [Premium.violet, Premium.gold])
                              : Premium.purpleGradient)
                          : null,
                      color: done ? null : Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10.r),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        SizedBox(width: 14.w),
        Text(
          '$currentStep/$totalSteps',
          style: GoogleFonts.poppins(
            fontSize: 13.sp,
            fontWeight: FontWeight.w600,
            color: Colors.white70,
          ),
        ),
      ],
    );
  }
}
