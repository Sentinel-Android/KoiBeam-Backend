import 'package:flutter/material.dart';

/// Keep the accessible label and switch together. Only the switch receives
/// pointer, keyboard focus and hover feedback, including on desktop.
class ControlSwitch extends StatelessWidget {
  const ControlSwitch({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.contentPadding = const EdgeInsets.symmetric(horizontal: 16),
    this.dense = false,
  });
  final Widget title;
  final Widget? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final EdgeInsetsGeometry contentPadding;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final disabled = onChanged == null;
    final text = theme.textTheme;
    return MergeSemantics(
      child: Padding(
        padding: contentPadding,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: dense
                ? 48
                : subtitle != null
                ? 72
                : 56,
          ),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: subtitle == null ? 0 : 6,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DefaultTextStyle.merge(
                        style: (dense ? text.bodyMedium : text.bodyLarge)
                            ?.copyWith(
                              color: disabled
                                  ? theme.disabledColor
                                  : theme.colorScheme.onSurface,
                            ),
                        child: title,
                      ),
                      if (subtitle != null)
                        DefaultTextStyle.merge(
                          style: text.bodyMedium?.copyWith(
                            color: disabled
                                ? theme.disabledColor
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          child: subtitle!,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Switch(value: value, onChanged: onChanged),
            ],
          ),
        ),
      ),
    );
  }
}

/// Keep checkbox focus, hover and press feedback on the checkbox.
class ControlCheckbox extends StatelessWidget {
  const ControlCheckbox({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.contentPadding = const EdgeInsets.symmetric(horizontal: 16),
    this.leading = false,
    this.dense = false,
    this.visualDensity,
    this.tristate = false,
  });
  final Widget title;
  final bool? value;
  final ValueChanged<bool?>? onChanged;
  final EdgeInsetsGeometry contentPadding;
  final bool leading, dense, tristate;
  final VisualDensity? visualDensity;

  @override
  Widget build(BuildContext context) {
    final checkbox = Checkbox(
      value: value,
      tristate: tristate,
      onChanged: onChanged,
      visualDensity: visualDensity,
    );
    final label = Expanded(
      child: DefaultTextStyle.merge(
        style: dense
            ? Theme.of(context).textTheme.bodyMedium
            : Theme.of(context).textTheme.bodyLarge,
        child: title,
      ),
    );
    return MergeSemantics(
      child: Padding(
        padding: contentPadding,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: dense ? 40 : 56),
          child: Row(
            children: leading
                ? [checkbox, const SizedBox(width: 8), label]
                : [label, const SizedBox(width: 12), checkbox],
          ),
        ),
      ),
    );
  }
}
