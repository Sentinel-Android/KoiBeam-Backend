# KoiBeam third-party notices

KoiBeam 0.3.2 is distributed under GPL-3.0-or-later. See LICENSE and the corresponding source ZIP supplied with each build. Preserve copyright and license notices in modified copies.

The controller directly reuses Eden's original vector artwork, stock portrait/landscape coordinates, aspect ratios, visibility and control scales. The Original (un-tinted) Eden palette is used. Android XML drawables are rendered to transparent PNGs for Flutter by tools/import_eden_overlay.py, preserving paths, gradients and alpha. These are original Eden artwork, not recreated Material buttons. Original reference files are retained in third_party/eden with their original headers:

- InputOverlayDrawableJoystick.kt — Copyright 2025 Eden Emulator Project; GPL-3.0-or-later.
- InputOverlay.kt — Copyright 2026 Eden Emulator Project and the additional contributors identified in that file; GPL-3.0-or-later.
- InputOverlayDrawableButton.kt, InputOverlayDrawableDpad.kt, OverlayArtwork.kt, OverlayColors.kt, OverlayBitmapTint.kt and model/OverlayControl.kt — Eden Emulator Project and contributors; GPL-3.0-or-later, per their headers.
- model/OverlayLayout.kt — Copyright 2023 yuzu Emulator Project; GPL-2.0-or-later, used under GPL-3.0-or-later.
- res/drawable/*.xml, res/values/integers.xml and android_settings.h — copied unchanged from the same pinned repository under its GPL terms. SHA-256 provenance is recorded in third_party/eden/PROVENANCE.json.

Pinned Eden source: https://git.eden-emu.dev/eden-emu/eden at 8caacfe80d70fb09f155f8d547b421666f564520. Upstream paths: src/android/app/src/main/java/org/yuzu/yuzu_emu/overlay/.

The Flutter port replaces Android BitmapDrawable/Canvas drawing and emulator JNI calls with the copied artwork, independent touch pointers, relative-centre sticks, circular clamping, sliding D-pad and controller reports. KoiBeam sends reports through its active casting session. No Eden emulator core is included or executed.

Keyboard mapping presets were transcribed from pinned Eden/Yuzu Qt and Citra/Azahar Qt mappings. They are starting points; configure corresponding bindings in the receiver. Stored mapping profiles keep their names and assignments when upgraded, while the controller artwork and layout switch to Eden.

Flutter and dependencies retain their bundled licenses, available from About → View licenses. Windows preview engine notices are supplied in the installer bundle's licenses folder. Third-party names remain the property of their respective owners.


## Strato / Skyline overlay

The Strato layout and geometry are ported from strato-emu/strato commit ae1566a48285816a87e81d4aeb40bd2f4e56e60b. Original onscreen Kotlin files retain their MPL-2.0 headers and Skyline Team and Contributors copyright. lib/kuma/strato_art.dart is an MPL-2.0 Flutter port of those drawing resources. The root Strato repository license is GPL-3.0; file-level MPL notices are retained. See MPL-2.0.txt and third_party/strato/PROVENANCE.json. Modified source and originals are supplied with every build.

## Final original Citra overlay

The Citra layout uses original PNGs and vector artwork from nightly-2104, commit 0ff3440, source archive citra-unified-source-20240303-0ff3440.tar.xz, independently hash-verified in the source review. Original Citra overlay sources, resource coordinates and GPL license are retained in third_party/citra. This is the original final-release layout, not an Azahar replacement. No emulator core is built or executed.

DejaVu Sans is bundled only as a cross-platform fallback for Strato control symbols. Font notices and redistribution terms are in DEJAVU-LICENSE.txt and About → View licenses.

The fullscreen editor follows the Skyline/Strato draggable panel workflow, including selection groups, enable/toggle, scale/opacity, nudge, source colors, grid and reset. Native reference files and MPL notices are retained. Portrait layouts for Strato are explicitly user-created; Skyline does not supply a portrait default.

## Eden desktop input configuration (0.2.23)

The PC keyboard-to-gamepad profile editor adapts Eden's desktop ConfigureInputPlayer, QtConfig and input profile workflow at commit bdfc5a1207d8a3e3fcb4eb18c0b79e85a52ea6c6. Copyright 2026 Eden Emulator Project, with earlier Citra/yuzu GPL-2.0-or-later notices retained in the upstream files. This port is distributed under GPL-3.0-or-later. Original sources, license and provenance are in third_party/eden_desktop. Corresponding source accompanies this installer; no emulator core is included.

## KoiBeam 0.3.2

This build adapts the controller overlay, artwork, layout and mapping editor, and keyboard from KumaKeys 0.2.47. The USB keyboard and consumer report descriptors come from KumaKeys windows/runner/BluetoothKeyboard.cs. KoiBeam transports reports through the user's approved casting session. The corresponding modified source is included in this distribution.

Windows gamepad support uses ViGEmClient v1.16.18.0 (MIT). Its source and licensing information are in windows/vigem. KoiBeam does not install drivers. Windows USB forwarding includes the Android platform tools and accompanying NOTICE.txt from the TakaCam test bundle.

## ZXing Core 3.5.3 (Android QR scanning)

Copyright ZXing authors. Apache License 2.0. Source https://github.com/zxing/zxing/tree/zxing-3.5.3/core and licence https://www.apache.org/licenses/LICENSE-2.0. A copy is included in android/app/libs/LICENSE-ZXing.txt.

## Windows encoder headers

KoiBeam dynamically opens the encoding runtime installed with the selected GPU driver. No NVIDIA or Intel runtime binaries are redistributed.

The NVIDIA NVENC API header comes from https://github.com/FFmpeg/nv-codec-headers/tree/n12.1.14.0/include/ffnvcodec.


 This copyright notice applies to this header file only:

 Copyright (c) 2010-2023 NVIDIA Corporation

 Permission is hereby granted, free of charge, to any person
 obtaining a copy of this software and associated documentation
 files (the "Software"), to deal in the Software without
 restriction, including without limitation the rights to use,
 copy, modify, merge, publish, distribute, sublicense, and/or sell
 copies of the software, and to permit persons to whom the
 software is furnished to do so, subject to the following
 conditions:

 The above copyright notice and this permission notice shall be
 included in all copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
 EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
 OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
 NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
 HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
 WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
 FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
 OTHER DEALINGS IN THE SOFTWARE.
 

The Intel VPL API headers come from https://github.com/intel/libvpl/tree/v2.13.0/api/vpl.

MIT License

Copyright (c) 2020 Intel Corporation

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.


## WebRTC

The transport uses Pion WebRTC and its Go dependencies, Gorilla WebSocket and libopus 1.5.2. See RTC-LICENSES.txt for notices and licenses. Source versions and checksums are in rtc/go.mod, rtc/go.sum and rtc/build.sh. The server and browser receiver are distributed separately.
