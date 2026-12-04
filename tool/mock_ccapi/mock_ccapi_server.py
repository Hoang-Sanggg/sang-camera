#!/usr/bin/env python3
"""
MÁY CHỦ CCAPI MÔ PHỎNG cho Sang Camera — CHỈ DÙNG ĐỂ PHÁT TRIỂN / KIỂM THỬ.

Mô phỏng một phần hành vi Canon Camera Control API dựa trên những gì công khai
và những gì các dự án mã nguồn mở đã quan sát. Kết quả chạy với máy chủ này
KHÔNG chứng minh tương thích với Canon EOS R6 Mark II thật.

Chạy:
    python3 tool/mock_ccapi/mock_ccapi_server.py --port 8080
    python3 tool/mock_ccapi/mock_ccapi_server.py --auth digest --user sang --password 1234
    python3 tool/mock_ccapi/mock_ccapi_server.py --no-events      # thử cơ chế dò thư mục dự phòng

Điều khiển lỗi (chỉ có ở mô phỏng):
    POST /__mock__/control      {"busy": true} | {"drop_next": 2} | {"shutter_hang_seconds": 30}
    POST /__mock__/hardware_shutter   (giả lập bấm nút chụp trên thân máy)
    GET  /__mock__/stats
"""
from __future__ import annotations

import argparse
import hashlib
import io
import json
import os
import re
import secrets
import threading
import time
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

try:  # Pillow là tuỳ chọn; không có thì dùng JPEG tối giản.
    from PIL import Image, ImageDraw
except Exception:  # pragma: no cover
    Image = None

PAGE_SIZE = 100
FOLDER = "100CANON"
STORAGE = "sd1"

ISO_ABILITY = ["auto", "100", "125", "160", "200", "250", "320", "400", "500", "640", "800",
               "1000", "1250", "1600", "2000", "2500", "3200", "6400", "12800"]
AV_ABILITY = ["f1.8", "f2.0", "f2.2", "f2.5", "f2.8", "f3.2", "f3.5", "f4.0", "f5.6", "f8.0", "f11"]
TV_ABILITY = ["1/8000", "1/4000", "1/2000", "1/1000", "1/500", "1/250", "1/200", "1/160",
              "1/125", "1/60", "1/30", "1/15"]
WB_ABILITY = ["auto", "awbwhite", "daylight", "shade", "cloudy", "tungsten", "whitefluorescent",
              "flash", "colortemp"]


def make_jpeg(text: str, size=(1200, 800), color=(46, 48, 44)) -> bytes:
    if Image is None:
        # JPEG 1x1 hợp lệ tối giản (xám).
        return bytes.fromhex(
            "ffd8ffe000104a46494600010100000100010000ffdb004300080606070605080707070909080a0c140d0c0b0b0c1912130f141d1a1f1e1d1a1c1c20242e2720222c231c1c2837292c30313434341f27393d38323c2e333432ffc0000b080001000101011100ffc4001f0000010501010101010100000000000000000102030405060708090a0bffc400b5100002010303020403050504040000017d01020300041105122131410613516107227114328191a1082342b1c11552d1f02433627282090a161718191a25262728292a3435363738393a434445464748494a535455565758595a636465666768696a737475767778797a838485868788898a92939495969798999aa2a3a4a5a6a7a8a9aab2b3b4b5b6b7b8b9bac2c3c4c5c6c7c8c9cad2d3d4d5d6d7d8d9dae1e2e3e4e5e6e7e8e9eaf1f2f3f4f5f6f7f8f9faffda0008010100003f00fbd3ffd9")
    img = Image.new("RGB", size, color)
    d = ImageDraw.Draw(img)
    w, h = size
    d.rectangle([8, 8, w - 9, h - 9], outline=(122, 139, 105), width=6)
    d.text((24, 24), "MOCK CCAPI - MO PHONG", fill=(244, 241, 232))
    d.text((24, 48), text, fill=(244, 241, 232))
    buf = io.BytesIO()
    img.save(buf, "JPEG", quality=70)
    return buf.getvalue()


class MockCamera:
    def __init__(self, events_enabled=True, raw_plus_jpeg=False):
        self.lock = threading.RLock()
        self.events_enabled = events_enabled
        self.raw_plus_jpeg = raw_plus_jpeg
        self.counter = 0
        self.files: list[str] = []  # tên tệp trong sd1/100CANON
        self.pending_added: list[str] = []
        self.first_poll_done = False
        self.liveview_size = "off"
        self.settings = {
            "iso": {"value": "auto", "ability": ISO_ABILITY},
            "av": {"value": "f2.8", "ability": AV_ABILITY},
            "tv": {"value": "1/200", "ability": TV_ABILITY},
            "wb": {"value": "auto", "ability": WB_ABILITY},
        }
        self.busy = False
        self.drop_next = 0
        self.shutter_hang_seconds = 0.0
        self.stats = {"shutter_posts": 0, "flip_gets": 0, "downloads": 0, "liveview_posts": 0}
        for _ in range(3):
            self._new_file()
        self.pending_added.clear()

    def _new_file(self) -> list[str]:
        self.counter += 1
        base = f"IMG_{self.counter:04d}"
        added = []
        names = [base + ".JPG"]
        if self.raw_plus_jpeg:
            names.insert(0, base + ".CR3")
        for n in names:
            self.files.append(n)
            path = f"/ccapi/ver110/contents/{STORAGE}/{FOLDER}/{n}"
            self.pending_added.append(path)
            added.append(path)
        return added

    def shoot(self):
        with self.lock:
            return self._new_file()


def api_table(base: str, events: bool):
    def e(path, get=False, post=False, put=False, delete=False):
        return {"path": base + path, "get": get, "post": post, "put": put, "delete": delete}

    ver100 = [
        e("/ccapi/ver100/deviceinformation", get=True),
        e("/ccapi/ver100/devicestatus/battery", get=True),
        e("/ccapi/ver100/devicestatus/storage", get=True),
        e("/ccapi/ver100/shooting/control/shutterbutton", post=True),
        e("/ccapi/ver100/shooting/liveview", post=True),
        e("/ccapi/ver100/shooting/liveview/flip", get=True),
        e("/ccapi/ver100/shooting/settings/iso", get=True, put=True),
        e("/ccapi/ver100/shooting/settings/av", get=True, put=True),
        e("/ccapi/ver100/shooting/settings/tv", get=True, put=True),
        e("/ccapi/ver100/shooting/settings/wb", get=True, put=True),
        e("/ccapi/ver100/contents", get=True),
    ]
    if events:
        ver100.append(e("/ccapi/ver100/event/polling", get=True))
    ver110 = [
        e("/ccapi/ver110/contents", get=True),
    ]
    return {"ver100": ver100, "ver110": ver110}


class DigestState:
    def __init__(self, user, password, realm="Camera Control API (MOCK)"):
        self.user = user
        self.password = password
        self.realm = realm
        self.nonces: set[str] = set()

    def challenge(self):
        nonce = secrets.token_hex(16)
        self.nonces.add(nonce)
        return f'Digest realm="{self.realm}", nonce="{nonce}", qop="auth", algorithm=MD5'

    @staticmethod
    def parse(header: str) -> dict:
        out = {}
        for m in re.finditer(r'(\w+)=("([^"]*)"|[^,\s]+)', header):
            out[m.group(1).lower()] = m.group(3) if m.group(3) is not None else m.group(2)
        return out

    def verify(self, method: str, header: str | None) -> bool:
        if not header or not header.startswith("Digest "):
            return False
        p = self.parse(header[7:])
        if p.get("username") != self.user or p.get("nonce") not in self.nonces:
            return False
        md5 = lambda s: hashlib.md5(s.encode()).hexdigest()
        ha1 = md5(f"{self.user}:{self.realm}:{self.password}")
        ha2 = md5(f"{method}:{p.get('uri', '')}")
        if p.get("qop"):
            expect = md5(f"{ha1}:{p['nonce']}:{p.get('nc', '')}:{p.get('cnonce', '')}:{p['qop']}:{ha2}")
        else:
            expect = md5(f"{ha1}:{p['nonce']}:{ha2}")
        return expect == p.get("response")


def make_handler(cam: MockCamera, digest: DigestState | None):
    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"
        server_version = "MockCCAPI/0.1"

        def log_message(self, fmt, *args):
            if os.environ.get("MOCK_QUIET"):
                return
            # Không bao giờ ghi header Authorization.
            super().log_message(fmt, *args)

        # ---- tiện ích ----
        def _send(self, status, body=b"", ctype="application/json", extra=None):
            if isinstance(body, (dict, list)):
                body = json.dumps(body).encode()
            self.send_response(status)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("X-Mock-CCAPI", "1")
            for k, v in (extra or {}).items():
                self.send_header(k, v)
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(body)

        def _err(self, status, message):
            self._send(status, {"message": message})

        def _body(self):
            n = int(self.headers.get("Content-Length") or 0)
            raw = self.rfile.read(n) if n else b""
            if not raw:
                return {}
            try:
                return json.loads(raw)
            except Exception:
                return None

        def _base(self):
            host = self.headers.get("Host") or f"127.0.0.1:{self.server.server_address[1]}"
            return f"http://{host}"

        def _guard(self) -> bool:
            """Trả False nếu đã trả lời (lỗi giả lập / chưa xác thực)."""
            if self.path.startswith("/__mock__"):
                return True
            if cam.drop_next > 0:
                with cam.lock:
                    cam.drop_next -= 1
                # Đóng kết nối không trả lời — mô phỏng mất mạng.
                self.close_connection = True
                try:
                    self.connection.shutdown(2)
                except Exception:
                    pass
                return False
            if digest and not digest.verify(self.command, self.headers.get("Authorization")):
                self._send(401, {"message": "Unauthorized"},
                           extra={"WWW-Authenticate": digest.challenge()})
                return False
            return True

        # ---- định tuyến ----
        def do_GET(self):
            if not self._guard():
                return
            u = urlparse(self.path)
            q = {k: v[0] for k, v in parse_qs(u.query).items()}
            p = u.path.rstrip("/") or "/"

            if p == "/__mock__/stats":
                return self._send(200, dict(cam.stats, files=len(cam.files), liveview=cam.liveview_size))
            if p == "/ccapi":
                return self._send(200, api_table(self._base(), cam.events_enabled))
            if p == "/ccapi/ver100/deviceinformation":
                return self._send(200, {
                    "manufacturer": "SangCamera MOCK (khong phai Canon)",
                    "productname": "MOCK EOS R6 Mark II (MO PHONG)",
                    "guid": "00000000-0000-0000-0000-00000000M0CK",
                    "serialnumber": "MOCK000000",
                    "macaddress": "00:00:00:00:00:00",
                    "firmwareversion": "1.7.0-mock",
                })
            if p == "/ccapi/ver100/devicestatus/battery":
                return self._send(200, {"name": "LP-E6NH", "kind": "battery", "level": "full", "quality": "good"})
            if p == "/ccapi/ver100/devicestatus/storage":
                return self._send(200, {"storagelist": [{
                    "name": STORAGE, "url": self._base() + f"/ccapi/ver110/contents/{STORAGE}",
                    "path": f"/ccapi/ver110/contents/{STORAGE}", "accesscapability": "readwrite",
                    "maxsize": 64000000000, "spacesize": 50000000000, "contentsnumber": len(cam.files)}]})
            if p == "/ccapi/ver100/shooting/liveview/flip":
                cam.stats["flip_gets"] += 1
                if cam.busy:
                    return self._err(503, "Device busy")
                if cam.liveview_size == "off":
                    return self._err(503, "Live view not started")
                sz = (640, 427) if cam.liveview_size == "small" else (960, 640)
                return self._send(200, make_jpeg(datetime.now().strftime("LIVE %H:%M:%S.%f")[:-3], sz),
                                  ctype="image/jpeg")
            if p == "/ccapi/ver100/event/polling" and cam.events_enabled:
                with cam.lock:
                    if not cam.first_poll_done:
                        cam.first_poll_done = True
                        added = []
                        cam.pending_added.clear()
                        body = {"iso": cam.settings["iso"], "av": cam.settings["av"],
                                "tv": cam.settings["tv"], "wb": cam.settings["wb"]}
                    else:
                        added, cam.pending_added = cam.pending_added, []
                        body = {}
                if added:
                    body["addedcontents"] = added
                return self._send(200, body)
            m = re.fullmatch(r"/ccapi/ver100/shooting/settings/(iso|av|tv|wb)", p)
            if m:
                return self._send(200, cam.settings[m.group(1)])
            m = re.fullmatch(r"/ccapi/(ver100|ver110)/contents(?:/(.*))?", p)
            if m:
                return self._contents(m.group(1), m.group(2) or "", q)
            return self._err(404, "Not found")

        def _contents(self, ver, rest, q):
            parts = [x for x in rest.split("/") if x]
            prefix = f"/ccapi/{ver}/contents"
            if len(parts) == 0:
                return self._send(200, {"path": [f"{prefix}/{STORAGE}"]})
            if parts[0] != STORAGE:
                return self._err(404, "Not found")
            if len(parts) == 1:
                return self._send(200, {"path": [f"{prefix}/{STORAGE}/{FOLDER}"]})
            if parts[1] != FOLDER:
                return self._err(404, "Not found")
            with cam.lock:
                files = list(cam.files)
            if len(parts) == 2:
                if q.get("type"):
                    want = q["type"].lower()
                    files = [f for f in files if (want == "jpeg" and f.endswith(".JPG")) or
                             (want == "cr3" and f.endswith(".CR3"))]
                if q.get("kind") == "number":
                    pages = max(1, (len(files) + PAGE_SIZE - 1) // PAGE_SIZE)
                    return self._send(200, {"contentsnumber": len(files), "pagenumber": pages})
                page = int(q.get("page", "1"))
                chunk = files[(page - 1) * PAGE_SIZE: page * PAGE_SIZE]
                return self._send(200, {"path": [f"{prefix}/{STORAGE}/{FOLDER}/{f}" for f in chunk]})
            name = parts[2]
            if name not in files:
                return self._err(404, "Not found")
            if cam.busy:
                return self._err(503, "Device busy")
            kind = q.get("kind", "original")
            cam.stats["downloads"] += 1
            if kind == "info":
                return self._send(200, {"filesize": 1234567, "protect": "disable", "rating": "off",
                                        "lastmodifieddate": datetime.now().strftime("%a, %d %b %Y %H:%M:%S")})
            if name.endswith(".CR3") and kind == "original":
                return self._send(200, b"MOCK-CR3-NOT-A-REAL-RAW", ctype="application/octet-stream")
            size = {"thumbnail": (160, 107), "display": (1620, 1080), "embedded": (1620, 1080),
                    "original": (2400, 1600)}.get(kind)
            if size is None:
                return self._err(400, "Invalid parameter")
            return self._send(200, make_jpeg(f"{name} [{kind}]", size), ctype="image/jpeg")

        def do_POST(self):
            if not self._guard():
                return
            p = urlparse(self.path).path.rstrip("/")
            body = self._body()
            if body is None:
                return self._err(400, "Invalid JSON")
            if p == "/__mock__/control":
                with cam.lock:
                    if "busy" in body:
                        cam.busy = bool(body["busy"])
                    if "drop_next" in body:
                        cam.drop_next = int(body["drop_next"])
                    if "shutter_hang_seconds" in body:
                        cam.shutter_hang_seconds = float(body["shutter_hang_seconds"])
                return self._send(200, {"ok": True})
            if p == "/__mock__/hardware_shutter":
                return self._send(200, {"added": cam.shoot()})
            if p == "/ccapi/ver100/shooting/control/shutterbutton":
                cam.stats["shutter_posts"] += 1
                if not isinstance(body.get("af"), bool):
                    return self._err(400, "Invalid parameter")
                if cam.busy:
                    return self._err(503, "Device busy")
                if cam.shutter_hang_seconds:
                    # Máy đã chụp nhưng phản hồi bị trễ — để kiểm thử chống chụp trùng.
                    cam.shoot()
                    time.sleep(cam.shutter_hang_seconds)
                    return self._send(200, {})
                cam.shoot()
                return self._send(200, {})
            if p == "/ccapi/ver100/shooting/liveview":
                cam.stats["liveview_posts"] += 1
                size = body.get("liveviewsize")
                if size not in ("off", "small", "medium"):
                    return self._err(400, "Invalid parameter")
                cam.liveview_size = size
                return self._send(200, {})
            return self._err(404, "Not found")

        def do_PUT(self):
            if not self._guard():
                return
            p = urlparse(self.path).path.rstrip("/")
            body = self._body() or {}
            m = re.fullmatch(r"/ccapi/ver100/shooting/settings/(iso|av|tv|wb)", p)
            if m:
                s = cam.settings[m.group(1)]
                if body.get("value") not in s["ability"]:
                    return self._err(400, "Invalid parameter")
                if cam.busy:
                    return self._err(503, "Device busy")
                s["value"] = body["value"]
                return self._send(200, {"value": s["value"]})
            return self._err(404, "Not found")

        def do_DELETE(self):
            # Mô phỏng không hỗ trợ xoá — ứng dụng cũng không bao giờ gọi xoá.
            self._err(405, "Method not allowed")

    return Handler


def build_server(host="0.0.0.0", port=8080, auth="none", user="sang", password="1234",
                 events=True, raw_plus_jpeg=False):
    cam = MockCamera(events_enabled=events, raw_plus_jpeg=raw_plus_jpeg)
    digest = DigestState(user, password) if auth == "digest" else None
    srv = ThreadingHTTPServer((host, port), make_handler(cam, digest))
    srv.daemon_threads = True
    return srv, cam


def main():
    ap = argparse.ArgumentParser(description="Máy chủ CCAPI MÔ PHỎNG (không phải máy ảnh thật)")
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8080)
    ap.add_argument("--auth", choices=["none", "digest"], default="none")
    ap.add_argument("--user", default="sang")
    ap.add_argument("--password", default="1234")
    ap.add_argument("--no-events", action="store_true", help="bỏ event/polling khỏi bảng API")
    ap.add_argument("--raw-plus-jpeg", action="store_true", help="mỗi lần chụp tạo CR3 + JPG")
    a = ap.parse_args()
    srv, _ = build_server(a.host, a.port, a.auth, a.user, a.password, not a.no_events, a.raw_plus_jpeg)
    print(f"[MÔ PHỎNG] CCAPI giả lập tại http://{a.host}:{a.port}/ccapi  (auth={a.auth})")
    print("Đây KHÔNG phải máy ảnh thật. Ctrl+C để dừng.")
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
