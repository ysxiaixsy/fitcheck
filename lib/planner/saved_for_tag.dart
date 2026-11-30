import 'package:flutter/material.dart';

import '../theme/fitcheck_theme.dart';
import 'plan_text.dart';

/// "Saved for Sun, Oct 11": an item held for a plan. Icon and words, never
/// color alone. Computed from the plans, never stored on the item.
class SavedForTag extends StatelessWidget {
  const SavedForTag({super.key, required this.date});
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm,
        vertical: AppSpace.xs,
      ),
      decoration: BoxDecoration(
        color: c.accentSubtle,
        borderRadius: BorderRadius.circular(AppRadius.full),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.event_outlined, size: AppSize.iconSmall, color: c.accent),
          const SizedBox(width: AppSpace.xs),
          Flexible(
            child: Text(
              savedForLabel(date),
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: c.accent),
            ),
          ),
        ],
      ),
    );
  }
}

String savedForLabel(DateTime date) => 'Saved for ${shortDate(date)}';
