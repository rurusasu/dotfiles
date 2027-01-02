"""Sync timestamped policy notes; tag verified snapshots only. No policy data in Actions logs."""

from __future__ import annotations

import hashlib
import json
import os
import subprocess
import sys
import tempfile
from datetime import datetime, timedelta, timezone
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import quote, urlencode
from urllib.request import HTTPRedirectHandler, Request, build_opener

APPLIED = "applied"
TITLE = "%Y-%m-%d %H:%M:%S JST"
OLD_POLICY = "latest"
OLD_RECEIPT = "latest-applied"
JST = timezone(timedelta(hours=9))
API = "https://api.tailscale.com/api/v2"


class Stop(Exception):
    pass


def require(condition, reason):
    if not condition:
        raise Stop(reason)


def unique_keys(pairs):
    result = dict(pairs)
    require(len(result) == len(pairs), "Duplicate JSON key.")
    return result


def canonical(policy):
    require(isinstance(policy, dict), "Expected a policy object.")
    require(
        any(isinstance(policy.get(k), list) for k in ("acls", "grants")),
        "Explicit access rules are required.",
    )
    require(
        isinstance(policy.get("tests"), list) and policy["tests"],
        "Refusing an untested policy.",
    )
    # Same byte representation as the existing backup script.
    return subprocess.run(
        ["jq", "-cS", "."],
        input=json.dumps(policy, allow_nan=False).encode(),
        capture_output=True,
        check=True,
    ).stdout


def digest(data):
    return hashlib.sha256(data).hexdigest()


def op(*args, body=None):
    cmd = [
        "op",
        "item",
        *args,
        "--vault",
        os.environ["OP_POLICY_VAULT_ID"],
        "--format=json",
    ]
    result = subprocess.run(
        cmd, input=body, capture_output=True, check=True, timeout=60
    )
    if args[0] != "delete":
        return json.loads(result.stdout)


def list_notes():
    return op("list", "--categories", "Secure Note")


def get_note(item_id):
    item = op("get", item_id)
    require(
        item["id"] == item_id
        and item["category"] == "SECURE_NOTE"
        and item["vault"]["id"] == os.environ["OP_POLICY_VAULT_ID"]
        and not item.get("trashed")
        and not item.get("archived"),
        "The selected note is unavailable.",
    )
    return item


def body(item):
    (value,) = [f["value"] for f in item["fields"] if f["id"] == "notesPlain"]
    return value


def policy_bytes(item):
    return canonical(json.loads(body(item), object_pairs_hook=unique_keys))


def select(items):
    """Return the last successful policy and the newest dated policy, by title."""
    dated = {}
    current = None
    now = datetime.now(JST).strftime(TITLE)
    for item in items:
        tags = item.get("tags") or []
        title = item["title"]
        if any(t.startswith("policy-sha256/") for t in tags):
            require(APPLIED not in tags, "A backup cannot be marked applied.")
            continue
        require(
            title not in (OLD_POLICY, OLD_RECEIPT)
            and not {OLD_POLICY, OLD_RECEIPT}.intersection(tags),
            "Finish the fixed-title migration before syncing.",
        )
        try:
            stamp = datetime.strptime(title, TITLE)
        except ValueError:
            require(APPLIED not in tags, "Invalid applied policy title.")
            continue
        require(
            stamp.strftime(TITLE) == title and title <= now and title not in dated,
            "Invalid, future or duplicate policy timestamp.",
        )
        require(tags in ([], [APPLIED]), "Unexpected policy tags.")
        dated[title] = item["id"]
        if tags and (current is None or title > current):
            current = title
    if not dated:
        return None, None
    require(current is not None, "Missing applied baseline.")
    newest = max(dated)
    return (current, dated[current]), (newest, dated[newest])


def read_selected(ref, applied):
    title, ident = ref
    note = get_note(ident)
    require(
        note["title"] == title
        and (note.get("tags") or []) == ([APPLIED] if applied else []),
        "Policy selection changed.",
    )
    return note


def unchanged(note):
    other = get_note(note["id"])
    require(
        other["version"] == note["version"]
        and other["title"] == note["title"]
        and other.get("tags") == note.get("tags")
        and body(other) == body(note),
        "Note changed during synchronization.",
    )


def mark_applied(note, title):
    unchanged(note)
    ident = note["id"]
    args = ("--title", title) if title != note["title"] else ()
    op("edit", ident, *args, "--tags", APPLIED)
    saved = read_selected((title, ident), True)
    require(body(saved) == body(note), "Policy changed while adding the tag.")


def import_live():
    live, _ = tailscale()()
    data = canonical(live)
    backup(data)
    require(select(list_notes()) == (None, None), "Vault changed during import.")
    title = datetime.now(JST).strftime(TITLE)
    template = {
        "category": "SECURE_NOTE",
        "title": title,
        "tags": [APPLIED],
        "fields": [
            {
                "id": "notesPlain",
                "type": "STRING",
                "purpose": "NOTES",
                "value": json.dumps(live, indent=2, ensure_ascii=False),
            }
        ],
    }
    saved = op(
        "create",
        "-",
        "--title",
        title,
        "--tags",
        APPLIED,
        body=json.dumps(template).encode(),
    )
    ref = (title, saved["id"])
    require(
        select(list_notes()) == (ref, ref)
        and policy_bytes(read_selected(ref, True)) == data,
        "Import readback failed.",
    )
    print("Imported the running policy.")


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def request(url, body=None, **headers):
    req = Request(url, data=body, headers=headers)
    with build_opener(NoRedirect).open(req, timeout=30) as r:
        require(r.status == 200, "Unexpected service status.")
        data = r.read()
        # Tailscale can return 200 with no body on ACL validation or update.
        if not data and body is not None and url.endswith(("/acl/validate", "/acl")):
            return {}, None
        return json.loads(data, object_pairs_hook=unique_keys), r.headers.get("ETag")


def tailscale():
    env = os.environ
    issuer = env["ACTIONS_ID_TOKEN_REQUEST_URL"]
    audience = urlencode({"audience": env["TS_OIDC_AUDIENCE"]})
    assertion, _ = request(
        issuer + ("&" if "?" in issuer else "?") + audience,
        Authorization="Bearer " + env["ACTIONS_ID_TOKEN_REQUEST_TOKEN"],
    )
    exchange = urlencode(
        {
            "client_id": env["TS_OAUTH_ID"],
            "jwt": assertion["value"],
            "grant_type": "authorization_code",
            "code": "",
        }
    )
    response, _ = request(API + "/oauth/token-exchange", exchange.encode())
    url = API + "/tailnet/" + quote(env["TS_TAILNET"], safe="") + "/acl"

    def acl(suffix="", body=None, **headers):
        return request(
            url + suffix,
            body,
            Authorization="Bearer " + response["access_token"],
            Accept="application/json",
            **{"Content-Type": "application/hujson", **headers},
        )

    return acl


def backup(data):
    with tempfile.TemporaryDirectory() as tmp:
        file = Path(tmp) / "policy.json"
        file.write_bytes(data)
        script = Path(__file__).resolve().parents[1] / "sh/tailscale-policy-vault.sh"
        subprocess.run(
            [script, "backup", file],
            env={**os.environ, "POLICY_SHA256": digest(data)},
            capture_output=True,
            check=True,
            timeout=120,
        )


def migrate_tags():
    """Remove only the superseded receipt after verifying the applied policy."""
    pair = {}
    others = []
    for item in list_notes():
        title = item["title"]
        if title not in (OLD_POLICY, OLD_RECEIPT):
            others.append(item)
            continue
        require(title not in pair and not item.get("tags"), "Ambiguous old note.")
        note = get_note(item["id"])
        require(note["title"] == title and not note.get("tags"), "Old note changed.")
        pair[title] = note
    require(
        set(pair) == {OLD_POLICY, OLD_RECEIPT} and select(others) == (None, None),
        "Expected only the synchronized pair and backups.",
    )
    source = pair[OLD_POLICY]
    receipt = pair[OLD_RECEIPT]
    state = json.loads(body(receipt), object_pairs_hook=unique_keys)
    data = policy_bytes(source)
    acl = tailscale()
    live, etag = acl()
    require(
        set(state) == {"source", "version", "sha256", "etag"}
        and source["id"] != receipt["id"]
        and not receipt.get("files")
        and not receipt.get("urls")
        and all(
            f["id"] == "notesPlain" or not f.get("value") for f in receipt["fields"]
        )
        and state["source"] == source["id"]
        and state["version"] == source["version"]
        and state["sha256"] == digest(data)
        and canonical(live) == data
        and etag
        and state["etag"] == etag,
        "Reconcile pending changes before migration.",
    )
    stamp = source["updated_at"]
    updated = datetime.fromisoformat(
        stamp[:-1] + "+00:00" if stamp.endswith("Z") else stamp
    )
    require(
        updated.tzinfo is not None and updated <= datetime.now(JST),
        "Invalid source timestamp.",
    )
    title = updated.astimezone(JST).strftime(TITLE)
    ref = (title, source["id"])
    unchanged(receipt)
    mark_applied(source, title)
    active = list_notes()
    verified, current_etag = acl()
    require(
        select([n for n in active if n["id"] != receipt["id"]]) == (ref, ref)
        and body(read_selected(ref, True)) == body(source)
        and canonical(verified) == data
        and current_etag == etag,
        "Check the migrated policy before removing the receipt.",
    )
    unchanged(receipt)
    op("delete", receipt["id"])
    remaining = op("list", "--categories", "Secure Note", "--include-archive")
    require(
        all(x["id"] != receipt["id"] for x in remaining)
        and select(list_notes()) == (ref, ref)
        and body(read_selected(ref, True)) == body(source),
        "Check the migrated policy and old receipt.",
    )
    print("Verified applied tag, unchanged policy and removal of the old receipt.")


def sync(initialize=False):
    baseline, newest = select(list_notes())
    if initialize:
        require(not baseline, "Import requires an empty policy history.")
        return import_live()
    require(baseline, "Missing applied baseline; no automatic import.")
    previous = read_selected(baseline, True)
    before = policy_bytes(previous)
    acl = tailscale()
    live, etag = acl()
    running = canonical(live)
    if newest == baseline:
        require(running == before, "Applied policy differs from live. Reconcile first.")
        print("No new policy.")
        return

    candidate = read_selected(newest, False)
    desired = policy_bytes(candidate)

    def recheck():
        require(select(list_notes()) == (baseline, newest), "Policy selection changed.")
        unchanged(previous)
        unchanged(candidate)

    if running != desired:
        require(running == before, "Live policy changed; reconcile before applying.")
        require(
            etag and etag.startswith('"') and etag.endswith('"'),
            "Missing strong policy ETag.",
        )
        result, _ = acl("/validate", desired)
        require(
            isinstance(result, dict) and not any(result.values()),
            "Policy validation failed.",
        )
        recheck()
        acl(body=desired, **{"If-Match": etag})

    live, _ = acl()
    require(canonical(live) == desired, "Live readback differs from candidate.")
    recheck()
    backup(desired)
    recheck()
    mark_applied(candidate, newest[0])
    require(select(list_notes()) == (newest, newest), "Check the applied tag.")
    print("Verified policy, backup and applied tag.")


if __name__ == "__main__":
    try:
        initialize = os.environ.get("IMPORT_RUNNING_POLICY") == "true"
        if os.environ.get("MIGRATE_POLICY_TAGS") == "true":
            require(not initialize, "Select only one operation.")
            migrate_tags()
        else:
            sync(initialize)
    except Stop as error:
        sys.exit(str(error))
    except HTTPError as error:
        sys.exit(f"Service returned HTTP {error.code}. Response suppressed.")
    except subprocess.CalledProcessError as error:
        operation = {"op": "Vault operation", "jq": "JSON conversion"}.get(
            error.cmd[0], "Policy backup"
        )
        sys.exit(f"{operation} failed. Output suppressed.")
    except Exception:  # noqa: BLE001 - never print credentials or server responses
        sys.exit("Could not verify policy synchronization. Service output suppressed.")
