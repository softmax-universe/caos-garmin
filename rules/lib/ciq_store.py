"""Upload a Connect IQ package (.iq) as a new version of an app in the Connect IQ store.

  ciq_store.py upload FILE.iq STORE_ID [X.Y.Z]   default version: the latest, last number + 1
  ciq_store.py next-version STORE_ID            the version upload would choose
  ciq_store.py record STORE_ID                  the app's record, as the dashboard reads it
  ciq_store.py apps                             the signed-in developer's apps

Garmin has no upload API, so this makes the same calls as the developer dashboard
(apps.garmin.com/en-US/developer/dashboard). They are Garmin's internals and can change: every
step checks the answer and stops with a plain message. Ported from music-controller's
scripts/ciq-upload, whose approach is from Traceway's apps/garmin/tools/connectiq_store.py (MIT,
github.com/NxT-Solutions/Traceway).

Signing in, from the environment (never argv):
  CIQ_STORE_CURL       a dashboard request copied from a browser with Copy as cURL (bash): its
                       cookie and headers are replayed; or
  CIQ_STORE_COOKIE     a dashboard session's Cookie header, copied from a browser; or
  GARMIN_USERNAME and GARMIN_PASSWORD, for an account without two-step sign-in.
  CIQ_DEVELOPER_ID     optional: the developer id, if the store will not say who is signed in.
"""
import http.cookiejar
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
import uuid

STORE = "https://apps.garmin.com"
API = STORE + "/api/ciq-developerservices"
LOCALE = "en_US"  # as the dashboard sends it
# Where the store wants Garmin's sign-in to send its ticket; the ticket is only good for this.
SERVICE = STORE + "/api/auth/login?returnTo=%2Fen-US%2Fdeveloper%2Fdashboard"
USER_AGENT = "Mozilla/5.0 (X11; Linux x86_64) caos-garmin"


class Fail(Exception):
    pass


class Store:
    def __init__(self):
        self.jar = http.cookiejar.CookieJar()
        self.opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(self.jar))
        self.plain = urllib.request.build_opener()
        self.cookie = os.environ.get("CIQ_STORE_COOKIE") or None
        self.developer = os.environ.get("CIQ_DEVELOPER_ID") or None
        self.extra = {}
        if os.environ.get("CIQ_STORE_CURL"):
            self.from_curl(os.environ["CIQ_STORE_CURL"])

    def from_curl(self, text):
        """A dashboard request copied from a browser ("Copy as cURL (bash)"): its cookie and headers."""
        text = text.replace("\\\n", " ")
        headers, cookie = {}, None
        for flag, dollar, a, b in re.findall(r"(-H|--header|-b|--cookie)\s+(?:(\$?)'((?:[^'\\]|\\.)*)'|\"((?:[^\"\\]|\\.)*)\")", text):
            value = a or b
            if dollar:  # bash $'...': backslash escapes
                value = value.encode("latin-1", "backslashreplace").decode("unicode_escape")
            elif a:      # '...': only \' can occur, as '\''
                value = value.replace("'\\''", "'")
            if flag in ("-b", "--cookie"):
                cookie = value
            elif ":" in value:
                name, _, v = value.partition(":")
                if name.strip().lower() == "cookie":
                    cookie = v.strip()
                else:
                    headers[name.strip()] = v.strip()
        if not cookie:
            raise Fail("The copied request has no cookie: copy a request to apps.garmin.com with Copy as cURL (bash).")
        self.cookie = cookie
        # Never replayed: they describe the browser's own request, or would break ours.
        skip = {"cookie", "content-type", "content-length", "accept-encoding", "host", "connection",
                "priority", "sentry-trace", "baggage", "accept"}
        self.extra = {k: v for k, v in headers.items() if k.lower() not in skip}
        dev = re.search(r"/developers/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})", text)
        if dev and not self.developer:
            self.developer = dev.group(1)

    def request(self, method, url, data=None, headers=None, expect=(200,)):
        req = urllib.request.Request(url, data=data, method=method)
        req.add_header("User-Agent", USER_AGENT)
        opener = self.opener
        if url.startswith(STORE) and self.cookie:
            for k, v in self.extra.items():
                req.add_header(k, v)
            req.add_header("Cookie", self.cookie)  # sent exactly as copied
            opener = self.plain
        for k, v in (headers or {}).items():
            req.add_header(k, v)
        try:
            with opener.open(req, timeout=120) as resp:
                status, body = resp.status, resp.read()
        except urllib.error.HTTPError as e:
            status, body = e.code, e.read()
        if status in (401, 403) and 401 not in expect:
            raise Fail(f"The store refused ({status}): signed out? A copied store-cookie lasts about"
                       f" two weeks. It said: {summary(body)}")
        if status not in expect:
            raise Fail(f"{method} {redact(url)} answered {status}: {summary(body)}")
        return status, body

    def json(self, method, url, payload=None, expect=(200,)):
        data = None if payload is None else json.dumps(payload).encode()
        headers = {"Accept": "application/json"}
        if data is not None:
            headers["Content-Type"] = "application/json"
        _, body = self.request(method, url, data, headers, expect)
        return json.loads(body) if body.strip() else None

    # --- signing in -----------------------------------------------------------------

    def sign_in(self):
        if self.cookie:
            return
        user, pw = os.environ.get("GARMIN_USERNAME"), os.environ.get("GARMIN_PASSWORD")
        if not (user and pw):
            raise Fail("No store sign-in: set CIQ_STORE_CURL or CIQ_STORE_COOKIE, or GARMIN_USERNAME and"
                       " GARMIN_PASSWORD.")
        url = "https://sso.garmin.com/sso/signin?" + urllib.parse.urlencode(
            {"service": SERVICE, "clientId": "APPS_LIBRARY", "embedWidget": "true"})
        _, page = self.request("GET", url)
        fields = {k.decode(): v.decode() for k, v in
                  re.findall(rb'<input[^>]*name="([^"]+)"[^>]*value="([^"]*)"', page)}
        fields.update({"username": user, "password": pw, "embed": "true"})
        _, result = self.request("POST", url, urllib.parse.urlencode(fields).encode(),
                                 {"Content-Type": "application/x-www-form-urlencoded",
                                  "Origin": "https://sso.garmin.com"})
        m = re.search(rb"ticket=([A-Za-z0-9-]+)", result)
        if not m:
            st = re.search(rb'var\s+status\s*=\s*"([^"]+)"', result)
            raise Fail("Garmin sign-in failed: " + (st.group(1).decode() if st else "no ticket")
                       + ". With two-step sign-in, use store-cookie= instead.")
        self.request("GET", SERVICE + "&ticket=" + urllib.parse.quote(m.group(1).decode()),
                     expect=(200, 302))
        if not any(c.domain.lstrip(".").endswith("apps.garmin.com") for c in self.jar):
            raise Fail("Garmin accepted the sign-in, but the store gave no session.")

    # --- the dashboard's calls --------------------------------------------------------

    def developer_ids(self):
        if self.developer:
            return [self.developer]
        me = self.json("GET", API + "/developers")
        if not isinstance(me, dict):
            raise Fail(f"The store did not say who is signed in ({type(me).__name__}).")
        dev = me.get("developer") if isinstance(me.get("developer"), dict) else {}
        ids = [v for v in list(dev.values()) + list(me.values()) if is_id(v)]
        return list(dict.fromkeys(ids))

    def apps(self):
        """[(developer id, app dict)] for every app the signed-in developer has uploaded."""
        refused = []
        for dev in self.developer_ids():
            status, body = self.request(
                "GET", f"{API}/developers/{dev}/apps?" + urllib.parse.urlencode({"locale": LOCALE}),
                expect=(200, 400, 401, 403, 404))
            if status != 200:
                refused.append(f"{status}: {summary(body)}")
                continue
            data = json.loads(body)
            items = data if isinstance(data, list) else next(
                (v for v in data.values() if isinstance(v, list)), []) if isinstance(data, dict) else []
            return [(dev, a) for a in items if isinstance(a, dict)]
        raise Fail("The store would not list your apps (signed out?). It said: "
                   + " / ".join(refused or ["no developer id"]))

    def find(self, store_id):
        for dev, app in self.apps():
            if store_id in (app.get("id"), app.get("appId"), app.get("storeAppId")):
                return dev, app
        raise Fail(f"None of your uploaded apps has store id {store_id}.")

    def metadata(self, dev, store_id):
        """The app's details as the dashboard's edit page reads them (they carry the version)."""
        return self.json("GET", f"{API}/developers/{dev}/apps/{store_id}/metadata?isShadowApp=false")

    def upload(self, dev, store_id, package, version):
        with open(package, "rb") as f:
            content = f.read()
        query = urllib.parse.urlencode({"isNewAppVersion": "true", "appVersion": version, "appId": store_id})
        body, boundary = multipart([("appBinaryFile", os.path.basename(package), "application/octet-stream", content)])
        _, answer = self.request("POST", f"{API}/iqFiles/validate?{query}", body,
                                 {"Content-Type": f"multipart/form-data; boundary={boundary}",
                                  "Accept": "application/json"})
        result = json.loads(answer) if answer.strip() else {}
        temp = result.get("tempFileId") if isinstance(result, dict) else None
        if not temp:
            raise Fail(f"The store did not accept the package: {summary(answer)}")
        answer = self.json("POST", f"{API}/developers/{dev}/apps/{store_id}/version?"
                           + urllib.parse.urlencode({"locale": LOCALE, "juniorAppUpdate": "false"}),
                           {"tempFileId": temp, "appVersion": version}, expect=(200, 201, 204))
        return result, answer


def latest_version(app):
    """The highest X.Y.Z anywhere in the app's record (its versions' field names vary)."""
    found = re.findall(r'"(\d+)\.(\d+)\.(\d+)"', json.dumps(app))
    return max((tuple(map(int, v)) for v in found), default=None)


def is_id(v):
    return isinstance(v, str) and re.fullmatch(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", v) is not None


def multipart(parts):
    boundary = "ciq" + uuid.uuid4().hex
    out = []
    for name, filename, ctype, content in parts:
        out += [f"--{boundary}\r\n".encode(),
                f'Content-Disposition: form-data; name="{name}"; filename="{filename}"\r\n'.encode(),
                f"Content-Type: {ctype}\r\n\r\n".encode(), content, b"\r\n"]
    out.append(f"--{boundary}--\r\n".encode())
    return b"".join(out), boundary


def summary(body):
    text = body.decode(errors="replace") if isinstance(body, bytes) else str(body)
    text = re.sub(r"(ticket|token|session|cookie)[=:]\S+", r"\1=…", text, flags=re.I)
    return re.sub(r"\s+", " ", text)[:300]


def redact(url):
    return re.sub(r"ticket=[^&]+", "ticket=…", url)


def next_version(store, dev, store_id):
    """The store's latest version of the app with its last number plus one, or 1.0.0."""
    v = latest_version(store.metadata(dev, store_id))
    return f"{v[0]}.{v[1]}.{v[2] + 1}" if v else "1.0.0"


def main(argv):
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0
    store = Store()
    cmd, args = argv[0], argv[1:]
    if cmd == "apps":
        store.sign_in()
        for dev, a in store.apps():
            v = latest_version(store.metadata(dev, a.get("appId") or a.get("id")))
            print(a.get("appId") or a.get("id"), a.get("localizedAppName") or a.get("name") or "?",
                  ".".join(map(str, v)) if v else "-", "beta" if a.get("betaApp") else "")
        return 0
    if cmd == "record":
        if len(args) != 1:
            raise Fail("usage: ciq_store.py record STORE_ID")
        store.sign_in()
        dev, app = store.find(args[0])
        print("app, as the dashboard lists it:")
        print(json.dumps(app, indent=1))
        print("metadata, as the dashboard's edit page reads it:")
        print(json.dumps(store.metadata(dev, args[0]), indent=1))
        return 0
    if cmd == "next-version":
        if len(args) != 1:
            raise Fail("usage: ciq_store.py next-version STORE_ID")
        store.sign_in()
        dev, _ = store.find(args[0])
        print(next_version(store, dev, args[0]))
        return 0
    if cmd == "upload":
        if len(args) not in (2, 3) or not args[0].endswith(".iq"):
            raise Fail("usage: ciq_store.py upload FILE.iq STORE_ID [X.Y.Z]")
        package, store_id = args[0], args[1]
        store.sign_in()
        dev, _ = store.find(store_id)
        before = latest_version(store.metadata(dev, store_id))
        version = args[2] if len(args) == 3 else next_version(store, dev, store_id)
        validated, answer = store.upload(dev, store_id, package, version)
        print(f"Uploaded {os.path.basename(package)} to store app {store_id} as version {version}.")
        # What Garmin said, and whether the store now lists the version: the version
        # call can answer 2xx without the version appearing.
        print("validate answered:", json.dumps(validated)[:1500])
        print("version answered:", json.dumps(answer)[:3000])
        after = store.metadata(dev, store_id)
        listed = latest_version(after)
        fmt = lambda v: ".".join(map(str, v)) if v else "-"
        print(f"store's latest version: {fmt(before)} before, {fmt(listed)} after")
        if listed != tuple(map(int, version.split("."))):
            print(f"NOT LISTED: the store does not list {version} yet. The app's record now:")
            print(json.dumps(after)[:6000])
        return 0
    raise Fail(f"Unknown command {cmd}; see --help")


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except Fail as e:
        print("ciq_store:", e)
        sys.exit(1)
