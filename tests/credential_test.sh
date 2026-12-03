#!/bin/sh
# Tests for the GitHub account each repository's credentials come from, against
# a throwaway HOME and a gh stub whose active account is "active" and which
# knows "yaito3014" and "active". Also runs under Git Bash on Windows.
set -eu

repo=$(cd -P "$(dirname "$0")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
failures=0

unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME GH_TOKEN GITHUB_TOKEN
export GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
# gh's default host, which must not decide whose github.com token git gets.
export GH_HOST=ghe.example.com

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    failures=$((failures + 1))
}

mkdir -p "$scratch/bin"
cat >"$scratch/bin/gh" <<'EOF'
#!/bin/sh
known() { case $1 in yaito3014 | active) return 0 ;; esac; return 1; }
case "$1 $2" in
"auth token")
    shift 2
    host=$GH_HOST user=
    while [ $# -gt 0 ]; do
        case $1 in
        --hostname) host=$2 && shift ;;
        --user) user=$2 && shift ;;
        esac
        shift
    done
    [ "$host" = github.com ] && known "$user" && echo "token-$user" && exit 0
    exit 1
    ;;
"auth git-credential")
    # Like gh's own helper: the active account, unless git asks for another.
    while IFS='=' read -r k v; do
        [ -n "$k" ] || break
        [ "$k" = username ] && [ "$v" != active ] && exit 1
    done
    printf 'username=active\npassword=token-active\n'
    ;;
*) exit 1 ;;
esac
EOF
chmod +x "$scratch/bin/gh"

h=$(mktemp -d "$scratch/home.XXXXXX")
PATH="$scratch/bin:$h/.local/bin:$PATH"
if [ "$(uname -s | cut -c1-5)" = MINGW ] || [ "$(uname -s | cut -c1-4)" = MSYS ]; then
    export USERPROFILE
    USERPROFILE=$(cygpath -w "$h")
fi
export HOME="$h"

# What gh auth setup-git leaves in ~/.gitconfig, which apply.sh must work with.
gh_setup_git() {
    git config --global --replace-all credential.https://github.com.helper ""
    git config --global --add credential.https://github.com.helper '!gh auth git-credential'
}

gh_setup_git
"$repo/apply.sh" >/dev/null
printf '[credential "https://github.com/org"]\n\tusername = active\n' >"$h/.config/git/config.local"

# The account git gets credentials for when accessing github.com/$1.
account() {
    path=$1
    shift
    printf 'protocol=https\nhost=github.com\npath=%s\n\n' "$path" |
        git "$@" credential fill 2>/dev/null | sed -n 's/^password=token-//p'
}

[ "$(account yaito3014/dotfiles.git)" = yaito3014 ] ||
    fail "unmapped: did not use yaito3014 while another account is active"
[ "$(account org/repo.git)" = active ] ||
    fail "mapped: did not use the account config.local maps the owner to"
[ "$(account yaito3014/dotfiles.git -c credential.username=active)" = active ] ||
    fail "override: credential.username on the command line did not win"

gh_setup_git
[ "$(account yaito3014/dotfiles.git)" = yaito3014 ] ||
    fail "setup-git: gh auth setup-git dropped the helper"

"$repo/apply.sh" >/dev/null
[ "$(git config --global --get-all credential.https://github.com/.helper | wc -l)" -eq 1 ] ||
    fail "rerun: registered the helper more than once"

[ "$failures" -eq 0 ] || exit 1
echo "credential_test: ok"
