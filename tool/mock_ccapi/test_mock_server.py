"""Kiểm thử hợp đồng cho máy chủ CCAPI MÔ PHỎNG.

Chạy: python3 -m pytest -q tool/mock_ccapi
Các kiểm thử này chỉ chứng minh máy chủ mô phỏng hoạt động như thiết kế,
KHÔNG chứng minh tương thích với máy ảnh Canon thật.
"""
import hashlib
import json
import os
import re
import secrets
import socket
import sys
import threading
import time
import urllib.error
import urllib.request

import pytest

sys.path.insert(0, os.path.dirname(__file__))
os.environ["MOCK_QUIET"] = "1"
from mock_ccapi_server import build_server  # noqa: E402


def free_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    p = s.getsockname()[1]
    s.close()
    return p


@pytest.fixture
def server(request):
    opts = getattr(request, "param", {})
    port = free_port()
    srv, cam = build_server("127.0.0.1", port, **opts)
    t = threading.Thread(target=srv.serve_forever, daemon=True)
    t.start()
    yield f"http://127.0.0.1:{port}", cam
    srv.shutdown()
    srv.server_close()


def call(base, method, path, body=None, headers=None, timeout=5):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(base + path, data=data, method=method, headers=headers or {})
    if data is not None:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, dict(r.headers), r.read()
    except urllib.error.HTTPError as e:
        return e.code, dict(e.headers), e.read()


def j(b):
    return json.loads(b)


def md5(s):
    return hashlib.md5(s.encode()).hexdigest()


def digest_header(method, uri, user, password, challenge, nc="00000001", cnonce=None):
    p = dict((m.group(1).lower(), m.group(3) if m.group(3) is not None else m.group(2))
             for m in re.finditer(r'(\w+)=("([^"]*)"|[^,\s]+)', challenge[7:]))
    cnonce = cnonce or secrets.token_hex(8)
    ha1 = md5(f"{user}:{p['realm']}:{password}")
    ha2 = md5(f"{method}:{uri}")
    resp = md5(f"{ha1}:{p['nonce']}:{nc}:{cnonce}:auth:{ha2}")
    return (f'Digest username="{user}", realm="{p["realm"]}", nonce="{p["nonce"]}", uri="{uri}", '
            f'qop=auth, nc={nc}, cnonce="{cnonce}", response="{resp}", algorithm=MD5')


def test_rfc2617_vector():
    # Vector chuẩn RFC 2617 — cùng vector dùng trong kiểm thử Dart.
    ha1 = md5("Mufasa:testrealm@host.com:Circle Of Life")
    ha2 = md5("GET:/dir/index.html")
    r = md5(f"{ha1}:dcd98b7102dd2f0e8b11d0f600bfb0c093:00000001:0a4f113b:auth:{ha2}")
    assert r == "6629fae49393a05397450978507c4ef1"


def test_api_table_lists_paths(server):
    base, _ = server
    st, _, b = call(base, "GET", "/ccapi")
    assert st == 200
    t = j(b)
    paths = [e["path"] for e in t["ver100"]]
    assert any(p.endswith("/ccapi/ver100/shooting/control/shutterbutton") for p in paths)
    assert any(p.endswith("/ccapi/ver100/event/polling") for p in paths)


@pytest.mark.parametrize("server", [{"events": False}], indirect=True)
def test_table_without_events(server):
    base, _ = server
    t = j(call(base, "GET", "/ccapi")[2])
    assert not any("event/polling" in e["path"] for e in t["ver100"])
    assert call(base, "GET", "/ccapi/ver100/event/polling")[0] == 404


def test_device_information_is_marked_mock(server):
    base, _ = server
    info = j(call(base, "GET", "/ccapi/ver100/deviceinformation")[2])
    assert "MOCK" in info["productname"]
    assert "Canon" not in info["manufacturer"].split("(")[0]


@pytest.mark.parametrize("server", [{"auth": "digest", "user": "sang", "password": "pw"}], indirect=True)
def test_digest_auth(server):
    base, _ = server
    st, h, _ = call(base, "GET", "/ccapi")
    assert st == 401
    ch = h.get("WWW-Authenticate")
    assert ch.startswith("Digest ")
    bad = digest_header("GET", "/ccapi", "sang", "wrong", ch)
    assert call(base, "GET", "/ccapi", headers={"Authorization": bad})[0] == 401
    good = digest_header("GET", "/ccapi", "sang", "pw", ch)
    assert call(base, "GET", "/ccapi", headers={"Authorization": good})[0] == 200


def test_shutter_creates_event_exactly_once(server):
    base, cam = server
    # Lần poll đầu trả trạng thái, không có addedcontents.
    first = j(call(base, "GET", "/ccapi/ver100/event/polling?continue=off")[2])
    assert "addedcontents" not in first
    assert call(base, "POST", "/ccapi/ver100/shooting/control/shutterbutton", {"af": True})[0] == 200
    ev = j(call(base, "GET", "/ccapi/ver100/event/polling?continue=off")[2])
    assert ev["addedcontents"] == ["/ccapi/ver110/contents/sd1/100CANON/IMG_0004.JPG"]
    ev2 = j(call(base, "GET", "/ccapi/ver100/event/polling?continue=off")[2])
    assert "addedcontents" not in ev2


def test_shutter_requires_af_bool(server):
    base, _ = server
    assert call(base, "POST", "/ccapi/ver100/shooting/control/shutterbutton", {"af": "yes"})[0] == 400


def test_busy_returns_503(server):
    base, cam = server
    call(base, "POST", "/__mock__/control", {"busy": True})
    st, _, b = call(base, "POST", "/ccapi/ver100/shooting/control/shutterbutton", {"af": False})
    assert st == 503 and j(b)["message"] == "Device busy"
    call(base, "POST", "/__mock__/control", {"busy": False})
    assert call(base, "POST", "/ccapi/ver100/shooting/control/shutterbutton", {"af": False})[0] == 200


def test_liveview_on_off(server):
    base, _ = server
    assert call(base, "GET", "/ccapi/ver100/shooting/liveview/flip")[0] == 503
    call(base, "POST", "/ccapi/ver100/shooting/liveview", {"liveviewsize": "small", "cameradisplay": "on"})
    st, h, b = call(base, "GET", "/ccapi/ver100/shooting/liveview/flip")
    assert st == 200 and h["Content-Type"] == "image/jpeg" and b[:2] == b"\xff\xd8"
    call(base, "POST", "/ccapi/ver100/shooting/liveview", {"liveviewsize": "off", "cameradisplay": "on"})
    assert call(base, "GET", "/ccapi/ver100/shooting/liveview/flip")[0] == 503


def test_contents_listing_and_kinds(server):
    base, _ = server
    assert j(call(base, "GET", "/ccapi/ver110/contents")[2])["path"] == ["/ccapi/ver110/contents/sd1"]
    n = j(call(base, "GET", "/ccapi/ver110/contents/sd1/100CANON?kind=number")[2])
    assert n == {"contentsnumber": 3, "pagenumber": 1}
    files = j(call(base, "GET", "/ccapi/ver110/contents/sd1/100CANON?page=1")[2])["path"]
    assert files[-1].endswith("IMG_0003.JPG")
    for kind in ("thumbnail", "display", "original"):
        st, h, b = call(base, "GET", files[0] + f"?kind={kind}")
        assert st == 200 and b[:2] == b"\xff\xd8", kind


@pytest.mark.parametrize("server", [{"raw_plus_jpeg": True}], indirect=True)
def test_raw_plus_jpeg_pairs(server):
    base, _ = server
    call(base, "GET", "/ccapi/ver100/event/polling")
    call(base, "POST", "/__mock__/hardware_shutter", {})
    ev = j(call(base, "GET", "/ccapi/ver100/event/polling")[2])
    names = [p.rsplit("/", 1)[1] for p in ev["addedcontents"]]
    assert names == ["IMG_0004.CR3", "IMG_0004.JPG"]


def test_settings_put_validates_ability(server):
    base, _ = server
    assert call(base, "PUT", "/ccapi/ver100/shooting/settings/iso", {"value": "999"})[0] == 400
    assert call(base, "PUT", "/ccapi/ver100/shooting/settings/iso", {"value": "400"})[0] == 200
    assert j(call(base, "GET", "/ccapi/ver100/shooting/settings/iso")[2])["value"] == "400"


def test_shutter_hang_still_shoots_once(server):
    """Lệnh chụp hết thời gian chờ phía client nhưng máy vẫn chụp — client không được gửi lại."""
    base, cam = server
    call(base, "GET", "/ccapi/ver100/event/polling")
    call(base, "POST", "/__mock__/control", {"shutter_hang_seconds": 1.5})
    with pytest.raises(Exception):
        call(base, "POST", "/ccapi/ver100/shooting/control/shutterbutton", {"af": False}, timeout=0.5)
    time.sleep(1.7)
    ev = j(call(base, "GET", "/ccapi/ver100/event/polling")[2])
    assert len(ev["addedcontents"]) == 1
    assert cam.stats["shutter_posts"] == 1


def test_drop_connection(server):
    base, _ = server
    call(base, "POST", "/__mock__/control", {"drop_next": 1})
    with pytest.raises(Exception):
        call(base, "GET", "/ccapi/ver100/deviceinformation", timeout=2)
    assert call(base, "GET", "/ccapi/ver100/deviceinformation")[0] == 200


def test_delete_is_never_allowed(server):
    base, cam = server
    assert call(base, "DELETE", "/ccapi/ver110/contents/sd1/100CANON/IMG_0001.JPG")[0] == 405
    assert len(cam.files) == 3
