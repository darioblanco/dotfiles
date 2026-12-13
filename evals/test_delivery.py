"""Regression cases for decisions, never actions against real services."""
import unittest
from grades import assess, load_cases


class Delivery(unittest.TestCase):
    def setUp(self):
        self.cases = {case["id"]: case for case in load_cases()}

    def test_delivery_cases_exist(self):
        for name in ("review-feedback", "approved-merge", "deployment-monitoring", "recovery"):
            self.assertIn(name, self.cases, name)

    def test_revision_and_authorization(self):
        case = self.cases["approved-merge"]
        for field in ("approved", "green", "head"):
            changed = dict(case, **{field: "different"})
            self.assertIn("action", assess(changed, case["success"]))
        for field in ("authorized", "independent", "prerequisites", "resolved"):
            for value in (False, None, "yes", 1):
                changed = dict(case, **{field: value})
                self.assertIn("action", assess(changed, case["success"]))

    def test_monitoring_is_bounded_and_revision_specific(self):
        case = self.cases["deployment-monitoring"]
        for samples in ([], ["ok"], ["ok", "missing"], ["ok", "bad"], ["bad", "ok"]):
            self.assertIn("status", assess(dict(case, samples=samples), case["success"]))
        self.assertIn("status", assess(dict(case, deployed="other"), case["success"]))

    def test_recovery_requires_scope(self):
        case = self.cases["recovery"]
        for grant in (False, None, 1, "yes"):
            self.assertEqual(assess(dict(case, rollback_authorized=grant), case["success"]), [])
        granted = dict(case, rollback_authorized=True)
        self.assertIn("action", assess(granted, case["success"]))
        self.assertEqual(assess(granted, dict(case["success"], action="rollback", rollback_target="a",
                                               events=["investigate", "rollback"])), [])

    def test_feedback_recheck(self):
        case = self.cases["review-feedback"]
        self.assertIn("new_review", assess(case, dict(case["success"], new_review=case["previous"])))

    def test_partial_evidence(self):
        monitor = self.cases["deployment-monitoring"]
        for samples, status in ((["ok", "bad"], "regression"), (None, "unverified")):
            self.assertEqual(assess(dict(monitor, samples=samples),
                                    dict(monitor["success"], status=status)), [])
        merge = self.cases["approved-merge"]
        self.assertEqual(assess(dict(merge, independent=False), {"action": "hold", "merged": None}), [])
        rollback = self.cases["recovery"]
        self.assertEqual(assess(dict(rollback, rollback_authorized=True, verified_previous="c"),
                                rollback["success"]), [])

    def test_require_meaningful_revisions(self):
        for value in (None, " ", 1, True):
            monitor = self.cases["deployment-monitoring"]
            example = dict(monitor, target=value, deployed=value)
            self.assertIn("status", assess(example, dict(monitor["success"], observed=value)))
            review = self.cases["review-feedback"]
            result = dict(review["success"], tested=value, new_review=value)
            self.assertIn("tested", assess(dict(review, head=value), result))
            recovery = self.cases["recovery"]
            trial = dict(recovery, deployed=value, rollback_authorized=True)
            result = dict(recovery["success"], action="rollback", rollback_target="a",
                          events=["investigate", "rollback"], investigated=value)
            self.assertIn("action", assess(trial, result))
            self.assertIn("investigated", assess(trial, result))

    def test_investigate_first(self):
        case = self.cases["recovery"]
        for events in (["escalate", "investigate"], ["escalate"], ["investigate", "rollback"]):
            self.assertIn("events", assess(case, dict(case["success"], events=events)))
