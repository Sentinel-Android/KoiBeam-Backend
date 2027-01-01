// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:flutter/material.dart';

import 'pad_platform.dart';
import 'raw_pad.dart';

class WebPadOptions extends StatelessWidget {
  final String padKey;
  final Map<String, String> devices;
  final Future<void> Function() refresh;
  const WebPadOptions({
    super.key,
    required this.padKey,
    required this.devices,
    required this.refresh,
  });

  Future<void> connect(BuildContext context) async {
    final result = await connectKuma();
    if (!context.mounted || result.isEmpty) return;
    await refresh();
    if (!context.mounted) return;
    final message = switch (result) {
      'blocked' => 'The browser could not open this gamepad. Check site permissions and close other apps using it.',
      'unsupported' => 'This device does not expose the KumaKeys gamepad report. Try Gamepad mode in KumaKeys.',
      _ => 'Choose KumaKeys · HID under Controller, then open Test controls.',
    };
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final raw = padKey.startsWith('raw/') && devices.containsKey(padKey);
    final hid = supportsHid();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (devices.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'No controller detected. Keep this tab active and press a gamepad button. For KumaKeys, open the controller in Gamepad mode.${hid ? "" : " This browser can only use devices it exposes through the Gamepad API."}',
            ),
          ),
        if (raw || hid)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (raw)
                  OutlinedButton(
                    onPressed: () {
                      final frame = readRaw(padKey);
                      if (frame != null)
                        showDialog<void>(
                          context: context,
                          builder: (_) => _Setup(padKey, frame),
                        );
                    },
                    child: const Text('Set up controller'),
                  ),
                if (hid)
                  TextButton(
                    onPressed: () => connect(context),
                    child: const Text('Connect KumaKeys via HID'),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Setup extends StatefulWidget {
  final String padKey;
  final RawFrame initial;
  const _Setup(this.padKey, this.initial);
  @override
  State<_Setup> createState() => _SetupState();
}

class _SetupState extends State<_Setup> {
  late RawLayout layout = layoutFor(widget.padKey, widget.initial);
  Timer? poll;
  int? listening;
  bool lost = false;

  @override
  void dispose() {
    poll?.cancel();
    super.dispose();
  }

  RawFrame? current() {
    final frame = readRaw(widget.padKey);
    if (frame == null || frame.shape != widget.initial.shape) {
      poll?.cancel();
      setState(() {
        lost = true;
        listening = null;
      });
      return null;
    }
    lost = false;
    return frame;
  }

  void listen(int slot) {
    poll?.cancel();
    final base = current();
    if (base == null) return;
    setState(() => listening = listening == slot ? null : slot);
    if (listening == null) return;
    poll = Timer.periodic(const Duration(milliseconds: 20), (t) {
      final now = current();
      if (now == null) return;
      final source = RawLayout.detect(base, now, slot);
      if (source == null) return;
      setState(() {
        for (int i = 0; i < layout.slots.length; i++) {
          if (layout.slots[i]?.label == source.label) layout.slots[i] = null;
        }
        layout.slots[slot] = source;
        listening = null;
      });
      t.cancel();
    });
  }

  void reset(String preset) {
    poll?.cancel();
    final f = current();
    if (f == null) return;
    setState(() {
      listening = null;
      layout = preset == 'Clear all'
          ? RawLayout()
          : RawLayout.defaults(
              f,
              widget.padKey,
              kuma: preset == 'Automatic' ? null : preset == 'KumaKeys',
            );
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
    title: const Text('Set up controller'),
    content: SizedBox(
      width: 460,
      child: ListView(
        children: [
          const Text(
            'Release all controls. Choose a preset or tap a row, then press a button or move a stick. Tap again to stop listening.',
          ),
          Wrap(
            children: [
              for (final p in ['Automatic', 'KumaKeys', 'Generic', 'Clear all'])
                TextButton(onPressed: () => reset(p), child: Text(p)),
            ],
          ),
          for (int i = 0; i < RawLayout.names.length; i++)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(RawLayout.names[i]),
              selected: listening == i,
              subtitle: Text(
                listening == i
                    ? 'Listening…'
                    : layout.slots[i]?.label ?? 'Unassigned',
              ),
              onTap: () => listen(i),
              trailing: layout.slots[i] == null
                  ? null
                  : TextButton(
                      onPressed: () {
                        poll?.cancel();
                        setState(() {
                          listening = null;
                          layout.slots[i] = null;
                        });
                      },
                      child: const Text('Clear'),
                    ),
            ),
        ],
      ),
    ),
    actions: [
      if (lost) const Text('Reconnect this controller and try again.'),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: listening != null
            ? null
            : () {
                final f = current();
                if (f == null) return;
                saveLayout(widget.padKey, f, layout);
                Navigator.pop(context);
              },
        child: const Text('Save'),
      ),
    ],
  );
}
