import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'tokens.dart';
import 'widgets.dart';

/// Screen title row used on every page: back button when pushed, a 22pt title,
/// an optional caption under it and an optional trailing button.
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.subtitle, this.trailing, this.onBack});
  final String title;
  final String? subtitle;
  final Widget? trailing;

  /// Replaces the default pop, e.g. for a close button on a full-screen form.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final canPop = onBack != null || Navigator.of(context).canPop();
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52), // taller with a large system font
      child: Row(children: [
        if (canPop) ...[
          RoundIconButton(
            key: const Key('page_back'),
            icon: Iconsax.arrow_left_copy,
            tooltip: 'Back',
            onPressed: onBack ?? () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: DT.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (subtitle != null) ...[
              const SizedBox(height: 1),
              Text(subtitle!, style: DT.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ]),
        ),
        if (trailing != null) ...[const SizedBox(width: 12), trailing!],
      ]),
    );
  }
}

/// Page padding used by every scrolling screen.
EdgeInsets pagePadding({double bottom = 32}) => EdgeInsets.fromLTRB(DT.gutter, 12, DT.gutter, bottom);

/// Rows stacked in one card with hairline dividers, like a settings list.
class GroupCard extends StatelessWidget {
  const GroupCard({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => DCard(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, indent: 68, endIndent: 16, color: DT.stroke),
            children[i],
          ],
        ]),
      );
}

/// One row in a [GroupCard]: icon tile, title, optional caption, trailing chevron.
class GroupRow extends StatelessWidget {
  const GroupRow({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
    this.titleColor,
  });
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Color? titleColor;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(children: [
            IconTile(icon: icon, color: color, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: DT.label.copyWith(color: titleColor), maxLines: 1, overflow: TextOverflow.ellipsis),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: DT.caption, maxLines: 2, overflow: TextOverflow.ellipsis),
                ],
              ]),
            ),
            const SizedBox(width: 8),
            trailing ?? (onTap == null ? const SizedBox.shrink() : Icon(Iconsax.arrow_right_3_copy, size: 18, color: DT.text3)),
          ]),
        ),
      );
}

/// The one dialog shell: surface card, tinted icon, 20pt title, body, then actions.
class DDialog extends StatelessWidget {
  const DDialog({super.key, required this.icon, required this.iconColor, required this.title, this.message, this.children = const []});
  final IconData icon;
  final Color iconColor;
  final String title;
  final Widget? message;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: DT.surface,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(DT.rCard)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            IconTile(icon: icon, color: iconColor, size: 48),
            const SizedBox(height: 16),
            Text(title, style: DT.title.copyWith(fontSize: 20)),
            if (message != null) ...[
              const SizedBox(height: 8),
              DefaultTextStyle.merge(style: DT.body.copyWith(color: DT.text2, height: 1.45), child: message!),
            ],
            if (children.isNotEmpty) const SizedBox(height: 20),
            ...children,
          ]),
        ),
      );
}

/// Yes/no question in a [DDialog]. Resolves to false when dismissed.
Future<bool> confirmDialog(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String message,
  required String confirmLabel,
  bool danger = false,
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (ctx) => DDialog(
      icon: icon,
      iconColor: danger ? DT.danger : DT.limeInk,
      title: title,
      message: Text(message),
      children: [
        Row(children: [
          Expanded(
            child: GhostButton(
                buttonKey: const Key('dialog_cancel'), label: 'Cancel', color: DT.text2, onPressed: () => Navigator.pop(ctx, false)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SizedBox(
              height: 50,
              child: PrimaryButton(
                buttonKey: const Key('dialog_confirm'),
                label: confirmLabel,
                color: danger ? DT.danger : null,
                foreground: danger ? Colors.white : null,
                onPressed: () => Navigator.pop(ctx, true),
              ),
            ),
          ),
        ]),
      ],
    ),
  );
  return answer ?? false;
}

/// An empty list: an icon, one line saying what's missing, and one button to fix it.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.actionKey,
  });
  final IconData icon;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;
  final Key? actionKey;

  @override
  Widget build(BuildContext context) => DCard(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          IconTile(icon: icon, color: DT.sky, size: 48),
          const SizedBox(height: 14),
          Text(message, textAlign: TextAlign.center, style: DT.body.copyWith(color: DT.text2, height: 1.45)),
          const SizedBox(height: 16),
          PrimaryButton(buttonKey: actionKey, label: actionLabel, onPressed: onAction),
        ]),
      );
}
