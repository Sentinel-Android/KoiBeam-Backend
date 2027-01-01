// SPDX-License-Identifier: GPL-3.0-or-later
// Full-canvas Flutter editor following the Skyline/Strato on-screen editor flow.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../web_support.dart' show videoCanvasColor, PreviewSlot;

import 'app_settings.dart';
import 'control_options.dart';
import 'editor_controls.dart';
import 'controller_model.dart';
import 'layout_modes.dart';
import 'eden_controls.dart';

import 'channel.dart';
import 'live_view.dart';

import 'package:flutter/foundation.dart';

class LayoutEditorScreen extends StatefulWidget {
  final ControllerProfile profile;
  final bool managesFullscreen;
  final Future<void> Function(ControllerProfile)? onSave;
  final bool nativePad;
  final ValueListenable<CastView?>? view;
  const LayoutEditorScreen({
    this.nativePad = false,
    this.view,
    super.key,
    required this.profile,
    this.managesFullscreen = true,
    this.onSave,
  });
  @override
  State<LayoutEditorScreen> createState() => _LayoutEditorScreenState();
}

class _LayoutEditorScreenState extends State<LayoutEditorScreen> {
  late final draft = widget.profile.copy();
  final selected = <String>{};
  late final localInput = ControllerInput(draft);
  Offset? panel, lens;
  bool zoom = true;
  String? dragging;
  void startDrag(PointerDownEvent event, Size size, Size full) {
    if (widget.nativePad || event.buttons != 2 || widget.view == null) return;
    final local =
        event.localPosition -
        (full.center(Offset.zero) - size.center(Offset.zero));
    for (final id in modePositions(
      draft.style,
      size.width > size.height,
    ).keys.toList().reversed) {
      final control = current(size)[id]!;
      if (!buttonBits.containsKey(id) ||
          !control.visible ||
          !actionRect(draft, id, size).contains(local)) {
        continue;
      }
      dragging = id;
      control.dragEnd = null;
      choose(id);
      return;
    }
  }

  void moveDrag(PointerMoveEvent event, Size size, Size full) {
    if (widget.view == null || event.buttons == 0) return;
    setState(() {
      if (zoom) lens = event.localPosition;
      final id = dragging;
      if (id == null) return;
      final local =
          event.localPosition -
          (full.center(Offset.zero) - size.center(Offset.zero));
      final center = actionRect(draft, id, size).center;
      current(size)[id]!.dragEnd = (local - center).distance < 6
          ? null
          : (
              (local.dx / size.width).clamp(0, 1),
              (local.dy / size.height).clamp(0, 1),
            );
    });
  }

  void endDrag(PointerEvent event) {
    dragging = null;
    if (lens != null) setState(() => lens = null);
  }

  bool expanded = true, saving = false, closing = false;
  String error = '';
  @override
  void initState() {
    super.initState();
    localInput.addListener(redraw);
    if (widget.view == null) {
      selected.addAll(modePositions(draft.style, true).keys);
    } else {
      selected.add('leftStick');
      expanded = false;
    }
    if (widget.managesFullscreen) {
      controllerChannel
          .invokeMethod('setControllerFullscreen', {'enabled': true})
          .catchError((_) {});
    }
  }

  void redraw() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    localInput.removeListener(redraw);
    localInput.dispose();
    if (widget.managesFullscreen) {
      controllerChannel
          .invokeMethod('setControllerFullscreen', {'enabled': false})
          .catchError((_) {});
    }
    super.dispose();
  }

  Map<String, ControlPlacement> current(Size s) =>
      s.width > s.height ? draft.landscape : draft.portrait;
  void choose(String id) => setState(
    () => selected
      ..clear()
      ..add(id),
  );
  void update(Size size, void Function(ControlPlacement) change) => setState(
    () {
      for (final id in selected) {
        change(current(size)[id]!);
        if (draft.style != 'Strato') {
          // Enabled and individual scale are shared by Eden/Citra orientations.
          final a = current(size)[id]!,
              b = (size.width > size.height
                  ? draft.portrait
                  : draft.landscape)[id]!;
          b.scale = a.scale;
          b.visible = a.visible;
        }
      }
    },
  );
  void move(String id, Offset delta, Size size) {
    if (!selected.contains(id)) {
      selected
        ..clear()
        ..add(id);
    }
    final ySize = draft.style == 'Strato' && size.width > size.height
        ? size.width / stratoAspect
        : size.height;
    setState(() {
      final controls = current(size);
      var dx = delta.dx / size.width, dy = delta.dy / ySize;
      // Group movement keeps spacing, including at the screen edges.
      final minX = selected.map((id) => controls[id]!.x).reduce(math.min);
      final maxX = selected.map((id) => controls[id]!.x).reduce(math.max);
      final minY = selected.map((id) => controls[id]!.y).reduce(math.min);
      final maxY = selected.map((id) => controls[id]!.y).reduce(math.max);
      dx = dx.clamp(-minX, 1 - maxX);
      dy = dy.clamp(-minY, 1 - maxY);
      for (final key in selected) {
        final p = controls[key]!;
        p.x += dx;
        p.y += dy;
        if (draft.snapToGrid) {
          final step = draft.style == 'Strato'
              ? 8.0
              : draft.gridSize / View.of(context).devicePixelRatio;
          p.x = (p.x * size.width / step).round() * step / size.width;
          p.y = (p.y * ySize / step).round() * step / ySize;
          p.x = p.x.clamp(0, 1);
          p.y = p.y.clamp(0, 1);
        }
      }
    });
  }

  Future<void> save(Size size) async {
    if (saving) return;
    setState(() => saving = true);
    if (draft.style == 'Strato' && size.width < size.height) {
      draft.portraitConfigured = true;
    }
    try {
      await widget.onSave?.call(draft.copy());
      if (mounted) {
        closing = true;
        Navigator.pop(context, draft);
      }
    } catch (e) {
      if (mounted) setState(() => error = 'Could not save: $e');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> cancel() async {
    if (saving) return;
    final discard = await confirmDiscardLayout(context);
    if (discard == true && mounted) {
      closing = true;
      Navigator.pop(context);
    }
  }

  Future<void> colors(Size size) async {
    final first = current(size)[selected.first]!;
    var body = first.backgroundColor, text = first.textColor;
    final picked = await pickGamepadColors(context, body, text);
    if (picked != null && mounted) {
      update(size, (p) {
        p.backgroundColor = picked.$1;
        p.textColor = picked.$2;
      });
    }
  }

  Future<void> reset(Size size) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Reset selected controls?'),
        content: const Text(
          'Restore their positions, size, visibility and appearance.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final defaults = defaultLayout(size.width > size.height, draft.style);
    setState(() {
      for (final id in selected) {
        current(size)[id] = defaults[id]!;
        final other = size.width > size.height
            ? draft.portrait
            : draft.landscape;
        other[id]!.scale = defaults[id]!.scale;
        other[id]!.visible = defaults[id]!.visible;
      }
    });
  }

  Widget slider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> changed, {
    int? divisions,
    String? display,
  }) => GamepadSlider(
    label: label,
    value: value,
    min: min,
    max: max,
    divisions: divisions,
    display: display,
    onChanged: saving ? null : changed,
  );

  @override
  Widget build(BuildContext context) => widget.view == null
      ? editor(null)
      : ValueListenableBuilder<CastView?>(
          valueListenable: widget.view!,
          builder: (_, video, _) => editor(video),
        );

  Widget editor(CastView? video) => LayoutBuilder(
    builder: (context, c) {
      final full = c.biggest;
      final size = widget.view == null
              ? full
              : applyBoxFit(
                  BoxFit.contain,
                  Size(video?.aspect ?? 16 / 9, 1),
                  full,
                ).destination,
          layout = current(size),
          primary = Theme.of(context).colorScheme;
      final allowed = modePositions(
        draft.style,
        size.width > size.height,
      ).keys.toSet();
      selected.removeWhere((id) => !allowed.contains(id));
      if (selected.isEmpty) selected.add(allowed.first);
      final p = layout[selected.first]!;
      final cardWidth = math.min(390.0, full.width - 24),
          cardHeight = math.min(340.0, full.height - 70);
      panel = Offset(
        (panel?.dx ?? (full.width - cardWidth) / 2).clamp(
          0,
          full.width - cardWidth,
        ),
        (panel?.dy ?? 48).clamp(0, math.max(0, full.height - cardHeight)),
      );
      final scale =
          selected.map((id) => layout[id]!.scale).reduce((a, b) => a + b) /
          selected.length;
      final opacity =
          selected.map((id) => layout[id]!.opacity).reduce((a, b) => a + b) /
          selected.length;
      bool? groupState(bool Function(ControlPlacement) test) {
        final flags = selected.map((id) => test(layout[id]!)).toList();
        return flags.every((v) => v)
            ? true
            : flags.every((v) => !v)
            ? false
            : null;
      }

      final enabledState = groupState((p) => p.visible),
          toggleState = groupState((p) => p.toggleMode);
      final all = selected.length == allowed.length;
      final stick = selected.length == 1 && selected.first.endsWith('Stick');
      return controllerCanvasSurface(
        PopScope(
          canPop: closing,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) cancel();
          },
          child: Scaffold(
            backgroundColor: videoCanvasColor,
            body: Stack(
              fit: StackFit.expand,
              children: [
                Listener(
                  onPointerDown: (e) => startDrag(e, size, full),
                  onPointerMove: (e) => moveDrag(e, size, full),
                  onPointerUp: endDrag,
                  onPointerCancel: endDrag,
                  child: Center(
                    child: SizedBox.fromSize(
                      size: size,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (video != null) const PreviewSlot(),
                          ControllerCanvas(
                            profile: draft,
                            editing: expanded || widget.view != null,
                            input: localInput,
                            key: ValueKey(expanded),
                            selectedControls: selected,
                            onSelect: choose,
                            onMove: move,
                            onChanged: () => setState(() {}),
                          ),
                          if (widget.view != null)
                            KeyHints(draft, nativePad: widget.nativePad),
                        ],
                      ),
                    ),
                  ),
                ),
                if (zoom && lens != null)
                  Positioned(
                    left: lens!.dx - 56,
                    top: lens!.dy + (lens!.dy > 165 ? -150 : 38),
                    child: IgnorePointer(
                      child: RawMagnifier(
                        size: const Size(112, 112),
                        magnificationScale: 2,
                        focalPointOffset: Offset(0, lens!.dy > 165 ? 94 : -94),
                        decoration: const MagnifierDecoration(
                          shape: CircleBorder(
                            side: BorderSide(color: Colors.white, width: 2),
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  top: 0,
                  right: 8,
                  child: SafeArea(
                    bottom: false,
                    left: false,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.view != null)
                          IconButton(
                            tooltip: 'Precision view',
                            onPressed: () => setState(() => zoom = !zoom),
                            icon: Icon(
                              zoom ? Icons.zoom_in : Icons.zoom_out,
                              color: Colors.white,
                            ),
                          ),
                        if (draft.style == 'Strato' && size.width < size.height)
                          const Text(
                            'Custom portrait layout',
                            style: TextStyle(color: Colors.white),
                          ),
                        IconButton(
                          tooltip: 'Save layout',
                          onPressed: saving ? null : () => save(size),
                          icon: const Icon(Icons.check, color: Colors.white),
                        ),
                        IconButton(
                          tooltip: 'Cancel editing',
                          onPressed: saving ? null : cancel,
                          icon: const Icon(Icons.close, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
                if (!widget.nativePad &&
                    widget.view != null &&
                    !expanded &&
                    !saving &&
                    lens == null)
                  const Positioned(
                    top: 4,
                    left: 10,
                    right: 166,
                    child: IgnorePointer(
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black87,
                            borderRadius: BorderRadius.all(Radius.circular(10)),
                          ),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            child: Text(
                              'Drag to position  ·  Right-drag a button to set a swipe  ·  Right-click to clear',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (!expanded)
                  Positioned(
                    top: 48,
                    right: 12,
                    child: FloatingActionButton.small(
                      tooltip: 'Show editor panel',
                      onPressed: () {
                        localInput.clear();
                        setState(() => expanded = true);
                      },
                      child: const Icon(Icons.tune),
                    ),
                  ),
                if (expanded)
                  Positioned(
                    left: panel!.dx,
                    top: panel!.dy,
                    width: cardWidth,
                    height: cardHeight,
                    child: GamepadEditorPanel(
                      onMove: (delta) => setState(() => panel = panel! + delta),
                      onCollapse: () {
                        localInput.clear();
                        setState(() => expanded = false);
                      },
                      children: [
                        ...gamepadSelection(
                          context,
                          title: all
                              ? 'All'
                              : selected.length > 1
                              ? '${selected.length} controls'
                              : draft.label(selected.first),
                          onAll: () => setState(
                            () => selected
                              ..clear()
                              ..addAll(allowed),
                          ),
                          enabledState: enabledState,
                          onEnabled: (v) => update(size, (p) => p.visible = v),
                        ),
                        if (draft.style == 'Strato' && !stick)
                          ControlCheckbox(
                            contentPadding: EdgeInsets.zero,
                            leading: true,
                            dense: true,
                            visualDensity: const VisualDensity(vertical: -4),
                            title: const Text('Toggle Mode'),
                            tristate: true,
                            value: toggleState,
                            onChanged: (v) => update(
                              size,
                              (p) => p.toggleMode = toggleState == null
                                  ? true
                                  : v ?? false,
                            ),
                          ),

                        ...gamepadSizing(
                          sliders: [
                            if (draft.style == 'Strato')
                              slider(
                                'Scale',
                                ((scale - .5) / 2 * 100),
                                0,
                                100,
                                (v) => update(
                                  size,
                                  (p) => p.scale = .5 + v / 100 * 2,
                                ),
                                divisions: 100,
                                display: '${((scale - .5) / 2 * 100).round()}%',
                              )
                            else if (draft.style == 'Citra')
                              slider(
                                'Scale',
                                draft.overlayScale + 50,
                                50,
                                200,
                                (v) =>
                                    setState(() => draft.overlayScale = v - 50),
                                divisions: 150,
                                display:
                                    '${(draft.overlayScale + 50).round()}%',
                              )
                            else
                              slider(
                                'Scale',
                                p.scale,
                                .5,
                                4,
                                (v) => update(size, (p) => p.scale = v),
                                divisions: 35,
                                display: '${p.scale.toStringAsFixed(1)}×',
                              ),
                            if (draft.style == 'Strato')
                              slider(
                                'Opacity',
                                opacity * 100,
                                0,
                                100,
                                (v) => update(
                                  size,
                                  (p) =>
                                      p.opacity = (v / 100 * 255).floor() / 255,
                                ),
                                divisions: 100,
                                display: '${(opacity * 100).round()}%',
                              )
                            else if (draft.style == 'Eden')
                              slider(
                                'Opacity',
                                draft.overlayOpacity * 100,
                                0,
                                100,
                                (v) => setState(
                                  () => draft.overlayOpacity = v / 100,
                                ),
                                divisions: 100,
                                display:
                                    '${(draft.overlayOpacity * 100).round()}%',
                              ),
                          ],
                          onMove: (delta) => move(selected.first, delta, size),
                          onColors: draft.style == 'Strato'
                              ? () => colors(size)
                              : null,
                          snap: draft.snapToGrid,
                          onSnap: () => setState(
                            () => draft.snapToGrid = !draft.snapToGrid,
                          ),
                          onReset: () => reset(size),
                        ),
                        if (error.isNotEmpty)
                          Text(error, style: TextStyle(color: primary.error)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
