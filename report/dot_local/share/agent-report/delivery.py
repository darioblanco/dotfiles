"""Optional read-only GitHub queries. Keep only the printed aggregates."""
import json
import statistics
import subprocess
import time
from collections import Counter
from datetime import datetime, timedelta, timezone

DEPLOYMENTS = """mergeCommit {
     deployments(first: 3, environments: ["production"]) {
      pageInfo { hasNextPage }
      nodes { environment statuses(first: 5) { pageInfo { hasNextPage } nodes { state createdAt } } }
     }
    }"""
QUERY = """query($cursor: String) {
 viewer {
  pullRequests(first: 50, after: $cursor, orderBy: {field: CREATED_AT, direction: DESC}) {
   pageInfo { hasNextPage endCursor }
   nodes {
    id createdAt mergedAt """ + DEPLOYMENTS + """
    reviews(first: 50, states: [APPROVED, CHANGES_REQUESTED, DISMISSED]) {
     pageInfo { hasNextPage }
     nodes { state submittedAt }
    }
    commits(last: 1) {
     nodes { commit { checkSuites(first: 30) {
      pageInfo { hasNextPage }
      nodes { conclusion workflowRun { runAttempt } }
     } } }
    }
   }
  }
 }
}"""


def timestamp(value):
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def production_time(pr):
    # Discard incomplete history rather than reporting a later success as the first.
    try:
        deployments = pr["mergeCommit"]["deployments"]
        if deployments["pageInfo"]["hasNextPage"]:
            return None
        successes = []
        for deployment in deployments["nodes"]:
            if deployment["environment"] != "production":
                continue
            statuses = deployment["statuses"]
            if statuses["pageInfo"]["hasNextPage"]:
                return None
            for event in statuses["nodes"]:
                if event["state"] == "SUCCESS" and timestamp(event["createdAt"]) >= timestamp(pr["mergedAt"]):
                    successes.append(timestamp(event["createdAt"]))
        return min(successes, default=None)
    except (ValueError, KeyError, TypeError, AttributeError, OverflowError):
        return None


def summarize(rows, days, clipped):
    hours, production, first, ci = [], [], Counter(), Counter()
    changes = reviewed = covered = passed = failed = unavailable = 0
    for pr in rows:
        if pr["mergedAt"]:
            hours.append((timestamp(pr["mergedAt"]) - timestamp(pr["createdAt"])).total_seconds() / 3600)
            unavailable += "mergeCommit" not in pr
            deployed = production_time(pr)
            if deployed:
                production.append((deployed - timestamp(pr["createdAt"])).total_seconds() / 3600)
        reviews = pr["reviews"]
        if reviews and not reviews["pageInfo"]["hasNextPage"]:
            events = sorted(reviews["nodes"], key=lambda r: r.get("submittedAt") or "")
            changes += sum(e["state"] == "CHANGES_REQUESTED" for e in events)
            if events:
                reviewed += 1
                if events[0].get("submittedAt") and (len(events) == 1 or events[0]["submittedAt"] != events[1]["submittedAt"]):
                    first[events[0]["state"]] += 1

        # A green rerun does not establish a first-attempt success.
        commits = pr["commits"]["nodes"]
        suites = commits[0]["commit"]["checkSuites"] if commits else None
        if not suites or suites["pageInfo"]["hasNextPage"]:
            continue
        runs = [s for s in suites["nodes"] if s["workflowRun"]]
        covered += bool(runs)
        if any(s["workflowRun"]["runAttempt"] == 1 and s["conclusion"] == "FAILURE" for s in runs):
            failed += 1
        elif runs and all(s["workflowRun"]["runAttempt"] == 1 and s["conclusion"] == "SUCCESS" for s in runs):
            passed += 1
        for suite in runs:
            if suite["workflowRun"]["runAttempt"] > 1:
                ci["rerun"] += 1
            else:
                ci[suite["conclusion"]] += 1

    median = f"{statistics.median(hours):.1f} h" if hours else "unknown"
    unknown = len(rows) - first["APPROVED"] - first["CHANGES_REQUESTED"]
    print(f"GitHub • last {days} days by creation • {len(rows)} authored PRs, {len(hours)} merged"
          + (" (truncated)" if clipped else ""))
    print(f"  Median open to merge for merged PRs: {median}")
    print(f"  First formal review: {first['APPROVED']} approved, {first['CHANGES_REQUESTED']} changes requested,"
          f" {unknown} unknown. {changes} change requests across {reviewed} PRs with recorded reviews.")
    print(f"  Actions suites on last commits ({covered} PRs): {ci['SUCCESS']} passed, {ci['FAILURE']} failed"
          f" on attempt one, {ci['rerun']} rerun (initial result unknown). Other states omitted.")
    share = f"{passed}/{len(rows)} ({passed / len(rows):.0%})" if rows else "n/a"
    print(f"  PRs with all visible Actions suites green on attempt one at latest head: {share},"
          f" {failed} failed, {len(rows) - passed - failed} unknown.")
    lead = f"{statistics.median(production):.1f} h" if production else "unknown"
    if unavailable:
        print(f"  Deployment field unavailable for {unavailable} merged PRs.")
    print(f"  GitHub production on merge commit: {len(production)} confirmed, {len(hours)-len(production)} unknown,"
          f" median open to success {lead}. No agent attribution or PR-wide first-pass inference.")


def report(days):
    cutoff = datetime.now(timezone.utc) - timedelta(days=days)
    deadline = time.monotonic() + 60
    by_id, cursor, clipped = {}, None, True
    query = QUERY
    pages = 0
    while pages < 10:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            break
        cmd = ["gh", "api", "graphql", "-f", "query=" + query]
        if cursor:
            cmd.extend(["-f", "cursor=" + cursor])
        try:
            proc = subprocess.run(cmd, check=False, timeout=min(20, remaining), stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL)
            # A token can read PRs but lack deployment access. Retry once without that field.
            payload = {} if proc.returncode else json.loads(proc.stdout)
            errors = payload.get("errors") or []
            if query == QUERY and (proc.returncode or any("mergeCommit" in (e.get("path") or []) for e in errors)):
                query = QUERY.replace(DEPLOYMENTS, "")
                continue
            proc.check_returncode()
            if errors:
                raise ValueError
            page = payload["data"]["viewer"]["pullRequests"]
            pages += 1
            for row in page["nodes"]:
                if timestamp(row["createdAt"]) >= cutoff:
                    by_id.setdefault(row["id"], row)
            if not page["pageInfo"]["hasNextPage"] or any(
                    timestamp(row["createdAt"]) < cutoff for row in page["nodes"]):
                clipped = False
                break
            next_cursor = page["pageInfo"].get("endCursor")
            if not next_cursor or next_cursor == cursor:
                break
            cursor = next_cursor
        except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError, AttributeError, OverflowError):
            if not by_id:
                print("GitHub metadata unavailable. Check gh authentication and read access.")
                return
            break
    try:
        summarize(list(by_id.values()), days, clipped)
    except (ValueError, KeyError, TypeError, AttributeError, OverflowError):
        print("GitHub metadata unavailable. Check response format.")
