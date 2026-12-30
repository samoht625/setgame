#!/usr/bin/env python3
"""Fill in the App Store listing and submit it for review.

Uses only the public App Store Connect API. Every step reads the current
state first and writes only what differs, so any mode can be run again.

  asc.py fill             fill in the listing; attach the build if it is ready
  asc.py submit           attach the build and submit for review
  asc.py fill-and-submit  both, submitting only when filling had no failures
  asc.py check            validate the committed metadata without network access
"""

import argparse
import base64
import hashlib
import http.client
import json
import os
import re
import struct
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import Counter
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent
API = "https://api.appstoreconnect.apple.com"

# Build 7 predates the App Review readiness changes.
BUILD_FLOOR = 8

EDITABLE = {"PREPARE_FOR_SUBMISSION", "READY_FOR_REVIEW", "DEVELOPER_REJECTED",
            "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
EDITABLE_INFO = {"PREPARE_FOR_SUBMISSION", "READY_FOR_REVIEW", "DEVELOPER_REJECTED", "REJECTED"}
SUBMITTED = {"WAITING_FOR_REVIEW", "IN_REVIEW", "WAITING_FOR_EXPORT_COMPLIANCE", "ACCEPTED",
             "PENDING_APPLE_RELEASE", "PENDING_DEVELOPER_RELEASE", "PROCESSING_FOR_DISTRIBUTION",
             "PROCESSING_FOR_APP_STORE", "READY_FOR_DISTRIBUTION", "READY_FOR_SALE"}

SECRET_FIELDS = {
    "contactEmail": "ASC_REVIEW_EMAIL",
    "contactPhone": "ASC_REVIEW_PHONE",
    "demoAccountName": "ASC_DEMO_EMAIL",
    "demoAccountPassword": "ASC_DEMO_CODE",
}
KEY_VARS = ("ASC_API_KEY_ID", "ASC_API_ISSUER_ID", "ASC_API_KEY_P8_BASE64")
LIMITS = {"name": 30, "subtitle": 30, "promotionalText": 170, "keywords": 100,
          "description": 4000, "notes": 4000}
LEVEL_ALIASES = {"INFREQUENT_OR_MILD": "INFREQUENT", "FREQUENT_OR_INTENSE": "FREQUENT"}
LEGACY_LEVELS = {new: old for old, new in LEVEL_ALIASES.items()}

_secrets = []
_summary = []


# ---------------------------------------------------------------- output

def add_secret(value):
    if value and value not in _secrets:
        _secrets.append(value)
        _secrets.sort(key=len, reverse=True)


def redact(text):
    text = str(text)
    for secret in _secrets:
        text = re.sub(re.escape(secret), "***", text, flags=re.IGNORECASE)
    return text


def log(message, summary=True):
    line = redact(message)
    print(line, flush=True)
    if summary:
        _summary.append(line)


def write_summary():
    path = os.environ.get("GITHUB_STEP_SUMMARY")
    if path and _summary:
        with open(path, "a", encoding="utf-8") as out:
            out.write("## App Store Connect\n\n```text\n" + "\n".join(_summary) + "\n```\n")


class Failure(Exception):
    pass


def unexpected(err):
    """Names where an error happened without putting raw values in public logs."""
    frame = err.__traceback__
    while frame.tb_next:
        frame = frame.tb_next
    return f"unexpected {type(err).__name__} in {frame.tb_frame.f_code.co_name} (line {frame.tb_lineno})"


# ---------------------------------------------------------------- API client

def flatten_errors(errors, parent=""):
    """Yields (code, pointer, detail) for each error and its associated errors."""
    for error in errors or []:
        source = error.get("source") or {}
        where = source.get("pointer") or source.get("parameter") or parent
        yield error.get("code", ""), where, error.get("detail") or error.get("title") or ""
        associated = (error.get("meta") or {}).get("associatedErrors") or {}
        if isinstance(associated, dict):
            for path, nested in associated.items():
                yield from flatten_errors(nested, path)


class ApiError(Failure):
    def __init__(self, status, method, path, errors):
        self.status = status
        self.errors = list(flatten_errors(errors))
        lines = [f"{method} {path.split('?')[0]} returned HTTP {status}"]
        for code, where, detail in self.errors:
            lines.append(f"  - {code}{' at ' + where if where else ''}{': ' + detail if detail else ''}")
        super().__init__("\n".join(lines))

    def has(self, code):
        return any(c.startswith(code) for c, _, _ in self.errors)


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def der_to_raw(der):
    """Converts an ASN.1 ECDSA signature to the 64-byte r||s form JWT uses."""
    if der[0] != 0x30:
        raise Failure("Unexpected signature format from openssl")
    index = 2 + ((der[1] & 0x7F) if der[1] & 0x80 else 0)
    raw = b""
    for _ in range(2):
        if der[index] != 0x02:
            raise Failure("Unexpected signature format from openssl")
        length = der[index + 1]
        raw += int.from_bytes(der[index + 2:index + 2 + length], "big").to_bytes(32, "big")
        index += 2 + length
    return raw


class Signer:
    def __init__(self, key_id, issuer, key_b64):
        self.key_id, self.issuer = key_id, issuer
        try:
            self.key = base64.b64decode("".join(key_b64.split()), validate=True)
        except ValueError:
            raise Failure("ASC_API_KEY_P8_BASE64 is not valid base64") from None
        if not self.key.lstrip().startswith(b"-----BEGIN PRIVATE KEY-----"):
            raise Failure("ASC_API_KEY_P8_BASE64 is not a .p8 private key")
        self.token, self.expires = None, 0

    def __call__(self):
        now = int(time.time())
        if self.token and now < self.expires - 60:
            return self.token
        header = b64url(json.dumps({"alg": "ES256", "kid": self.key_id, "typ": "JWT"}).encode())
        claims = b64url(json.dumps({"iss": self.issuer, "iat": now, "exp": now + 600,
                                    "aud": "appstoreconnect-v1"}).encode())
        signing_input = f"{header}.{claims}"
        with tempfile.NamedTemporaryFile(suffix=".p8") as key_file:
            key_file.write(self.key)
            key_file.flush()
            signed = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key_file.name],
                                    input=signing_input.encode(), capture_output=True)
        if signed.returncode != 0:
            raise Failure("openssl could not sign with the App Store Connect key")
        self.token = f"{signing_input}.{b64url(der_to_raw(signed.stdout))}"
        self.expires = now + 600
        add_secret(self.token)
        return self.token


def ref(kind, ident):
    return {"data": {"type": kind, "id": ident}}


def attrs(resource):
    return (resource or {}).get("attributes") or {}


def related(resource, name):
    data = (((resource or {}).get("relationships") or {}).get(name) or {}).get("data")
    return data.get("id") if isinstance(data, dict) else None


class Client:
    def __init__(self, token, base=API, sleep=time.sleep):
        self.token, self.base, self.sleep = token, base, sleep

    def request(self, method, path, body=None, params=None, private=False):
        url = path if path.startswith("http") else self.base + path
        if not url.startswith(self.base + "/"):
            raise Failure("Refusing to send the API token to another host")
        if params:
            url += "?" + urllib.parse.urlencode(params, safe="[],")
        shown = url[len(self.base):]
        data = json.dumps(body).encode() if body is not None else None
        for attempt in range(5):
            req = urllib.request.Request(url, data=data, method=method, headers={
                "Authorization": f"Bearer {self.token()}",
                "Accept": "application/json",
                "Content-Type": "application/json",
            })
            try:
                with urllib.request.urlopen(req, timeout=60) as resp:
                    raw = resp.read()
                return json.loads(raw) if raw else {}
            except urllib.error.HTTPError as err:
                status, raw = err.code, err.read()
                retry = status == 429 or (status >= 500 and method in ("GET", "PATCH"))
                if retry and attempt < 4:
                    self.sleep(2 ** attempt * 2)
                    continue
                try:
                    errors = json.loads(raw).get("errors", [])
                except (ValueError, AttributeError):
                    errors = []
                if private:
                    # Apple may echo a reformatted phone number or address.
                    errors = [{"code": e.get("code", ""), "source": e.get("source")} for e in errors]
                raise ApiError(status, method, shown, errors) from None
            except (OSError, http.client.HTTPException) as err:
                if method in ("GET", "PATCH") and attempt < 4:
                    self.sleep(2 ** attempt * 2)
                    continue
                raise Failure(f"{method} {shown.split('?')[0]} failed: {type(err).__name__}") from None

    def get(self, path, **params):
        return self.request("GET", path, params=params or None).get("data")

    def find(self, path):
        """A to-one relationship that may not exist yet."""
        try:
            return self.get(path)
        except ApiError as err:
            if err.status == 404:
                return None
            raise

    def list(self, path, params=None):
        items, included = [], []
        page = self.request("GET", path, params={"limit": 200, **(params or {})})
        while True:
            items += page.get("data") or []
            included += page.get("included") or []
            following = (page.get("links") or {}).get("next")
            if not following:
                return items, included
            page = self.request("GET", following)

    def all(self, path, params=None):
        return self.list(path, params)[0]

    def create(self, path, kind, attributes=None, relationships=None, included=None, private=False):
        data = {"type": kind}
        if attributes is not None:
            data["attributes"] = attributes
        if relationships:
            data["relationships"] = relationships
        body = {"data": data}
        if included:
            body["included"] = included
        return self.request("POST", path, body, private=private).get("data")

    def update(self, kind, ident, attributes=None, relationships=None, private=False):
        data = {"type": kind, "id": ident}
        if attributes is not None:
            data["attributes"] = attributes
        if relationships:
            data["relationships"] = relationships
        return self.request("PATCH", f"/v1/{kind}/{ident}", {"data": data}, private=private).get("data")

    def delete(self, kind, ident):
        self.request("DELETE", f"/v1/{kind}/{ident}")

    def upload(self, operation, content):
        """Sends one part of a file to Apple's presigned URL, without the API token."""
        start = operation.get("offset") or 0
        part = content[start:start + operation["length"]]
        headers = {h["name"]: h["value"] for h in operation.get("requestHeaders") or []}
        url = urllib.parse.urlsplit(operation["url"])
        target = url.path + (f"?{url.query}" if url.query else "")
        connect = http.client.HTTPSConnection if url.scheme == "https" else http.client.HTTPConnection
        for attempt in range(4):
            # http.client sends only the headers Apple signed.
            conn = connect(url.netloc, timeout=120)
            try:
                conn.request(operation.get("method") or "PUT", target, body=part, headers=headers)
                status = conn.getresponse().status
                if 200 <= status < 300:
                    return
                problem = f"HTTP {status}"
            except (OSError, http.client.HTTPException) as err:
                problem = type(err).__name__
            finally:
                conn.close()
            if attempt < 3:
                self.sleep(2 ** attempt * 2)
        raise Failure(f"Screenshot upload failed: {problem}")


# ---------------------------------------------------------------- metadata

def png_info(content):
    if content[:8] != b"\x89PNG\r\n\x1a\n":
        raise Failure("not a PNG")
    width, height, _, color = struct.unpack(">IIBB", content[16:26])
    return width, height, color in (4, 6) or b"tRNS" in content[:content.find(b"IDAT")]


def load(root=ROOT):
    meta = json.loads((root / "metadata.json").read_text(encoding="utf-8"))
    meta["versionLocalization"]["description"] = (root / "description.txt").read_text(encoding="utf-8").strip()
    meta["review"]["notes"] = (root / "review-notes.txt").read_text(encoding="utf-8").strip()
    meta["minimumBuild"] = max(BUILD_FLOOR, int(meta["minimumBuild"]))

    fields = {**meta["appInfoLocalization"], **meta["versionLocalization"], **meta["review"]}
    for field, limit in LIMITS.items():
        if not fields.get(field) or len(fields[field]) > limit:
            raise Failure(f"{field} must have 1 to {limit} characters")
    if SECRET_FIELDS.keys() & meta["review"].keys():
        raise Failure("Review contact and demo credentials must come from secrets")

    for group in meta["screenshots"]:
        group["files"] = []
        for path in sorted((root / group["directory"]).glob("*.png")):
            content = path.read_bytes()
            width, height, alpha = png_info(content)
            if (width, height) != (group["width"], group["height"]) or alpha:
                raise Failure(f"{path.name} must be {group['width']}x{group['height']} without alpha")
            group["files"].append({"name": path.name, "content": content,
                                   "md5": hashlib.md5(content).hexdigest()})
        if not 1 <= len(group["files"]) <= 10:
            raise Failure(f"{group['directory']} must hold 1 to 10 screenshots")
    return meta


def same(current, wanted):
    if isinstance(current, str) and isinstance(wanted, str):
        current, wanted = current.replace("\r\n", "\n").strip(), wanted.strip()
        return LEVEL_ALIASES.get(current, current) == LEVEL_ALIASES.get(wanted, wanted)
    return current == wanted


def changes(resource, wanted):
    return {k: v for k, v in wanted.items() if not same(attrs(resource).get(k), v)}


def version_state(version):
    return attrs(version).get("appVersionState") or attrs(version).get("appStoreState")


def parse_time(value):
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def build_number(build):
    value = str(attrs(build).get("version", ""))
    return int(value) if value.isdigit() else -1


def delivery_state(shot):
    return (attrs(shot).get("assetDeliveryState") or {}).get("state")


def describe_build(build):
    a = attrs(build)
    return f"build {a.get('version')} (uploaded {a.get('uploadedDate')}, {a.get('processingState')})"


# ---------------------------------------------------------------- workflow

class Release:
    def __init__(self, client, meta, secrets, wanted_build=None, wait_minutes=0):
        self.c, self.meta, self.secrets = client, meta, secrets
        self.app_id = meta["appId"]
        self.wanted_build = wanted_build
        self.wait_minutes = wait_minutes
        self.failures = []
        self.privacy_url = f"https://appstoreconnect.apple.com/apps/{self.app_id}/appPrivacy"
        if wanted_build is not None and wanted_build < meta["minimumBuild"]:
            raise Failure(f"Build {wanted_build} is older than the minimum allowed build {meta['minimumBuild']}")

    # -- lookup

    def open(self, create=False):
        self.app = self.c.get(f"/v1/apps/{self.app_id}")
        if attrs(self.app).get("bundleId") != self.meta["bundleId"]:
            raise Failure("The App Store Connect app has a different bundle ID")
        self.locale = attrs(self.app).get("primaryLocale") or "en-US"

        versions = self.c.all(f"/v1/apps/{self.app_id}/appStoreVersions",
                              {"filter[platform]": self.meta["platform"]})
        wanted = self.meta["version"]
        self.version = next((v for v in versions if attrs(v).get("versionString") == wanted), None)
        if not self.version:
            # App Store Connect starts a new app at version "1.0".
            draft = next((v for v in versions if version_state(v) in EDITABLE), None)
            if draft and create:
                log(f"Version: renaming {attrs(draft).get('versionString')} to {wanted}")
                self.version = self.c.update("appStoreVersions", draft["id"], {"versionString": wanted})
            elif create:
                log(f"Version: creating {wanted}")
                self.version = self.c.create("/v1/appStoreVersions", "appStoreVersions",
                                             {"platform": self.meta["platform"], "versionString": wanted},
                                             {"app": ref("apps", self.app_id)})
            else:
                raise Failure(f"Version {wanted} does not exist yet. Run the fill mode first.")
        log(f"Version {wanted}: {version_state(self.version)} (locale {self.locale})")

    def app_info(self):
        infos = self.c.all(f"/v1/apps/{self.app_id}/appInfos", {"include": ",".join(self.meta["categories"])})
        info = next((i for i in infos if attrs(i).get("state") in EDITABLE_INFO), None)
        return info or (infos[0] if infos else None)

    def step(self, name, action):
        try:
            return action()
        except Failure as err:
            problem = str(err)
        except Exception as err:
            problem = unexpected(err)
        self.failures.append(name)
        log(f"FAILED {name}: {problem}")
        return None

    def patch(self, label, kind, resource, wanted, private=False):
        diff = changes(resource, wanted)
        if diff:
            self.c.update(kind, resource["id"], diff, private=private)
            log(f"{label}: updated {', '.join(diff)}")
        else:
            log(f"{label}: already set")

    # -- fill

    def fill(self):
        self.open(create=True)
        state = version_state(self.version)
        if state not in EDITABLE:
            log(f"Version is {state} and can't be edited; nothing filled in.")
            self.step("Age rating report", self.report_age_rating)
            return

        self.step("Content rights", lambda: self.patch("Content rights", "apps", self.app, self.meta["app"]))
        self.step("Version settings", lambda: self.patch(
            "Version settings", "appStoreVersions", self.version, self.meta["appStoreVersion"]))

        info = self.step("App info", self.app_info)
        if not info and "App info" not in self.failures:
            self.failures.append("App info")
            log("FAILED App info: App Store Connect returned no app info")
        if info:
            self.step("Categories", lambda: self.fill_categories(info))
            self.step("Name, subtitle and privacy URL", lambda: self.fill_localization(
                "Name, subtitle and privacy URL", f"/v1/appInfos/{info['id']}/appInfoLocalizations",
                "appInfoLocalizations", {"appInfo": ref("appInfos", info["id"])},
                self.meta["appInfoLocalization"]))
            self.step("Age rating", lambda: self.fill_age_rating(info))

        localization = self.step("Description and listing text", lambda: self.fill_localization(
            "Description and listing text",
            f"/v1/appStoreVersions/{self.version['id']}/appStoreVersionLocalizations",
            "appStoreVersionLocalizations", {"appStoreVersion": ref("appStoreVersions", self.version["id"])},
            self.meta["versionLocalization"]))
        self.step("Price", self.fill_price)
        self.step("Availability", self.fill_availability)
        self.step("Review details", self.fill_review)
        if localization:
            for group in self.meta["screenshots"]:
                self.step(f"Screenshots {group['displayType']}",
                          lambda group=group: self.fill_screenshots(localization, group))
        self.step("Build", lambda: self.attach_build(required=False))
        log(f"App Privacy: the public API can't read or set these answers. Check {self.privacy_url}")

    def fill_categories(self, info):
        wanted = self.meta["categories"]
        if all(related(info, name) == value for name, value in wanted.items()):
            log("Categories: already set")
            return
        self.c.update("appInfos", info["id"], relationships={
            name: ref("appCategories", value) for name, value in wanted.items()})
        log(f"Categories: set {', '.join(wanted.values())}")

    def fill_localization(self, label, path, kind, parent, wanted):
        found = self.c.all(path, {"filter[locale]": self.locale})
        if found:
            self.patch(label, kind, found[0], wanted)
            return found[0]
        created = self.c.create(f"/v1/{kind}", kind, {"locale": self.locale, **wanted}, parent)
        log(f"{label}: created for {self.locale}")
        return created

    def fill_age_rating(self, info):
        declaration = self.c.get(f"/v1/appInfos/{info['id']}/ageRatingDeclaration")
        wanted = dict(self.meta["ageRating"])
        # Leave overrides unset unless an earlier answer raised the rating.
        for key in ("ageRatingOverrideV2", "koreaAgeRatingOverride"):
            if attrs(declaration).get(key) not in (None, "NONE"):
                wanted[key] = "NONE"
        if changes(declaration, wanted):
            self.save_age_rating(declaration["id"], wanted)
            log("Age rating: answers saved")
        else:
            log("Age rating: already set")

        saved = attrs(self.c.get(f"/v1/appInfos/{info['id']}/ageRatingDeclaration"))
        unanswered = [k for k, v in saved.items() if v is None and k not in wanted and k not in (
            "kidsAgeBand", "ageRatingOverride", "ageRatingOverrideV2", "koreaAgeRatingOverride",
            "gracRatingClassificationNumber", "developerAgeRatingInfoUrl")]
        if unanswered:
            log(f"Age rating: WARNING unanswered questions not in metadata.json: {', '.join(unanswered)}")
        self.report_age_rating(info["id"])

    def save_age_rating(self, ident, wanted):
        legacy = {k: LEGACY_LEVELS.get(v, v) if isinstance(v, str) else v for k, v in wanted.items()}
        attempts = [wanted, legacy]
        if not wanted.get("socialMedia"):
            # This follow-up question may not apply without social media.
            attempts += [{k: v for k, v in a.items() if k != "socialMediaAgeRestricted"} for a in attempts]
        first = None
        for attempt in attempts:
            try:
                self.c.update("ageRatingDeclarations", ident, attempt)
                return
            except ApiError as err:
                if err.status not in (400, 409):
                    raise
                first = first or err
                log(f"Age rating: Apple refused this form of the answers: {err}", summary=False)
        raise first

    def report_age_rating(self, info_id=None):
        info = self.c.get(f"/v1/appInfos/{info_id}") if info_id else self.app_info()
        if not info:
            return
        a = attrs(info)
        log(f"Age rating calculated by Apple: {a.get('appStoreAgeRating') or 'not available yet'}")
        regional = [f"{k}={a[k]}" for k in ("australiaAgeRating", "brazilAgeRatingV2", "franceAgeRating",
                                            "koreaAgeRating") if a.get(k)]
        if regional:
            log(f"Regional age ratings: {', '.join(regional)}")
        try:
            ratings = self.c.all(f"/v1/appInfos/{info['id']}/territoryAgeRatings", {"include": "territory"})
        except Failure as err:
            log(f"Territory age ratings unavailable: {err}", summary=False)
            return
        groups = {}
        for rating in ratings:
            groups.setdefault(attrs(rating).get("appStoreAgeRating"), []).append(related(rating, "territory") or "?")
        for rating, places in sorted(groups.items(), key=lambda g: -len(g[1])):
            detail = f" ({', '.join(sorted(places))})" if len(places) <= 20 else ""
            log(f"  {rating} in {len(places)} territories{detail}")

    def fill_price(self):
        base = self.meta["price"]["baseTerritory"]
        target = float(self.meta["price"]["customerPrice"])

        schedule = self.c.find(f"/v1/apps/{self.app_id}/appPriceSchedule")
        if schedule:
            try:
                prices, included = self.c.list(f"/v1/appPriceSchedules/{schedule['id']}/manualPrices",
                                               {"include": "appPricePoint"})
            except ApiError as err:
                # An app that never had a price answers 404 here.
                if err.status != 404:
                    raise
                prices, included = [], []
            points = {p["id"]: attrs(p).get("customerPrice") for p in included}
            if prices and all(points.get(related(p, "appPricePoint")) is not None
                              and float(points[related(p, "appPricePoint")]) == target for p in prices):
                log(f"Price: already {target:g}")
                return

        points = self.c.all(f"/v1/apps/{self.app_id}/appPricePoints", {"filter[territory]": base})
        point = next((p for p in points if float(attrs(p).get("customerPrice") or -1) == target), None)
        if not point:
            raise Failure(f"No price point of {target:g} in {base}")
        local = "${price-1}"
        self.c.create("/v1/appPriceSchedules", "appPriceSchedules", relationships={
            "app": ref("apps", self.app_id),
            "baseTerritory": ref("territories", base),
            "manualPrices": {"data": [{"type": "appPrices", "id": local}]},
        }, included=[{"type": "appPrices", "id": local, "attributes": {"startDate": None},
                      "relationships": {"appPricePoint": ref("appPricePoints", point["id"])}}])
        log(f"Price: set to {target:g} (base territory {base})")

    def fill_availability(self):
        excluded = set(self.meta["availability"]["excludedTerritories"])
        new_territories = self.meta["availability"]["availableInNewTerritories"]
        availability = self.c.find(f"/v1/apps/{self.app_id}/appAvailabilityV2")

        if not availability:
            territories = [t["id"] for t in self.c.all("/v1/territories")]
            if not excluded <= set(territories):
                raise Failure(f"Unknown territories: {', '.join(sorted(excluded - set(territories)))}")
            # Apple requires an entry for every territory, excluded ones too.
            included = [{"type": "territoryAvailabilities", "id": f"${{{t}}}",
                         "attributes": {"available": t not in excluded},
                         "relationships": {"territory": ref("territories", t)}} for t in territories]
            availability = self.c.create("/v2/appAvailabilities", "appAvailabilities",
                                         {"availableInNewTerritories": new_territories}, {
                                             "app": ref("apps", self.app_id),
                                             "territoryAvailabilities": {"data": [
                                                 {"type": i["type"], "id": i["id"]} for i in included]},
                                         }, included)
            log(f"Availability: created with {len(territories) - len(excluded)} territories, "
                f"excluding {', '.join(sorted(excluded))}")
        elif attrs(availability).get("availableInNewTerritories") != new_territories:
            log("Availability: WARNING the setting for future territories differs and the API can't change it")

        path = f"/v2/appAvailabilities/{availability['id']}/territoryAvailabilities"
        entries = self.c.all(path, {"include": "territory"})
        changed, refused = 0, []
        for entry in entries:
            territory = related(entry, "territory")
            if not territory:
                raise Failure("Apple did not say which territory an availability entry is for")
            wanted = territory not in excluded
            if bool(attrs(entry).get("available")) == wanted:
                continue
            try:
                self.c.update("territoryAvailabilities", entry["id"], {"available": wanted})
                changed += 1
            except ApiError as err:
                if not wanted:
                    raise
                refused.append(f"{territory}: {err}")
        if changed:
            log(f"Availability: updated {changed} territories")
            entries = self.c.all(path, {"include": "territory"})
        for problem in refused:
            log(f"Availability: WARNING could not enable {problem}")

        live = [e for e in entries if attrs(e).get("available")]
        log(f"Availability: {len(live)} of {len(entries)} territories enabled")
        statuses = Counter(s for e in live for s in attrs(e).get("contentStatuses") or []
                           if not s.startswith(("AVAILABLE", "PROCESSING_TO_AVAILABLE")))
        for status, count in statuses.most_common():
            log(f"  {status} in {count} territories")
            if status.startswith("TRADER_STATUS"):
                log("  EU trader status is declared under Business on the App Store Connect website.")

    def fill_review(self):
        missing = [var for field, var in SECRET_FIELDS.items() if not self.secrets.get(field)]
        if missing:
            raise Failure(f"Missing secrets: {', '.join(missing)}")
        wanted = {**self.meta["review"], **self.secrets, "demoAccountRequired": True}
        current = self.c.find(f"/v1/appStoreVersions/{self.version['id']}/appStoreReviewDetail")
        try:
            if current:
                self.patch("Review details", "appStoreReviewDetails", current, wanted, private=True)
            else:
                self.c.create("/v1/appStoreReviewDetails", "appStoreReviewDetails", wanted,
                              {"appStoreVersion": ref("appStoreVersions", self.version["id"])}, private=True)
                log("Review details: created")
        except ApiError as err:
            raise Failure(f"{err}\n  Check the contact secrets. The phone number needs a country code, "
                          "such as +1 555 010 1234.") from None

    def fill_screenshots(self, localization, group):
        kind, files = group["displayType"], group["files"]
        sets = self.c.all(f"/v1/appStoreVersionLocalizations/{localization['id']}/appScreenshotSets",
                          {"filter[screenshotDisplayType]": kind})
        shot_set = sets[0] if sets else self.c.create(
            "/v1/appScreenshotSets", "appScreenshotSets", {"screenshotDisplayType": kind},
            {"appStoreVersionLocalization": ref("appStoreVersionLocalizations", localization["id"])})
        path = f"/v1/appScreenshotSets/{shot_set['id']}/appScreenshots"

        def matches(shot, file):
            a = attrs(shot)
            if delivery_state(shot) not in ("COMPLETE", "UPLOAD_COMPLETE"):
                return False
            if a.get("sourceFileChecksum"):
                return a["sourceFileChecksum"].lower() == file["md5"]
            return a.get("fileName") == file["name"] and a.get("fileSize") == len(file["content"])

        existing = self.c.all(path)
        kept, uploaded = [], 0
        for file in files:
            shot = next((s for s in existing if matches(s, file)), None)
            if shot:
                existing.remove(shot)
            kept.append(shot)
        for shot in existing:
            self.c.delete("appScreenshots", shot["id"])
        for index, file in enumerate(files):
            if kept[index] is None:
                kept[index] = self.upload_screenshot(shot_set, file)
                uploaded += 1

        order = [s["id"] for s in kept]
        for _ in range(60):
            current = self.c.all(path)
            for shot in current:
                if delivery_state(shot) == "FAILED":
                    errors = (attrs(shot).get("assetDeliveryState") or {}).get("errors")
                    raise Failure(f"Apple rejected {attrs(shot).get('fileName')}: {json.dumps(errors)}")
            if len(current) == len(order) and all(delivery_state(s) == "COMPLETE" for s in current):
                break
            self.c.sleep(5)
        else:
            raise Failure("Apple is still processing the screenshots. Run fill again in a few minutes.")

        if [s["id"] for s in current] != order:
            self.c.request("PATCH", f"/v1/appScreenshotSets/{shot_set['id']}/relationships/appScreenshots",
                           {"data": [{"type": "appScreenshots", "id": i} for i in order]})
            log(f"Screenshots {kind}: reordered")
        log(f"Screenshots {kind}: {len(order)} in place ({uploaded} uploaded, {len(existing)} removed)")

    def upload_screenshot(self, shot_set, file):
        shot = self.c.create("/v1/appScreenshots", "appScreenshots",
                             {"fileName": file["name"], "fileSize": len(file["content"])},
                             {"appScreenshotSet": ref("appScreenshotSets", shot_set["id"])})
        for operation in attrs(shot).get("uploadOperations") or []:
            self.c.upload(operation, file["content"])
        self.c.update("appScreenshots", shot["id"], {"uploaded": True, "sourceFileChecksum": file["md5"]})
        log(f"  uploaded {file['name']}", summary=False)
        return shot

    # -- build

    def eligible(self, build):
        a = attrs(build)
        return (build_number(build) >= self.meta["minimumBuild"]
                and bool(a.get("uploadedDate"))
                and parse_time(a["uploadedDate"]) >= parse_time(self.meta["earliestBuildUpload"])
                and not a.get("expired")
                and a.get("buildAudienceType") != "INTERNAL_ONLY")

    def candidates(self):
        page = self.c.request("GET", "/v1/builds", params={
            "filter[app]": self.app_id,
            "filter[preReleaseVersion.version]": self.meta["version"],
            "filter[preReleaseVersion.platform]": self.meta["platform"],
            "sort": "-uploadedDate", "limit": 50})
        builds = [b for b in page.get("data") or [] if self.eligible(b)]
        if self.wanted_build is not None:
            builds = [b for b in builds if build_number(b) == self.wanted_build]
        return sorted(builds, key=build_number, reverse=True)

    def attach_build(self, required):
        deadline = time.monotonic() + self.wait_minutes * 60
        while True:
            builds = self.candidates()
            ready = next((b for b in builds if attrs(b).get("processingState") == "VALID"), None)
            if ready or time.monotonic() >= deadline:
                break
            log("Build: waiting for an eligible build to finish processing", summary=False)
            self.c.sleep(30)

        if not ready:
            seen = "; ".join(describe_build(b) for b in builds) or "none uploaded yet"
            which = self.wanted_build or f"{self.meta['minimumBuild']} or later"
            message = f"No processed build {which} is available ({seen})"
            if required:
                raise Failure(message)
            log(f"Build: not attached. {message}. The submit mode attaches it later.")
            return None

        if attrs(ready).get("usesNonExemptEncryption") is None:
            self.c.update("builds", ready["id"], {"usesNonExemptEncryption": False})
            log("Build: declared no non-exempt encryption")

        attached = self.c.find(f"/v1/appStoreVersions/{self.version['id']}/build")
        if attached and attached["id"] == ready["id"]:
            log(f"Build: {describe_build(ready)} already attached")
        else:
            self.c.request("PATCH", f"/v1/appStoreVersions/{self.version['id']}/relationships/build",
                           ref("builds", ready["id"]))
            log(f"Build: attached {describe_build(ready)}")
        return ready

    # -- submit

    def submission_items(self, submission):
        items = self.c.all(f"/v1/reviewSubmissions/{submission['id']}/items", {"include": "appStoreVersion"})
        return [i for i in items if attrs(i).get("state") != "REMOVED"]

    def submit(self):
        self.open()
        state = version_state(self.version)
        if state in SUBMITTED:
            log(f"Already submitted: version {self.meta['version']} is {state}.")
            attached = self.c.find(f"/v1/appStoreVersions/{self.version['id']}/build")
            if attached:
                log(f"Build: {describe_build(attached)}")
            return
        if state not in EDITABLE:
            raise Failure(f"Version is {state} and can't be submitted")

        submissions = self.c.all(f"/v1/apps/{self.app_id}/reviewSubmissions", {
            "filter[platform]": self.meta["platform"],
            "filter[state]": "READY_FOR_REVIEW,WAITING_FOR_REVIEW,IN_REVIEW,UNRESOLVED_ISSUES,CANCELING"})
        draft, item, others = None, None, []
        for submission in submissions:
            items = self.submission_items(submission)
            mine = next((i for i in items if related(i, "appStoreVersion") == self.version["id"]), None)
            sub_state = attrs(submission).get("state")
            if mine or (sub_state == "READY_FOR_REVIEW" and draft is None):
                draft, item = submission, mine
                others = [i for i in items if i is not mine]
            if mine:
                break
        if draft and attrs(draft).get("state") in ("WAITING_FOR_REVIEW", "IN_REVIEW"):
            log(f"Already submitted: review submission is {attrs(draft)['state']}.")
            return
        if draft and attrs(draft).get("state") == "CANCELING":
            raise Failure("An earlier submission is still being canceled. Try again shortly.")
        if others:
            raise Failure("The open review submission holds other items. Submit or clear it on the website.")

        build = self.attach_build(required=True)
        attached = self.c.find(f"/v1/appStoreVersions/{self.version['id']}/build")
        if not attached or attached["id"] != build["id"] or not self.eligible(attached):
            raise Failure("The eligible build is not attached to the version")

        try:
            if not draft:
                draft = self.c.create("/v1/reviewSubmissions", "reviewSubmissions",
                                      {"platform": self.meta["platform"]}, {"app": ref("apps", self.app_id)})
            if not item:
                self.c.create("/v1/reviewSubmissionItems", "reviewSubmissionItems", relationships={
                    "reviewSubmission": ref("reviewSubmissions", draft["id"]),
                    "appStoreVersion": ref("appStoreVersions", self.version["id"])})
            elif attrs(item).get("state") == "REJECTED":
                self.c.update("reviewSubmissionItems", item["id"], {"resolved": True})
            result = self.send_for_review(draft)
        except ApiError as err:
            hint = ""
            text = str(err).lower()
            if err.has("STATE_ERROR.APP_DATA_USAGES_REQUIRED") or "app privacy" in text or "data usage" in text:
                hint = f"\nPublish the App Privacy answers at {self.privacy_url} and run submit again."
            if "compliance requirement" in text:
                hint += ("\nAnswer the open App Compliance requirements under App Information at "
                         f"https://appstoreconnect.apple.com/apps/{self.app_id}/distribution/info")
            raise Failure(f"App Store Connect refused the submission. {err}{hint}") from None
        log(f"Submitted for review: version {self.meta['version']}, {describe_build(build)}. "
            f"Submission state: {attrs(result).get('state')}")

    def send_for_review(self, draft):
        # Right after a version is added, Apple can refuse until it reads READY_FOR_REVIEW.
        try:
            return self.c.update("reviewSubmissions", draft["id"], {"submitted": True})
        except ApiError as err:
            if not (err.status == 409 and len(err.errors) == 1 and err.has("STATE_ERROR.ENTITY_STATE_INVALID")):
                raise
            for _ in range(18):
                state = version_state(self.c.get(f"/v1/appStoreVersions/{self.version['id']}"))
                if state == "READY_FOR_REVIEW":
                    break
                if state not in EDITABLE:
                    raise err
                log(f"Submission: version is still {state}; waiting for READY_FOR_REVIEW", summary=False)
                self.c.sleep(10)
            else:
                raise Failure(f"{err}\n  App Store Connect has not marked the version ready. "
                              "Run submit again in a few minutes.") from None
        return self.c.update("reviewSubmissions", draft["id"], {"submitted": True})


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("mode", choices=["fill", "submit", "fill-and-submit", "check"])
    parser.add_argument("--build", default="", help="build number; default is the newest eligible build")
    parser.add_argument("--wait-minutes", default="0", help="how long to wait for build processing")
    args = parser.parse_args(argv)

    try:
        meta = load()
        if args.mode == "check":
            log("Metadata and screenshots look valid.")
            return 0
        if args.build and not args.build.isdigit():
            raise Failure("The build number must be a whole number")
        if not args.wait_minutes.isdigit() or int(args.wait_minutes) > 60:
            raise Failure("wait minutes must be a whole number from 0 to 60")

        env = {name: os.environ.get(name, "").strip() for name in (*KEY_VARS, *SECRET_FIELDS.values())}
        for value in env.values():
            add_secret(value)
        digits = re.sub(r"\D", "", env["ASC_REVIEW_PHONE"])
        if len(digits) >= 7:
            add_secret(digits)
        missing = [name for name in KEY_VARS if not env[name]]
        if missing:
            raise Failure(f"Missing secrets: {', '.join(missing)}")

        client = Client(Signer(*(env[name] for name in KEY_VARS)))
        secrets = {field: env[var] for field, var in SECRET_FIELDS.items()}
        release = Release(client, meta, secrets, int(args.build) if args.build else None, int(args.wait_minutes))

        if args.mode in ("fill", "fill-and-submit"):
            release.fill()
            if release.failures:
                raise Failure(f"These steps failed: {', '.join(release.failures)}. "
                              "Nothing was submitted. Fix them and run again.")
            log("Fill complete.")
        if args.mode in ("submit", "fill-and-submit"):
            release.submit()
        return 0
    except Failure as err:
        log(f"BLOCKED: {err}")
        return 1
    except Exception as err:
        log(f"BLOCKED: {unexpected(err)}")
        return 1
    finally:
        write_summary()


if __name__ == "__main__":
    sys.exit(main())
