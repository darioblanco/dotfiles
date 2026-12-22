"""Check which everyday commands the installed Claude Code rules prompt for, deny or let through.

    python3 -ISB tests/claude-rules-test.py settings.json

Deny beats ask, and ask beats allow, so one broad ask rule prompts however much is allowed.
"""
import fnmatch
import json
import os
import sys

HOME = os.environ["HOME"]
EXPECTED = {
    "through": [
        "gh api repos/o/r/pulls/1/comments -f body=hi",
        "gh api graphql -F n=1 -f query='query { viewer { login } }'",
        "gh api repos/o/r/contents/a-file?ref=pr-fix",
        "gh api -X POST repos/o/r/issues/1/labels --input labels.json",
        "gh api --method PATCH repos/o/r/pulls/1 -f title=x",
        "gh pr merge 1 --squash",
        "gh secret list",
        "git push --force-with-lease origin feat/x",
        "git push --force-with-lease",
        f"docker run --rm -v {HOME}/Code/app:/app image test",
        "docker run --rm -v $PWD:/app image test",
        "docker run --rm -v $HOME/Code/app:/app -v cache:/root/.cache image test",
        "docker run --mount type=bind,source=/tmp/x,target=/x image",
        "docker run --mount type=bind,target=/x,source=/tmp/x image",
        "docker run -v ~/.config/app:/c image",
        "docker exec db ls /root/.ssh",
        "gh auth status",
        "gh auth status --json hosts --template x",
        "gh release view v1",
        "gh api graphql -f query='mutation { addPullRequestReviewThreadReply(input: {}) { clientMutationId } }'",
    ],
    "ask": [
        "gh api -X DELETE repos/o/r",
        "gh api -XDELETE repos/o/r",
        "gh api repos/o/r --method DELETE",
        "gh api repos/o/r --method=DELETE",
        "gh api graphql -f query='mutation { deleteRef(input: {}) { clientMutationId } }'",
        "gh api -X PATCH repos/o/r -f visibility=public",
        "gh api -X PATCH repos/o/r -F private=false",
        "gh api -X PATCH repos/o/r/git/refs/heads/x -f sha=abc -F force=true",
        "gh api -X PUT repos/o/r/actions/secrets/NAME --input secret.json",
        "gh release create v1 dist/app",
        "gh release new v1",
        "gh release delete v1 --yes",
        "gh config set pager x",
        "gh pr merge 1 --squash --admin",
        "gh secret set TOKEN",
        "gh secret delete TOKEN",
        "gh secret remove TOKEN",
        "gh repo create x --public",
        "gh repo delete o/r --yes",
        "gh repo edit o/r --visibility public",
        "git push --force",
        "git push --force origin feat/x",
        "git push origin feat/x --force",
        "git push origin -f",
        "git push -f origin feat/x",
        "git push origin +feat/x",
        "git push --delete origin feat/x",
        "git push origin --delete feat/x",
        "docker run -v /var/run/docker.sock:/var/run/docker.sock image",
        "docker run -v /:/host image",
        "docker run -v/:/host image",
        "docker run -v /Users:/u image",
        "docker run -v ~/.config:/c image",
        "docker run -v ~/.config/:/c image",
        "docker run -v ~/Library:/l image",
        "docker run --mount type=bind,source=$HOME/.codex,target=/c image",
        "docker run -v \"$HOME\":/h image",
        "docker run --mount type=bind,target=/h,source=$HOME image",
        "docker run -v ~:/h image",
        "docker run -v ~/:/h image",
        "docker run -v $HOME:/h image",
        f"docker run -v {HOME}:/h image",
        f"docker run -v {HOME}/:/h image",
        f"docker run --mount type=bind,source={HOME},target=/h image",
        "docker run -v ~/.ssh:/root/.ssh image",
        f"docker run -v {HOME}/.config/gcloud:/gcloud:ro image",
        "docker create --volume=$HOME/.npmrc:/root/.npmrc image",
        "docker push image",
        "docker cp db:/x .",
        "docker login",
    ],
    "deny": ["git reset --hard", "git clean -fd", "gh auth token", "gh auth status --show-token", "gh auth status -t",
             "gh ext install o/x", "gh extensions install o/x", "gh alias import x"],
}


def matches(command, rules):
    """Bash rules are globs, and a trailing ` *` also matches the command without arguments."""
    globs = [r[5:-1] for r in rules if r.startswith("Bash(")]
    return any(fnmatch.fnmatchcase(command, g) or (g.endswith(" *") and command == g[:-2]) for g in globs)


permissions = json.load(open(sys.argv[1]))["permissions"]
wrong = []
for expected, commands in EXPECTED.items():
    for command in commands:
        got = next((k for k in ("deny", "ask") if matches(command, permissions[k])), "through")
        if got != expected:
            wrong.append(f"{command}: expected {expected}, got {got}")
# `Bash(x:*)` is Claude Code's older prefix form, so a glob must not end that way by accident.
wrong += [f"{r}: ends in :*" for k in ("deny", "ask", "allow") for r in permissions[k] if r.endswith(":*)")]
if wrong:
    sys.exit("\n".join(wrong))
