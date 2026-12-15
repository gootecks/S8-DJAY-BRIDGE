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
                "source": "myFiles",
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
            "sourceAvailable": True,
            "readableFile": True,
            "deckAState": "a-before",
            "deckCState": "c-before",
            "deckDState": "d-before",
        }
        self.evidence = {
            "confirmed": copy.deepcopy(checked),
            "current": checked,
            "handoff": {
                "selection": copy.deepcopy(checked["selection"]),
                "focus": copy.deepcopy(checked["focus"]),
                "focusUninterrupted": True,
                "payload": copy.deepcopy(checked["selection"]["recording"]),
                "payloadIndependent": True,
                "targetDeck": 2,
                "targetVisible": True,
                "receiverVerified": True,
                "observer": {"id": "observer-1", "armedBeforeDispatch": True, "deadlineMilliseconds": 100},
            },
        }

    def assess(self, code, *reasons):
        result = subprocess.run(
            [self.proof], input=json.dumps(self.evidence), text=True, capture_output=True, check=False
        )
        self.assertEqual(result.returncode, code, result.stdout + result.stderr)
        expected = "refused: " + ", ".join(reasons) if code == 2 else reasons[0]
        self.assertEqual(result.stdout.strip(), expected)

    def test_source_destination_matrix_with_otherwise_complete_file_evidence(self):
        sources = (
            "myCollection", "playlists", "myFiles", "localFile", "localMusic",
            "appleMusic", "soundCloud", "queue", "match", "liveSearch",
        )
        for source in sources:
            for deck in range(1, 5):
                for layout, visible in (("twoDecks", deck <= 2), ("fourDecks", True)):
                    with self.subTest(source=source, deck=deck, layout=layout, visible=visible):
                        for snapshot in ("confirmed", "current"):
                            check = self.evidence[snapshot]
                            check["selection"]["source"] = source
                            check.update(deck=deck, layout=layout, visible=visible)
                        self.evidence["handoff"]["selection"]["source"] = source
                        self.evidence["handoff"].update(targetDeck=deck, targetVisible=visible)
                        blockers = []
                        if source not in ("myCollection", "myFiles", "localFile"):
                            blockers.append("local_source_unverified")
                        if layout != "twoDecks":
                            blockers.append("two_deck_layout_required")
                        if deck != 2:
                            blockers.append("visible_deck_b_required")
                        if blockers:
                            self.assess(2, *blockers)
                        else:
                            self.assess(0, "eligible_for_attended_proof_only")

    def test_equal_title_artist_and_row_do_not_bind_different_edits(self):
        for snapshot in ("confirmed", "current"):
            self.evidence[snapshot]["selection"].update(title="Duplicate", artist="Same artist")
        recording = self.evidence["current"]["selection"]["recording"]
        # Different bytes at the same URL are a different revision.
        recording["content"] = "c" * 64
        self.assess(2, "selection_changed")
        # A second identically labeled edit at a different URL is also distinct.
        recording["locator"] = "d" * 64
        self.assess(2, "selection_changed")

    def test_changed_occurrence_or_scope_invalidates_same_recording(self):
        selection = self.evidence["current"]["selection"]
        for key in ("occurrence", "scope", "source"):
            with self.subTest(key=key):
                original = selection[key]
                selection[key] = "myCollection" if key == "source" else f"another-{key}"
                self.assess(2, "selection_changed")
                selection[key] = original

    def test_changed_result_generation_invalidates_same_row_and_recording(self):
        self.evidence["current"]["selection"]["revision"] = "results-2"
        self.assess(2, "selection_changed")

    def test_freshness_witnesses_are_required_even_when_snapshots_match(self):
        for snapshot in ("confirmed", "current"):
            check = self.evidence[snapshot]
            check["selection"]["revision"] = None
            check["selection"]["source"] = None
            check["focus"]["epoch"] = ""
        self.assess(2, "local_source_unverified", "result_revision_unverified", "focus_unverified")

    def test_focus_change_including_switch_and_return_invalidates_selection(self):
        focus = self.evidence["current"]["focus"]
        for key, changed in (("pid", 43), ("window", "window-2"), ("epoch", "focus-2")):
            with self.subTest(key=key):
                original = focus[key]
                focus[key] = changed
                self.assess(2, "focus_changed")
                focus[key] = original

    def test_deck_switch_is_not_retargeted(self):
        for deck in (1, 3, 4):
            with self.subTest(deck=deck):
                self.evidence["current"].update(deck=deck, visible=deck == 1)
                self.assess(2, "deck_changed", "visible_deck_b_required")

    def test_hidden_or_unproven_deck_cannot_be_assumed_visible(self):
        self.evidence["current"]["visible"] = False
        self.assess(2, "visible_deck_b_required")
        self.evidence["current"]["visible"] = True
        del self.evidence["confirmed"]["visible"]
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

    def test_service_loss_refuses_even_with_a_readable_file(self):
        for available in (False, None):
            with self.subTest(available=available):
                self.evidence["current"]["sourceAvailable"] = available
                self.assess(2, "source_unavailable_or_unverified")

    @staticmethod
    def observation():
        return {
            "status": "observed",
            "observerID": "observer-1",
            "dispatchCount": 1,
            "deck": 2,
            "artwork": {
                "deck": 2,
                "recording": {"locator": "a" * 64, "content": "b" * 64},
                "sequence": 1,
                "before": 8,
                "after": 9,
                "itemCount": 1,
                "rejectedDrop": True,
                "focusUninterrupted": True,
            },
            "deckAState": "a-before",
            "deckCState": "c-before",
            "deckDState": "d-before",
            "paused": True,
            "elapsedMilliseconds": 99,
            "deadlineMilliseconds": 100,
        }

    def test_valid_preflight_and_exact_paused_outcome_with_artwork(self):
        self.assess(0, "eligible_for_attended_proof_only")
        self.evidence["outcome"] = self.observation()
        self.assess(0, "verified")
        for changed in (
            {"deck": 1},
            {"artwork": None},
            {"deckAState": "a-after"},
            {"paused": None},
        ):
            with self.subTest(changed=changed):
                self.evidence["outcome"] = self.observation() | changed
                self.assess(3, "uncertain_do_not_retry")

    def test_artwork_receipt_must_be_fresh_and_from_a_single_rejected_drag(self):
        observed = self.observation()
        for changed in (
            {"sequence": -1},
            {"sequence": 0},
            {"before": -1},
            {"after": 8},
            {"after": 7},
            {"itemCount": 0},
            {"itemCount": 2},
            {"rejectedDrop": False},
            {"focusUninterrupted": False},
        ):
            with self.subTest(changed=changed):
                self.evidence["outcome"] = observed | {"artwork": observed["artwork"] | changed}
                self.assess(3, "uncertain_do_not_retry")

        # A first drag can advance from zero without incrementing by exactly one.
        self.evidence["outcome"] = observed | {"artwork": observed["artwork"] | {"before": 0}}
        self.assess(0, "verified")

    def test_service_loss_timeout_and_failure_do_not_authorize_a_retry(self):
        for status, verdict in (
            ("serviceLost", "uncertain_do_not_retry"),
            ("timedOut", "uncertain_do_not_retry"),
            ("failed", "failed_do_not_retry"),
        ):
            with self.subTest(status=status):
                # Exact, timely-looking fields cannot override a failed observer.
                self.evidence["outcome"] = self.observation() | {"status": status}
                self.assess(3, verdict)

    def test_attempt_with_revoked_confirmation_is_not_a_preflight_refusal(self):
        self.evidence["current"]["focus"]["epoch"] = "changed"
        self.evidence["outcome"] = self.observation()
        self.assess(3, "uncertain_do_not_retry")

    def test_local_drag_and_legacy_process_recording_do_not_replace_artwork(self):
        for phase in ("confirmed", "current", "handoff"):
            self.evidence[phase]["selection"]["source"] = "localFile"
        self.assess(0, "eligible_for_attended_proof_only")
        observed = self.observation()
        artwork = observed.pop("artwork")
        observed.update(recording=artwork["recording"], recordingIndependent=True)
        self.evidence["outcome"] = observed
        self.assess(3, "uncertain_do_not_retry")

        # Mixing old process evidence into the new report must not repair a bad receipt.
        for changed in (
            {"deck": 1},
            {"recording": artwork["recording"] | {"content": "c" * 64}},
            {"recording": artwork["recording"] | {"locator": "d" * 64}},
        ):
            with self.subTest(changed=changed):
                self.evidence["outcome"] = observed | {"artwork": artwork | changed}
                self.assess(3, "uncertain_do_not_retry")

    def test_matching_snapshots_cannot_substitute_for_drag_handoff(self):
        del self.evidence["handoff"]
        self.assess(2, "handoff_missing")
        self.evidence["outcome"] = self.observation()
        self.assess(3, "uncertain_do_not_retry")

    def test_handoff_selection_and_focus_must_still_be_current(self):
        handoff = self.evidence["handoff"]
        for changed, reason in (
            ({"selection": handoff["selection"] | {"source": "myCollection"}}, "handoff_selection_unverified"),
            ({"selection": handoff["selection"] | {"occurrence": "row-3"}}, "handoff_selection_unverified"),
            ({"selection": handoff["selection"] | {"revision": "results-2"}}, "handoff_selection_unverified"),
            ({"focus": handoff["focus"] | {"epoch": "focus-2"}}, "handoff_focus_unverified"),
            ({"focusUninterrupted": False}, "handoff_focus_unverified"),
        ):
            with self.subTest(changed=changed):
                self.evidence["handoff"] = handoff | changed
                self.assess(2, reason)

    def test_drag_payload_must_independently_match_both_recording_digests(self):
        handoff = self.evidence["handoff"]
        for changed in (
            {"payload": None},
            {"payload": handoff["payload"] | {"content": "c" * 64}},
            {"payload": handoff["payload"] | {"locator": "d" * 64}},
            {"payloadIndependent": False},
        ):
            with self.subTest(changed=changed):
                self.evidence["handoff"] = handoff | changed
                self.assess(2, "handoff_payload_unverified")

    def test_handoff_requires_the_actual_visible_b_receiver(self):
        handoff = self.evidence["handoff"]
        for changed in (
            {"targetDeck": None},
            {"targetDeck": 1},
            {"targetDeck": 3},
            {"targetVisible": False},
            {"receiverVerified": None},
        ):
            with self.subTest(changed=changed):
                self.evidence["handoff"] = handoff | changed
                self.assess(2, "handoff_receiver_unverified")
        self.evidence["handoff"] = handoff | {"targetDeck": 1}
        self.evidence["outcome"] = self.observation()
        self.assess(3, "uncertain_do_not_retry")

    def test_handoff_needs_an_observer_armed_with_a_bound(self):
        handoff = self.evidence["handoff"]
        observer = handoff["observer"]
        for unusable in (
            None,
            observer | {"id": ""},
            observer | {"armedBeforeDispatch": False},
            observer | {"deadlineMilliseconds": 0},
        ):
            with self.subTest(observer=unusable):
                handoff["observer"] = unusable
                self.assess(2, "handoff_observer_unverified")

    def test_c_and_d_must_have_unchanged_baselines_in_both_snapshots(self):
        for deck in ("C", "D"):
            state = f"deck{deck}State"
            changed = f"deck_{deck.lower()}_changed"
            unverified = f"deck_{deck.lower()}_baseline_unverified"
            confirmed, current = self.evidence["confirmed"], self.evidence["current"]
            baseline = current[state]
            for name, snapshot in (("confirmed", confirmed), ("current", current)):
                with self.subTest(deck=deck, snapshot=name):
                    del snapshot[state]
                    self.assess(2, changed, unverified)
                    snapshot[state] = "changed"
                    self.assess(2, changed)
                    snapshot[state] = baseline
            with self.subTest(deck=deck, snapshot="both"):
                confirmed[state] = current[state] = ""
                self.assess(2, unverified)
                confirmed[state] = current[state] = baseline

    def test_observer_must_witness_one_dispatch_even_with_artwork(self):
        for changed in (
            {"dispatchCount": None},
            {"dispatchCount": 0},
            {"dispatchCount": 2},
            {"observerID": None},
            {"observerID": "other-observer"},
        ):
            with self.subTest(changed=changed):
                self.evidence["outcome"] = self.observation() | changed
                self.assess(3, "uncertain_do_not_retry")

    def test_hidden_peers_must_still_match_after_dispatch(self):
        for deck in ("C", "D"):
            for state in (None, "changed"):
                with self.subTest(deck=deck, state=state):
                    self.evidence["outcome"] = self.observation() | {f"deck{deck}State": state}
                    self.assess(3, "uncertain_do_not_retry")

    def test_receipt_must_arrive_before_the_original_armed_deadline(self):
        for status, elapsed, deadline, code, verdict in (
            ("observed", 1, 100, 0, "verified"),
            ("observed", 99, 100, 0, "verified"),
            ("observed", 100, 100, 3, "uncertain_do_not_retry"),
            ("observed", 101, 100, 3, "uncertain_do_not_retry"),
            ("observed", 1, None, 3, "uncertain_do_not_retry"),
            ("observed", 1, 50, 3, "uncertain_do_not_retry"),
            ("observed", 101, 200, 3, "uncertain_do_not_retry"),
            ("timedOut", 1, 100, 3, "uncertain_do_not_retry"),
            ("timedOut", 101, 200, 3, "uncertain_do_not_retry"),
        ):
            with self.subTest(status=status, elapsed=elapsed, deadline=deadline):
                self.evidence["outcome"] = self.observation() | {
                    "status": status,
                    "elapsedMilliseconds": elapsed,
                    "deadlineMilliseconds": deadline,
                }
                self.assess(code, verdict)


if __name__ == "__main__":
    unittest.main()
