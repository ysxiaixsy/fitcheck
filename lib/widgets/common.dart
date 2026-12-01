import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/fitcheck_theme.dart';

class AppSvg extends StatelessWidget {
  const AppSvg(
    this.name, {
    super.key,
    this.color,
    this.illustration = false,
    this.size,
  });
  final String name;
  final Color? color;
  final bool illustration;
  final double? size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size ?? (illustration ? AppSize.illustration : AppSize.icon),
      child: SvgPicture.asset(
        'assets/${illustration ? 'illustrations' : 'icons'}/$name.svg',
        colorFilter: color == null
            ? null
            : ColorFilter.mode(color!, BlendMode.srcIn),
      ),
    ),
  );
}

class SurfaceCard extends StatelessWidget {
  const SurfaceCard({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: const EdgeInsets.all(AppSpace.lg), child: child),
  );
}

class InlineMessage extends StatelessWidget {
  const InlineMessage(this.message, {super.key, this.isError = false});
  final String message;
  final bool isError;
  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpace.md),
        decoration: BoxDecoration(
          color: isError ? c.dangerSubtle : c.successSubtle,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Text(
          message,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: isError ? c.danger : c.success),
        ),
      ),
    );
  }
}

/// A warning shown in place on the page, never as a pop-up: an icon and
/// words, with an optional action button.
class InlineNotice extends StatelessWidget {
  const InlineNotice(
    this.message, {
    super.key,
    this.icon = Icons.local_laundry_service_outlined,
    this.actionLabel,
    this.onAction,
  });
  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(
          AppSpace.md,
          AppSpace.md,
          AppSpace.xs,
          AppSpace.md,
        ),
        decoration: BoxDecoration(
          color: c.warningSubtle,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(icon, color: c.warning, size: AppSize.iconMedium),
            ),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: c.warning),
              ),
            ),
            if (actionLabel != null)
              TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(foregroundColor: c.warning),
                child: Text(actionLabel!),
              ),
          ],
        ),
      ),
    );
  }
}

/// Confirms a successful save, change, or delete with a floating snackbar
/// (4 seconds, or [duration]) and announces it to screen readers. Errors stay inline on the
/// page instead ("Status in place"). The optional action is a 48 px tall
/// text button that also closes the snackbar.
void showSaved(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  Duration duration = const Duration(seconds: 4),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final c = FitCheckColors.of(context);
  final text = Theme.of(context).textTheme;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: duration,
        backgroundColor: c.primary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        padding: const EdgeInsets.fromLTRB(
          AppSpace.lg,
          AppSpace.xs,
          AppSpace.xs,
          AppSpace.xs,
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSize.touch),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  message,
                  style: text.bodyMedium?.copyWith(color: c.canvas),
                ),
              ),
              if (actionLabel != null)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: c.canvas,
                    minimumSize: const Size(AppSize.touch, AppSize.touch),
                    textStyle: text.labelLarge,
                  ),
                  onPressed: () {
                    messenger.hideCurrentSnackBar(
                      reason: SnackBarClosedReason.action,
                    );
                    onAction?.call();
                  },
                  child: Text(actionLabel),
                ),
            ],
          ),
        ),
      ),
    );
  // The snackbar is a live region, which iOS and macOS do not announce.
  if (defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS) {
    SemanticsService.sendAnnouncement(
      View.of(context),
      message,
      Directionality.of(context),
    );
  }
}

/// One delete button of [showDeleteChoices]: its label, the value it returns,
/// and a stable key for tests.
class DeleteChoice<T> {
  const DeleteChoice({
    required this.label,
    required this.value,
    this.key = const Key('confirm-delete'),
  });
  final String label;
  final T value;
  final Key key;
}

/// The one confirmation every delete uses: a dialog titled with the thing to
/// delete ("Delete this plan?"), one line on what is lost, a **Keep** button,
/// and one or more delete buttons in the danger color. Picking a delete
/// button is the confirmation; Keep, Back, or a tap outside returns null.
Future<T?> showDeleteChoices<T>(
  BuildContext context, {
  required String title,
  required String message,
  required List<DeleteChoice<T>> choices,
}) => showDialog<T>(
  context: context,
  builder: (context) {
    final c = FitCheckColors.of(context);
    return AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          key: const Key('confirm-keep'),
          onPressed: () => Navigator.pop(context),
          child: const Text('Keep'),
        ),
        for (final choice in choices)
          FilledButton(
            key: choice.key,
            style: FilledButton.styleFrom(
              backgroundColor: c.danger,
              foregroundColor: c.surface,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.lg,
                vertical: AppSpace.md,
              ),
            ),
            onPressed: () => Navigator.pop(context, choice.value),
            child: Text(choice.label),
          ),
      ],
    );
  },
);

/// Asks before a delete with [showDeleteChoices] and a single **Delete**
/// button. True only when the user picks Delete.
Future<bool> confirmDelete(
  BuildContext context, {
  required String title,
  required String message,
  String deleteLabel = 'Delete',
}) async =>
    await showDeleteChoices<bool>(
      context,
      title: title,
      message: message,
      choices: [DeleteChoice(label: deleteLabel, value: true)],
    ) ??
    false;

const weekdayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
DateTime dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);
String readableDate(DateTime date) =>
    '${weekdayNames[date.weekday - 1]}, ${monthNames[date.month - 1]} ${date.day}';
