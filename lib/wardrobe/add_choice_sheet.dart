import 'package:flutter/material.dart';

import '../theme/fitcheck_theme.dart';
import '../widgets/common.dart';

/// What the user chose to add from the Wardrobe's Add button.
enum AddChoice { clothing, fragrance }

/// Asks whether to add a clothing item or a fragrance. Returns null when the
/// sheet closes without a choice.
Future<AddChoice?> showAddChoiceSheet(BuildContext context) =>
    showModalBottomSheet<AddChoice>(
      context: context,
      useSafeArea: true,
      builder: (_) => const AddChoiceSheet(),
    );

class AddChoiceSheet extends StatelessWidget {
  const AddChoiceSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context), text = Theme.of(context).textTheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.lg,
          AppSpace.sm,
          AppSpace.lg,
          AppSpace.xxl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: AppSize.illustration,
                height: AppSpace.xs,
                decoration: BoxDecoration(
                  color: c.borderStrong,
                  borderRadius: BorderRadius.circular(AppSpace.xxs),
                ),
              ),
            ),
            const SizedBox(height: AppSpace.md),
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'What do you want to add?',
                      style: text.titleLarge,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close add options',
                  onPressed: () => Navigator.pop(context),
                  icon: AppSvg('close', color: c.primary),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.md),
            const _ChoiceRow(
              key: Key('add-choice-clothing'),
              choice: AddChoice.clothing,
              label: 'Clothing item',
              illustration: 'top',
            ),
            const SizedBox(height: AppSpace.sm),
            const _ChoiceRow(
              key: Key('add-choice-fragrance'),
              choice: AddChoice.fragrance,
              label: 'Fragrance',
              illustration: 'scent',
            ),
          ],
        ),
      ),
    );
  }
}

/// A full-width option row that closes the sheet with its [choice].
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    super.key,
    required this.choice,
    required this.label,
    required this.illustration,
  });
  final AddChoice choice;
  final String label, illustration;

  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context);
    void choose() => Navigator.pop(context, choice);
    return Semantics(
      button: true,
      label: label,
      onTap: choose,
      excludeSemantics: true,
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(color: c.border, width: AppSize.stroke),
        ),
        child: InkWell(
          onTap: choose,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSize.touch),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.md,
                vertical: AppSpace.sm,
              ),
              child: Row(
                children: [
                  AppSvg(illustration, illustration: true),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  AppSvg('next', color: c.secondary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
