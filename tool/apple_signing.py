"""Gets the iPhone/iPad app and the Apple TV app ready to be signed, with an App Store Connect API key only.

Based on the Leylot Yavan app's tool/ios_signing.py. Radio Kahol Yavan is on the App Store (id1585558940,
com.chagil.kaholYavanRadioApp); the iPhone and the Apple TV app share that identifier, so they are one app there.
Gets the distribution certificate for our own private key and an App Store profile for each platform, installs them
on the build machine, writes the signing details into the iPhone Xcode project and an ExportOptions plist for each,
and gives the Apple TV build its profile and team through $GITHUB_ENV. Safe to run on every build.

Environment: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 (the .p8 file's text).

Our signing key is made here on the first build and kept in SIGNING_KEY_FILE, encrypted with a key made from the .p8,
so the .p8 is the only secret to look after. A new .p8 means a new signing key and certificate (Apple allows a few).
"""
import base64
import os
import pathlib
import plistlib
import re
import subprocess
import sys
import time

import jwt
import requests
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.fernet import Fernet, InvalidToken
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from cryptography.x509.oid import NameOID

BUNDLE = "com.chagil.kaholYavanRadioApp"
API = "https://api.appstoreconnect.apple.com/v1/"


def die(msg):
    print(f"::error::{msg}")
    sys.exit(1)


def api_key():
    """The .p8 text. Pasting can lose its line breaks or its BEGIN/END lines; the key between them is what counts."""
    pasted = os.environ["ASC_KEY_P8"]
    body = re.sub(r"-----[^-]*-----|\\n|[\s\"']", "", pasted)
    pem = "-----BEGIN PRIVATE KEY-----\n" + "\n".join(re.findall(".{1,64}", body)) + "\n-----END PRIVATE KEY-----\n"
    try:
        serialization.load_pem_private_key(pem.encode(), None)
    except ValueError:
        # Says what kind of text it is, never the text itself.
        die(f"ASC_KEY_P8 is not the key. It has {len(pasted.strip())} characters in {len(pasted.split(chr(10)))} lines, "
            f"BEGIN line: {'BEGIN PRIVATE KEY' in pasted}. The .p8 file has about 257 characters in 6 lines, starting with -----BEGIN PRIVATE KEY-----.")
    return pem


def token():
    now = int(time.time())
    return jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"].strip(), "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"},
        api_key(),
        algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"].strip()},
    )


def call(method, path, body=None, **params):
    r = requests.request(method, API + path, json=body, params=params, headers={"Authorization": f"Bearer {token()}"}, timeout=60)
    if r.status_code >= 400:
        errors = "; ".join(e.get("detail") or e.get("title", "") for e in r.json().get("errors", [])) if r.content else ""
        die(f"Apple refused {method} {path} ({r.status_code}): {errors}")
    return r.json() if r.content else {}


def data(type_, attributes=None, **relations):
    d = {"type": type_}
    if attributes:
        d["attributes"] = attributes
    if relations:
        d["relationships"] = {k: {"data": v} for k, v in relations.items()}
    return {"data": d}


def spki(key):
    return key.public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo)


def bundle_id():
    # The filter also matches longer identifiers, so compare exactly.
    for b in call("GET", "bundleIds", **{"filter[identifier]": BUNDLE, "limit": 200})["data"]:
        if b["attributes"]["identifier"] == BUNDLE:
            found = b["id"]
            break
    else:
        found = call("POST", "bundleIds", data("bundleIds", {"identifier": BUNDLE, "name": "Radio Kahol Yavan", "platform": "IOS"}))["data"]["id"]
    return found


def certificate(key):
    for c in call("GET", "certificates", **{"filter[certificateType]": "DISTRIBUTION", "limit": 200})["data"]:
        der = base64.b64decode(c["attributes"]["certificateContent"])
        if spki(x509.load_der_x509_certificate(der).public_key()) == spki(key.public_key()):
            return c["id"], der
    csr = (
        x509.CertificateSigningRequestBuilder()
        .subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "Kahol Yavan Radio")]))
        .sign(key, hashes.SHA256())
        .public_bytes(serialization.Encoding.PEM)
        .decode()
    )
    c = call("POST", "certificates", data("certificates", {"certificateType": "DISTRIBUTION", "csrContent": csr}))["data"]
    return c["id"], base64.b64decode(c["attributes"]["certificateContent"])


def profile(bundle, cert, kind):
    name = f"Kahol Yavan {kind} App Store {cert}"
    for p in call("GET", "profiles", **{"filter[name]": name, "limit": 200})["data"]:
        if p["attributes"]["name"] != name:
            continue
        if p["attributes"]["profileState"] == "ACTIVE":
            return name, base64.b64decode(p["attributes"]["profileContent"])
        call("DELETE", f"profiles/{p['id']}")
    p = call("POST", "profiles", data("profiles", {"name": name, "profileType": f"{kind}_APP_STORE"},
             bundleId={"type": "bundleIds", "id": bundle}, certificates=[{"type": "certificates", "id": cert}]))["data"]
    return name, base64.b64decode(p["attributes"]["profileContent"])


def profile_info(raw):
    return plistlib.loads(raw[raw.index(b"<?xml"):raw.index(b"</plist>") + 8])


def project_signing(text, team, name):
    """Only the app itself is signed with the profile: the packages it uses must not get one."""
    add = (
        f"PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE};\n"
        "\t\t\t\tCODE_SIGN_STYLE = Manual;\n"
        f"\t\t\t\tDEVELOPMENT_TEAM = {team};\n"
        f'\t\t\t\tPROVISIONING_PROFILE_SPECIFIER = "{name}";\n'
        '\t\t\t\t"CODE_SIGN_IDENTITY[sdk=iphoneos*]" = "Apple Distribution";'
    )
    text, n = re.subn(rf"PRODUCT_BUNDLE_IDENTIFIER = {re.escape(BUNDLE)};", lambda _: add, text)
    if n != 3:
        die(f"Expected 3 signing places in the Xcode project, found {n}.")
    return text


def install(key, cert, raw, uuid):
    tmp = pathlib.Path(os.environ["RUNNER_TEMP"])
    chain, pw = str(tmp / "ios.keychain-db"), base64.b16encode(os.urandom(16)).decode()
    (tmp / "k.pem").write_bytes(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.TraditionalOpenSSL, serialization.NoEncryption()))
    (tmp / "c.pem").write_bytes(x509.load_der_x509_certificate(cert).public_bytes(serialization.Encoding.PEM))
    run = lambda *a: subprocess.run(a, check=True, stdout=subprocess.DEVNULL)
    # Apple's own openssl: the keychain cannot open files from newer ones.
    run("/usr/bin/openssl", "pkcs12", "-export", "-inkey", str(tmp / "k.pem"), "-in", str(tmp / "c.pem"), "-out", str(tmp / "d.p12"), "-passout", f"pass:{pw}")
    run("security", "create-keychain", "-p", pw, chain)
    run("security", "set-keychain-settings", "-lut", "21600", chain)
    run("security", "unlock-keychain", "-p", pw, chain)
    run("security", "import", str(tmp / "d.p12"), "-P", pw, "-f", "pkcs12", "-k", chain, "-T", "/usr/bin/codesign", "-T", "/usr/bin/security")
    run("security", "set-key-partition-list", "-S", "apple-tool:,apple:", "-s", "-k", pw, chain)
    run("security", "list-keychains", "-d", "user", "-s", chain, "login.keychain-db")
    for f in ("k.pem", "c.pem", "d.p12"):
        (tmp / f).unlink()
    for d in ("Library/Developer/Xcode/UserData/Provisioning Profiles", "Library/MobileDevice/Provisioning Profiles"):
        folder = pathlib.Path.home() / d
        folder.mkdir(parents=True, exist_ok=True)
        (folder / f"{uuid}.mobileprovision").write_bytes(raw)


def install_profile(raw, uuid):
    for d in ("Library/Developer/Xcode/UserData/Provisioning Profiles", "Library/MobileDevice/Provisioning Profiles"):
        folder = pathlib.Path.home() / d
        folder.mkdir(parents=True, exist_ok=True)
        (folder / f"{uuid}.mobileprovision").write_bytes(raw)


def signing_key(path):
    secret = "".join(api_key().split()).encode()
    box = Fernet(base64.urlsafe_b64encode(HKDF(hashes.SHA256(), 32, None, b"kahol yavan apple signing key").derive(secret)))
    if path.exists():
        try:
            return serialization.load_pem_private_key(box.decrypt(path.read_bytes()), None)
        except InvalidToken:
            print("::warning::The App Store Connect key changed: making a new signing key.")
    key = rsa.generate_private_key(65537, 2048)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(box.encrypt(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption())))
    return key


def main():
    if "--check" in sys.argv:
        # Reads only: is the key right, and does it open the app we update?
        apps = call("GET", "apps", **{"filter[bundleId]": BUNDLE})["data"]
        if not any(a["attributes"]["bundleId"] == BUNDLE for a in apps):
            die(f"The key works, but this Apple account has no app {BUNDLE}.")
        print("The App Store Connect key works.")
        return
    if "--write-key" in sys.argv:
        # For altool, which reads the key from a file and only in Apple's exact form.
        path = pathlib.Path.home() / ".appstoreconnect/private_keys" / f"AuthKey_{os.environ['ASC_KEY_ID'].strip()}.p8"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.touch(mode=0o600)
        path.write_text(api_key())
        return
    key = signing_key(pathlib.Path(os.environ["SIGNING_KEY_FILE"]))
    bundle = bundle_id()
    cert_id, cert = certificate(key)
    profiles = {kind: profile(bundle, cert_id, kind) for kind in ("IOS", "TVOS")}
    team = None
    for kind, (name, raw) in profiles.items():
        info = profile_info(raw)
        team = info["TeamIdentifier"][0]
        install(key, cert, raw, info["UUID"]) if kind == "IOS" else install_profile(raw, info["UUID"])
        pathlib.Path(f"ExportOptions-{kind.lower()}.plist").write_bytes(plistlib.dumps({
            "method": "app-store-connect", "signingStyle": "manual", "teamID": team, "uploadSymbols": True,
            "signingCertificate": "Apple Distribution", "provisioningProfiles": {BUNDLE: name},
        }))
    pbx = pathlib.Path("ios/Runner.xcodeproj/project.pbxproj")
    pbx.write_text(project_signing(pbx.read_text(), team, profiles["IOS"][0]))
    with open(os.environ["GITHUB_ENV"], "a") as env:
        env.write(f"APPLE_TEAM={team}\nTV_PROFILE={profiles['TVOS'][0]}\n")
    print("Signing is ready.")

if __name__ == "__main__":
    main()
