// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'branding.dart';
import 'game_layout.dart';
import 'kuma/live_view.dart' show shortKey;
import 'kuma/pc_gamepad_model.dart';

/// The phone owns placement, visibility and activation. Windows can only
/// change the keyboard assignments of controls already in the profile.
class GameMappings extends StatefulWidget {
  const GameMappings({
    super.key,
    required this.book,
    required this.wide,
    this.sharedIds,
  });
  // While connected, list only layouts actually shared during this cast.
  final Set<String>? sharedIds;
  final GameBook book;
  final bool wide;
  @override
  State<GameMappings> createState() => _GameMappingsState();
}

class _GameMappingsState extends State<GameMappings> {
  GameBook get book => widget.book;
  late bool wide = widget.wide;
  late final int original;
  bool saving = false;
  String error = '';
  GameLayout get layout => book.current(wide);
  Future<void> bind(GameTarget target, int index) async {
    final value = await showDialog<int>(
      context: context,
      builder: (c) => Focus(
        autofocus: true,
        onKeyEvent: (_, e) {
          final usb = e.physicalKey.usbHidUsage;
          if (e is KeyDownEvent &&
              !e.synthesized &&
              usb >> 16 == 7 &&
              PcGamepadProfile.validUsage(usb & 65535)) {
            Navigator.pop(c, usb & 65535);
          }
          return KeyEventResult.handled;
        },
        child: AlertDialog(
          title: Text(
            target.multi
                ? '${target.label} · ${directions[index]}'
                : target.label,
          ),
          content: const Text(
            'Press a PC key. If it is already assigned, the two bindings will swap.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, 0),
              child: const Text('Clear key'),
            ),
          ],
        ),
      ),
    );
    if (value != null && mounted && layout.items.contains(target)) {
      setState(() {
        book.rebind(wide, target, index, value);
      });
    }
  }

  Future<void> save() async {
    if (saving) return;
    setState(() => saving = true);
    try {
      // Editing the keys for a different profile must not activate it remotely.
      final result = GameBook.decode(book.encode())..selected = original;
      await result.save();
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(result);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          error = 'Could not save these mappings. Try again.';
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    original = book.selected;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Key mappings'),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: FilledButton(
            onPressed: saving ? null : save,
            child: const Text('Save'),
          ),
        ),
      ],
    ),
    body: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: AbsorbPointer(
            absorbing: saving,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (book.names.length > 1 || book.ids.first.isNotEmpty) ...[
                  DropdownButtonFormField<int>(
                    decoration: const InputDecoration(
                      labelText: 'Profile / Layout',
                    ),
                    isExpanded: true,
                    initialValue: book.selected,
                    items: [
                      for (var i = 0; i < book.names.length; i++)
                        if (widget.sharedIds?.contains(book.ids[i]) ?? true)
                          DropdownMenuItem(
                            value: i,
                            child: Text(
                              book.names[i],
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => book.selected = value);
                    },
                  ),
                  const SizedBox(height: 16),
                ],
                SegmentedButton<bool>(
                  style: overlaySelectionStyle(context),
                  segments: const [
                    ButtonSegment(
                      value: false,
                      icon: Icon(Icons.stay_current_portrait),
                      label: Text('Portrait'),
                    ),
                    ButtonSegment(
                      value: true,
                      icon: Icon(Icons.stay_current_landscape),
                      label: Text('Landscape'),
                    ),
                  ],
                  selected: {wide},
                  onSelectionChanged: (s) => setState(() => wide = s.single),
                ),
                const SizedBox(height: 16),
                if (error.isNotEmpty)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (layout.items.isEmpty)
                  const Text(
                    'Use Overlays → Layouts & mappings → Edit layout on your phone to place controls for this orientation. Their PC keys will appear here.',
                  ),
                for (final (index, t) in layout.items.indexed)
                  Card(
                    margin: const EdgeInsets.only(bottom: 16),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '${index + 1} · ${t.title}${t.enabled ? '' : ' · Disabled'}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              for (var i = 0; i < t.keys.length; i++)
                                OutlinedButton(
                                  key: ValueKey('bind-$index-$i'),
                                  onPressed: () => bind(t, i),
                                  child: Text(
                                    '${t.multi ? directions[i] : "Key"}   ${shortKey(t.keys[i])}',
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
