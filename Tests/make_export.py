"""Builds a fake Google Authenticator export and the codes it should give.
Written separately from the Swift code (own protobuf writer, own TOTP) so the two check each other."""
import base64, hashlib, hmac, struct, sys, urllib.parse

def varint(n):
    out = b""
    while True:
        n, low = n >> 7, n & 0x7F
        out += bytes([low | (0x80 if n else 0)])
        if not n: return out
num = lambda f, n: varint(f << 3) + varint(n)
blob = lambda f, b: varint(f << 3 | 2) + varint(len(b)) + b

def totp(secret, t, algo, digits):
    mac = hmac.new(secret, struct.pack(">Q", t // 30), algo).digest()
    o = mac[-1] & 15
    return str((struct.unpack(">I", mac[o:o + 4])[0] & 0x7FFFFFFF) % 10 ** digits).zfill(digits)

T = 1798640000
# secret, label, issuer, algorithm, digits, type (1 = counter, 2 = time), shown issuer, shown name
rows = [
    (b"test-secret-number-1", "GitHub:octo@example.com", "GitHub", 1, 1, 2, "GitHub", "octo@example.com"),
    (b"\x00\xff\xfe\x80\x81bin", "me@example.com", "Google", 0, 0, 2, "Google", "me@example.com"),
    (b"sha256-secret-abcdefghijklmnopqr", "Банк:Матвей", "", 2, 2, 2, "Банк", "Матвей"),
    (b"sha512-secret", "no issuer here", "", 3, 1, 2, "", "no issuer here"),
    (b"counter-secret", "Old:token", "Old", 1, 1, 1, None, None),
]
payload, lines = b"", []
for secret, label, issuer, algo, digits, kind, want_issuer, want_name in rows:
    payload += blob(1, blob(1, secret) + blob(2, label.encode()) + blob(3, issuer.encode())
                    + num(4, algo) + num(5, digits) + num(6, kind) + blob(8, b"future-field"))
    if want_issuer is not None:
        h = {2: hashlib.sha256, 3: hashlib.sha512}.get(algo, hashlib.sha1)
        lines.append(f"{want_issuer}|{want_name}|{totp(secret, T, h, 8 if digits == 2 else 6)}")
payload += num(2, 1) + num(3, 3) + num(4, 1) + num(5, 777)
link = "otpauth-migration://offline?data=" + urllib.parse.quote(base64.b64encode(payload).decode(), safe="")
open(sys.argv[1], "w").write("\n".join([link, str(T), *lines]))
