import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'kuma/controller_model.dart';

bool webTouch = false;
@JS('kbUI.transformVideo')
external void transformVideo(double scale, double x, double y);
ControllerInput? externalController;
const videoCanvasColor = Colors.transparent;
Uint8List neutralPad() => Uint8List(13)..[2] = 8;

// Measure the same rectangle that wraps the native Texture. The shell puts
// its existing video there, without creating a second stream or decoder.
@JS('kbUI.preview')
external void _preview(double x, double y, double width, double height);

class PreviewSlot extends StatelessWidget {
  const PreviewSlot({super.key});
  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      final origin = box.localToGlobal(Offset.zero);
      _preview(origin.dx, origin.dy, box.size.width, box.size.height);
    });
    return const SizedBox.expand();
  }
}
