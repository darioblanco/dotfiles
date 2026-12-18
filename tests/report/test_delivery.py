"""Offline GitHub report tests."""
import io
import json
import subprocess
import unittest
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "report/dot_local/share/agent-report"))
from contextlib import redirect_stdout
from datetime import datetime, timezone, timedelta
from unittest.mock import patch

import delivery


def pr(*reviews, attempts=(), age=2, merged=True, clipped=False):
    created = datetime.now(timezone.utc) - timedelta(days=age)
    return dict(createdAt=created.isoformat(), mergedAt=(created + timedelta(hours=4)).isoformat() if merged else None,
                reviews=dict(pageInfo=dict(hasNextPage=clipped),
                             nodes=[dict(state=s, submittedAt=(created + timedelta(seconds=i)).isoformat())
                                    for i, s in enumerate(reviews)]),
                commits=dict(nodes=[dict(commit=dict(checkSuites=dict(
                    pageInfo=dict(hasNextPage=False), nodes=[dict(conclusion=c, workflowRun=dict(runAttempt=n))
                                                            for n, c in attempts]))) ]))


class Delivery(unittest.TestCase):
    def collect(self, *rows, failure=None, more=False, errors=False):
        data = dict(data=dict(viewer=dict(pullRequests=dict(nodes=[dict(row,id=str(i)) for i,row in enumerate(rows)], pageInfo=dict(hasNextPage=more)))))
        if errors:
            data["errors"] = [{"message": "sensitive-example"}]
        out = io.StringIO()
        with patch.object(subprocess, "run", side_effect=failure,
                          return_value=subprocess.CompletedProcess([], 0, json.dumps(data))) as run, redirect_stdout(out):
            delivery.report(7)
        run.assert_called_once()
        self.assertIn("timeout", run.call_args.kwargs)
        self.assertEqual(run.call_args.args[0][:3], ["gh", "api", "graphql"])
        self.assertNotIn("mutation", str(run.call_args))
        self.assertNotIn("sensitive-example", out.getvalue())
        return out.getvalue()

    def test_outcomes(self):
        a = pr("CHANGES_REQUESTED", "APPROVED", attempts=[(2, "SUCCESS"), (1, "FAILURE")])
        a["reviews"]["nodes"].reverse()
        out = self.collect(a, pr("APPROVED", attempts=[(1, "SUCCESS")], merged=False),
                           pr("DISMISSED"), pr("APPROVED", age=9), pr("APPROVED", clipped=True))
        for part in ["4 authored", "3 merged", "4.0 h", "1 approved", "1 changes requested",
                     "2 unknown", "1 change requests", "1 passed", "1 failed", "1 rerun"]:
            self.assertIn(part, out)

    def test_gaps(self):
        a = pr()
        a["commits"]["nodes"] = []
        b = pr(attempts=[(1, None)])
        b["commits"]["nodes"][0]["commit"]["checkSuites"]["nodes"].append(dict(workflowRun=None))
        self.assertIn("truncated", self.collect(a, b, more=True))
        self.assertIn("0 authored", self.collect())
        self.assertIn("unavailable", self.collect({"createdAt": a["createdAt"]}))
        self.assertIn("unavailable", self.collect(errors=True))
        c = pr("APPROVED", "CHANGES_REQUESTED", attempts=[(1, "SUCCESS")])
        c["reviews"]["nodes"][0]["submittedAt"] = c["reviews"]["nodes"][1]["submittedAt"]
        c["commits"]["nodes"][0]["commit"]["checkSuites"]["pageInfo"]["hasNextPage"] = True
        out = self.collect(c)
        self.assertIn("1 unknown", out)
        self.assertIn("0 passed", out)
        self.assertIn("unavailable", self.collect(failure=subprocess.TimeoutExpired("sensitive-example", 1)))
        self.assertIn("unavailable", self.collect({"sensitive-example": 1}))

    def pages(self, pages, ticks=None):
        def response(i, rows):
            info = dict(hasNextPage=True, endCursor=f"cursor{i}")
            data = dict(data=dict(viewer=dict(pullRequests=dict(nodes=rows, pageInfo=info))))
            return subprocess.CompletedProcess([], 0, json.dumps(data))
        replies = [response(i, rows) for i, rows in enumerate(pages)]
        out = io.StringIO()
        with patch.object(subprocess, "run", side_effect=replies) as run, redirect_stdout(out), patch(
                "time.monotonic", side_effect=ticks, return_value=0):
            delivery.report(7)
        self.assertEqual(len(replies), run.call_count)
        for i, call in enumerate(run.call_args_list):
            if i:
                self.assertIn(f"cursor=cursor{i-1}", call.args[0])
            self.assertLessEqual(call.kwargs["timeout"], 20)
        return out.getvalue()

    def test_paginated(self):
        a = dict(pr(attempts=[(1, "SUCCESS"), (1, "SUCCESS")]), id="a")
        b = dict(pr(attempts=[(2, "SUCCESS")]), id="b")
        c = dict(pr(attempts=[(1, "FAILURE")]), id="c")
        out = self.pages([[a, b], [b, c, dict(pr(age=10), id="d")]])
        self.assertIn("3 authored", out)
        self.assertIn("1/3 (33%)", out)
        self.assertIn("1 failed, 1 unknown", out)
        self.assertNotIn("truncated", out)

    def test_limits(self):
        pages = [[dict(pr(),id=str(i))] for i in range(10)]
        self.assertIn("truncated", self.pages(pages))
        self.assertIn("truncated", self.pages([pages[0], [{}]]))
        self.assertIn("truncated", self.pages(pages[:1], [0, 0, 60]))

    def test_production(self):
        def deployed(environment="production", truncated=False, incomplete=False):
            row = pr()
            merged = delivery.timestamp(row["mergedAt"])
            statuses = [dict(state=state, createdAt=(merged + timedelta(hours=h)).isoformat())
                        for state, h in [("SUCCESS", -1), ("FAILURE", 0), ("SUCCESS", 3), ("SUCCESS", 1)]]
            deployment = dict(environment=environment, statuses=dict(
                pageInfo=dict(hasNextPage=incomplete), nodes=statuses))
            row["mergeCommit"] = dict(deployments=dict(
                pageInfo=dict(hasNextPage=truncated), nodes=[deployment]))
            return row
        rows = [deployed(), deployed("Production"), deployed(incomplete=True), deployed(truncated=True),
                dict(pr(), mergeCommit=None)]
        self.assertIn("1 confirmed, 4 unknown, median open to success 5.0 h", self.collect(*rows))

    def test_deployment_access(self):
        denied = subprocess.CompletedProcess([], 1, "sensitive-example")
        page = dict(nodes=[dict(pr(),id="a")], pageInfo=dict(hasNextPage=False))
        ok = subprocess.CompletedProcess([], 0, json.dumps(dict(data=dict(viewer=dict(pullRequests=page)))))
        out = io.StringIO()
        with patch.object(subprocess, "run", side_effect=[denied,ok]) as run, redirect_stdout(out):
            delivery.report(7)
        self.assertIn("deployments", run.call_args_list[0].args[0][-1])
        self.assertNotIn("deployments", run.call_args_list[1].args[0][-1])
        self.assertIn("1 authored", out.getvalue())
        self.assertIn("0 confirmed, 1 unknown, median open to success unknown", out.getvalue())
        self.assertNotIn("sensitive-example", out.getvalue())

    def test_missing_time(self):
        row = pr("APPROVED", "CHANGES_REQUESTED")
        row["reviews"]["nodes"][0]["submittedAt"] = None
        self.assertIn("1 unknown", self.collect(row))
        row["reviews"]["nodes"].pop()
        self.assertIn("1 unknown", self.collect(row))
