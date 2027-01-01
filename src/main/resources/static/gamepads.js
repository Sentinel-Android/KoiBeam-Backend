// SPDX-License-Identifier: GPL-3.0-or-later
'use strict';

// The caller owns the cast session and all permission checks. Hardware IDs,
// calibration and reports stay in this page. Only the Flutter controller sends
// mapped gamepad or keyboard actions over the existing data channel.
class KoiGamepads {
  constructor(allowed, editing, lease) {
    this.allowed = allowed;
    this.editing = editing;
    this.lease = lease;
    this.slots = new Map();
    this.hidPads = new Map();
    this.pending = false;
    this.active = null;
    try {
      this.hid = navigator.hid;
      this.hid?.addEventListener('disconnect', e => this.remove(e.device));
    } catch { this.hid = null; }
    addEventListener('gamepaddisconnected', e => this.slots.delete(e.gamepad.index));
    addEventListener('pagehide', () => this.clear());
  }

  available() {
    if (!this.allowed()) return [];
    let pads = [];
    try {
      pads = Array.from(navigator.getGamepads?.() || []).filter(p =>
        p?.connected && (p.buttons.length || p.axes.length)
      );
    } catch { /* Gamepad API unavailable or blocked. */ }
    // Keep identical models distinct when a lower index is unplugged.
    for (const [i, slot] of this.slots) {
      if (!pads.some(p => p.index === i && p.id === slot.id && p.mapping === slot.mapping))
        this.slots.delete(i);
    }
    const found = pads.map(p => {
      if (!this.slots.has(p.index)) {
        const prefix = p.mapping === 'standard' ? 'web/' : 'raw/';
        const name = p.id || 'Gamepad';
        const used = new Set(Array.from(this.slots.values(), d => d.key));
        let n = 1;
        while (used.has(prefix + n + '/' + name)) n++;
        this.slots.set(p.index, {id:p.id, mapping:p.mapping, key:prefix + n + '/' + name,
          label:name + (n === 1 ? '' : ' (' + n + ')')});
      }
      return [this.slots.get(p.index), p];
    });
    for (const d of this.hidPads.values()) found.push([d, null]);
    return found;
  }

  list() {
    return JSON.stringify(Object.fromEntries(this.available().map(([d]) => [d.key, d.label])));
  }

  read(key, owner) {
    const item = this.available().find(([d]) => d.key === key);
    if (!item) return null;
    const [d, pad] = item;
    if (!pad) {
      if (owner <= 0) return null;
      if (this.active?.owner !== owner || this.active.key !== key || this.active.epoch !== this.lease()) {
        this.active = {key, owner, epoch:this.lease()};
        d.sample = null;
      }
      // KumaKeys refreshes unchanged state every 150 ms. Fail closed when
      // reports stop, even before the OS announces a Bluetooth disconnect.
      return d.sample && performance.now() - d.time < 900 ? JSON.stringify(d.sample) : null;
    }
    const buttons = Array.from(pad.buttons, b =>
      Number.isFinite(b?.value) ? Math.max(0, Math.min(1, b.value)) : b?.pressed ? 1 : 0);
    const axes = Array.from(pad.axes, x => Number.isFinite(x) ? x : 0);
    if (pad.mapping !== 'standard') {
      // Raw hat switches can report an out-of-range value at rest.
      return JSON.stringify({buttons, axes});
    }
    const out = Array.from({length:17}, (_,i) => buttons[i] || 0);
    for (let i=0; i<4; i++) out.push(Math.round((axes[i] || 0)*32767)/32767);
    return JSON.stringify(out);
  }

  release(owner) {
    if (this.active && (owner === undefined || owner === this.active.owner)) {
      const d = this.hidPads.get(this.active.key);
      if (d) d.sample = null;
      this.active = null;
    }
  }

  static kumaCollection(device) {
    return device.collections?.some(c => c.usagePage === 1 && c.usage === 5 &&
      c.inputReports?.some(r => {
        if (r.reportId !== 2 || !r.items) return false;
        const bits = n => r.items.filter(i => i.reportSize === n && !i.isConstant)
          .reduce((count,i) => count + i.reportCount, 0);
        return bits(1) === 16 && bits(4) === 1 && bits(16) === 4 && bits(8) === 2;
      }));
  }

  static kumaReport(id, bytes) {
    if (id !== 2 || bytes?.byteLength !== 13 || bytes.getUint8(2) > 8) return null;
    const mask = bytes.getUint16(0,true), hat = bytes.getUint8(2);
    const v = new Array(22).fill(0);
    [0,1,3,4,6,7,8,9,10,11,13,14].forEach((bit,i) => v[i] = (mask >> bit) & 1);
    v[16] = (mask >> 12) & 1;
    v[21] = (mask >> 15) & 1;
    v[12] = +[7,0,1].includes(hat);
    v[13] = +[3,4,5].includes(hat);
    v[14] = +[5,6,7].includes(hat);
    v[15] = +[1,2,3].includes(hat);
    for (let i=0; i<4; i++) v[17+i] = Math.max(-1, bytes.getInt16(3+i*2,true)/32767);
    for (let i=0; i<2; i++) {
      const b = bytes.getUint8(11+i);
      if (b) v[6+i] = b === 128 && !v[6+i] ? .5 : b/255;
    }
    return v;
  }

  // Invoked only from a user click in the local mappings page. Request only
  // the gamepad collection and accept KumaKeys report 2, never keyboard data.
  async connect() {
    if (this.pending || !this.hid || !this.allowed() || !this.editing()) return '';
    this.pending = true;
    const epoch = this.lease();
    const valid = () => this.lease() === epoch && this.editing();
    let device;
    try {
      [device] = await this.hid.requestDevice({filters:[{usagePage:1,usage:5}]});
      if (!device || !valid()) return '';
      if (!KoiGamepads.kumaCollection(device)) return 'unsupported';
      for (const d of this.hidPads.values()) if (d.device === device) return d.key;
      await device.open();
      if (!valid()) { await device.close(); return ''; }
      const base = 'hid/' + device.vendorId + '/' + device.productId + '/';
      let n = 1;
      while (this.hidPads.has(base + n)) n++;
      const key = base + n;
      const d = {device,key,label:'KumaKeys · HID' + (n>1 ? ' (' + n + ')' : '')};
      d.listen = e => {
        if (this.active?.key !== key || this.active.epoch !== this.lease() || !this.allowed()) return;
        const sample = KoiGamepads.kumaReport(e.reportId,e.data);
        if (sample) { d.sample=sample; d.time=performance.now(); }
      };
      device.addEventListener('inputreport', d.listen);
      this.hidPads.set(key,d);
      return key;
    } catch (error) {
      return error.name === 'NotFoundError' ? '' : 'blocked';
    } finally {
      this.pending = false;
    }
  }

  remove(device) {
    for (const [key,d] of this.hidPads) {
      if (device !== d.device) continue;
      if (this.active?.key === key) this.release();
      device.removeEventListener('inputreport', d.listen);
      this.hidPads.delete(key);
      if (device.opened) device.close().catch(() => {});
    }
  }
  clear() {
    this.release();
    for (const d of this.hidPads.values()) this.remove(d.device);
    this.slots.clear();
  }
}
