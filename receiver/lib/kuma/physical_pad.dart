// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:flutter/widgets.dart';

import 'controller_model.dart';
import 'pad_platform.dart';

// A single owner receives samples. Start/reconnect with a neutral controller
// so a held button from a menu, another session or a pause cannot fire.
class PadBinding {
  static int _serial = 0;
  final int owner = ++_serial;
  final ControllerInput input;
  final bool Function() enabled;
  final String key;
  Timer? _timer;
  bool _busy = false, _armed = false, _reading = false, _closed = false;
  int _generation = 0;
  PadBinding(this.key, this.input, this.enabled) {
    if (key.isNotEmpty) {
      _timer = Timer.periodic(const Duration(milliseconds: 12), (_) => _poll());
    }
  }

  void suspend() {
    _generation++;
    _armed = false;
    if (_reading) {
      _reading = false;
      unawaited(stopPad(owner).catchError((_) {}));
      if (!_closed) input.physicalSample(null);
    }
  }

  Future<void> _poll() async {
    if (_closed || _busy) return;
    if (!enabled() ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      suspend();
      return;
    }
    final generation = _generation;
    _reading = _busy = true;
    List<num>? data;
    try {
      data = await readPad(key, owner);
    } catch (_) {
      data = null;
    } finally {
      _busy = false;
    }
    if (_closed || generation != _generation) return;
    if (!enabled()) {
      suspend();
      return;
    }
    if (data == null || data.length != 21 || data.any((v) => !v.isFinite)) {
      _armed = false;
      input.physicalSample(null);
      return;
    }
    if (!_armed) {
      _armed =
          data.take(17).every((v) => v.abs() < .1) &&
          data.skip(17).every((v) => v.abs() < .18);
      return;
    }
    input.physicalSample([
      for (var i = 0; i < 21; i++) data[i].clamp(i < 17 ? 0 : -1, 1).toDouble(),
    ]);
  }

  void dispose() {
    _closed = true;
    _timer?.cancel();
    suspend();
  }
}
