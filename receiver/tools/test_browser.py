"""Run from the KoiBeam app root using Python, Playwright, ffmpeg and Java 21.
Set KOIBEAM_JAR and optionally KB_LIB and KB_CHROME. The browser runs locally
with a test pattern and silent PCM. Both roles use the real transport.
"""

import ctypes, os, secrets, socket, struct, threading, json, subprocess, time, urllib.request
from playwright.sync_api import sync_playwright

port_socket = socket.socket()
port_socket.bind(("127.0.0.1", 0))
port = port_socket.getsockname()[1]
port_socket.close()
origin = f"http://127.0.0.1:{port}"
key = secrets.token_hex(24)
lib = ctypes.CDLL(os.path.abspath(os.environ.get("KB_LIB", "rtc/.build/libkoirtc.so")))
lib.KBOpen.restype = ctypes.c_void_p
lib.KBFree.argtypes = [ctypes.c_void_p]
lib.KBFree.restype = None


def pack(*v):
    return struct.pack(">" + "I" * len(v), *v)


def packet(kind, data=b"", pts=0):
    return struct.pack(">IQI", len(data), pts, kind) + data


ff = subprocess.check_output(
    [
        "ffmpeg",
        "-loglevel",
        "error",
        "-f",
        "lavfi",
        "-i",
        "testsrc2=size=640x360:rate=15",
        "-frames:v",
        "1",
        "-c:v",
        "libx264",
        "-profile:v",
        "baseline",
        "-pix_fmt",
        "yuv420p",
        "-preset",
        "ultrafast",
        "-tune",
        "zerolatency",
        "-f",
        "h264",
        "-",
    ]
)


def exercise(browser, direction, touch, grant=True, fallback=False, mapped=False, portrait=390):
    tag = direction + ("-touch" if touch else "-desktop") + ("" if grant else "-viewer")
    if mapped: tag += "-mapped"
    print("testing", tag, flush=True)
    p = lib.KBOpen()
    port, token = ctypes.string_at(p).decode().split(":")
    lib.KBFree(p)
    s = socket.create_connection(("127.0.0.1", int(port)), 24)
    s.sendall(
        (
            json.dumps(
                dict(
                    server=origin,
                    token=token,
                    direction=direction,
                    host=True,
                    browser=True,
                    key=key,
                )
            )
            + "\n"
        ).encode()
    )
    f = s.makefile("rb")

    def state():
        m = json.loads(f.read(int.from_bytes(f.read(4), "big")))
        print("native", m["state"], m.get("message", ""), flush=True)
        assert m["state"] != "error", m
        return m

    def read(kind, check=lambda d: bool(d)):
        got = []
        for _ in range(240):
            n, _, k = struct.unpack(">IQI", f.read(16))
            buf = f.read(n)
            if k == kind and check(buf):
                return buf
            if k != 4:
                got.append((k, buf.hex()))
        raise Exception((kind, got))

    def quiet():
        # Cross a heartbeat barrier and fail on any active input. Empty reports
        # and neutral releases are always allowed when a menu takes focus.
        for _ in range(300):
            n, _, k = struct.unpack(">IQI", f.read(16))
            buf = f.read(n)
            if k == 4:
                return
            assert not any(buf), (k, buf)
        raise TimeoutError("No heartbeat")

    code = state()["invite"]
    context = browser.new_context(
        viewport=(
            {"width": portrait, "height": 844} if touch else {"width": 1280, "height": 780}
        ),
        has_touch=touch,
        is_mobile=touch,
        user_agent=(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148 Safari/604.1"
            if touch
            else None
        ),
        color_scheme="dark" if touch else "light",
    )
    page = context.new_page()
    page.set_default_timeout(10000)

    def await_condition(expr):
        for i in range(160):
            if page.evaluate(
                expr if expr.startswith("async") else "() => (" + expr + ")"
            ):
                return
            page.wait_for_timeout(75)
        raise TimeoutError(expr)

    errors = []
    if fallback:
        page.add_init_script(
            "Element.prototype.requestFullscreen=undefined; Element.prototype.webkitRequestFullscreen=undefined"
        )
    page.on(
        "pageerror", lambda error: (errors.append(str(error)), print("JS error", error))
    )
    page.on(
        "console",
        lambda c: (
            print(c.type, c.text[:140]) if c.type in ["error", "warning"] else None
        ),
    )
    try:
        page.goto(origin)
        assert ("Touch" if touch else "Desktop") in page.inner_text("#platform")
        assert page.evaluate("document.documentElement.scrollWidth<=innerWidth")
        if touch:
            page.goto(origin + f"/?test=1#watch={code}&from={direction}")
            assert page.evaluate("location.hash===''")
        else:
            page.fill("#code", code)
        page.click("#connect")
        assert state()["state"] == "negotiating"
        linked = state()
        assert linked["state"] == "linked", linked
        magic = 0x4B424D31
        opts = 16 | 128 | 1 | (2 if grant else 0)
        if direction == "pc":
            s.sendall(pack(magic, 6, opts))
            assert f.read(8) == pack(magic, 16 | 128)
        else:
            offer = f.read(12)
            assert offer[:8] == pack(magic, 7)
            assert not int.from_bytes(offer[8:], "big") & 2048
            s.sendall(pack(magic, opts | 32 | 256 | 1024 | (2048 if mapped else 0)))
        page.wait_for_selector("#accept")
        assert page.inner_text("#numbers").replace(" ", "") == linked["code"].replace(
            " ", ""
        ), (page.inner_text("#numbers"), linked["code"])
        page.click("#accept")
        assert f.read(4) == pack(1)
        s.sendall(pack(1) + packet(8, pack(640, 360, 15)))

        def feed():
            try:
                for i in range(3000):
                    s.sendall(
                        packet(16, bytes(3840), i * 20000)
                        + (packet(1, ff, i * 20000) if i % 3 == 0 else b"")
                        + (packet(4) if i % 40 == 0 else b"")
                    )
                    time.sleep(0.02)
            except OSError:
                pass

        threading.Thread(target=feed, daemon=True).start()
        await_condition('document.querySelector("#movie").videoWidth===640')
        await_condition('document.querySelector("#movie").currentTime>0')
        await_condition(
            'document.querySelector("#movie").srcObject.getAudioTracks().length===1'
        )
        assert page.locator("#sound").count() == 0
        await_condition('!document.querySelector("#movie").muted')
        await_condition(
            'async () => [...(await session.pc.getStats()).values()].some(r=>r.type==="inbound-rtp"&&r.kind==="audio"&&r.packetsReceived>0)'
        )
        def painted(name):
            await_condition(
                f"document.querySelector('#appControls').dataset.pane==='{name}' && "
                "document.querySelector('#loadingControls').hidden"
            )
            page.wait_for_timeout(500)

        if os.environ.get("KB_TEST_PADS") in ("1", "raw", "hid"):
            page.evaluate("""() => {
            window.mockPad=(index,button=-1,dx=0,trigger=0)=>({
              mapping:'standard',connected:true,index,id:'Koi Test Pad',
              buttons:Array.from({length:17},(_,i)=>({value:i===button ? 1 : i===6 ? trigger:0})),
              axes:[dx,0,0,-dx]});
            window.pads=[mockPad(0),mockPad(1)];
            window.pollCount=0;
            Object.defineProperty(navigator,'getGamepads',{configurable:true,value:()=>{window.pollCount++;return window.pads}})
            }""")
            raw=os.environ.get("KB_TEST_PADS")=="raw"
            if raw:
                page.evaluate("""() => {
                  window.mockPad=(index,button=-1,dx=0,trigger=0)=>({
                    mapping:'',connected:true,index,id:'KumaKeys',
                    buttons:Array.from({length:16},(_,i)=>({value:i===[0,1,3,4,6,7,8,9,10,11,13,14][button]?1:0})),
                    axes:[dx,0,2*trigger-1,0,-dx,-1,0,0,0,9/7]});
                  window.pads=[mockPad(0),mockPad(1)];
                }""")
            page.wait_for_timeout(350)
            assert page.evaluate("window.pollCount") == 0
            if direction=="pc":
                if touch: page.set_viewport_size(dict(width=844,height=780))
                page.click("#layouts")
                painted("layouts")
                await_condition("window.pollCount > 0")
                page.wait_for_timeout(400)
                if os.environ.get("KB_TEST_PADS")=="hid":
                    page.evaluate("""() => {
                      window.pads=[];
                      window.hidTest=Object.assign(new EventTarget(),{vendorId:123,productId:456,
                        open:async()=>{hidTest.opened=true}, close:async()=>{hidTest.opened=false},
                        collections:[{usagePage:1,usage:5,inputReports:[{reportId:2,
                          items:[[1,16],[4,1],[4,1,true],[16,4],[8,2]].map(([reportSize,reportCount,isConstant])=>({reportSize,reportCount,isConstant}))}]}]});
                      navigator.hid.requestDevice=async()=>{window.activeGesture=navigator.userActivation.isActive;return [hidTest]};
                      window.nextReport=new DataView(new ArrayBuffer(13));
                      nextReport.setUint8(2,8);
                      window.repeat=setInterval(()=>{if(hidTest.opened)hidTest.dispatchEvent(Object.assign(new Event('inputreport'),{reportId:2,data:nextReport}))},80);
                    }""")
                    page.wait_for_timeout(1150)
                    page.mouse.click(364,490)
                    page.wait_for_timeout(950)
                    assert page.evaluate("window.activeGesture && hidTest.opened")
                    page.mouse.click(635,190)
                    page.wait_for_timeout(480)
                    page.mouse.click(445,334)
                    page.wait_for_timeout(630)
                    assert page.evaluate("JSON.parse(localStorage.getItem('koibeam.v1.controllers-pc-keys')).padKey")=="hid/123/456/1"
                    page.mouse.click(25,27)
                    page.wait_for_selector("#game")
                    page.click("#game")
                    painted("game")
                    page.wait_for_timeout(750)
                    page.evaluate("() => {nextReport.setUint16(0,0x8008,true);nextReport.setUint8(2,7);nextReport.setUint8(11,128)}")
                    read(65,lambda b:len(b)==21 and struct.unpack("<HBhhhhBB",b[:13])==(0x8008,7,0,0,0,0,128,0))
                    page.evaluate("clearInterval(repeat)")
                    read(65,lambda b:len(b)==21 and struct.unpack("<HBhhhhBB",b[:13])==(0,8,0,0,0,0,0,0))
                    page.click("#end")
                    page.wait_for_selector("#join")
                    assert page.evaluate("!hidTest.opened")
                    assert not errors,errors
                    print("PASS HID-only controller, gesture, report, timeout and cleanup")
                    return
                # Open the Controller dropdown and select the second physical pad.
                page.mouse.click(450 if touch else 635, 190)
                page.wait_for_timeout(460)
                page.mouse.click(445,386)
                page.wait_for_timeout(570)
                scope="koibeam.v1.controllers-pc-"+("touch" if touch else "keys")
                def saved():
                    return page.evaluate("key=>JSON.parse(localStorage.getItem(key))",scope)
                assert saved()["padKey"]==("raw/2/KumaKeys" if raw else "web/2/Koi Test Pad")
                assert saved()["profiles"][0]["style"]=="Eden"
                if raw and not touch:
                    # Bind an otherwise unused button and verify the saved
                    # device-specific assignment in the live game below.
                    page.mouse.click(340,500)
                    page.wait_for_timeout(530)
                    page.mouse.click(480,330)  # North
                    page.wait_for_timeout(220)
                    page.evaluate("() => {pads[1].buttons[2].value=1}")
                    page.wait_for_timeout(250)
                    page.evaluate("() => {pads[1].buttons[2].value=0}")
                    page.mouse.click(835,730)
                    page.wait_for_timeout(460)
                    assert page.evaluate("JSON.parse(localStorage.getItem('koibeam.v1.input.16.10.raw/2/KumaKeys'))[3][1]")==2
                    quiet()
                # Select Citra through the separate Artwork dropdown.
                page.mouse.click(444,263)
                page.wait_for_timeout(540)
                page.mouse.click(444,360)
                page.wait_for_timeout(600)
                assert saved()["profiles"][0]["style"]=="Citra"
                if not touch:
                    # Test controls over live video must remain local.
                    page.mouse.click(350,458)
                    page.wait_for_timeout(900)
                    page.evaluate("() => {pads[1]=mockPad(1,0,.56,.3)}")
                    page.wait_for_timeout(300)
                    quiet()
                    page.evaluate("() => {pads[1]=mockPad(1)}")
                    page.mouse.click(24,26)
                    page.wait_for_timeout(600)
                page.mouse.click(25,27)
                page.wait_for_selector("#game")
                if touch: page.set_viewport_size(dict(width=844,height=390))
                page.click("#game")
                painted("game")
                page.wait_for_timeout(650)
                def recv(test):
                    state=read(65,lambda b:len(b)==21 and test(struct.unpack("<HBhhhhBB",b[:13])))
                    print("pad",struct.unpack("<HBhhhhBB",state[:13]),flush=True)
                page.evaluate("() => {pads[0]=mockPad(0,1); pads[1]=mockPad(1,0,.75,.5)}")
                recv(lambda v:v[0]==1 and v[2]>0 and v[5]<0 and v[6]==128)
                page.click("#hide")
                assert page.locator("#hide").get_attribute("aria-pressed")=="false"
                if raw and not touch:
                    page.evaluate("() => {pads[1]=mockPad(1);pads[1].buttons[2].value=1}")
                else:
                    page.evaluate("() => {pads[1]=mockPad(1,3)}")
                recv(lambda v:v[0]==16 and v[2]==0)
                page.evaluate("() => {pads[1]=null}")
                recv(lambda v:v==(0,8,0,0,0,0,0,0))
                if raw:
                    # Reconnect holding a trigger and a direction. No input
                    # until a neutral frame, even after the profile reload.
                    page.evaluate("() => {pads[1]=mockPad(1,4,0,.8);pads[1].axes[9]=-1}")
                    for _ in range(3):
                        assert struct.unpack("<HBhhhhBB",read(65)[:13])==(0,8,0,0,0,0,0,0)
                page.evaluate("() => {pads[1]=mockPad(1)}")
                page.wait_for_timeout(260)
                page.evaluate("() => {pads[1]=mockPad(1,4)}")
                recv(lambda v:v[0]==64)
                s.sendall(packet(36, bytes([1])))
                await_condition("document.querySelector('#game').disabled")
                read(67,lambda d:not d)
                page.wait_for_timeout(340)
                quiet()
                page.evaluate("() => {pads[1]=mockPad(1)}")
                s.sendall(packet(36,bytes([3])))
                await_condition("!document.querySelector('#game').disabled")
                painted("game")
                page.evaluate("() => {pads[1]=mockPad(1,5)}")
                recv(lambda v:v[0]==128)
                print("PASS hardware selection, hide, release, reconnect, pause and resume")

            else:
                page.click("#touch")
                painted("none")
                page.wait_for_timeout(500)
                assert page.evaluate("window.pollCount")==0
                quiet()
            page.click("#end")
            page.wait_for_selector("#join")
            assert not errors, errors
            print("PASS", tag, flush=True)
            return

        def check_pauses(full):
            # Check every path through active/input-only/cast-only/both.
            all_bits = 1 if direction == "phone" else 3
            labels = ["All input paused by the sender", "Gamepad paused by the sender",
                      "Touch paused by the sender"]
            def change(kind, value):
                s.sendall(packet(kind, bytes([value])))
                if kind == 36:
                    await_condition(f"session.mask === {value}")
                else:
                    await_condition(f"session.paused === {str(bool(value)).lower()}")
                    await_condition("document.querySelector('#movie').paused === session.paused")
            def verify(cast, mask):
                restricted = grant and mask != all_bits
                assert page.is_visible("#castPause") == cast
                assert page.is_visible("#pausedInput") == (full and restricted and not cast)
                assert page.is_hidden("#signal")
                assert page.evaluate("document.querySelector('#movie').muted") == cast
                if cast:
                    assert page.inner_text("#castPause span").strip() == "Casting paused by the sender"
                    assert page.is_hidden("#touch")
                    assert page.evaluate("""() => {
                        const el=document.querySelector('#castPause > div');
                        const b=el.getBoundingClientRect(), a=document.querySelector('#stage').getBoundingClientRect();
                        return Math.abs((a.x+a.width/2)-(b.x+b.width/2))<1 &&
                           Math.abs((a.y+a.height/2)-(b.y+b.height/2))<1 &&
                           getComputedStyle(el).backgroundColor === 'rgba(0, 0, 0, 0.87)' &&
                           getComputedStyle(el.parentElement).backgroundColor === 'rgba(0, 0, 0, 0.26)';
                    }""")
                    if restricted and not full:
                        assert page.inner_text("#help") == labels[mask]
                elif grant:
                    assert page.is_disabled("#touch") == (mask & 1 == 0)
                    if direction == "pc":
                        assert page.is_disabled("#game") == (mask & 2 == 0)
                    if restricted:
                        assert page.inner_text("#pausedInput" if full else "#access") == labels[mask]
                else:
                    assert page.is_hidden("#touch")
                    assert page.inner_text("#access") == "View only"
            if not grant:
                change(38,1)
                verify(True,0)
                change(38,0)
                verify(False,0)
                return
            for mask in range(all_bits):
                for cast_first in (False,True):
                    for resume_cast_first in (False,True):
                        for kind in ([38,36] if cast_first else [36,38]):
                            change(kind, 1 if kind == 38 else mask)
                            verify(cast_first or kind == 38, mask if kind == 36 or not cast_first else all_bits)
                        for kind in ([38,36] if resume_cast_first else [36,38]):
                            change(kind, 0 if kind == 38 else all_bits)
                            verify(not resume_cast_first and kind == 36, mask if resume_cast_first and kind == 38 else all_bits)
            assert page.locator("#touch").get_attribute("aria-pressed") == "true"
            painted("none")
            print("PASS pause order matrix", tag, "fullscreen" if full else "normal", flush=True)

        assert page.is_visible("#device") == (grant and direction == "phone")
        assert page.is_visible("#layouts") == (grant and direction == "pc")
        assert page.is_visible("#keys") == (grant and direction == "pc")
        assert page.is_visible("#game") == (grant and direction == "pc")
        assert page.is_visible("#overlays") == (grant and direction == "phone" and not touch)
        assert page.is_visible("#test") == (grant and direction == "phone")
        assert page.is_visible("#bindings") == (grant and direction == "phone" and not touch)
        assert page.is_visible("#touch") == grant
        if direction == "phone" and grant:
            assert int.from_bytes(offer[8:], "big") & (256 | 1024) == (256 | 1024)
            obj = {
                "sourceId": "b" * 32, "profileId": "demo",
                "profileName": "Profile", "layoutName": "Game",
                "wide": False, "enabled": False, "layout": {"items":[]},
                "other": {"layout": {"items": [
                    {"id":"tap","x":0.3,"y":0.6,"keys":[26],"kind":"button"}
                ]}},
            }
            s.sendall(packet(39, bytes([5,0,0]) + json.dumps(obj).encode()))
        if grant:
            page.click("#touch")
            painted("none")
            check_pauses(False)
            assert page.is_visible("#mode") == (direction == "pc")
            if touch:
                for edge in [0, 10000]:
                    page.evaluate("(x) => document.querySelector('#toolStrip').scrollLeft = x", edge)
                    page.wait_for_timeout(250)
                    assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
                    assert page.evaluate("""() => {
                        const chevron = document.querySelector('#collapse');
                        const r = chevron.getBoundingClientRect();
                        return document.fonts.check('22px KoiIcons') &&
                            r.right <= innerWidth && r.left >= 0 && r.width >= 44 &&
                            chevron.contains(document.elementFromPoint(r.x+22,r.y+22));
                    }""")
                    page.click("#collapse")
                    assert page.is_hidden("#toolbar")
                    page.click("#reveal")
                    assert page.is_visible("#toolbar")
                if direction == "phone":
                    assert page.is_hidden("#lock") and page.is_hidden("#mode")
                    page.click("#device")
                    painted("device")
                    assert page.is_visible("#toolbar")
                    page.click("#device")
                    painted("none")
                    page.click("#test")
                    painted("test")
                    page.touchscreen.tap(portrait * .3, 440)
                    quiet()
                    page.click("#test")
                    painted("none")
                page.set_viewport_size(dict(width=844, height=portrait))
            elif direction == "pc":
                # Trackpad and Zoom belong to the Windows sender. Neither is
                # a keyboard or a controller, and zoom must stay local.
                for name in ("Zoom", "Trackpad", "Direct"):
                    page.click("#mode")
                    page.get_by_role("button", name=name, exact=True).click()
                    painted("none")
                    assert page.locator("#appControls").get_attribute("data-mode") == name
                    if name != "Direct":
                        box = page.locator("#screen").bounding_box()
                        page.mouse.click(box["x"] + box["width"]/2, box["y"] + box["height"]/2)
                        if name == "Zoom":
                            quiet()
                        else:
                            assert read(70, lambda b: len(b) == 7 and b[-1] == 1)
                page.click("#keys")
                painted("keys")
                box = page.locator("#screen").bounding_box()
                page.mouse.click(box["x"] + box["width"]/2, box["y"] + box["height"]/2)
                assert len(read(69)) == 5
                page.keyboard.press("a")
                assert read(64, lambda b: 4 in b[2:8]) == bytes([0, 0, 4, 0, 0, 0, 0, 0, 0, 0])
                page.click("#keys")
            else:
                page.click("#device")
                painted("device")
                assert page.locator("#device b").inner_text() == chr(0xf4a8)
                # First button in the native three-column media bank.
                box = page.locator("#appControls").bounding_box()
                page.mouse.click(box["x"] + box["width"] - 300, box["y"] + 340)
                assert read(73) == bytes([1, 1])
                page.click("#device")
            if touch:
                page.wait_for_timeout(400)
                assert page.evaluate("visualViewport.scale === 1")
            page.click("#full")
            page.wait_for_selector("#collapse")
            assert page.locator("#full b").inner_text() == chr(0xe2cc)
            page.wait_for_timeout(650)
            assert page.evaluate("!!document.fullscreenElement") != fallback
            check_pauses(True)
            if touch:
                if direction == "phone":
                    page.click("#device")
                    painted("device")
                    # Android navigation uses the same device panel as the keyboard.
                    page.touchscreen.tap(578, 262)
                    assert read(73) == bytes([2, 82, 0])
                    if fallback:
                        page.touchscreen.tap(578, 79)
                        page.wait_for_timeout(450)
                        page.keyboard.insert_text("Koi")
                        assert read(73) == bytes([3]) + b"Koi"
                    page.click("#device")
                    painted("none")
                    page.click("#test")
                    painted("test")
                    s.sendall(packet(36,bytes([0])))
                    page.wait_for_selector("#pausedInput")
                    painted("test")
                    assert page.locator("#pausedInput").bounding_box()["y"] > portrait - 65
                    s.sendall(packet(36,bytes([1])))
                    page.wait_for_selector("#pausedInput", state="hidden")
                    painted("test")
                    page.touchscreen.tap(254, portrait * .6)
                    quiet()
                    page.touchscreen.tap(422, portrait - 36)
                    painted("none")
                    assert page.is_visible("#toolbar")
                page.touchscreen.tap(422, portrait // 2)
                pos = read(69 if direction == "pc" else 68)
                assert (
                    len(pos) == 5 and abs(int.from_bytes(pos[1:3], "big") - 32768) < 800
                ), pos
                read(69 if direction == "pc" else 68, lambda b: not b)
                s.sendall(packet(36, bytes([0])))
                await_condition("document.querySelector('#touch').disabled")
                assert page.is_visible("#pausedInput")
                assert page.inner_text("#pausedInput") == "All input paused by the sender"
                for name in (["touch","device","test"] if direction == "phone" else ["touch","keys","game","layouts","mode"]):
                    assert page.is_disabled("#"+name)
                assert page.locator("#touch").get_attribute("aria-pressed") == "true"
                page.touchscreen.tap(422, portrait // 2)
                quiet()
                s.sendall(packet(36, bytes([1 if direction == "phone" else 3])))
                await_condition("!document.querySelector('#touch').disabled")
                assert page.is_hidden("#pausedInput")
                painted("none")
                page.touchscreen.tap(422, portrait // 2)
                assert len(read(69 if direction == "pc" else 68)) == 5
                # The toolbar stays interactive. Only a panel consumes outside taps.
                page.click("#stats")
                assert page.is_visible("#toolbar")
                page.touchscreen.tap(120, 195)
                assert page.is_hidden("#drawer")
                assert page.is_visible("#toolbar")
                quiet()
                s.sendall(packet(38, b"\1"))
                await_condition(
                    "!document.querySelector('#castPause').hidden"
                )
                page.touchscreen.tap(422, portrait // 2)
                quiet()
                s.sendall(packet(38, b"\0"))
                await_condition('!document.querySelector("#movie").muted')
                assert page.is_visible("#toolbar")
                if direction == "pc":
                    assert page.locator("#touch").get_attribute("aria-pressed") == "true"
                    assert page.is_visible("#toolbar")
                    page.click("#game")
                    painted("game")
                    assert page.locator("#touch").get_attribute("aria-pressed") == "true"
                    page.touchscreen.tap(422, portrait // 2)
                    assert len(read(69)) == 5
                    # Touch the Eden L trigger in the native landscape layout.
                    page.touchscreen.tap(58, round(87 * portrait / 390))
                    assert read(65, lambda b: len(b)==21 and b[0] & 64)
                    assert page.is_visible("#toolbar")
            else:
                if direction == "phone":
                    page.wait_for_timeout(320)
                    assert page.is_visible("#toolbar")
                    page.click("#test")
                    painted("test")
                    page.keyboard.press("w")
                    page.mouse.click(640, 390)
                    quiet()
                    assert page.is_visible("#toolbar")
                    page.click("#overlays")
                    painted("overlays")
                    page.click("#hide")
                    assert page.locator("#hide b").inner_text() == chr(0xf4a0)
                    page.click("#hide")
                    assert page.locator("#hide b").inner_text() == chr(0xf4a1)
                    assert page.is_visible("#toolbar")
                    page.keyboard.down("w")
                    assert 0 < read(68)[0] < 10
                    page.mouse.move(640, 390)
                    page.mouse.down()
                    mixed = read(68, lambda b: len(b) == 10)
                    assert mixed[0] == 0 and 0 < mixed[5] < 10
                    page.mouse.up()
                    assert 0 < read(68, lambda b: len(b) == 5)[0] < 10
                    page.keyboard.up("w")
                    read(68, lambda b: not b)
                    s.sendall(packet(36, bytes([0])))
                    await_condition("document.querySelector('#touch').disabled")
                    painted("overlays")
                    for button in ["touch","overlays","bindings","test","device","hide"]:
                        assert page.is_disabled("#"+button)
                    assert page.locator("#overlays").get_attribute("aria-pressed") == "true"
                    page.keyboard.press("w")
                    page.mouse.click(640,390)
                    quiet()
                    s.sendall(packet(36, bytes([1])))
                    await_condition("!document.querySelector('#touch').disabled")
                    painted("overlays")
                    page.keyboard.down("w")
                    assert 0 < read(68)[0] < 10
                    page.keyboard.up("w")
                    read(68, lambda b: not b)
                else:
                    assert page.is_visible("#toolbar")
                    page.click("#game")
                    painted("game")
                    page.keyboard.down("w")
                    assert read(65, lambda d: len(d)==21 and d[6] != 0)
                    s.sendall(packet(36, bytes([1])))
                    await_condition("document.querySelector('#game').disabled")
                    painted("game")
                    assert page.is_enabled("#touch") and page.is_disabled("#hide")
                    # Held frames queued before the mask arrived precede the
                    # ordered release. Nothing active may follow that release.
                    read(67, lambda d: not d)
                    page.keyboard.up("w")
                    page.keyboard.down("w")
                    page.wait_for_timeout(500)
                    page.keyboard.up("w")
                    quiet()
                    quiet()
                    s.sendall(packet(36, bytes([3])))
                    await_condition("!document.querySelector('#game').disabled")
                    painted("game")
                    page.keyboard.down("w")
                    assert read(65, lambda d: len(d)==21 and d[6] != 0)
                    page.evaluate("() => window.dispatchEvent(new Event('blur'))")
                    read(67, lambda d: not d)
                    page.keyboard.up("w")
                    quiet()
                assert page.is_visible("#toolbar")
        else:
            check_pauses(False)
            page.click("#full")
            page.wait_for_timeout(550)
            check_pauses(True)
            page.keyboard.press("a")
            page.click("#screen")
            quiet()
        page.click("#end")
        page.wait_for_selector("#join")
        assert not errors, errors
        print("PASS", tag, flush=True)
    except:
        if os.environ.get("KB_FAILURE_SCREENSHOT"):
            page.screenshot(path=os.environ["KB_FAILURE_SCREENSHOT"])
        print(page.locator("body").inner_text()[:650], errors, flush=True)
        raise
    finally:
        context.close()
        f.close()
        s.close()


jar = os.environ["KOIBEAM_JAR"]
proc = subprocess.Popen(
    [
        os.environ.get("JAVA", "java"),
        "-jar",
        jar,
        "--server.address=127.0.0.1",
        "--server.port=" + str(port),
    ],
    env=dict(
        os.environ, HOST_API_TOKEN=key, PUBLIC_ORIGIN=origin, ICE_SERVERS_JSON="[]"
    ),
    stdout=subprocess.DEVNULL,
    stderr=subprocess.STDOUT,
)
try:
    for _ in range(260):
        if proc.poll() != None:
            raise Exception("Server exited")
        try:
            urllib.request.urlopen(origin + "/health", timeout=0.5)
            break
        except OSError:
            time.sleep(0.2)
    else:
        raise TimeoutError("Backend failed to start")
    with sync_playwright() as pw:
        browser = pw.chromium.launch(
            executable_path=os.environ.get("KB_CHROME"),
            headless=True,
            args=[
                "--disable-dev-shm-usage",
                "--enable-unsafe-swiftshader",
                "--no-proxy-server",
                "--disable-features=WebRtcHideLocalIpsWithMdns",
                "--allow-loopback-in-peer-connection",
            ],
        )
        try:
            if os.environ.get("KB_TEST_PADS") in ("1", "raw", "hid"):
                for touch in ((False,) if os.environ.get("KB_TEST_PADS")=="hid" else (False, True)):
                    exercise(browser, "pc", touch)
                    exercise(browser, "phone", touch)
            else:
                exercise(browser, "pc", False)
                exercise(browser, "phone", True, fallback=True)
                exercise(browser, "phone", True, grant=False)
                exercise(browser, "phone", True, portrait=320)
                exercise(browser, "pc", True, portrait=320)
                exercise(browser, "pc", True)
                exercise(browser, "phone", False)
                exercise(browser, "phone", False, mapped=True)
                exercise(browser, "phone", False, grant=False)
                exercise(browser, "pc", False, grant=False)
        finally:
            browser.close()
finally:
    proc.terminate()
    proc.wait(timeout=15)
