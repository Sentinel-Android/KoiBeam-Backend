// SPDX-License-Identifier: GPL-3.0-or-later
const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
let allowed=false, editing=true, epoch=1, now=0, chooser=0;
const hid = new EventTarget(), device = new EventTarget();
Object.assign(device,{vendorId:42,productId:56,
  open:async()=>{ device.opened=true; },
  close:async()=>{ device.opened=false; },
  collections:[{usagePage:1,usage:5,inputReports:[{reportId:2,
    items:[[1,16],[4,1],[4,1,true],[16,4],[8,2]].map(([reportSize,reportCount,isConstant])=>({reportSize,reportCount,isConstant}))}]}]});
hid.requestDevice = async ({filters})=>{
  assert.equal(JSON.stringify(filters),'[{"usagePage":1,"usage":5}]');
  chooser++;
  return [device];
};
let pads=[];
const ctx={navigator:{getGamepads:()=>pads,hid},performance:{now:()=>now},addEventListener(){}};
const K=vm.runInNewContext(fs.readFileSync(__dirname+'/../../src/main/resources/static/gamepads.js','utf8')+'\nKoiGamepads',ctx);
const receiver=new K(()=>allowed,()=>editing,()=>epoch);
const read=(key,owner=1)=>JSON.parse(receiver.read(key,owner));
async function test(){
  const raw=i=>({index:i,id:'Pad',mapping:'',connected:true,buttons:[],axes:[0,0,9/7]});
  pads=[null,raw(1),raw(2)];
  assert.equal(receiver.list(),'{}');
  assert.equal(await receiver.connect(),'');
  assert.equal(chooser,0);
  allowed=true;
  assert.equal(read('raw/2/Pad').axes[2],9/7);
  pads[1]=null;
  assert.deepEqual(Object.keys(JSON.parse(receiver.list())),['raw/2/Pad']);
  pads[1]=raw(1);
  assert.equal(read('raw/1/Pad').axes[2],9/7);
  assert.equal(K.kumaReport(1,new DataView(new ArrayBuffer(13))),null);
  assert.equal(K.kumaReport(2,new DataView(new ArrayBuffer(8))),null);
  device.collections[0].usage=6;
  assert.equal(await receiver.connect(),'unsupported');
  assert(!device.opened);
  device.collections[0].usage=5;
  const key=await receiver.connect();
  assert.equal(key,'hid/42/56/1');
  assert.equal(read(key),null);
  const bytes=new DataView(new ArrayBuffer(13));
  const send=()=>device.dispatchEvent(Object.assign(new Event('inputreport'),{reportId:2,data:bytes}));
  bytes.setUint16(0,0x8008,true);
  bytes.setUint8(2,7);
  bytes.setInt16(3,-32767,true);
  bytes.setInt16(9,32767,true);
  bytes.setUint8(11,128);
  send();
  assert.deepEqual(read(key),[0,0,1,0,0,0,.5,0,0,0,0,0,1,0,1,0,0,-1,0,0,1,1]);
  now=901;
  assert.equal(read(key),null);
  send();
  epoch++;
  assert.equal(read(key),null);
  send();
  assert.equal(read(key,2),null);
  receiver.release(1);
  send();
  assert.equal(read(key,2)[2],1);
  receiver.release(2);
  assert.equal(read(key,2),null);
  hid.dispatchEvent(Object.assign(new Event('disconnect'),{device}));
  assert(!device.opened);
  assert.equal(read(key),null);
  const pending=receiver.connect();
  epoch++;
  assert.equal(await pending,'');
  assert(!device.opened);
  console.log('PASS discovery, HID decoder, permission scope, stale reports, disconnect and ownership');
}
test().catch(e=>{console.error(e);process.exitCode=1;});
