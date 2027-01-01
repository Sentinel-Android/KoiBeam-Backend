import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

Widget controllerCanvasSurface(Widget child) {
  if (defaultTargetPlatform != TargetPlatform.android) return child;
  return AnnotatedRegion<SystemUiOverlayStyle>(
    key: const ValueKey('controller-canvas-system-bars'),
    value: const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.black,
      systemNavigationBarDividerColor: Colors.black,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarContrastEnforced: false,
    ),
    child: child,
  );
}
