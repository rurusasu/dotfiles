"""Only synthetic notes and mocked service calls."""

import copy
import json
import os
import sys
import unittest
from pathlib import Path
from unittest.mock import MagicMock, Mock, call, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import sync_tailscale_policy as sync


def note(ident, minute, policy, *tags):
    return {
        "id": ident,
        "category": "SECURE_NOTE",
        "vault": {"id": "test"},
        "title": f"2025-01-01 00:{minute:02d}:00 JST",
        "version": 1,
        "tags": list(tags),
        "fields": [{"id": "notesPlain", "value": json.dumps(policy)}],
    }


class SyncTests(unittest.TestCase):
    def setUp(self):
        self.before = {"grants": [], "tests": [{"src": "phone", "deny": ["dev:22"]}]}
        self.after = dict(self.before, hosts={"dev": "100.64.0.1"})
        self.notes = {
            "new": note("new", 2, self.after),
            "backup": note("backup", 3, self.before, "policy-sha256/example"),
            "old": note("old", 0, self.before, "applied"),
            "skipped": note("skipped", 1, self.before),
        }
        self.acl = Mock()
        self.backup = Mock()
        self.edits = []
        for mock in (
            patch.dict(os.environ, OP_POLICY_VAULT_ID="test"),
            patch.multiple(
                sync,
                op=self.vault,
                backup=self.backup,
                tailscale=Mock(return_value=self.acl),
            ),
        ):
            mock.start()
            self.addCleanup(mock.stop)

    def vault(self, action, key, *args, body=None):
        if action == "list":
            return copy.deepcopy(list(self.notes.values()))
        if action == "create":
            item = json.loads(body)
            self.notes["import"] = dict(
                item, id="import", vault={"id": "test"}, version=1
            )
            return self.notes["import"]
        if action == "edit":
            self.edits.append(key)
            self.notes[key]["tags"] = args[args.index("--tags") + 1].split(",")
            self.notes[key]["version"] += 1
        else:
            self.assertEqual(action, "get")
        return copy.deepcopy(self.notes[key])

    def test_empty_success_is_valid_only_for_acl_posts(self):
        url = f"{sync.API}/tailnet/-/acl"
        response = MagicMock(status=200)
        response.read.return_value = b""
        with patch.object(sync, "build_opener") as opener:
            opener.return_value.open.return_value.__enter__.return_value = response
            self.assertEqual(sync.request(url + "/validate", b"{}")[0], {})
            sync.request(url, b"{}")
            with self.assertRaises(ValueError):
                sync.request(url)

    def test_newest_only_then_read_only(self):
        self.acl.side_effect = [
            (self.before, '"v1"'),
            ({}, None),
            ({}, None),
            (self.after, '"v2"'),
            (self.after, '"v2"'),
        ]
        sync.sync()
        sync.sync()
        data = sync.canonical(self.after)
        self.assertEqual(
            self.acl.call_args_list,
            [
                call(),
                call("/validate", data),
                call(body=data, **{"If-Match": '"v1"'}),
                call(),
                call(),
            ],
        )
        self.backup.assert_called_once_with(data)
        self.assertEqual(self.edits, ["new"])
        self.assertEqual(self.notes["new"]["tags"], ["applied"])

    def test_ambiguous_or_missing_baseline_stops_before_network(self):
        for change in (
            {"tags": []},
            {"title": self.notes["new"]["title"]},
            {"tags": ["applied", "policy-sha256/backup"]},
        ):
            with patch.dict(self.notes["old"], change), self.assertRaises(sync.Stop):
                sync.sync()
        self.acl.assert_not_called()

    def test_live_edits_or_validation_failure_cannot_apply(self):
        self.acl.side_effect = [
            (dict(self.before, ssh=[]), '"v2"'),
            (self.before, '"v3"'),
            ({"data": ["rejected"]}, None),
        ]
        for _ in range(2):
            with self.assertRaises(sync.Stop):
                sync.sync()
        self.assertEqual(self.acl.call_count, 3)
        self.assertFalse(self.edits)

    def test_source_change_during_validation_stops_before_write(self):
        def validate(*args):
            if args:
                self.notes["new"]["version"] += 1
                return {}, None
            return self.before, '"v1"'

        self.acl.side_effect = validate
        with self.assertRaises(sync.Stop):
            sync.sync()
        self.assertEqual(self.acl.call_count, 2)
        self.assertFalse(self.edits)

    def test_bad_readback_or_failed_backup_never_marks_applied(self):
        self.acl.side_effect = [
            (self.before, '"v1"'),
            ({}, None),
            ({}, None),
            (self.before, '"v1"'),
        ]
        with self.assertRaises(sync.Stop):
            sync.sync()
        self.backup.assert_not_called()
        self.acl.side_effect = None
        self.acl.return_value = self.after, '"v2"'
        self.acl.reset_mock()
        self.backup.side_effect = [sync.Stop(), None]
        with self.assertRaises(sync.Stop):
            sync.sync()
        self.assertFalse(self.edits)
        sync.sync()
        self.assertTrue(all(args == call() for args in self.acl.call_args_list))
        self.assertEqual(self.edits, ["new"])

    def test_initial_import_reads_live_without_writing_it(self):
        self.notes.clear()
        self.acl.return_value = self.after, '"current"'
        sync.sync(initialize=True)
        self.acl.assert_called_once_with()
        self.assertEqual(self.notes["import"]["tags"], ["applied"])
        self.assertEqual(len(self.notes), 1)
