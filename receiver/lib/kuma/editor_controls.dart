// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';

import 'control_options.dart';
import 'controller_model.dart';

Future<bool?> confirmDiscardLayout(BuildContext context) => showDialog<bool>(
  context: context,
  builder: (c) => AlertDialog(
    title: const Text('Discard layout changes?'),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(c, false),
        child: const Text('Keep editing'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(c, true),
        child: const Text('Discard'),
      ),
    ],
  ),
);

/// Both canvases edit copies. A dismissed palette leaves every selection alone.
Future<(int, int)?> pickGamepadColors(
  BuildContext context,
  int body,
  int text,
) async {
  const palette = [
    0xff888888,
    0xff000000,
    0xffffffff,
    0xffe6ff00,
    0xffb400e6,
    0xffff3c28,
    0xffe10f00,
    0xff0ab9e6,
    0xff4655f5,
    0xff1edc00,
  ];
  final apply = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, refresh) => AlertDialog(
        title: const Text('Button colors'),
        content: SizedBox(
          width: 300,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in ['Background', 'Text']) ...[
                  Text(entry),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final color in palette)
                        GestureDetector(
                          onTap: () => refresh(() {
                            if (entry == 'Background') {
                              body = color;
                            } else {
                              text = color;
                            }
                          }),
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: Color(color),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color:
                                    (entry == 'Background' ? body : text) ==
                                        color
                                    ? Theme.of(c).colorScheme.primary
                                    : Colors.grey,
                                width: 3,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Apply'),
          ),
        ],
      ),
    ),
  );
  return apply == true ? (body, text) : null;
}

class GamepadNudge extends StatelessWidget {
  const GamepadNudge({super.key, required this.onMove});
  final ValueChanged<Offset> onMove;
  @override
  Widget build(BuildContext context) {
    Widget nudge(String direction, IconData symbol, Offset delta) =>
        IconButton.filledTonal(
          constraints: const BoxConstraints.tightFor(width: 38, height: 38),
          padding: EdgeInsets.zero,
          tooltip: 'Move $direction',
          onPressed: () => onMove(delta),
          icon: Icon(symbol),
        );
    return SizedBox(
      width: 120,
      child: Column(
        children: [
          nudge('up', Icons.keyboard_arrow_up, const Offset(0, -2)),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              nudge('left', Icons.keyboard_arrow_left, const Offset(-2, 0)),
              nudge('right', Icons.keyboard_arrow_right, const Offset(2, 0)),
            ],
          ),
          nudge('down', Icons.keyboard_arrow_down, const Offset(0, 2)),
        ],
      ),
    );
  }
}

class GamepadSlider extends StatelessWidget {
  const GamepadSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
    this.divisions,
    this.display,
    this.sliderKey,
    this.accent,
  });
  final String label;
  final double value, min, max;
  final ValueChanged<double>? onChanged, onChangeStart, onChangeEnd;
  final int? divisions;
  final String? display;
  final Key? sliderKey;
  final Color? accent;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(child: Text(label)),
          Text(
            display ?? value.toStringAsFixed(1),
            style: TextStyle(color: accent),
          ),
        ],
      ),
      Slider(
        key: sliderKey,
        value: value.clamp(min, max),
        min: min,
        max: max,
        divisions: divisions,
        onChanged: onChanged,
        onChangeStart: onChangeStart,
        onChangeEnd: onChangeEnd,
      ),
    ],
  );
}

class StickControls extends StatelessWidget {
  const StickControls({super.key, required this.stick, required this.update});
  final StickSettings stick;
  final ValueChanged<VoidCallback> update;
  Widget slider(
    String title,
    double value,
    double min,
    double max,
    ValueChanged<double> change,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('$title: ${value.toStringAsFixed(2)}'),
      Slider(
        value: value,
        min: min,
        max: max,
        onChanged: (v) => update(() => change(v)),
      ),
    ],
  );
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      slider(
        'Sensitivity',
        stick.sensitivity,
        .25,
        2,
        (v) => stick.sensitivity = v,
      ),
      slider('Dead zone', stick.deadZone, 0, .45, (v) => stick.deadZone = v),
      slider('Response curve', stick.curve, .5, 2.5, (v) => stick.curve = v),
      const Text(
        'Curve 1 is linear. Higher values give finer movement near the centre.',
      ),
      ControlSwitch(
        title: const Text('Invert X'),
        value: stick.invertX,
        onChanged: (v) => update(() => stick.invertX = v),
      ),
      ControlSwitch(
        title: const Text('Invert Y'),
        value: stick.invertY,
        onChanged: (v) => update(() => stick.invertY = v),
      ),
    ],
  );
}

/// Keep the controller and overlay menus identical as the app theme changes.
class ControllerMenuCard extends StatelessWidget {
  const ControllerMenuCard({
    super.key,
    required this.title,
    required this.summary,
    required this.selectors,
    required this.layoutName,
    required this.description,
    required this.onTest,
    required this.onSettings,
    this.openButton,
    this.inputOptions,
    this.error = '',
    this.testLabel = 'Test controls',
    this.settingsLabel = 'Layout & mappings',
  });
  final String title,
      summary,
      layoutName,
      description,
      error,
      testLabel,
      settingsLabel;
  final List<Widget> selectors;
  final Widget? openButton, inputOptions;
  final VoidCallback? onTest, onSettings;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(summary),
          const SizedBox(height: 12),
          ...selectors,
          const SizedBox(height: 8),
          Text(
            'Layout: $layoutName',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          Text(description),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ?openButton,
              OutlinedButton.icon(
                onPressed: onTest,
                icon: const Icon(Icons.touch_app),
                label: Text(testLabel),
              ),
              OutlinedButton.icon(
                onPressed: onSettings,
                icon: const Icon(Icons.tune),
                label: Text(settingsLabel),
              ),
            ],
          ),
          ?inputOptions,
          if (error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
  );
}

List<Widget> profileAndLayout(
  BuildContext context, {
  required Widget profilePicker,
  required Widget layoutPicker,
  required VoidCallback? newProfile,
  required VoidCallback renameProfile,
  required VoidCallback? deleteProfile,
  required VoidCallback? newLayout,
  required VoidCallback? deleteLayout,
  required String description,
}) => [
  Text('PROFILE', style: Theme.of(context).textTheme.labelLarge),
  const SizedBox(height: 8),
  profilePicker,
  Wrap(
    spacing: 8,
    children: [
      TextButton.icon(
        onPressed: newProfile,
        icon: const Icon(Icons.create_new_folder_outlined),
        label: const Text('New profile'),
      ),
      IconButton(
        tooltip: 'Edit profile name',
        onPressed: renameProfile,
        icon: const Icon(Icons.edit_outlined),
      ),
      IconButton(
        tooltip: 'Delete profile',
        onPressed: deleteProfile,
        icon: const Icon(Icons.delete_outline),
      ),
    ],
  ),
  Text(description),
  const Divider(height: 32),
  Text('LAYOUT', style: Theme.of(context).textTheme.labelLarge),
  const SizedBox(height: 8),
  layoutPicker,
  const SizedBox(height: 12),
  Row(
    children: [
      FilledButton.icon(
        onPressed: newLayout,
        icon: const Icon(Icons.add),
        label: const Text('New'),
      ),
      if (deleteLayout != null)
        TextButton(onPressed: deleteLayout, child: const Text('Delete')),
    ],
  ),
];
List<Widget> layoutActions({
  required String name,
  required VoidCallback rename,
  required VoidCallback? openCanvasEditor,
}) => [
  ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(name),
    subtitle: const Text('Layout name'),
    trailing: IconButton(
      tooltip: 'Edit layout name',
      onPressed: rename,
      icon: const Icon(Icons.edit_outlined),
    ),
  ),
  FilledButton.icon(
    onPressed: openCanvasEditor,
    icon: const Icon(Icons.open_in_full),
    label: const Text('Edit layout'),
  ),
];

/// The same movable panel hosts the gamepad and custom overlay controls.
class GamepadEditorPanel extends StatelessWidget {
  const GamepadEditorPanel({
    super.key,
    this.onMove,
    this.onHandlePointer,
    required this.onCollapse,
    this.onResetPanel,
    required this.children,
    this.controller,
    this.footer,
    this.handleKey,
    this.optionsKey,
  }) : assert((onMove == null) != (onHandlePointer == null));
  final ValueChanged<Offset>? onMove;
  final ValueChanged<PointerEvent>? onHandlePointer;
  final VoidCallback onCollapse;
  final VoidCallback? onResetPanel;
  final List<Widget> children;
  final ScrollController? controller;
  final Widget? footer;
  final Key? handleKey, optionsKey;
  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme;
    return Material(
      color: primary.primaryContainer.withValues(alpha: .95),
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      elevation: 6,
      child: Column(
        children: [
          SizedBox(
            height: 24,
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    key: handleKey,
                    onDoubleTap: onResetPanel,
                    behavior: HitTestBehavior.opaque,
                    onPanUpdate: onMove == null
                        ? null
                        : (e) => onMove!(e.delta),
                    child: Listener(
                      onPointerDown: onHandlePointer,
                      onPointerMove: onHandlePointer,
                      onPointerCancel: onHandlePointer,
                      onPointerUp: onHandlePointer,
                      behavior: HitTestBehavior.opaque,
                      child: Center(
                        child: Container(
                          width: 42,
                          height: 5,
                          decoration: BoxDecoration(
                            color: primary.onPrimaryContainer.withValues(
                              alpha: .5,
                            ),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Collapse editor panel',
                  padding: EdgeInsets.zero,
                  onPressed: onCollapse,
                  icon: const Icon(Icons.close, size: 20),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              key: optionsKey,
              controller: controller,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: children,
              ),
            ),
          ),
          ?footer,
        ],
      ),
    );
  }
}

List<Widget> gamepadSelection(
  BuildContext context, {
  required String title,
  required VoidCallback onAll,
  required bool? enabledState,
  required ValueChanged<bool> onEnabled,
}) => [
  Row(
    children: [
      Expanded(
        child: Text(
          'Current Button: $title',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      TextButton(onPressed: onAll, child: const Text('Select All')),
    ],
  ),
  ControlCheckbox(
    contentPadding: EdgeInsets.zero,
    leading: true,
    dense: true,
    visualDensity: const VisualDensity(vertical: -4),
    title: const Text('Enabled'),
    tristate: true,
    value: enabledState,
    onChanged: (v) => onEnabled(enabledState == null ? true : v ?? false),
  ),
];
List<Widget> gamepadSizing({
  required List<Widget> sliders,
  required ValueChanged<Offset> onMove,
  required VoidCallback? onColors,
  required bool snap,
  required VoidCallback onSnap,
  required VoidCallback onReset,
}) => [
  Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: Column(children: sliders)),
      const SizedBox(width: 8),
      GamepadNudge(onMove: onMove),
    ],
  ),
  Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      if (onColors != null)
        IconButton.filledTonal(
          constraints: const BoxConstraints.tightFor(width: 38, height: 38),
          padding: EdgeInsets.zero,
          tooltip: 'Button colors',
          onPressed: onColors,
          icon: const Icon(Icons.palette_outlined),
        ),
      const SizedBox(width: 8),
      IconButton.filledTonal(
        constraints: const BoxConstraints.tightFor(width: 38, height: 38),
        padding: EdgeInsets.zero,
        tooltip: 'Snap to grid',
        isSelected: snap,
        onPressed: onSnap,
        icon: Icon(snap ? Icons.grid_off : Icons.grid_on),
      ),
      const SizedBox(width: 8),
      IconButton.filledTonal(
        constraints: const BoxConstraints.tightFor(width: 38, height: 38),
        padding: EdgeInsets.zero,
        tooltip: 'Reset selected controls',
        onPressed: onReset,
        icon: const Icon(Icons.restart_alt),
      ),
    ],
  ),
];
