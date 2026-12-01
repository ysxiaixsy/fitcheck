import 'package:flutter/material.dart';

import '../theme/fitcheck_theme.dart';
import '../widgets/common.dart';

/// What Today's pinned Wear this bar shows.
@immutable
class WearBarState {
  const WearBarState({
    required this.busy,
    required this.worn,
    required this.onWear,
    required this.onUndoWear,
  });

  final bool busy, worn;
  final VoidCallback onWear, onUndoWear;

  @override
  bool operator ==(Object other) =>
      other is WearBarState &&
      other.busy == busy &&
      other.worn == worn &&
      other.onWear == onWear &&
      other.onUndoWear == onUndoWear;

  @override
  int get hashCode => Object.hash(busy, worn, onWear, onUndoWear);
}

/// Today publishes its bar here so the app shell can show it in the
/// Scaffold's bottom slot, above the nav bar. There, floating snackbars
/// appear above the bar instead of covering it. Null hides the bar.
class WearBarSlot extends ValueNotifier<WearBarState?> {
  WearBarSlot() : super(null);
}

/// The full-width Wear this bar pinned at the bottom of Today.
class WearBar extends StatelessWidget {
  const WearBar({super.key, required this.state});

  final WearBarState state;

  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context);
    return DecoratedBox(
      key: const Key('wear-bar'),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSize.contentWidth),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.lg,
              vertical: AppSpace.md,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  onPressed: state.busy || state.worn ? null : state.onWear,
                  icon: AppSvg(
                    'outfit_check',
                    color: c.onAccent,
                    size: AppSize.iconMedium,
                  ),
                  label: Text(
                    state.busy
                        ? 'Saving outfit…'
                        : state.worn
                        ? 'Worn today'
                        : 'Wear this',
                  ),
                ),
                if (state.worn)
                  TextButton(
                    key: const Key('outfit-undo-wear'),
                    onPressed: state.busy ? null : state.onUndoWear,
                    child: const Text('Undo wear'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows the bar Today publishes in [slot]; put it in a Scaffold's
/// bottomNavigationBar so floating snackbars appear above it.
class WearBarHost extends StatelessWidget {
  const WearBarHost({super.key, required this.slot});

  final WearBarSlot slot;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<WearBarState?>(
    valueListenable: slot,
    builder: (context, state, _) =>
        state == null ? const SizedBox.shrink() : WearBar(state: state),
  );
}
