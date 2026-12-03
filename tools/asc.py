"""Tiny App Store Connect API client (ES256 JWT signed with the openssl CLI).

Credentials come from env vars: ASC_P8 (path to AuthKey_XXXX.p8), ASC_KEY_ID,
ASC_ISSUER_ID. The private key is never printed.
"""
import base64
import json
import os
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request

BASE = "https://api.appstoreconnect.apple.com"


def _b64u(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def _der_to_raw(sig: bytes) -> bytes:
    i = 2
    rlen = sig[i + 1]
    r = sig[i + 2:i + 2 + rlen]
    i += 2 + rlen
    slen = sig[i + 1]
    s = sig[i + 2:i + 2 + slen]
    return r.lstrip(b"\x00").rjust(32, b"\x00") + s.lstrip(b"\x00").rjust(32, b"\x00")


def token() -> str:
    now = int(time.time())
    header = _b64u(json.dumps({"alg": "ES256", "kid": os.environ["ASC_KEY_ID"], "typ": "JWT"}).encode())
    payload = _b64u(json.dumps({"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 900,
                                "aud": "appstoreconnect-v1"}).encode())
    msg = f"{header}.{payload}".encode()
    der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", os.environ["ASC_P8"]],
                         input=msg, capture_output=True, check=True).stdout
    return f"{header}.{payload}.{_b64u(_der_to_raw(der))}"


_TOKEN = None


def call(method, path, body=None, params=None, raw=None, headers=None, absolute=False):
    global _TOKEN
    if _TOKEN is None:
        _TOKEN = token()
    url = path if absolute else BASE + path
    if params:
        url += "?" + urllib.parse.urlencode(params)
    data = raw if raw is not None else (json.dumps(body).encode() if body is not None else None)
    h = {} if absolute else {"Authorization": f"Bearer {_TOKEN}"}
    if body is not None:
        h["Content-Type"] = "application/json"
    h.update(headers or {})
    req = urllib.request.Request(url, data=data, method=method, headers=h)
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            text = r.read()
            return json.loads(text) if text else {}
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")
        raise RuntimeError(f"{method} {path} -> HTTP {e.code}: {detail[:1500]}") from None


def get(path, **params):
    return call("GET", path, params=params or None)


def patch(path, body):
    return call("PATCH", path, body=body)


def post(path, body):
    return call("POST", path, body=body)
