import 'package:flutter/material.dart';

import '../outfits/outfit_picker.dart';
import '../theme/fitcheck_theme.dart';
import '../wardrobe/wardrobe_models.dart';
import '../widgets/common.dart';

abstract final class OutfitMetrics {
  static const double tileImageHeight = 96;
  static const double tileIllustration = 64;
  static const double swapGlyph = 14;
  static const double optionImage = 56;
  static const double optionIllustration = 44;
  static const double detailImage = 112;
  static const double detailIllustration = 80;
}

/// A controlled card: the caller owns the suggested/worn state and mutations.
class OutfitCard extends StatelessWidget {
  const OutfitCard({
    super.key,
    required this.outfit,
    required this.onWear,
    required this.onSwapAll,
    required this.onSwapItem,
    required this.onViewOutfit,
    this.onUndoWear,
    this.busy = false,
    this.worn = false,
    this.error,
    this.planLine,
  });

  final OutfitSuggestion outfit;
  final VoidCallback? onWear, onSwapAll;
  final ValueChanged<ClothingItem>? onSwapItem;
  final VoidCallback onViewOutfit;

  /// Shown as "Undo wear" under "Worn today" while the outfit is worn.
  final VoidCallback? onUndoWear;
  final bool busy, worn;
  final String? error;

  /// The plan this outfit is for, such as "Church · Morning". Shown under the
  /// title only when a plan exists.
  final String? planLine;

  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context);
    final text = Theme.of(context).textTheme;
    final canChange = !busy && !worn;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        side: BorderSide(color: c.border),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.lg,
          AppSpace.lg,
          AppSpace.lg,
          AppSpace.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Outfit of the day', style: text.titleLarge),
            if (planLine != null) ...[
              const SizedBox(height: AppSpace.xxs),
              Text(
                planLine!,
                key: const Key('outfit-plan-line'),
                style: text.labelSmall?.copyWith(color: c.secondary),
              ),
            ],
            const SizedBox(height: AppSpace.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < outfit.pieces.length; i++) ...[
                  if (i != 0) const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: _PieceTile(
                      item: outfit.pieces[i],
                      onPressed: canChange && onSwapItem != null
                          ? () => onSwapItem!(outfit.pieces[i])
                          : null,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: AppSpace.md),
            OutfitReason(outfit.reason),
            if (error != null) ...[
              const SizedBox(height: AppSpace.md),
              InlineMessage(error!, isError: true),
            ],
            const SizedBox(height: AppSpace.md),
            FilledButton.icon(
              onPressed: canChange ? onWear : null,
              icon: AppSvg(
                'outfit_check',
                color: c.onAccent,
                size: AppSize.iconMedium,
              ),
              label: Text(
                busy
                    ? 'Saving outfit…'
                    : worn
                    ? 'Worn today'
                    : 'Wear this',
              ),
            ),
            if (worn && onUndoWear != null)
              TextButton(
                key: const Key('outfit-undo-wear'),
                onPressed: busy ? null : onUndoWear,
                child: const Text('Undo wear'),
              ),
            const SizedBox(height: AppSpace.xs),
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: canChange ? onSwapAll : null,
                    icon: AppSvg(
                      'outfit_shuffle',
                      color: c.accent,
                      size: AppSize.iconMedium,
                    ),
                    label: const Text('Swap all'),
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: TextButton(
                    onPressed: onViewOutfit,
                    child: const Text('View outfit'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class OutfitReason extends StatelessWidget {
  const OutfitReason(this.reason, {super.key});
  final String reason;

  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.xxs),
          child: AppSvg(
            'outfit_sparkles',
            color: c.accent,
            size: AppSize.iconSmall,
          ),
        ),
        const SizedBox(width: AppSpace.xs),
        Expanded(
          child: Text(
            reason,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: c.secondary),
          ),
        ),
      ],
    );
  }
}

class _PieceTile extends StatelessWidget {
  const _PieceTile({required this.item, required this.onPressed});
  final ClothingItem item;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context);
    final text = Theme.of(context).textTheme;
    // Its own node even when it can't be tapped (a worn outfit), so the
    // card's name stays the title and reason.
    return Semantics(
      container: true,
      button: onPressed != null,
      label:
          '${onPressed == null ? '' : 'Change ${item.category.label.toLowerCase()}: '}${item.name}, ${item.colorName}, ${item.laundryStatus.label}',
      onTap: onPressed,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('outfit-item-${item.id}'),
        onTap: onPressed,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                OutfitPieceImage(
                  item: item,
                  height: OutfitMetrics.tileImageHeight,
                  illustrationSize: OutfitMetrics.tileIllustration,
                ),
                if (onPressed != null)
                  Positioned(
                    top: AppSpace.xs,
                    right: AppSpace.xs,
                    child: Container(
                      width: AppSize.icon,
                      height: AppSize.icon,
                      decoration: BoxDecoration(
                        color: c.surface,
                        border: Border.all(color: c.border),
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      alignment: Alignment.center,
                      child: AppSvg(
                        'outfit_badge_swap',
                        color: c.primary,
                        size: OutfitMetrics.swapGlyph,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpace.sm),
            Text(
              item.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: text.labelMedium,
            ),
            const SizedBox(height: AppSpace.xxs),
            // Caption 12: the color word, then the category.
            Text(
              '${item.colorName} · ${item.category.label}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: text.labelSmall?.copyWith(
                color: c.secondary,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A dynamic photo or the existing Figma category illustration.
class OutfitPieceImage extends StatelessWidget {
  const OutfitPieceImage({
    super.key,
    required this.item,
    required this.height,
    required this.illustrationSize,
    this.width = double.infinity,
    this.radius = AppRadius.md,
  });
  final ClothingItem item;
  final double width, height, illustrationSize, radius;

  @override
  Widget build(BuildContext context) {
    Widget placeholder() => Center(
      child: AppSvg(
        item.category.name,
        illustration: true,
        size: illustrationSize,
      ),
    );
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(
          width: width,
          height: height,
          child: ColoredBox(
            color: FitCheckColors.of(context).subtle,
            child: item.photoUrl == null
                ? placeholder()
                : Image.network(
                    item.photoUrl!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => placeholder(),
                  ),
          ),
        ),
      ),
    );
  }
}
