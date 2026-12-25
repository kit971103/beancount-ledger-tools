#!/bin/sh
# Move the /ledger checkout to the tip of a branch on GitHub, whatever that is: it
# is a read-only mirror.  Run every LEDGER_PULL_INTERVAL seconds by entrypoint.sh
# and on demand by fava's Status page; flock keeps the two apart.
#
#   ledger-pull            pull the branch being served
#   ledger-pull <branch>   switch to <branch> (e.g. a pull request's) and pull it;
#                          the periodic pull follows it until the next switch
#   ledger-pull --list     print the repository's branches, one per line
#
# The branch being served is kept in $LEDGER_BRANCH_FILE (default
# /tmp/ledger-branch); without it, $LEDGER_BRANCH (default master).  The file is
# in memory on Cloud Run, so a restarted instance serves $LEDGER_BRANCH again.
set -eu
: "${LEDGER_REPO:?set LEDGER_REPO=<owner>/<repo>}"
: "${GITHUB_TOKEN:?set GITHUB_TOKEN to a read-only token for $LEDGER_REPO}"
URL="https://x-access-token:${GITHUB_TOKEN}@github.com/${LEDGER_REPO}.git"
STATE="${LEDGER_BRANCH_FILE:-/tmp/ledger-branch}"

if [ "${1:-}" = "--list" ]; then
	git ls-remote --heads "$URL" | sed 's|.*refs/heads/||'
	exit 0
fi

exec 9>/tmp/ledger-pull.lock
flock 9

if [ -n "${1:-}" ]; then
	BRANCH="$1"
	# Only a real branch name, and only one that exists on GitHub.
	git check-ref-format --branch "$BRANCH" >/dev/null
	if ! git ls-remote --exit-code --heads "$URL" "refs/heads/$BRANCH" >/dev/null; then
		echo "no branch '$BRANCH' in $LEDGER_REPO" >&2
		exit 1
	fi
else
	BRANCH="${LEDGER_BRANCH:-master}"
	if [ -s "$STATE" ]; then
		chosen=$(cat "$STATE")
		# A pull request's branch is usually deleted once merged: fall back.
		if git ls-remote --exit-code --heads "$URL" "refs/heads/$chosen" >/dev/null; then
			BRANCH="$chosen"
		else
			echo "branch '$chosen' is gone; back to $BRANCH"
		fi
	fi
fi

git -C /ledger fetch -q --depth 1 "$URL" "refs/heads/$BRANCH"
printf '%s\n' "$BRANCH" >"$STATE"
if [ "$(git -C /ledger rev-parse HEAD)" != "$(git -C /ledger rev-parse FETCH_HEAD)" ]; then
	git -C /ledger reset -q --hard FETCH_HEAD
	echo "ledger updated to $BRANCH at $(git -C /ledger rev-parse --short HEAD)"
fi
