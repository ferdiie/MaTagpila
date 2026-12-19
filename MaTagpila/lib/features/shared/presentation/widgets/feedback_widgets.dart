// lib/features/shared/presentation/widgets/feedback_widgets.dart
//
// Small presentational pieces shared by the Bulk Import and Receipt Scanner
// screens: summary chips, info cards, error banners and empty/busy states.
// Styled from AppColors / AppRadius / AppTextStyles like the rest of the app.

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

/// A rounded "3 New" style count chip.
class StatChip extends StatelessWidget {
  final String label;
  final int count;
  final Color color;

  const StatChip({
    super.key,
    required this.label,
    required this.count,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(AppRadius.full),
      ),
      child: Text(
        '$count $label',
        style: AppTextStyles.labelSm
            .copyWith(color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// A small uppercase status pill, e.g. NEW / UPDATE / ERROR.
class StatusPill extends StatelessWidget {
  final String label;
  final Color color;

  const StatusPill({super.key, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.full),
      ),
      child: Text(
        label,
        style: AppTextStyles.labelSm.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
          fontSize: 10,
        ),
      ),
    );
  }
}

/// A white card with an orange icon heading, used for help text.
class InfoCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<Widget> children;

  const InfoCard({
    super.key,
    required this.icon,
    required this.title,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppColors.orange),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: AppTextStyles.headingSm)),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}

/// An orange-dotted bullet line for the info cards.
class BulletLine extends StatelessWidget {
  final String text;
  const BulletLine(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6, right: 8),
            child: Container(
              width: 5,
              height: 5,
              decoration: const BoxDecoration(
                color: AppColors.orange,
                shape: BoxShape.circle,
              ),
            ),
          ),
          Expanded(child: Text(text, style: AppTextStyles.bodyMd)),
        ],
      ),
    );
  }
}

/// A coloured message banner. Defaults to the error palette.
class MessageBanner extends StatelessWidget {
  final String message;
  final IconData icon;
  final Color color;
  final Color surface;

  const MessageBanner({
    super.key,
    required this.message,
    this.icon = Icons.error_outline_rounded,
    this.color = AppColors.error,
    this.surface = AppColors.errorSurface,
  });

  /// Amber variant for "worth checking, not fatal" messages.
  const MessageBanner.warning({
    super.key,
    required this.message,
    this.icon = Icons.warning_amber_rounded,
    this.color = AppColors.warning,
    this.surface = AppColors.warningSurface,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: AppTextStyles.bodyMd.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-screen spinner with a caption.
class BusyView extends StatelessWidget {
  final String message;
  const BusyView({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(color: AppColors.orange),
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              message,
              style: AppTextStyles.bodyMd,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

/// Centred icon + title + message, for empty and blocked states.
class CenteredNotice extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  const CenteredNotice({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: AppColors.textMuted),
            const SizedBox(height: 16),
            Text(title, style: AppTextStyles.headingMd,
                textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(message,
                style: AppTextStyles.bodyMd, textAlign: TextAlign.center),
            if (action != null) ...[
              const SizedBox(height: 20),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
