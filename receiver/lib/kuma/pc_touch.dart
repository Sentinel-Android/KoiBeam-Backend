// SPDX-License-Identifier: GPL-3.0-or-later
import '../cast_route.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../web_support.dart' show videoCanvasColor, PreviewSlot;
import 'package:flutter/services.dart';

import 'controller_model.dart';
import 'physical_pad.dart';
import 'eden_controls.dart';
import 'layout_editor.dart';
import 'live_view.dart';
import 'pc_gamepad_model.dart';

class PcMappingEditor extends StatelessWidget {
  final ControllerProfile profile;
  final VoidCallback onChanged;
  const PcMappingEditor({
    super.key,
    required this.profile,
    required this.onChanged,
  });

  Future<void> capture(BuildContext context, String id, String label) async {
    final value = await showDialog<int>(
      context: context,
      builder: (c) => Focus(
        autofocus: true,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent && !event.synthesized) {
            final usage = event.physicalKey.usbHidUsage;
            if (event.logicalKey == LogicalKeyboardKey.escape) {
              Navigator.pop(c);
            } else if (usage >> 16 == 7 &&
                PcGamepadProfile.validUsage(usage & 0xffff)) {
              Navigator.pop(c, usage & 0xffff);
            }
          }
          return KeyEventResult.handled;
        },
        child: AlertDialog(
          title: Text(label),
          content: const Text(
            'Press a key to assign it. If the key is in use, the two bindings will swap.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(c, 0),
              child: const Text('Clear binding'),
            ),
          ],
        ),
      ),
    );
    if (value == null || !context.mounted) return;
    final map = profile.pcBindings;
    if (value != 0) {
      for (final action in pcActions) {
        if (action != id && map[action] == value) map[action] = map[id] ?? 0;
      }
    }
    map[id] = value;
    onChanged();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Choose a control and press a PC key. Hold a stick modifier for half speed.',
      ),
      for (final group in pcMappingGroups.entries) ...[
        const SizedBox(height: 18),
        Text(group.key, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final action in group.value.entries)
              OutlinedButton.icon(
                key: ValueKey('map-${action.key}'),
                onPressed: () => capture(
                  context,
                  action.key,
                  '${group.key} · ${action.value}',
                ),
                icon: Text(action.value),
                label: Text(
                  shortKey(profile.pcBindings[action.key]),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
          ],
        ),
      ],
      const SizedBox(height: 18),
      TextButton.icon(
        onPressed: () {
          profile.pcBindings = Map.of(edenPcKeyboardBindings);
          onChanged();
        },
        icon: const Icon(Icons.restart_alt),
        label: const Text('Reset PC mappings'),
      ),
    ],
  );
}

// A practice surface has no transport, gamepad or callback to the sender.
// It only observes the current decoder texture and local key state.
class PcTouchTest extends StatefulWidget {
  final ControllerProfile profile;
  final bool nativePad;
  final ValueListenable<CastView?> view;
  final Future<void> Function(ControllerProfile) onSave;
  final String padKey;
  const PcTouchTest({
    this.padKey = '',
    super.key,
    required this.profile,
    this.nativePad = false,
    required this.view,
    required this.onSave,
  });
  @override
  State<PcTouchTest> createState() => _PcTouchTestState();
}

class _PcTouchTestState extends State<PcTouchTest> with WidgetsBindingObserver {
  late final ControllerInput input = widget.padKey.isEmpty
      ? pcInput(widget.profile)
      : ControllerInput(widget.profile);
  late final PadBinding device;
  PadStatus status = PadStatus.waiting;
  final focus = FocusNode();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    input.addListener(redraw);
    device = PadBinding(
      widget.padKey,
      input,
      () => mounted && ModalRoute.of(context)?.isCurrent == true,
      onStatus: (next) {
        if (mounted) setState(() => status = next);
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) input.clear();
  }

  void redraw() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    focus.dispose();
    input.removeListener(redraw);
    device.dispose();
    input.dispose();
    super.dispose();
  }

  Future<void> edit() async {
    input.clear();
    final changed = await Navigator.push<ControllerProfile>(
      context,
      castRoute(
        builder: (_) => LayoutEditorScreen(
          profile: widget.profile,
          managesFullscreen: false,
          onSave: widget.onSave,
          view: widget.view,
          nativePad: widget.nativePad,
        ),
      ),
    );
    if (!mounted) return;
    if (changed != null) setState(() => widget.profile.applyLayout(changed));
    focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: videoCanvasColor,
    appBar: AppBar(
      title: const Text('Test controls'),
      actions: [
        TextButton.icon(
          onPressed: edit,
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Edit layout'),
        ),
        const SizedBox(width: 10),
      ],
    ),
    bottomNavigationBar: Material(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Text(
          widget.padKey.isNotEmpty
              ? switch (status) {
                  PadStatus.waiting =>
                    'Local test · Waiting for controller input',
                  PadStatus.centre => 'Local test · Release buttons and triggers, then centre both sticks',
                  PadStatus.ready =>
                    'Local test · Ready · Press a button or move a stick',
                }
              : widget.nativePad
              ? 'USB gamepad · Local test · ${input.physicalKeys.isEmpty ? "Press a mapped key" : input.physicalKeys.map(pcKeyName).join(" + ")}'
              : input.physicalKeys.isEmpty
              ? 'Practice only  ·  No input goes to the phone.'
              : 'Practice only  ·  ${input.physicalKeys.map(pcKeyName).join(" + ")}',
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ),
    body: Focus(
      focusNode: focus,
      autofocus: true,
      onFocusChange: (v) {
        if (!v && mounted) input.clear();
      },
      onKeyEvent: (_, event) {
        final key = event.physicalKey.usbHidUsage;
        if (key >> 16 != 7 || event.logicalKey == LogicalKeyboardKey.escape) {
          return KeyEventResult.ignored;
        }
        if (event is! KeyRepeatEvent && !event.synthesized) {
          input.key(key & 0xffff, event is KeyDownEvent);
        }
        return KeyEventResult.handled;
      },
      child: Listener(
        onPointerDown: (_) => focus.requestFocus(),
        behavior: HitTestBehavior.opaque,
        child: ValueListenableBuilder<CastView?>(
          valueListenable: widget.view,
          builder: (context, video, _) => Center(
            child: AspectRatio(
              aspectRatio: video?.aspect ?? 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (video != null) const PreviewSlot(),
                  ControllerCanvas(
                    profile: widget.profile,
                    input: input,
                    onMenu: edit,
                  ),
                  if (widget.padKey.isEmpty)
                    KeyHints(
                      widget.profile,
                      input: input,
                      nativePad: widget.nativePad,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
