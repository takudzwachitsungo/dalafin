import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../money/money.dart';
import 'tokens.dart';

/// Surface card: no border, as in the reference (a soft shadow lifts it in light mode).
class DCard extends StatelessWidget {
  const DCard({super.key, required this.child, this.padding = const EdgeInsets.all(20), this.onTap, this.color});
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(DT.rCard);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: DT.isDark ? null : const [BoxShadow(color: Color(0x0F000000), blurRadius: 18, offset: Offset(0, 6))],
      ),
      child: Material(
        color: color ?? DT.surface,
        shape: RoundedRectangleBorder(borderRadius: radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      ),
    );
  }
}

/// The one lime card per screen.
class HeroCard extends StatelessWidget {
  const HeroCard({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(22, 20, 22, 20)});
  final Widget child;
  final EdgeInsets padding;

  /// Every lime card (Home, Wallets, Wishlist) is at least this tall, so they match.
  /// A child Column with spaceBetween spreads to fill it.
  static const double minHeight = 236;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(DT.rHero),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFD9F86E), DT.lime, Color(0xFFB2DE36)],
            ),
          ),
          child: Stack(children: [
            // Two soft rings in the corner, as in the reference card.
            const Positioned(right: -70, top: -60, child: _HeroRing(size: 220)),
            const Positioned(right: -20, bottom: -110, child: _HeroRing(size: 200)),
            DefaultTextStyle.merge(
              style: TextStyle(color: DT.onLime),
              child: IconTheme.merge(
                  data: IconThemeData(color: DT.onLime),
                  child: Padding(
                    padding: padding,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: minHeight - padding.vertical),
                      child: child,
                    ),
                  )),
            ),
          ]),
        ),
      );
}

class _HeroRing extends StatelessWidget {
  const _HeroRing({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.10),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12), width: 1),
          ),
        ),
      );
}

/// Money in the app's style; shrinks to fit rather than overflowing.
class MoneyText extends StatelessWidget {
  const MoneyText(this.cents, {super.key, this.currency = 'USD', this.style, this.signed = false, this.color});
  final int cents;
  final String currency;
  final TextStyle? style;
  final bool signed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final text = formatMoney(cents, currency);
    final shown = signed && cents > 0 ? '+$text' : text;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(shown, maxLines: 1, style: (style ?? DT.cardNumber).copyWith(color: color)),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action, this.onAction, this.actionKey});
  final String title;
  final String? action;
  final VoidCallback? onAction;
  final Key? actionKey;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(children: [
          Expanded(child: Text(title, style: DT.label.copyWith(fontSize: 16, letterSpacing: -0.2))),
          if (action != null)
            GestureDetector(
              key: actionKey,
              behavior: HitTestBehavior.opaque,
              onTap: onAction,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(action!, style: DT.caption.copyWith(color: DT.limeInk, fontWeight: FontWeight.w600)),
              ),
            ),
        ]),
      );
}

class PillNavItem {
  const PillNavItem(this.icon, this.label);
  final IconData icon;
  final String label;
}

/// Floating pill tab bar; the active tab is a lime pill with its label.
/// Bottom tab bar, docked to the bottom edge. The active tab is a lime pill with its label,
/// the others are outline icons, as in the reference.
class PillNav extends StatelessWidget {
  const PillNav({super.key, required this.index, required this.items, required this.onTap});
  final int index;
  final List<PillNavItem> items;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    // The bar's size is fixed by design; a large system font would only push it off screen.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.0,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: DT.surface,
          border: Border(top: BorderSide(color: DT.stroke)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: Row(children: [
              for (var i = 0; i < items.length; i++) Expanded(flex: i == index ? 2 : 1, child: Center(heightFactor: 1, child: _item(i))),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _item(int i) {
    final item = items[i];
    final active = i == index;
    return Semantics(
      button: true,
      selected: active,
      label: item.label,
      child: GestureDetector(
        key: Key('nav_${item.label.toLowerCase()}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => onTap(i),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          height: 44,
          padding: EdgeInsets.symmetric(horizontal: active ? 14 : 12),
          decoration:
              BoxDecoration(color: active ? DT.lime : Colors.transparent, borderRadius: BorderRadius.circular(999)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(item.icon, size: 21, color: active ? DT.onLime : DT.text3),
            if (active) ...[
              const SizedBox(width: 6),
              Flexible(
                child: Text(item.label,
                    maxLines: 1,
                    overflow: TextOverflow.fade,
                    softWrap: false,
                    style: TextStyle(color: DT.onLime, fontWeight: FontWeight.w600, fontSize: 13)),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Round dark tile with a coloured icon and a caption underneath.
class ActionButton extends StatelessWidget {
  const ActionButton({super.key, required this.icon, required this.label, required this.color, required this.onTap});
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(color: DT.surface, borderRadius: BorderRadius.circular(16)),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(height: 7),
          Text(label, style: DT.caption.copyWith(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis),
        ]),
      );
}

class SegmentedPills extends StatelessWidget {
  const SegmentedPills(
      {super.key, required this.options, required this.selected, required this.onChanged, this.keyPrefix});
  final List<String> options;
  final int selected;
  final ValueChanged<int> onChanged;
  final String? keyPrefix;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        // Borderless track with a raised selected segment, as in the reference.
        decoration: BoxDecoration(
          color: DT.isDark ? DT.surface : DT.surfaceHigh,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(children: [
          for (var i = 0; i < options.length; i++)
            Expanded(
              child: GestureDetector(
                key: keyPrefix == null ? null : Key('${keyPrefix}_${options[i].toLowerCase()}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: i == selected ? (DT.isDark ? DT.surfaceHigh : DT.surface) : Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                    boxShadow: i == selected && !DT.isDark
                        ? const [BoxShadow(color: Color(0x14000000), blurRadius: 6, offset: Offset(0, 2))]
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: Text(options[i],
                      style: DT.caption.copyWith(
                          fontSize: 13,
                          color: i == selected ? DT.text : DT.text2,
                          fontWeight: i == selected ? FontWeight.w600 : FontWeight.w500)),
                ),
              ),
            ),
        ]),
      );
}

class PrimaryButton extends StatelessWidget {
  PrimaryButton(
      {super.key,
      this.buttonKey,
      required this.label,
      this.onPressed,
      this.icon,
      Color? color,
      Color? foreground})
      : color = color ?? DT.lime, foreground = foreground ?? DT.onLime;

  /// Key placed on the inner [ElevatedButton] (tests read its `onPressed`).
  final Key? buttonKey;
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color color;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: ElevatedButton(
        key: buttonKey,
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: color,
          foregroundColor: foreground,
          disabledBackgroundColor: DT.surfaceHigh,
          disabledForegroundColor: DT.text3,
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontFamily: DT.font, fontWeight: FontWeight.w700, fontSize: 15),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 20, color: enabled ? foreground : DT.text3), const SizedBox(width: 8)],
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
        ]),
      ),
    );
  }
}

class GhostButton extends StatelessWidget {
  GhostButton({super.key, this.buttonKey, required this.label, this.icon, this.onPressed, Color? color})
      : color = color ?? DT.text;

  /// Key placed on the inner [TextButton].
  final Key? buttonKey;
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 50,
        child: TextButton(
          key: buttonKey,
          onPressed: onPressed,
          style: TextButton.styleFrom(
            backgroundColor: DT.surfaceHigh,
            foregroundColor: color,
            disabledForegroundColor: DT.text3,
            shape: StadiumBorder(side: BorderSide(color: DT.stroke)),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            textStyle: const TextStyle(fontFamily: DT.font, fontWeight: FontWeight.w600, fontSize: 14),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 8)],
            Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
          ]),
        ),
      );
}

/// Small label that sits above a form field or a group of choices.
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 2, bottom: 7),
        child: Text(text, style: DT.caption.copyWith(fontWeight: FontWeight.w500, color: DT.text2)),
      );
}

/// Text field: label above, soft filled box, lime outline while typing.
/// With [password] it hides the text and shows an eye button keyed `<key>_toggle`.
class DTextField extends StatefulWidget {
  const DTextField({
    super.key,
    required this.controller,
    required this.label,
    this.prefix,
    this.keyboardType,
    this.onChanged,
    this.maxLines = 1,
    this.hint,
    this.autofocus = false,
    this.password = false,
    this.errorText,
    this.autofillHints,
    this.textInputAction,
    this.onSubmitted,
    this.enabled = true,
    this.icon,
  });

  /// Optional leading icon inside the box (email, lock…).
  final IconData? icon;
  final TextEditingController controller;
  final String label;
  final String? prefix;
  final String? hint;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final int maxLines;
  final bool autofocus;
  final bool password;
  final String? errorText;
  final Iterable<String>? autofillHints;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final bool enabled;

  @override
  State<DTextField> createState() => _DTextFieldState();
}

class _DTextFieldState extends State<DTextField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final radius = BorderRadius.circular(14);
    final keyName = w.key is ValueKey<String> ? (w.key as ValueKey<String>).value : 'field';
    final plain = w.keyboardType == null && !w.password;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      FieldLabel(w.label),
      TextField(
        controller: w.controller,
        onChanged: w.onChanged,
        onSubmitted: w.onSubmitted,
        keyboardType: w.keyboardType,
        maxLines: w.password ? 1 : w.maxLines,
        autofocus: w.autofocus,
        enabled: w.enabled,
        obscureText: w.password && _hidden,
        autocorrect: !w.password && w.keyboardType != TextInputType.emailAddress,
        enableSuggestions: !w.password,
        autofillHints: w.autofillHints,
        textInputAction: w.textInputAction,
        style: DT.body.copyWith(fontSize: 15, fontWeight: FontWeight.w500),
        cursorColor: DT.limeInk,
        textCapitalization: plain ? TextCapitalization.sentences : TextCapitalization.none,
        decoration: InputDecoration(
          isDense: true,
          hintText: w.hint,
          prefixText: w.prefix,
          prefixStyle: DT.body.copyWith(fontSize: 15, color: DT.text2),
          hintStyle: DT.body.copyWith(fontSize: 15, color: DT.text3),
          errorText: w.errorText,
          errorStyle: DT.caption.copyWith(color: DT.danger, fontWeight: FontWeight.w500),
          errorMaxLines: 2,
          filled: true,
          fillColor: DT.surfaceHigh,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          prefixIcon: w.icon == null ? null : Padding(
            padding: const EdgeInsets.only(left: 14, right: 10),
            child: Icon(w.icon, size: 20, color: DT.text2),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 44, minHeight: 20),
          suffixIcon: w.password
              ? IconButton(
                  key: Key('${keyName}_toggle'),
                  tooltip: _hidden ? 'Show password' : 'Hide password',
                  icon: Icon(_hidden ? Iconsax.eye_copy : Iconsax.eye_slash_copy, size: 20, color: DT.text2),
                  onPressed: () => setState(() => _hidden = !_hidden),
                )
              : null,
          border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
          disabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: DT.limeInk, width: 1.5)),
          errorBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: DT.danger, width: 1.2)),
          focusedErrorBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: DT.danger, width: 1.5)),
        ),
      ),
    ]);
  }
}

/// One-of-many choice shown as chips (replaces dropdowns). Chip keys are `<keyPrefix>_<value key>`.
class ChoiceChips<T> extends StatelessWidget {
  const ChoiceChips({
    super.key,
    required this.label,
    required this.options,
    required this.selected,
    required this.onChanged,
    required this.keyPrefix,
  });
  final String label;

  /// (value, chip text, key suffix).
  final List<(T, String, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FieldLabel(label),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (value, text, k) in options)
            SelectPill(
              key: Key('${keyPrefix}_$k'),
              label: text,
              selected: value == selected,
              onTap: () => onChanged(value),
            ),
        ]),
      ]);
}

/// Bottom-sheet form: handle, title, scrolling fields and a Save button that stays
/// above the keyboard. Show it with [showFormSheet].
class FormSheet extends StatelessWidget {
  const FormSheet({
    super.key,
    required this.title,
    required this.children,
    required this.submitLabel,
    required this.onSubmit,
    this.submitKey,
    this.icon,
    this.iconColor,
  });
  final String title;
  final IconData? icon;
  final Color? iconColor;
  final List<Widget> children;
  final String submitLabel;
  final Key? submitKey;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SizedBox(height: 10),
          Center(
            child: Container(
                width: 40, height: 4, decoration: BoxDecoration(color: DT.stroke, borderRadius: BorderRadius.circular(2))),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 4),
            child: Row(children: [
              if (icon != null) ...[
                IconTile(icon: icon!, color: iconColor ?? DT.limeInk, size: 40),
                const SizedBox(width: 12),
              ],
              Expanded(child: Text(title, style: DT.title.copyWith(fontSize: 20), maxLines: 1, overflow: TextOverflow.ellipsis)),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: Icon(Iconsax.close_circle_copy, color: DT.text3, size: 22),
              ),
            ]),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(height: 16),
                  children[i],
                ],
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: PrimaryButton(buttonKey: submitKey, label: submitLabel, onPressed: onSubmit),
          ),
        ]),
      ),
    );
  }
}

/// Shows a [FormSheet] (or any sheet with its own handle) from the bottom.
Future<T?> showFormSheet<T>(BuildContext context, Widget sheet) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: DT.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(DT.rHero))),
      builder: (_) => sheet,
    );

/// Dark rounded bottom sheet with a grab handle; scrolls above the keyboard.
Future<T?> showDSheet<T>(BuildContext context, Widget child) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: DT.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(DT.rHero))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 10),
          Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: DT.stroke, borderRadius: BorderRadius.circular(2))),
          Flexible(child: child),
        ]),
      ),
    );

/// Small rounded icon tile tinted with [color].
class IconTile extends StatelessWidget {
  const IconTile({super.key, required this.icon, required this.color, this.size = 40});
  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration:
            BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(size * 0.32)),
        child: Icon(icon, color: color, size: size * 0.5),
      );
}

/// Category row: icon tile, name, amount, thin progress bar.
class CategoryBar extends StatelessWidget {
  const CategoryBar(
      {super.key, required this.category, required this.spentCents, this.limitCents, this.maxCents, this.onTap});
  final String category;
  final int spentCents;
  final int? limitCents;
  final int? maxCents;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = DT.categoryColor(category);
    final over = limitCents != null && spentCents > limitCents!;
    final denom = limitCents ?? maxCents ?? spentCents;
    final fraction = denom <= 0 ? 0.0 : (spentCents / denom).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(10)),
            child: Icon(DT.categoryIcon(category), color: color, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(category, style: DT.label, maxLines: 1, overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 8),
                Text(
                  limitCents == null
                      ? formatCents(spentCents)
                      : '${formatCents(spentCents)} / ${formatCents(limitCents!)}',
                  style: DT.bodyStrong.copyWith(color: over ? DT.coral : DT.text),
                ),
              ]),
              const SizedBox(height: 9),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 7,
                  child: Stack(children: [
                    Positioned.fill(child: ColoredBox(color: DT.surfaceHigh)),
                    FractionallySizedBox(
                      widthFactor: fraction,
                      child: DecoratedBox(
                        key: const Key('category_bar_fill'),
                        decoration:
                            BoxDecoration(color: over ? DT.danger : color, borderRadius: BorderRadius.circular(4)),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// A transaction row: icon tile, title, caption, signed amount.
class TxnRow extends StatelessWidget {
  TxnRow({
    super.key,
    required this.title,
    required this.caption,
    required this.cents,
    required this.currency,
    required this.isIncome,
    Color? color,
    this.icon = Iconsax.receipt_2_copy,
    this.onTap,
  })
      : color = color ?? DT.text2;
  final String title;
  final String caption;
  final int cents;
  final String currency;
  final bool isIncome;
  final Color color;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final amount = formatMoney(cents, currency);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(DT.rSmall),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.16), shape: BoxShape.circle),
            child: Icon(icon, color: color, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: DT.label, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              Text(caption, style: DT.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          const SizedBox(width: 12),
          Text(isIncome ? '+$amount' : '−$amount', style: DT.bodyStrong.copyWith(color: isIncome ? DT.limeInk : DT.text)),
        ]),
      ),
    );
  }
}

/// Small rounded label chip.
class DChip extends StatelessWidget {
  DChip(this.text, {super.key, Color? color, this.background, this.icon})
      : color = color ?? DT.text2;
  final String text;
  final Color color;
  final Color? background;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration:
            BoxDecoration(color: background ?? color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 4)],
          Flexible(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ]),
      );
}

/// Round icon button on a dark tile (headers: settings, close, add).
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({super.key, required this.icon, required this.onPressed, this.tooltip});
  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip ?? '',
        child: Material(
          color: DT.surface,
          shape: const CircleBorder(),
          elevation: DT.isDark ? 0 : 1,
          shadowColor: const Color(0x22000000),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox(width: 44, height: 44, child: Icon(icon, size: 20, color: DT.text)),
          ),
        ),
      );
}

/// Selectable pill (wallet/category pickers).
class SelectPill extends StatelessWidget {
  SelectPill(
      {super.key, required this.label, required this.selected, required this.onTap, this.icon, Color? color})
      : color = color ?? DT.limeInk;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Color color;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? color.withValues(alpha: 0.16) : DT.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? color : DT.stroke, width: selected ? 1.4 : 1),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 16, color: selected ? color : DT.text2), const SizedBox(width: 6)],
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DT.caption
                      .copyWith(color: selected ? DT.text : DT.text2, fontWeight: FontWeight.w600, fontSize: 13)),
            ),
          ]),
        ),
      );
}
