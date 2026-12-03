#!/bin/sh
# Tests for the Claude Code hook that keeps gh commands on the GitHub account
# git maps the repository to, against a throwaway HOME with the repository's git
# config and a gh stub whose active account is $ACTIVE. Also runs under Git Bash
# on Windows.
set -eu

repo=$(cd -P "$(dirname "$0")/.." && pwd)
hook=$repo/home/dot_claude/hooks/executable_gh-account.sh
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
failures=0

unset XDG_CONFIG_HOME GH_TOKEN GITHUB_TOKEN
export GIT_CONFIG_NOSYSTEM=1

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    failures=$((failures + 1))
}

mkdir -p "$scratch/bin" "$scratch/home/.config/git"
cat >"$scratch/bin/gh" <<'EOF'
#!/bin/sh
[ "$1 $2" = "auth status" ] && echo "$ACTIVE" && exit 0
exit 1
EOF
chmod +x "$scratch/bin/gh"
PATH="$scratch/bin:$PATH"
export HOME="$scratch/home"
cp "$repo/home/dot_config/git/config" "$HOME/.config/git/config"
printf '[credential "https://github.com/org"]\n\tusername = other\n' >"$HOME/.config/git/config.local"

own=$scratch/own
git init -q "$own"
git -C "$own" remote add origin https://github.com/yaito3014/x.git
theirs=$scratch/theirs
git init -q "$theirs"
git -C "$theirs" remote add origin https://github.com/org/x.git
plain=$scratch/plain
mkdir "$plain"

# Runs the hook as active account $1 on command $3 in directory $2, leaving its
# exit status in $status and its message in $out.
run() {
    out=$(jq -n --arg cwd "$2" --arg command "$3" \
        '{hook_event_name: "PreToolUse", tool_name: "Bash", cwd: $cwd, tool_input: {command: $command}}' |
        ACTIVE=$1 sh "$hook" 2>&1) && status=0 || status=$?
}

allows() {
    run "$@"
    [ "$status" -eq 0 ] && [ -z "$out" ]
}

blocks_for() {
    account=$1
    shift
    run "$@"
    [ "$status" -eq 2 ] && printf '%s\n' "$out" | grep -qF -- "gh auth token --hostname github.com --user $account"
}

allows other "$own" 'git status' || fail "not gh: blocked"
allows yaito3014 "$own" 'gh pr create --fill' || fail "matching: blocked"
blocks_for yaito3014 other "$own" 'gh pr create --fill' ||
    fail "mismatch: did not block with the mapped account"
# shellcheck disable=SC2016 # expanded by the hook's caller, not here
allows other "$own" 'GH_TOKEN=$(gh auth token --user yaito3014) gh pr create --fill' ||
    fail "explicit token: blocked"
allows other "$own" 'gh auth status' || fail "gh auth: blocked"
blocks_for other yaito3014 "$own" 'gh pr view 1 -R org/repo' ||
    fail "-R: did not use the owner of the named repository"
blocks_for other yaito3014 "$plain" 'gh pr view 1 --repo=org/repo' ||
    fail "--repo=: did not use the owner of the named repository"
blocks_for other yaito3014 "$plain" 'gh pr view 1 -R "org/repo"' ||
    fail "-R \"\": kept the quotes in the repository"
blocks_for other yaito3014 "$plain" "gh pr view 1 --repo='org/repo'" ||
    fail "--repo='': kept the quotes in the repository"
blocks_for other yaito3014 "$plain" 'gh pr view 1 -R https://github.com/org/repo' ||
    fail "-R URL: did not use the owner in the URL"
blocks_for other yaito3014 "$plain" 'gh api repos/org/repo/pulls -f title=x' ||
    fail "api: did not use the owner in the endpoint"
blocks_for other yaito3014 "$theirs" 'gh api repos/{owner}/{repo}/issues/1/comments -f body=x' ||
    fail "api placeholders: did not use the working directory's repository"
run yaito3014 "$own" "cd $theirs && gh pr create --fill"
{ [ "$status" -eq 2 ] && printf '%s\n' "$out" | grep -qF -- '-R <owner>/<repo>'; } ||
    fail "cd: did not block a gh command whose repository is unknown"
blocks_for other yaito3014 "$own" "cd $theirs && gh pr view 1 -R org/x" ||
    fail "cd with -R: did not use the named repository"
blocks_for yaito3014 other "$own" 'git push && gh pr create --fill' ||
    fail "compound: missed gh after another command"
allows other "$plain" 'gh api user' || fail "no repository: blocked"
allows "" "$own" 'gh pr create --fill' || fail "no active account: blocked"
run yaito3014 "$own" 'gh pr view 1 -R org/repo && gh pr view 2'
{ [ "$status" -eq 2 ] && printf '%s\n' "$out" | grep -q 'different GitHub accounts'; } ||
    fail "mixed owners: did not block"

[ "$failures" -eq 0 ] || exit 1
echo "gh_account_hook_test: ok"
