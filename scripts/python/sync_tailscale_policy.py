"""Sync one active Secure Note tagged 'latest'. No policy data in Actions logs."""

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

LATEST = "latest"
STATE = "latest-applied"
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
    return json.loads(result.stdout)


def role(item):
    tags = item.get("tags") or []
    matches = {LATEST, STATE}.intersection(tags)
    if not matches:
        return None
    require(len(matches) == 1, "Conflicting policy tags.")
    require(
        not any(tag.startswith("policy-sha256/") for tag in tags),
        "A backup cannot be a control note.",
    )
    return matches.pop()


def select_notes():
    result = {}
    for item in op("list", "--categories", "Secure Note"):
        name = role(item)
        if not name:
            continue
        require(name not in result, "Duplicate policy tag.")
        result[name] = item["id"]
    return result


def get_item(item_id, name):
    item = op("get", item_id)
    require(
        item["id"] == item_id
        and role(item) == name
        and item["category"] == "SECURE_NOTE"
        and item["vault"]["id"] == os.environ["OP_POLICY_VAULT_ID"]
        and not item.get("trashed")
        and not item.get("archived"),
        "The selected note changed or is unavailable.",
    )
    return item


def notes_field(item):
    (field,) = [f for f in item["fields"] if f["id"] == "notesPlain"]
    return field


def read_note(item_id, name):
    item = get_item(item_id, name)
    text = notes_field(item)["value"]
    return json.loads(text, object_pairs_hook=unique_keys), int(item["version"])


def write_note(name, data, item_id=None):
    # Never update the desired policy in place: the user owns it.
    require(not item_id or name == STATE, "Cannot edit the source.")
    title = datetime.now(JST).strftime("%Y-%m-%d %H:%M:%S JST")
    if item_id:
        template = get_item(item_id, STATE)
        args = ("edit", item_id)
    else:
        template = {
            "category": "SECURE_NOTE",
            "tags": [name],
            "fields": [{"id": "notesPlain", "type": "STRING", "purpose": "NOTES"}],
        }
        args = ("create", "-", "--tags", name)
    template["title"] = title
    notes_field(template)["value"] = json.dumps(data, indent=2, ensure_ascii=False)
    saved = op(*args, "--title", title, body=json.dumps(template).encode())
    require(
        (not item_id or saved["id"] == item_id)
        and saved["title"] == title
        and read_note(saved["id"], name)[0] == data,
        "Vault readback failed.",
    )
    return saved["id"]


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
    """Manual metadata change only. Never import, create or apply a policy here."""
    items = {}
    for item in op("list", "--categories", "Secure Note"):
        require(not role(item), "Control tags already present. Check migration state.")
        name = item["title"]
        if name in (LATEST, STATE):
            require(name not in items and not item.get("tags"), "Ambiguous old note.")
            items[name] = get_item(item["id"], None)
            require(
                items[name]["title"] == name and not items[name].get("tags"),
                "Old note changed before migration.",
            )
    require(set(items) == {LATEST, STATE}, "Expected the synchronized pair.")
    source = items[LATEST]
    state = json.loads(
        notes_field(items[STATE])["value"], object_pairs_hook=unique_keys
    )
    policy = json.loads(notes_field(source)["value"], object_pairs_hook=unique_keys)
    live, etag = tailscale()()
    require(
        state["source"] == source["id"]
        and state["version"] == source["version"]
        and state["sha256"] == digest(canonical(policy))
        and canonical(policy) == canonical(live)
        and etag
        and state["etag"] == etag,
        "Reconcile pending changes before migrating the notes.",
    )
    for name in (STATE, LATEST):
        item = items[name]
        ident = item["id"]
        current = get_item(ident, None)
        require(
            current["version"] == item["version"]
            and current["title"] == name
            and not current.get("tags")
            and notes_field(current) == notes_field(item),
            "Note changed during migration.",
        )
        stamp = item["updated_at"]
        updated = datetime.fromisoformat(
            stamp[:-1] + "+00:00" if stamp.endswith("Z") else stamp
        )
        require(updated.tzinfo is not None, "Missing timestamp offset.")
        title = updated.astimezone(JST).strftime("%Y-%m-%d %H:%M:%S JST")
        op("edit", ident, "--title", title, "--tags", name)
        saved = get_item(ident, name)
        require(
            saved["title"] == title
            and notes_field(saved)["value"] == notes_field(item)["value"],
            "Metadata migration readback failed.",
        )
    require(
        select_notes() == {k: v["id"] for k, v in items.items()}, "Check migrated tags."
    )
    print("Verified both tags and unchanged note bodies.")


def sync(initialize=False):
    notes = select_notes()
    if not initialize:
        require(
            set(notes) == {LATEST, STATE},
            "Missing policy tag. No changes made.",
        )
    if not notes:
        # Explicit first use: import from Tailscale, never from a dated backup.
        live, _ = tailscale()()
        canonical(live)
        require(not select_notes(), "A control note appeared during initialization.")
        notes[LATEST] = write_note(LATEST, live)
    require(LATEST in notes, "Missing latest policy; not restoring a backup.")
    source = notes[LATEST]
    policy, version = read_note(source, LATEST)
    desired = canonical(policy)
    previous = read_note(notes[STATE], STATE)[0] if STATE in notes else None
    if previous is not None:
        require(
            previous["source"] == source and version >= previous["version"],
            "Source item changed or its version went backwards.",
        )
        if previous["version"] == version and not initialize:
            require(
                previous["sha256"] == digest(desired), "Version and digest disagree."
            )
            print("No new version.")
            return
    acl = tailscale()
    live, etag = acl()
    require(
        etag and etag.startswith('"') and etag.endswith('"'),
        "Missing strong policy ETag.",
    )
    if canonical(live) != desired:
        require(
            not initialize
            and previous
            and previous["etag"] == etag
            and previous["sha256"] == digest(canonical(live)),
            "Live policy changed or baseline missing; reconcile before applying.",
        )
        result, _ = acl("/validate", desired)
        require(
            isinstance(result, dict) and not any(result.values()),
            "Policy validation failed.",
        )
        require(
            select_notes() == notes and read_note(source, LATEST) == (policy, version),
            "Source changed during validation.",
        )
        acl(body=desired, **{"If-Match": etag})
        live, etag = acl()
        require(
            etag and canonical(live) == desired, "Live readback differs from latest."
        )
    require(
        select_notes() == notes and read_note(source, LATEST) == (policy, version),
        "Source changed before recording synchronization.",
    )
    backup(desired)
    state = {
        "source": source,
        "version": version,
        "sha256": digest(desired),
        "etag": etag,
    }
    if state != previous:
        write_note(STATE, state, notes.get(STATE))
    print("Verified the latest policy and its backup.")


if __name__ == "__main__":
    try:
        initialize = os.environ.get("INITIALIZE_LATEST") == "true"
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
