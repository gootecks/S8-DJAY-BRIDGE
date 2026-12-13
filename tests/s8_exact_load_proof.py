"""No djay or controller required: uv run --no-project python tests/s8_exact_load_proof.py."""

import copy
import json
from pathlib import Path
import subprocess
import tempfile
import unittest


class ExactLoadProofTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        scratch = tempfile.TemporaryDirectory()
        cls.addClassCleanup(scratch.cleanup)
        cls.proof = Path(scratch.name) / "proof"
        source = Path(__file__).resolve().parents[1] / "examples/s8-exact-load-proof.swift"
        subprocess.run(["swiftc", "-parse-as-library", source, "-o", cls.proof], check=True)

    def setUp(self):
        checked = {
            "selection": {
                "scope": "local-test-folder",
                "revision": "results-1",
                "occurrence": "visible-row-2",
                "recording": {"locator": "a" * 64, "content": "b" * 64},
            },
            "focus": {"pid": 42, "window": "window-1", "epoch": "focus-1"},
            "layout": "twoDecks",
            "deck": 2,
            "visible": True,
            "occupancy": "empty",
            "pause": True,
            "protect": True,
            "readableFile": True,
            "deckAState": "a-before",
        }
        self.evidence = {"confirmed": copy.deepcopy(checked), "current": checked}

    def assess(self, code, verdict):
        result = subprocess.run(
            [self.proof], input=json.dumps(self.evidence), text=True, capture_output=True, check=False
        )
        self.assertEqual(result.returncode, code, result.stdout + result.stderr)
        self.assertIn(verdict, result.stdout)

    def test_same_title_and_location_cannot_mask_different_file_bytes(self):
        self.evidence["current"]["selection"]["recording"]["content"] = "c" * 64
        self.assess(2, "selection_changed")

    def test_changed_result_generation_invalidates_same_row_and_recording(self):
        self.evidence["current"]["selection"]["revision"] = "results-2"
        self.assess(2, "selection_changed")

    def test_focus_switch_and_return_invalidates_same_window(self):
        self.evidence["current"]["focus"]["epoch"] = "focus-2"
        self.assess(2, "focus_changed")

    def test_deck_switch_is_not_retargeted(self):
        self.evidence["current"]["deck"] = 1
        self.assess(2, "deck_changed")

    def test_hidden_or_unproven_deck_cannot_be_assumed_visible(self):
        del self.evidence["confirmed"]["visible"]
        self.assess(2, "visible_deck_b_required")
        self.evidence["current"].update(deck=3, visible=False)
        self.assess(2, "visible_deck_b_required")

    def test_layout_switch_invalidates_confirmed_target(self):
        self.evidence["current"]["layout"] = "fourDecks"
        self.assess(2, "two_deck_layout_required")

    def test_unknown_playing_or_occupied_target_is_not_empty(self):
        for state in ("unknown", "playing", "occupied", None):
            with self.subTest(state=state):
                self.evidence["current"]["occupancy"] = state
                self.assess(2, "empty_target_unverified")

    def test_pause_does_not_substitute_for_protect(self):
        self.evidence["current"]["protect"] = False
        self.assess(2, "pause_and_protect_required")

    def test_file_removed_since_confirmation(self):
        self.evidence["current"]["readableFile"] = False
        self.assess(2, "file_unavailable_or_unverified")

    def test_valid_preflight_and_exact_independent_paused_outcome(self):
        self.assess(0, "eligible_for_attended_proof_only")
        self.evidence["outcome"] = {
            "status": "observed",
            "recording": self.evidence["current"]["selection"]["recording"],
            "deck": 2,
            "deckAState": "a-before",
            "paused": True,
            "elapsedMilliseconds": 99,
            "deadlineMilliseconds": 100,
        }
        self.assess(0, "verified")
        for changed in (
            {"deck": 1},
            {"recording": None},
            {"deckAState": "a-after"},
            {"paused": None},
            {"elapsedMilliseconds": 100},
            {"deadlineMilliseconds": None},
        ):
            with self.subTest(changed=changed):
                baseline = self.evidence["outcome"].copy()
                self.evidence["outcome"].update(changed)
                self.assess(3, "uncertain_do_not_retry")
                self.evidence["outcome"] = baseline

    def test_timeout_and_failure_do_not_authorize_a_retry(self):
        self.evidence["outcome"] = {"status": "timedOut"}
        self.assess(3, "uncertain_do_not_retry")
        self.evidence["outcome"] = {"status": "failed"}
        self.assess(3, "failed_do_not_retry")


if __name__ == "__main__":
    unittest.main()
