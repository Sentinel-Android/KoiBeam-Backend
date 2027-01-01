// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:flutter/widgets.dart';

import 'controller_model.dart';
import 'pad_platform.dart';

enum PadStatus { waiting, centre, ready }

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
  final ValueChanged<PadStatus>? onStatus;
  PadStatus _status = PadStatus.waiting;
  void _setStatus(PadStatus next) {
    if (_status == next || _closed) return;
    _status = next;
    onStatus?.call(next);
  }

  PadBinding(this.key, this.input, this.enabled, {this.onStatus}) {
    if (key.isNotEmpty) {
      _timer = Timer.periodic(const Duration(milliseconds: 12), (_) => _poll());
    }
  }

  void suspend() {
    _generation++;
    _setStatus(PadStatus.waiting);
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
      data = await readPad(key, owner, armed: _armed);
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
    if (data == null ||
        (data.length != 21 && data.length != 22) ||
        data.any((v) => !v.isFinite)) {
      _armed = false;
      _setStatus(PadStatus.waiting);
      input.physicalSample(null);
      return;
    }
    if (!_armed) {
      _armed =
          data.take(17).every((v) => v.abs() < .1) &&
          data.skip(17).take(4).every((v) => v.abs() < .18) &&
          (data.length == 21 || data[21].abs() < .1);
      _setStatus(_armed ? PadStatus.ready : PadStatus.centre);
      return;
    }
    input.physicalSample([
      for (var i = 0; i < data.length; i++)
        data[i].clamp(i >= 17 && i < 21 ? -1 : 0, 1).toDouble(),
    ]);
  }

  void dispose() {
    _closed = true;
    _timer?.cancel();
    suspend();
  }
}
