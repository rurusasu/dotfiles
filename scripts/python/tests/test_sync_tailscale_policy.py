"""No live services, account data or credentials in these checks."""

import sys
import unittest
from pathlib import Path
from unittest.mock import MagicMock, Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import sync_tailscale_policy as sync


class SyncTests(unittest.TestCase):
    def setUp(self):
        self.before = {"grants": [], "tests": [{"src": "phone", "deny": ["dev:22"]}]}
        self.after = dict(self.before, hosts={"dev": "100.64.0.1"})
        self.notes = {"latest": "src", "latest-applied": "state"}
        self.record = {
            "source": "src",
            "version": 1,
            "etag": '"v1"',
            "sha256": sync.digest(sync.canonical(self.before)),
        }
        self.acl = Mock()
        self.read = Mock(
            side_effect=lambda i, _: (self.after, 2) if i == "src" else (self.record, 1)
        )
        self.write = Mock(return_value="src")
        self.backup = Mock()
        mocks = patch.multiple(
            sync,
            select_notes=Mock(return_value=self.notes),
            read_note=self.read,
            write_note=self.write,
            backup=self.backup,
            tailscale=Mock(return_value=self.acl),
        )
        mocks.start()
        self.addCleanup(mocks.stop)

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

    def test_validate_conditional_write_readback_then_skip(self):
        self.acl.side_effect = [
            (self.before, '"v1"'),
            ({}, None),
            ({}, None),
            (self.after, '"v2"'),
        ]
        sync.sync()
        self.assertEqual(
            self.acl.call_args_list[1].args, ("/validate", sync.canonical(self.after))
        )
        self.assertEqual(
            self.acl.call_args_list[2].kwargs,
            {"body": sync.canonical(self.after), "If-Match": '"v1"'},
        )
        self.backup.assert_called_once_with(sync.canonical(self.after))
        self.record = self.write.call_args.args[1]
        self.assertEqual(self.record["etag"], '"v2"')
        sync.sync()
        self.assertEqual(self.acl.call_count, 4)

    def test_admin_edits_or_missing_baseline_abort(self):
        self.acl.return_value = self.before, '"another"'
        for notes in (self.notes, {"latest": "src"}):
            sync.select_notes.return_value = notes
            with self.assertRaises(sync.Stop):
                sync.sync()
        self.assertEqual(self.acl.call_count, 2)
        self.write.assert_not_called()

    def test_concurrent_edit_or_rejected_test_does_not_apply(self):
        for validation in ({"data": ["rejected"]}, {}):
            self.acl.side_effect = [(self.before, '"v1"'), (validation, None)]
            self.read.side_effect = [(self.after, 2), (self.record, 1), (self.after, 3)]
            with self.assertRaises(sync.Stop):
                sync.sync()
        self.assertEqual(self.acl.call_count, 4)
        self.backup.assert_not_called()

    def test_initial_import_does_not_change_the_tailnet(self):
        sync.select_notes.side_effect = [{}, {}]
        self.acl.return_value = self.after, '"current"'
        sync.sync(initialize=True)
        self.assertEqual(self.write.call_args_list[0].args, ("latest", self.after))
        self.assertTrue(
            all(not c.args and not c.kwargs for c in self.acl.call_args_list)
        )

    def test_recover_after_write_without_reapplying(self):
        self.acl.return_value = self.after, '"v2"'
        sync.sync()
        self.acl.assert_called_once_with()
        self.backup.assert_called_once()

    def test_ambiguous_or_archival_sources_rejected(self):
        latest = {"title": "latest", "id": "one"}
        with patch("sync_tailscale_policy.op") as op:
            for entries in (
                [latest, latest],
                [dict(latest, tags=["policy-sha256/old"])],
            ):
                op.return_value = entries
                with self.assertRaises(sync.Stop):
                    original_select()


original_select = sync.select_notes
