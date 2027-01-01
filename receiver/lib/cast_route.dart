import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Live Windows textures must not be snapshotted during a page transition.
PageRoute<T> castRoute<T>({required WidgetBuilder builder}) =>
    defaultTargetPlatform == TargetPlatform.windows
    ? PageRouteBuilder<T>(
        allowSnapshotting: false,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (context, _, _) => builder(context),
      )
    : MaterialPageRoute<T>(builder: builder);
