"""Gets version 6.1.1 of Radio Kahol Yavan ready in App Store Connect, for the iPhone/iPad and for Apple TV,
with the App Store Connect API key only (like tool/apple_signing.py).

  --prepare   makes the version on both platforms if missing (the Apple TV one also adds Apple TV to the app),
              writes "what's new", copies the texts to the Apple TV version, uploads the Apple TV screenshots
              given in TV_SHOTS (a folder), and attaches the uploaded build of each platform once Apple has
              processed it. Changes nothing that is already right.
  --submit    sends both versions to Apple's review (then to the App Store, when Apple approves).

Environment: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8, VERSION, BUILD_NUMBER, TV_SHOTS (optional).
"""
import hashlib
import os
import pathlib
import sys
import time

import requests

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from apple_signing import token  # noqa: E402

API = "https://api.appstoreconnect.apple.com/v1/"
APP = "1585558940"
LOCALE = "he"
WHATS_NEW = os.environ.get("WHATS_NEW") or """חדש: ארבעת ערוצי כחול יוון מתחת לנגן: קלאסיקות, להיטים, מיקסים ושירי אהבה, עם השיר שמתנגן בכל ערוץ
הורדת פרקים ופלייליסטים להאזנה בלי אינטרנט ובמצב טיסה
הנגן חוזר לנגן אחרי שיחה או אחרי אפליקציה אחרת שהשמיעה צליל"""


def die(msg):
    print(f"::error::{msg}")
    sys.exit(1)


def call(method, path, body=None, ok_conflict=False, **params):
    r = requests.request(method, API + path if not path.startswith("http") else path, json=body, params=params,
                         headers={"Authorization": f"Bearer {token()}"}, timeout=60)
    if r.status_code >= 400:
        errs = r.json().get("errors", []) if r.content else []
        text = "; ".join((e.get("detail") or e.get("title", "")) for e in errs)
        import json as _j
        print(_j.dumps(errs, ensure_ascii=False)[:4000])
        for e in errs:
            for k, more in (e.get("meta", {}).get("associatedErrors") or {}).items():
                for m in more:
                    print(f"::error::{m.get('code', '')}: {m.get('detail') or m.get('title', '')}")
        if ok_conflict and r.status_code == 409:
            print(f"::warning::{method} {path}: {text}")
            return {}
        die(f"Apple refused {method} {path} ({r.status_code}): {text}")
    return r.json() if r.content else {}


def rel(type_, id_):
    return {"data": {"type": type_, "id": id_}}


def version(platform, number):
    vs = call("GET", f"apps/{APP}/appStoreVersions", **{"filter[platform]": platform, "limit": 50})["data"]
    for v in vs:
        if v["attributes"]["versionString"] == number:
            return v
    editable = [v for v in vs if v["attributes"]["appStoreState"] in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED")]
    if editable:
        v = editable[0]
        return call("PATCH", f"appStoreVersions/{v['id']}", {"data": {"type": "appStoreVersions", "id": v["id"], "attributes": {"versionString": number}}})["data"]
    return call("POST", "appStoreVersions", {"data": {"type": "appStoreVersions",
                "attributes": {"platform": platform, "versionString": number},
                "relationships": {"app": rel("apps", APP)}}})["data"]


def localization(v, copy_from=None):
    locs = call("GET", f"appStoreVersions/{v['id']}/appStoreVersionLocalizations")["data"]
    loc = next((l for l in locs if l["attributes"]["locale"].startswith(LOCALE)), None)
    attrs = {}
    if copy_from:
        for k in ("description", "keywords", "supportUrl", "marketingUrl", "promotionalText"):
            if copy_from["attributes"].get(k) and not (loc and loc["attributes"].get(k)):
                attrs[k] = copy_from["attributes"][k]
    if loc is None:
        locale = copy_from["attributes"]["locale"] if copy_from else "he"
        loc = call("POST", "appStoreVersionLocalizations", {"data": {"type": "appStoreVersionLocalizations",
                   "attributes": {"locale": locale, **attrs}, "relationships": {"appStoreVersion": rel("appStoreVersions", v["id"])}}})["data"]
        attrs = {}
    # "What's new" is not allowed on an app's first version for a platform.
    if v["attributes"]["platform"] == "IOS" and loc["attributes"].get("whatsNew") != WHATS_NEW:
        attrs["whatsNew"] = WHATS_NEW
    if attrs:
        loc = call("PATCH", f"appStoreVersionLocalizations/{loc['id']}", {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": attrs}})["data"]
    return loc


def tv_screenshots(loc, folder):
    shots = sorted(pathlib.Path(folder).glob("*.png")) if folder else []
    if not shots:
        print("::warning::No Apple TV screenshots given.")
        return
    sets = call("GET", f"appStoreVersionLocalizations/{loc['id']}/appScreenshotSets")["data"]
    s = next((x for x in sets if x["attributes"]["screenshotDisplayType"] == "APP_APPLE_TV"), None)
    if s is None:
        s = call("POST", "appScreenshotSets", {"data": {"type": "appScreenshotSets", "attributes": {"screenshotDisplayType": "APP_APPLE_TV"},
                 "relationships": {"appStoreVersionLocalization": rel("appStoreVersionLocalizations", loc["id"])}}})["data"]
    for old in call("GET", f"appScreenshotSets/{s['id']}/appScreenshots")["data"]:
        call("DELETE", f"appScreenshots/{old['id']}")
    for f in shots:
        raw = f.read_bytes()
        a = call("POST", "appScreenshots", {"data": {"type": "appScreenshots", "attributes": {"fileName": f.name, "fileSize": len(raw)},
                 "relationships": {"appScreenshotSet": rel("appScreenshotSets", s["id"])}}})["data"]
        for op in a["attributes"]["uploadOperations"]:
            part = raw[op["offset"]:op["offset"] + op["length"]]
            requests.request(op["method"], op["url"], data=part, headers={h["name"]: h["value"] for h in op["requestHeaders"]}, timeout=120).raise_for_status()
        call("PATCH", f"appScreenshots/{a['id']}", {"data": {"type": "appScreenshots", "id": a["id"],
             "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(raw).hexdigest()}}})
        print(f"Apple TV screenshot {f.name} uploaded.")


def screenshots(loc, folder, kind):
    # A white page (the app not drawn yet) compresses to a small file: keep the screenshot already there instead.
    shots = [f for f in sorted(pathlib.Path(folder).glob("*.png")) if f.stat().st_size > 600_000] if folder else []
    if not shots:
        print(f"::warning::No usable {kind} screenshot given; the one in App Store Connect stays.")
        return
    sets = call("GET", f"appStoreVersionLocalizations/{loc['id']}/appScreenshotSets")["data"]
    s = next((x for x in sets if x["attributes"]["screenshotDisplayType"] == kind), None)
    if s is None:
        s = call("POST", "appScreenshotSets", {"data": {"type": "appScreenshotSets", "attributes": {"screenshotDisplayType": kind},
                 "relationships": {"appStoreVersionLocalization": rel("appStoreVersionLocalizations", loc["id"])}}})["data"]
    for old in call("GET", f"appScreenshotSets/{s['id']}/appScreenshots")["data"]:
        call("DELETE", f"appScreenshots/{old['id']}")
    for f in shots:
        raw = f.read_bytes()
        a = call("POST", "appScreenshots", {"data": {"type": "appScreenshots", "attributes": {"fileName": f.name, "fileSize": len(raw)},
                 "relationships": {"appScreenshotSet": rel("appScreenshotSets", s["id"])}}})["data"]
        for op in a["attributes"]["uploadOperations"]:
            part = raw[op["offset"]:op["offset"] + op["length"]]
            requests.request(op["method"], op["url"], data=part, headers={h["name"]: h["value"] for h in op["requestHeaders"]}, timeout=120).raise_for_status()
        call("PATCH", f"appScreenshots/{a['id']}", {"data": {"type": "appScreenshots", "id": a["id"],
             "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(raw).hexdigest()}}})
        print(f"{kind} screenshot {f.name} uploaded.")


def app_info():
    """What Apple now asks before a review: the Apple TV privacy text and the new age-rating question."""
    infos = call("GET", f"apps/{APP}/appInfos")["data"]
    info = next((i for i in infos if i["attributes"].get("appStoreState") in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", None)), infos[0])
    for loc in call("GET", f"appInfos/{info['id']}/appInfoLocalizations")["data"]:
        a = loc["attributes"]
        if not a.get("privacyPolicyText"):
            url = a.get("privacyPolicyUrl") or "https://leylotyavan.co.il/"
            call("PATCH", f"appInfoLocalizations/{loc['id']}", {"data": {"type": "appInfoLocalizations", "id": loc["id"], "attributes": {
                "privacyPolicyText": f"מדיניות הפרטיות של רדיו כחול יוון נמצאת באתר: {url}"}}})
            print(f"Privacy text set ({a.get('locale')}).")
    rating = call("GET", f"appInfos/{info['id']}/ageRatingDeclaration")["data"]
    if rating["attributes"].get("socialMedia") is None:
        call("PATCH", f"ageRatingDeclarations/{rating['id']}", {"data": {"type": "ageRatingDeclarations", "id": rating["id"], "attributes": {"socialMedia": False}}})
        print("Age rating: not a social network.")


def attach_build(v, platform, number):
    for _ in range(60):
        builds = call("GET", "builds", **{"filter[app]": APP, "filter[version]": number, "filter[preReleaseVersion.platform]": platform,
                                         "filter[preReleaseVersion.version]": v["attributes"]["versionString"]})["data"]
        if builds and builds[0]["attributes"]["processingState"] == "VALID":
            b = builds[0]
            if b["attributes"].get("usesNonExemptEncryption") is None:
                call("PATCH", f"builds/{b['id']}", {"data": {"type": "builds", "id": b["id"], "attributes": {"usesNonExemptEncryption": False}}})
            call("PATCH", f"appStoreVersions/{v['id']}/relationships/build", rel("builds", b["id"]))
            print(f"{platform}: build {number} attached to {v['attributes']['versionString']}.")
            return True
        state = builds[0]["attributes"]["processingState"] if builds else "not there yet"
        print(f"{platform}: build {number} {state}, waiting…")
        time.sleep(30)
    print(f"::warning::{platform}: build {number} was not processed in time.")
    return False


def submit(v, platform):
    open_ = [x for x in call("GET", "reviewSubmissions", **{"filter[app]": APP, "filter[platform]": platform})["data"]
             if x["attributes"]["state"] in ("READY_FOR_REVIEW", "UNRESOLVED_ISSUES")]
    sub = open_[0] if open_ else call("POST", "reviewSubmissions", {"data": {"type": "reviewSubmissions", "attributes": {"platform": platform},
               "relationships": {"app": rel("apps", APP)}}})["data"]
    items = call("GET", f"reviewSubmissions/{sub['id']}/items")["data"]
    if not items:
        call("POST", "reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems",
             "relationships": {"reviewSubmission": rel("reviewSubmissions", sub["id"]), "appStoreVersion": rel("appStoreVersions", v["id"])}}})
    call("PATCH", f"reviewSubmissions/{sub['id']}", {"data": {"type": "reviewSubmissions", "id": sub["id"], "attributes": {"submitted": True}}})
    print(f"{platform}: version {v['attributes']['versionString']} sent to Apple's review.")


def withdraw(platform):
    """Takes a version back from Apple's review (it can be sent again), and waits until it can be edited."""
    for x in call("GET", "reviewSubmissions", **{"filter[app]": APP, "filter[platform]": platform})["data"]:
        if x["attributes"]["state"] in ("WAITING_FOR_REVIEW", "IN_REVIEW"):
            call("PATCH", f"reviewSubmissions/{x['id']}", {"data": {"type": "reviewSubmissions", "id": x["id"], "attributes": {"canceled": True}}})
            print(f"{platform}: taken back from review.")
    for _ in range(60):
        v = version(platform, os.environ["VERSION"])
        if v["attributes"]["appStoreState"] in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"):
            return v
        time.sleep(10)
    die(f"{platform}: the version did not come back from review.")


def main():
    if "--replace-ipad" in sys.argv:
        if not list(pathlib.Path(os.environ["IPAD_SHOTS"]).glob("*.png")):
            die("No iPad screenshot.")
        ios = withdraw("IOS")
        screenshots(localization(ios), os.environ["IPAD_SHOTS"], "APP_IPAD_PRO_3GEN_129")
        submit(ios, "IOS")
        return
    number, build = os.environ["VERSION"], os.environ.get("BUILD_NUMBER", "")
    platforms = os.environ.get("PLATFORMS", "IOS,TV_OS")
    if "TV_OS" not in platforms:
        # The iPhone/iPad only: Apple TV keeps its own version (maybe still in review).
        ios = version("IOS", number)
        print(f"Versions: iPhone {number} {ios['attributes']['appStoreState']}.")
        if "--prepare" in sys.argv:
            localization(ios)
            if build:
                attach_build(ios, "IOS", build)
        if "--submit" in sys.argv:
            screenshots(localization(ios), os.environ.get("IPAD_SHOTS"), "APP_IPAD_PRO_3GEN_129")
            submit(ios, "IOS")
        return
    ios = version("IOS", number)
    tv = version("TV_OS", number)
    print(f"Versions: iPhone {ios['attributes']['appStoreState']}, Apple TV {tv['attributes']['appStoreState']}.")
    if "--prepare" in sys.argv:
        ios_loc = localization(ios)
        tv_loc = localization(tv, copy_from=ios_loc)
        tv_screenshots(tv_loc, os.environ.get("TV_SHOTS"))
        if build:
            attach_build(ios, "IOS", build)
            attach_build(tv, "TV_OS", build)
    if "--submit" in sys.argv:
        app_info()
        screenshots(localization(ios), os.environ.get("IPAD_SHOTS"), "APP_IPAD_PRO_3GEN_129")
        submit(ios, "IOS")
        submit(tv, "TV_OS")


if __name__ == "__main__":
    main()
