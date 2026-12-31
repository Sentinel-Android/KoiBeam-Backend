'use strict';
// All browser input is opt-in, scoped to this cast, and gated by sender grants.
// Capture listeners belong to the video surface. The toolbar is its sibling.
const controls = (() => {
  const stage = $('stage'),
    surface = $('screen'),
    pad = $('pad'),
    tools = $('tools');
  const held = new Set(),
    contacts = new Map(),
    actions = new Map(),
    virtual = new Set();
  let s = null,
    mode = 'Off',
    keys = false,
    game = false,
    immersive = false,
    drag = null,
    repeat,
    frame,
    zoom = 1,
    pan = [0, 0],
    buttons = 0,
    previousPad = '',
    lastPad = 0;
  let layout = null,
    editing = false,
    hide = false,
    pinch = null,
    wake = null,
    forcedMobile = null;
  const touchUI = () => forcedMobile ?? mobile();
  const unobstructed = () => $('drawer').hidden && (!immersive || $('toolbar').hidden);
  const clearSticks = [];
  const down = () =>
    !!(s?.live && s.allow && !s.paused && !s.lost && !editing && document.visibilityState !== 'hidden');
  const point = () => down() && !!(s.mask & 1);
  const keyboard = () => down() && !!(s.mask & (s.phone ? 1 : 2));
  const okInput = () => point() || keyboard();
  const clamp = (x, min, max) => Math.max(min, Math.min(max, x));
  const pressed = (id, value) => $(id).setAttribute('aria-pressed', String(value));
  const text = (id, t) => ($(id).querySelector('span').textContent = t);
  const button = (label, fn) => {
    const b = document.createElement('button');
    b.type = 'button';
    b.textContent = label;
    b.onclick = fn;
    tools.append(b);
    return b;
  };
  const line = (value) => {
    const p = document.createElement('p');
    p.textContent = value;
    tools.append(p);
  };
  const u8 = (...x) => new Uint8Array(x);
  function release() {
    if (s?.live && s.allow) wire(s.phone ? 68 : 67, u8(), true);
    held.clear();
    contacts.clear();
    actions.clear();
    virtual.clear();
    drag = pinch = null;
    buttons = 0;
    lastPad = 0;
    previousPad = '';
    for (const e of document.querySelectorAll('.pressed')) e.classList.remove('pressed');
    for (const e of pad.querySelectorAll('.stick span')) e.style.transform = '';
    for (const a of sticks) a.fill(0);
    for (const reset of clearSticks) reset();
    if (document.pointerLockElement === surface) document.exitPointerLock?.();
  }
  function update() {
    if (!s) return;
    const allow = s.allow;
    if (!keyboard()) {
      keys = false;
      game = false;
    }
    if (!point()) mode = 'Off';
    if (!allow || s.paused || !s.mask) {
      closePanel();
      release();
    }
    $('access').textContent = !allow
      ? 'View only'
      : !s.mask
        ? 'Controls paused by sender'
        : s.paused
          ? 'Casting paused'
          : editing
            ? 'Editing on phone'
            : keys || game || mode !== 'Off'
              ? 'Controls active'
              : 'Controls available';
    $('help').textContent =
      (touchUI() ? 'Touch browser' : 'Desktop browser') +
      ' · ' +
      (s.phone ? 'Android host' : 'Windows host');
    for (const id of ['touch', 'keys', 'game', 'device', 'lock']) $(id).hidden = !allow;
    $('touch').disabled = !point();
    $('device').disabled = !point();
    $('keys').disabled = !keyboard();
    $('game').disabled = !keyboard() || (s.phone && !hasOverlay());
    $('device').hidden = !allow || !s.phone;
    $('lock').hidden = !allow || s.phone || touchUI() || !surface.requestPointerLock;
    $('lock').disabled = !point();
    $('game').hidden = !allow || (s.phone && !s.overlays);
    text('game', s.phone ? 'Overlays' : 'Gamepad');
    text('keys', keys ? 'Pause keyboard' : 'Keyboard');
    text('touch', mode === 'Off' ? (touchUI() ? 'Touch' : 'Mouse & touch') : mode);
    pressed('touch', mode !== 'Off');
    pressed('keys', keys);
    pressed('game', game);
    pad.hidden = !game || s.phone || !touchUI();
    if (game && !touchUI() && !s.phone)
      $('help').textContent = 'WASD / IJKL · Sticks   ·   X C Z V · A B X Y   ·   Arrows · D-pad';
    if (game && s.phone)
      $('help').textContent = 'Phone overlays · ' + (layout?.layoutName || 'Selected layout');
    renderTargets();
    resize();
    sound();
  }
  function sound() {
    if (!s) return;
    $('sound').hidden = !s.audio;
    $('sound').disabled = !!s.paused;
    text('sound', movie.muted ? 'Enable audio' : 'Audio on');
    pressed('sound', !movie.muted);
  }
  $('sound').onclick = async () => {
    if (!s?.audio || s.paused) return;
    movie.muted = !movie.muted;
    s.listen = !movie.muted;
    try {
      await movie.play();
    } catch {
      movie.muted = true;
    }
    sound();
  };
  function closePanel() {
    $('drawer').hidden = true;
    tools.replaceChildren();
    if (immersive) $('toolbar').hidden = true;
  }
  function panel(title) {
    release();
    $('panelTitle').textContent = title;
    $('drawer').hidden = false;
    tools.replaceChildren();
    if (immersive) $('toolbar').hidden = true;
  }
  $('closePanel').onclick = closePanel;
  $('stats').onclick = () => {
    panel('Session details');
    line($('source').textContent + ' · ' + $('route').textContent);
    line($('metrics').textContent);
    if (s.detail) line(s.detail);
    line((s.audio ? 'System audio · Opus' : 'Video only') + ' · H.264');
    line('Resolution, FPS and access are set on the sending device.');
    button(touchUI() ? 'Use desktop controls' : 'Use touch controls', () => {
      forcedMobile = !touchUI();
      keys = game = false;
      mode = 'Off';
      resetZoom();
      closePanel();
      update();
    });
  };
  function videoRect() {
    const box = surface.getBoundingClientRect();
    const scale = Math.min(box.width / (movie.videoWidth || 16), box.height / (movie.videoHeight || 9));
    const w = (movie.videoWidth || 16) * scale,
      h = (movie.videoHeight || 9) * scale;
    return { x: box.left + (box.width - w) / 2, y: box.top + (box.height - h) / 2, w, h, box };
  }
  function resize() {
    if (!s) return;
    if (s.phone && s.overlays) $('game').disabled = !keyboard() || !hasOverlay();
    const r = videoRect();
    Object.assign($('mapped').style, {
      width: r.w + 'px',
      height: r.h + 'px',
      left: r.x - r.box.left + 'px',
      top: r.y - r.box.top + 'px',
    });
    pad.style.height = r.box.height + 'px';
    pad.style.bottom = 'auto';
    renderTargets();
  }
  function resetZoom() {
    zoom = 1;
    pan = [0, 0];
    movie.style.transform = '';
  }
  function chooseTouch(next) {
    release();
    game = false;
    mode = next;
    resetZoom();
    closePanel();
    update();
  }
  $('touch').onclick = () => {
    panel(touchUI() ? 'Touch mode' : 'Mouse & touch');
    for (const m of s.phone ? ['Direct', 'Zoom', 'Off'] : ['Direct', 'Trackpad', 'Zoom', 'Off']) {
      button(m, () => chooseTouch(m)).setAttribute('aria-pressed', String(mode === m));
    }
    line('Direct sends taps and drags. Zoom changes only this view.');
    if (!s.phone) line('Trackpad moves the PC pointer. Tap to click or use the scroll wheel.');
  };
  function pos(e, bound = false) {
    const r = videoRect(),
      x = (e.clientX - r.x) / r.w,
      y = (e.clientY - r.y) / r.h;
    if (!bound && (x < 0 || y < 0 || x > 1 || y > 1)) return null;
    return [clamp(x, 0, 1), clamp(y, 0, 1)];
  }
  function direct() {
    if (!point()) return;
    const pts = [...contacts.values()].filter((v) => v.p).map((v) => [v.id, ...v.p]);
    // The Android app reserves contact IDs 0–9 for Touch (including custom
    // overlays) and 10+ for the independent KumaKeys controller.
    if (s.phone && game) {
      for (const v of actions.values()) {
        if (pts.length >= 10) break;
        pts.push([v.contact, ...v.p]);
      }
    }
    const data = new DataView(new ArrayBuffer(pts.length * 5));
    pts.forEach(([id, x, y], i) => {
      data.setUint8(i * 5, id);
      data.setUint16(i * 5 + 1, Math.round(65535 * clamp(x, 0, 1)));
      data.setUint16(i * 5 + 3, Math.round(65535 * clamp(y, 0, 1)));
    });
    wire(s.phone ? 68 : 69, new Uint8Array(data.buffer));
  }
  function mouse(dx = 0, dy = 0, wheel = 0) {
    if (!point() || s.phone) return;
    const m = new DataView(new ArrayBuffer(7));
    [dx, dy, wheel].forEach((n, i) => m.setInt16(i * 2, clamp(Math.round(n), -32767, 32767)));
    m.setUint8(6, buttons & 7);
    wire(70, new Uint8Array(m.buffer));
  }
  function surfaceReady() {
    return point() && $('drawer').hidden && (!immersive || $('toolbar').hidden);
  }
  surface.oncontextmenu = (e) => e.preventDefault();
  surface.onpointerdown = (e) => {
    e.preventDefault();
    if (!$('drawer').hidden || (immersive && !$('toolbar').hidden)) {
      closePanel();
      return;
    }
    if (!surfaceReady()) return;
    if (document.pointerLockElement === surface) {
      buttons = e.buttons;
      mouse();
      return;
    }
    if (mode === 'Off' || contacts.size >= 10) return;
    const p = pos(e);
    if (!p) return;
    surface.setPointerCapture(e.pointerId);
    const ids = new Set([...contacts.values()].map((c) => c.id));
    let id = 0;
    while (ids.has(id)) id++;
    const item = {
      id,
      x: e.clientX,
      y: e.clientY,
      start: performance.now(),
      p: mode === 'Direct' ? p : null,
      moved: false,
    };
    contacts.set(e.pointerId, item);
    if (mode === 'Direct') direct();
    if (mode === 'Trackpad' && e.pointerType === 'mouse') {
      buttons = e.buttons;
      mouse();
    }
    if (mode === 'Zoom' && contacts.size === 2) pinch = { d: distance(), z: zoom };
  };
  const distance = () => {
    const [a, b] = contacts.values();
    return Math.max(1, Math.hypot(a.x - b.x, a.y - b.y));
  };
  surface.onpointermove = (e) => {
    if (!surfaceReady()) return;
    if (document.pointerLockElement === surface) {
      mouse(e.movementX, e.movementY);
      return;
    }
    const c = contacts.get(e.pointerId);
    if (!c) {
      if (mode === 'Trackpad' && e.pointerType === 'mouse') mouse(e.movementX, e.movementY);
      return;
    }
    const dx = e.clientX - c.x,
      dy = e.clientY - c.y;
    c.x = e.clientX;
    c.y = e.clientY;
    c.travel = (c.travel || 0) + Math.abs(dx) + Math.abs(dy);
    c.moved = c.travel > 8;
    if (mode === 'Direct') {
      c.p = pos(e, true);
      direct();
    }
    if (mode === 'Trackpad') {
      if (contacts.size > 1) {
        for (const v of contacts.values()) v.moved = true;
        mouse(0, 0, -dy * 4);
      } else mouse(dx * 1.45, dy * 1.45);
    }
    if (mode === 'Zoom') {
      if (pinch && contacts.size === 2) zoom = clamp((pinch.z * distance()) / pinch.d, 1, 4);
      else {
        pan[0] += dx;
        pan[1] += dy;
      }
      if (zoom === 1) pan = [0, 0];
      movie.style.transform = 'translate(' + pan[0] + 'px,' + pan[1] + 'px) scale(' + zoom + ')';
    }
  };
  function up(e) {
    if (document.pointerLockElement === surface) {
      buttons = e.buttons;
      mouse();
      return;
    }
    const c = contacts.get(e.pointerId);
    if (!c) return;
    contacts.delete(e.pointerId);
    pinch = null;
    if (mode === 'Direct') direct();
    if (mode === 'Trackpad') {
      if (e.pointerType !== 'mouse' && !c.moved && e.type === 'pointerup' && !contacts.size) {
        buttons = performance.now() - c.start > 500 ? 2 : 1;
        mouse();
      }
      buttons = 0;
      mouse();
    }
  }
  surface.onpointerup = surface.onpointercancel = surface.onlostpointercapture = up;
  surface.onwheel = (e) => {
    if (surfaceReady() && (mode === 'Trackpad' || document.pointerLockElement === surface)) {
      e.preventDefault();
      mouse(0, 0, -e.deltaY);
    }
  };
  $('lock').onclick = async () => {
    if (!point()) return;
    release();
    resetZoom();
    mode = 'Trackpad';
    game = false;
    closePanel();
    update();
    try {
      await surface.requestPointerLock();
    } catch {
      $('help').textContent = 'Pointer lock is unavailable in this browser.';
    }
  };
  document.addEventListener('pointerlockchange', () => {
    buttons = 0;
    mouse();
    pressed('lock', document.pointerLockElement === surface);
  });
  const hid = {
    Enter: 40,
    Escape: 41,
    Backspace: 42,
    Tab: 43,
    Space: 44,
    Minus: 45,
    Equal: 46,
    BracketLeft: 47,
    BracketRight: 48,
    Backslash: 49,
    Semicolon: 51,
    Quote: 52,
    Backquote: 53,
    Comma: 54,
    Period: 55,
    Slash: 56,
    CapsLock: 57,
    PrintScreen: 70,
    Insert: 73,
    Home: 74,
    PageUp: 75,
    Delete: 76,
    End: 77,
    PageDown: 78,
    ArrowRight: 79,
    ArrowLeft: 80,
    ArrowDown: 81,
    ArrowUp: 82,
    ControlLeft: 224,
    ShiftLeft: 225,
    AltLeft: 226,
    MetaLeft: 227,
    ControlRight: 228,
    ShiftRight: 229,
    AltRight: 230,
    MetaRight: 231,
  };
  for (let i = 0; i < 26; i++) hid['Key' + String.fromCharCode(65 + i)] = 4 + i;
  for (let i = 0; i < 10; i++) hid['Digit' + ((i + 1) % 10)] = 30 + i;
  for (let i = 1; i <= 12; i++) hid['F' + i] = 57 + i;
  const label = (id) =>
    Object.keys(hid)
      .find((k) => hid[k] === id)
      ?.replace(/^(Key|Digit|Arrow)/, '') || '';
  function keyboardReport(set = held) {
    const m = new Uint8Array(8);
    let i = 2;
    for (const id of set) {
      if (id >= 224) m[0] |= 1 << (id - 224);
      else if (i < 8) m[i++] = id;
    }
    return m;
  }
  function stroke(id, mod = 0) {
    if (!keyboard()) return;
    if (s.phone) wire(73, u8(2, id, mod));
    else {
      wire(64, u8(mod, 0, id, 0, 0, 0, 0, 0));
      wire(64, new Uint8Array(8));
    }
  }
  function onKey(e) {
    if (!s?.live || e.target.matches?.('input,textarea,select') || !keyboard() || !unobstructed())
      return;
    if (e.code === 'Escape' && immersive) {
      if (e.type === 'keydown') leaveFull();
      return;
    }
    const id = hid[e.code];
    if (!id || (!keys && !game)) return;
    if (
      e.type === 'keydown' &&
      (e.metaKey || (e.ctrlKey && ['KeyW', 'KeyT', 'KeyN', 'KeyR', 'KeyL'].includes(e.code)))
    ) {
      release();
      return;
    }
    e.preventDefault();
    const pressed = e.type === 'keydown';
    if (pressed) held.add(id);
    else held.delete(id);
    if (game) {
      if (s.phone && !e.repeat) mapKeys(id, pressed);
      return;
    }
    if (s.phone) {
      if (pressed && id < 224)
        stroke(id, (e.ctrlKey ? 1 : 0) | (e.shiftKey ? 2 : 0) | (e.altKey ? 4 : 0));
    } else wire(64, keyboardReport());
  }
  addEventListener('keydown', onKey);
  addEventListener('keyup', onKey);
  $('keys').onclick = () => {
    release();
    game = false;
    if (!touchUI()) {
      keys = !keys;
      closePanel();
      update();
      surface.focus({ preventScroll: true });
      return;
    }
    panel('Keyboard');
    keys = false;
    update();
    const field = document.createElement('input');
    field.placeholder = 'Type text';
    field.autocomplete = 'off';
    field.maxLength = 240;
    tools.append(field);
    const send = () => {
      if (!keyboard() || !field.value) return;
      if (!s.phone && /[^\x20-\x7e]/.test(field.value)) {
        line('Use US keyboard characters for Windows.');
        return;
      }
      const data = enc.encode(field.value);
      if (data.length > 1024) return;
      wire(s.phone ? 73 : 66, s.phone ? u8(3, ...data) : u8(0, 0, ...data));
      field.value = '';
    };
    field.onkeydown = (e) => {
      if (e.key === 'Enter') send();
    };
    button('Send', send);
    for (const [k, n] of Object.entries({
      Enter: 40,
      Backspace: 42,
      Tab: 43,
      Esc: 41,
      '←': 80,
      '↑': 82,
      '↓': 81,
      '→': 79,
    }))
      button(k, () => stroke(n));
    field.focus();
  };
  $('device').onclick = () => {
    panel('Device controls');
    for (const [label, id] of [
      ['Back', 7],
      ['Home', 3],
      ['Recents', 9],
      ['Volume −', 1],
      ['Volume +', 2],
      ['Previous', 4],
      ['Play / pause', 5],
      ['Next', 6],
      ['Brightness −', 14],
      ['Brightness +', 15],
      ['Screenshot', 12],
      ['Search', 11],
      ['Calculator', 13],
      ['Lock', 8],
    ]) {
      button(label, () => {
        if (point() && (id !== 8 || confirm('Lock the Android phone?'))) wire(73, u8(1, id));
      });
    }
  };
  const sticks = [
    [0, 0],
    [0, 0],
  ];
  function padUI() {
    const add = (el, x, y) => {
      el.style.left = x + '%';
      el.style.top = y + '%';
      pad.append(el);
    };
    for (const [index, x, y] of [
      [0, 16, 66],
      [1, 67, 79],
    ]) {
      const el = document.createElement('div'),
        knob = document.createElement('span');
      el.className = 'stick';
      el.append(knob);
      add(el, x, y);
      let active = null;
      clearSticks.push(() => {
        active = null;
      });
      const move = (e) => {
        if (active !== e.pointerId) return;
        const r = el.getBoundingClientRect(),
          dx = (e.clientX - r.left - r.width / 2) / (r.width / 2),
          dy = (e.clientY - r.top - r.height / 2) / (r.height / 2);
        const d = Math.max(1, Math.hypot(dx, dy));
        sticks[index] = [dx / d, dy / d];
        knob.style.transform = 'translate(' + (50 * dx) / d + '%,' + (50 * dy) / d + '%)';
      };
      el.onpointerdown = (e) => {
        if (!keyboard() || !game || !unobstructed() || active !== null) return;
        e.preventDefault();
        el.setPointerCapture(e.pointerId);
        active = e.pointerId;
        move(e);
      };
      el.onpointermove = move;
      el.onlostpointercapture =
        el.onpointercancel =
        el.onpointerup =
          (e) => {
            if (e.pointerId === active) {
              active = null;
              sticks[index] = [0, 0];
              knob.style.transform = '';
            }
          };
    }
    for (const [name, id, x, y] of [
      ['A', 0, 85, 75],
      ['B', 1, 93, 59],
      ['X', 2, 77, 59],
      ['Y', 3, 85, 43],
      ['L', 4, 12, 16],
      ['R', 5, 88, 16],
      ['ZL', 6, 23, 16],
      ['ZR', 7, 77, 16],
      ['−', 8, 43, 88],
      ['+', 9, 55, 88],
      ['↑', 12, 33, 52],
      ['↓', 13, 33, 83],
      ['←', 14, 26, 67],
      ['→', 15, 40, 67],
    ]) {
      const el = document.createElement('div');
      el.className = 'padkey';
      el.textContent = name;
      add(el, x, y);
      el.onpointerdown = (e) => {
        e.preventDefault();
        if (!keyboard() || !game || !unobstructed()) return;
        el.setPointerCapture(e.pointerId);
        virtual.add(id);
        el.classList.add('pressed');
      };
      el.onlostpointercapture =
        el.onpointercancel =
        el.onpointerup =
          () => {
            virtual.delete(id);
            el.classList.remove('pressed');
          };
    }
  }
  padUI();
  function sendGamepad(now) {
    let device;
    try {
      device = Array.from(navigator.getGamepads?.() || []).find(
        (p) => p?.connected && p.mapping === 'standard',
      );
    } catch {}
    const shortcuts = [27, 6, 29, 25, 20, 8, 21, 23, 17, 16, 9, 10, 82, 81, 80, 79];
    const buttonAt = (i) => virtual.has(i) || held.has(shortcuts[i]) || device?.buttons[i]?.pressed;
    const report = new Uint8Array(21),
      v = new DataView(report.buffer),
      backup = new Set();
    let bits = 0;
    [0, 1, 3, 4, 6, 7, 8, 9, 10, 11, 13, 14].forEach((bit, i) => {
      if (buttonAt(i)) {
        bits |= 1 << bit;
        backup.add(shortcuts[i]);
      }
    });
    v.setUint16(0, bits, true);
    const x = Number(!!buttonAt(15)) - Number(!!buttonAt(14)),
      y = Number(!!buttonAt(13)) - Number(!!buttonAt(12));
    report[2] = [7, 0, 1, 6, 8, 2, 5, 4, 3][(y + 1) * 3 + x + 1];
    for (let i = 12; i < 16; i++) if (buttonAt(i)) backup.add(shortcuts[i]);
    for (const [i, neg, pos] of [
      [0, 4, 7],
      [1, 26, 22],
      [2, 13, 15],
      [3, 12, 14],
    ]) {
      const axis = device?.axes[i] || 0;
      const n = clamp(
        sticks[i >> 1][i % 2] +
          (Math.abs(axis) > 0.12 ? axis : 0) +
          Number(held.has(pos)) -
          Number(held.has(neg)),
        -1,
        1,
      );
      v.setInt16(3 + i * 2, Math.round(n * 32767), true);
      if (Math.abs(n) > 0.38) backup.add(n > 0 ? pos : neg);
    }
    for (let i = 6; i <= 7; i++)
      report[5 + i] = buttonAt(i) ? 255 : Math.round((device?.buttons[i]?.value || 0) * 255);
    report.set(keyboardReport(backup), 13);
    const state = report.join(',');
    if (state !== previousPad || now - lastPad > 180) {
      wire(65, report);
      previousPad = state;
      lastPad = now;
    }
  }
  function activeLayout() {
    if (!layout) return [];
    const wide = movie.videoWidth > movie.videoHeight;
    const items = (wide === !!layout.wide ? layout : layout.other)?.layout?.items;
    return Array.isArray(items)
      ? items.filter((t) => t && t.enabled !== false && Array.isArray(t.keys)).slice(0, 32)
      : [];
  }
  function hasOverlay() {
    return activeLayout().some((t) => t.keys.some(Boolean));
  }
  function renderTargets() {
    const map = $('mapped');
    map.replaceChildren();
    if (!s?.phone || !game || hide) return;
    activeLayout().forEach((t, i) => {
      const el = document.createElement('span');
      el.className = 'target';
      el.id = 'target' + i;
      el.style.left = clamp(+t.x * 100, 0, 100) + '%';
      el.style.top = clamp(+t.y * 100, 0, 100) + '%';
      el.textContent = t.keys.map(label).join(' ');
      el.classList.toggle('pressed', actions.has(10 + i));
      if (el.textContent) map.append(el);
    });
  }
  function mapKeys(key, on) {
    if (!point() || !unobstructed()) return;
    activeLayout().forEach((t, i) => {
      if (!t.keys.includes(key)) return;
      const id = 10 + i;
      if (t.kind === 'swipe' && !on) return;
      if (t.toggle && !on) return;
      let x = +t.x,
        y = +t.y,
        pressed = t.toggle ? !actions.has(id) : on;
      if (t.keys.length === 4) {
        const [u, d, l, r] = t.keys.map((k) => Number(held.has(k)));
        const len = Math.hypot(r - l, d - u),
          size = Math.min(movie.videoHeight, movie.videoWidth) * clamp(+t.r || 0.1, 0.01, 0.45);
        pressed = len > 0;
        if (pressed) {
          x += (size * (r - l)) / len / movie.videoWidth;
          y += (size * (d - u)) / len / movie.videoHeight;
        }
      }
      if (pressed && Number.isFinite(x + y)) {
        let contact = actions.get(id)?.contact;
        if (contact === undefined) {
          const used = new Set([...actions.values()].map((a) => a.contact));
          contact = 0;
          while (used.has(contact)) contact++;
          if (contact >= 10) return;
        }
        actions.set(id, { p: [x, y], contact, t, start: performance.now() });
      } else actions.delete(id);
      $('target' + i)?.classList.toggle('pressed', pressed);
    });
    direct();
  }
  function overlay(data) {
    if (!s?.overlays || data.length < 3) return;
    const [act, tag, wide] = data;
    const reply = (body) => wire(74, u8(tag, ...body), true);
    try {
      if (act === 5 || act === 3) {
        release();
        layout = JSON.parse(dec.decode(data.slice(3)));
        hide = !!layout.hideOverlays;
        editing = false;
        if (act === 3) {
          reply([1]);
          game = !!layout.enabled && hasOverlay();
          keys = false;
          mode = 'Off';
          resetZoom();
        }
        update();
      } else if (act === 6) {
        hide = !!wide;
        renderTargets();
      } else if (act === 1 || act === 4) {
        release();
        editing = true;
        const id = dec.decode(data.slice(3));
        const current =
          layout?.profileId === id ? (!!wide === !!layout.wide ? layout : layout.other) : null;
        const model = {
          overlayProfiles: true,
          bindings: { profileId: id },
          layout: current?.layout || { items: [] },
          labels: true,
          bank: [],
          legend: {},
          enabled: game,
        };
        for (const n of Object.values(hid)) model.legend[n] = label(n);
        reply(enc.encode(JSON.stringify(act === 4 ? model.bindings : model)));
        update();
      } else if (act === 2) {
        editing = false;
        update();
      }
    } catch {
      if (tag) reply([0]);
      editing = false;
      update();
    }
  }
  $('game').onclick = () => {
    if (!keyboard()) return;
    release();
    keys = false;
    game = !game;
    mode = 'Off';
    resetZoom();
    closePanel();
    update();
    if (game) surface.focus({ preventScroll: true });
  };
  function poll(now) {
    if (!s?.live) return;
    if (game && keyboard() && $('drawer').hidden && (!immersive || $('toolbar').hidden)) {
      if (!s.phone) sendGamepad(now);
      else {
        let changed = false;
        for (const [id, a] of actions) {
          if (a.t.kind !== 'swipe') continue;
          const t = a.t,
            n = clamp((now - a.start) / clamp(+t.ms || 200, 20, 2500), 0, 1);
          a.p = [+t.x + (t.u - t.x) * n, +t.y + (t.v - t.y) * n];
          changed = true;
          if (n === 1) {
            if (a.end) {
              actions.delete(id);
              $('target' + (id - 10))?.classList.remove('pressed');
            }
            a.end = true;
          }
        }
        if (changed) direct();
      }
    }
    frame = requestAnimationFrame(poll);
  }
  function fullLayout(value) {
    release();
    immersive = value;
    stage.classList.toggle('play', value);
    document.documentElement.classList.toggle('play', value);
    text('full', value ? 'Exit full screen' : 'Full screen');
    $('reveal').hidden = !value;
    $('toolbar').hidden = value;
    $('drawer').hidden = true;
    if (!value) {
      wake?.release().catch(() => {});
      wake = null;
    }
    requestAnimationFrame(resize);
  }
  function leaveFull() {
    fullLayout(false);
    if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
    else if (document.webkitFullscreenElement) document.webkitExitFullscreen?.();
  }
  $('full').onclick = async () => {
    if (immersive) {
      leaveFull();
      return;
    }
    fullLayout(true);
    try {
      if (stage.requestFullscreen) await stage.requestFullscreen({ navigationUI: 'hide' });
      else if (stage.webkitRequestFullscreen) stage.webkitRequestFullscreen();
    } catch {
      /* Keep the edge-to-edge page view when native fullscreen is unavailable. */
    }
    try {
      if (immersive) wake = await navigator.wakeLock?.request('screen');
    } catch {}
  };
  for (const evt of ['fullscreenchange', 'webkitfullscreenchange'])
    document.addEventListener(evt, () => {
      if (!document.fullscreenElement && !document.webkitFullscreenElement && immersive)
        fullLayout(false);
    });
  $('reveal').onclick = () => {
    release();
    $('drawer').hidden = true;
    $('toolbar').hidden = !$('toolbar').hidden;
  };
  addEventListener('blur', () => {
    release();
    keys = game = false;
    if (s) update();
  });
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) {
      release();
      keys = game = false;
      if (s) update();
    }
  });
  addEventListener('resize', () => {
    release();
    if (s) {
      resize();
      update();
    }
  });
  for (const n of ['gesturestart', 'gesturechange', 'gestureend', 'touchmove'])
    stage.addEventListener(
      n,
      (e) => {
        if ((e.target === surface || pad.contains(e.target)) && e.cancelable) e.preventDefault();
      },
      { passive: false },
    );
  function start(next) {
    s = next;
    mode = 'Off';
    keys = game = editing = hide = false;
    layout = null;
    forcedMobile = null;
    closePanel();
    resetZoom();
    update();
    repeat = setInterval(() => {
      if (keys && keyboard() && !s.phone && held.size) wire(64, keyboardReport());
      if (point() && (contacts.size || actions.size) && (mode === 'Direct' || game)) direct();
      if (point() && buttons) mouse();
    }, 180);
    frame = requestAnimationFrame(poll);
  }
  function stop() {
    if (immersive) leaveFull();
    clearInterval(repeat);
    cancelAnimationFrame(frame);
    closePanel();
    resetZoom();
    s = layout = null;
    editing = false;
    $('mapped').replaceChildren();
    pad.hidden = true;
  }
  return { start, stop, release, update, resize, overlay, sound };
})();
