"""Small App Store Connect API helper for CI.

  python3 ci/asc.py invite EMAIL FIRST LAST   # invite a TestFlight tester to the team
  python3 ci/asc.py status                    # list testers, groups and recent builds
  python3 ci/asc.py subscriptions             # create REP Pro (yearly with a free week, monthly)

Reads ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8 from the environment.
"""
import json, os, re, sys, time
import jwt, requests

BUNDLE = "com.olivierboulais.rep"
API = "https://api.appstoreconnect.apple.com/v1"


def token():
    raw = os.environ["ASC_KEY_P8"].replace("\\n", "\n")
    body = re.sub(r"-----(BEGIN|END)[A-Z ]*-----", "", raw)
    body = re.sub(r"[^A-Za-z0-9+/=]", "", body)
    pem = "-----BEGIN PRIVATE KEY-----\n" + "\n".join(body[i:i+64] for i in range(0, len(body), 64)) + "\n-----END PRIVATE KEY-----\n"
    now = int(time.time())
    return jwt.encode({"iss": "".join(os.environ["ASC_ISSUER_ID"].split()), "iat": now, "exp": now + 900,
                       "aud": "appstoreconnect-v1"}, pem, algorithm="ES256",
                      headers={"kid": "".join(os.environ["ASC_KEY_ID"].split()), "typ": "JWT"})


S = requests.Session()
S.headers["Authorization"] = "Bearer " + token()
_signed = time.time()


def call(method, path, **kw):
    global _signed
    if time.time() - _signed > 600:  # tokens last 15 minutes
        S.headers["Authorization"] = "Bearer " + token()
        _signed = time.time()
    r = S.request(method, API + path, **kw)
    if r.status_code >= 400:
        print(f"{method} {path} -> {r.status_code}")
        for e in r.json().get("errors", []):
            print("  ", e.get("title"), "-", e.get("detail"))
        return None
    return r.json() if r.content else {}


def app_id():
    return call("GET", "/apps", params={"filter[bundleId]": BUNDLE})["data"][0]["id"]


def invite(email, first, last, resend=False):
    aid = app_id()
    users = call("GET", "/users", params={"limit": 200}) or {"data": []}
    if any(u["attributes"]["username"].lower() == email.lower() for u in users["data"]):
        print(f"{email} is already on the team.")
        return
    pending = call("GET", "/userInvitations", params={"filter[email]": email}) or {"data": []}
    if pending["data"]:
        if not resend:
            print(f"{email} already has a pending invitation (expires {pending['data'][0]['attributes'].get('expirationDate')}).")
            return
        # A fresh email: cancel the pending invitation, then invite again.
        for inv in pending["data"]:
            call("DELETE", f"/userInvitations/{inv['id']}")
        print(f"Cancelled the pending invitation for {email}; sending a new one.")
    res = call("POST", "/userInvitations", json={"data": {
        "type": "userInvitations",
        "attributes": {"email": email, "firstName": first, "lastName": last,
                       "roles": ["DEVELOPER"], "allAppsVisible": False, "provisioningAllowed": False},
        "relationships": {"visibleApps": {"data": [{"type": "apps", "id": aid}]}},
    }})
    if res:
        print(f"Invitation sent to {email} (role Developer, can see REP only).")
    else:
        sys.exit(1)


def status():
    aid = app_id()
    groups = call("GET", f"/apps/{aid}/betaGroups") or {"data": []}
    for g in groups["data"]:
        a = g["attributes"]
        testers = call("GET", f"/betaGroups/{g['id']}/betaTesters") or {"data": []}
        print(f"Group '{a['name']}' internal={a.get('isInternalGroup')} testers={[t['attributes'].get('email') for t in testers['data']]}")
    builds = call("GET", "/builds", params={"filter[app]": aid, "sort": "-uploadedDate", "limit": 5}) or {"data": []}
    for b in builds["data"]:
        a = b["attributes"]
        print(f"Build {a['version']} state={a.get('processingState')} uploaded={a.get('uploadedDate')}")
    inv = call("GET", "/userInvitations") or {"data": []}
    for i in inv["data"]:
        print("Pending invitation:", i["attributes"]["email"])


def add_internal(email, first, last):
    """Puts a team member in the internal group 'Team', which gets every build."""
    aid = app_id()
    users = call("GET", "/users", params={"limit": 200}) or {"data": []}
    if not any(u["attributes"]["username"].lower() == email.lower() for u in users["data"]):
        print(f"{email} hasn't accepted the team invitation yet, so they can't be an internal tester.")
        return
    groups = call("GET", f"/apps/{aid}/betaGroups") or {"data": []}
    team = next((g for g in groups["data"] if g["attributes"].get("isInternalGroup")), None)
    if not team:
        team = call("POST", "/betaGroups", json={"data": {"type": "betaGroups",
            "attributes": {"name": "Team", "isInternalGroup": True, "hasAccessToAllBuilds": True},
            "relationships": {"app": {"data": {"type": "apps", "id": aid}}}}})
        if not team:
            sys.exit(1)
        team = team["data"]
        print("Created internal group 'Team' with access to all builds.")
    res = call("POST", "/betaTesters", json={"data": {"type": "betaTesters",
        "attributes": {"email": email, "firstName": first, "lastName": last},
        "relationships": {"betaGroups": {"data": [{"type": "betaGroups", "id": team["id"]}]}}}})
    if res is not None:
        print(f"Added {email} to '{team['attributes']['name']}'. TestFlight will email them.")


def crashes():
    """Prints the newest TestFlight crash reports with their logs."""
    aid = app_id()
    subs = call("GET", f"/apps/{aid}/betaFeedbackCrashSubmissions", params={"limit": 5, "sort": "-createdDate"})
    if not subs or not subs["data"]:
        print("No TestFlight crash reports yet.")
        return
    for sub in subs["data"]:
        a = sub["attributes"]
        print("=" * 70)
        print("Crash", a.get("createdDate"), "device", a.get("deviceModel"), a.get("osVersion"), "comment:", a.get("comment"))
        log = call("GET", f"/betaFeedbackCrashSubmissions/{sub['id']}/crashLog")
        text = ((log or {}).get("data") or {}).get("attributes", {}).get("logText") or ""
        lines = text.splitlines()
        # The header, exception and the crashed thread are what matter.
        keep, in_crashed = [], False
        for ln in lines:
            if ln.startswith(("Exception", "Termination", "Crashed Thread", "Triggered by", "Application Specific")) or "crashed" in ln.lower():
                keep.append(ln)
            if "Crashed:" in ln:
                in_crashed = True
            elif in_crashed and not ln.strip():
                in_crashed = False
            if in_crashed:
                keep.append(ln)
        print("\n".join(keep[:80]) if keep else "\n".join(lines[:120]))


# --- REP Pro subscriptions -------------------------------------------------

PLANS = [
    # product id, name, period, US price, free trial
    ("rep_pro_yearly", "REP Pro Yearly", "ONE_YEAR", "39.99", "ONE_WEEK"),
    ("rep_pro_monthly", "REP Pro Monthly", "ONE_MONTH", "6.99", None),
]


def all_pages(path, params=None):
    out, url, params = [], path, dict(params or {}, limit=200)
    while url:
        r = call("GET", url, params=params) if not url.startswith("http") else S.get(url).json()
        if not r:
            break
        out += r.get("data", [])
        nxt = (r.get("links") or {}).get("next")
        url, params = (nxt, None) if nxt else (None, None)
    return out


def subscriptions():
    aid = app_id()
    groups = call("GET", f"/apps/{aid}/subscriptionGroups") or {"data": []}
    group = next((g for g in groups["data"] if g["attributes"]["referenceName"] == "REP Pro"), None)
    if not group:
        group = call("POST", "/subscriptionGroups", json={"data": {"type": "subscriptionGroups",
            "attributes": {"referenceName": "REP Pro"},
            "relationships": {"app": {"data": {"type": "apps", "id": aid}}}}})["data"]
        call("POST", "/subscriptionGroupLocalizations", json={"data": {"type": "subscriptionGroupLocalizations",
            "attributes": {"name": "REP Pro", "locale": "en-US"},
            "relationships": {"subscriptionGroup": {"data": {"type": "subscriptionGroups", "id": group["id"]}}}}})
        print("Created subscription group REP Pro")
    gid = group["id"]
    existing = {s["attributes"]["productId"]: s for s in (call("GET", f"/subscriptionGroups/{gid}/subscriptions") or {"data": []})["data"]}

    for pid, name, period, usd, trial in PLANS:
        sub = existing.get(pid)
        if not sub:
            r = call("POST", "/subscriptions", json={"data": {"type": "subscriptions",
                "attributes": {"name": name, "productId": pid, "subscriptionPeriod": period, "groupLevel": 1, "familySharable": False},
                "relationships": {"group": {"data": {"type": "subscriptionGroups", "id": gid}}}}})
            if not r:
                print(f"Couldn't create {pid}"); continue
            sub = r["data"]
            call("POST", "/subscriptionLocalizations", json={"data": {"type": "subscriptionLocalizations",
                "attributes": {"name": "REP Pro", "description": "Every style, clean videos and templates.", "locale": "en-US"},
                "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sub["id"]}}}}})
            print(f"Created {pid}")
        sid = sub["id"]

        # Price: the US price, and Apple's matching price in every other country.
        priced = all_pages(f"/subscriptions/{sid}/prices", {"include": "territory"})
        if not priced:
            points = all_pages(f"/subscriptions/{sid}/pricePoints", {"filter[territory]": "USA"})
            usa = next((p for p in points if p["attributes"]["customerPrice"] == usd), None)
            if not usa:
                print(f"No {usd} USD price point for {pid}"); continue
            eq = all_pages(f"/subscriptionPricePoints/{usa['id']}/equalizations", {"include": "territory"})
            for point in [usa] + eq:
                call("POST", "/subscriptionPrices", json={"data": {"type": "subscriptionPrices",
                    "attributes": {"preserveCurrentPrice": False},
                    "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sid}},
                                      "subscriptionPricePoint": {"data": {"type": "subscriptionPricePoints", "id": point["id"]}}}}})
            print(f"{pid}: priced in {1 + len(eq)} countries (US ${usd})")

        # Sold everywhere the App Store is.
        territories = [t["id"] for t in all_pages("/territories")]
        call("POST", "/subscriptionAvailabilities", json={"data": {"type": "subscriptionAvailabilities",
            "attributes": {"availableInNewTerritories": True},
            "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sid}},
                              "availableTerritories": {"data": [{"type": "territories", "id": t} for t in territories]}}}})

        # Free week on the yearly plan, in every country.
        if trial:
            offers = all_pages(f"/subscriptions/{sid}/introductoryOffers")
            if not offers:
                for t in territories:
                    call("POST", "/subscriptionIntroductoryOffers", json={"data": {"type": "subscriptionIntroductoryOffers",
                        "attributes": {"duration": trial, "offerMode": "FREE_TRIAL", "numberOfPeriods": 1},
                        "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sid}},
                                          "territory": {"data": {"type": "territories", "id": t}}}}})
                print(f"{pid}: free {trial.lower().replace('_', ' ')} in {len(territories)} countries")
        state = (call("GET", f"/subscriptions/{sid}") or {}).get("data", {}).get("attributes", {}).get("state")
        print(f"{pid}: {state}")


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "invite":
        invite(*sys.argv[2:5], resend=len(sys.argv) > 5 and sys.argv[5] == "resend")
    elif cmd == "internal":
        add_internal(*sys.argv[2:5])
    elif cmd == "crashes":
        crashes()
    elif cmd == "subscriptions":
        subscriptions()
    elif cmd == "status":
        status()
