"""Derives a backup's key without any of the Swift code, and opens it if the cryptography package is there."""
import base64, hashlib, json, sys

file = json.load(open(sys.argv[1]))
assert file["format"] == "Dozelock backup" and file["rounds"] == 600000 and len(base64.b64decode(file["salt"])) == 16
key = hashlib.pbkdf2_hmac("sha256", "pässword 🔒".encode(), base64.b64decode(file["salt"]), file["rounds"])
try:
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
except ImportError:
    print("  skip  opening a backup from Python (pip install cryptography)")
    sys.exit()
sealed = base64.b64decode(file["sealed"])
contents = json.loads(AESGCM(key).decrypt(sealed[:12], sealed[12:], None))
assert [a["issuer"] for a in contents["accounts"]] == ["GitHub", "Банк"]
print("  ok    Python opens the same backup")
