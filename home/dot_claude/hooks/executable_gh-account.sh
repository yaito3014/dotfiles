#!/bin/sh
# Claude Code PreToolUse hook on Bash: block a gh command when the repository
# it acts on maps to a GitHub account other than gh's active one, and say how
# to run it as that account. git picks the account by itself through
# git-credential-gh-account; gh uses the active one unless GH_TOKEN is set.
set -eu

input=$(cat)
field() {
  printf '%s' "$input" | jq -r "$1 // empty"
}
command=$(field .tool_input.command)
cwd=$(field .cwd)

# An explicit token already picks the account.
case $command in *GH_TOKEN=* | *GITHUB_TOKEN=*) exit 0 ;; esac
[ -z "${GH_TOKEN-}${GITHUB_TOKEN-}" ] || exit 0

origin() {
  git -C "$cwd" remote get-url origin 2>/dev/null |
    sed -nE 's#^(https://|git@)github\.com[:/]([^/]+/[^/]+)$#\2#p' || :
}
# The repository a gh invocation $1 names, if any. gh fills {owner}/{repo} in
# API paths from the working directory, so those name none.
named() {
  {
    printf '%s\n' "$1" | grep -oE '(-R|--repo)[[:space:]=]+[^[:space:]]+' |
      sed -E 's/^(-R|--repo)[[:space:]=]+//' || :
    printf '%s\n' "$1" | grep -oE '(^|[[:space:]"'\''/])repos/[^/[:space:]"'\'']+/[^/[:space:]"'\'']+' |
      sed -E 's#.*repos/##' || :
  } | sed -E "s/[\"']//g; s#^https://github\\.com/##; s#\\.git\$##" | grep -vE '^:|[{]' | head -n 1 || :
}
# The repository of each gh invocation, or "?" for one that names none after
# the command changed directory, where the working directory is unknown. Each
# invocation runs from a command's start to the next separator, so an argument
# that itself contains one cuts it short.
repos=$(printf '%s\n' "$command" | sed -E 's/(&&|\|\||[;&|()])/\n/g' | {
  moved=false
  while IFS= read -r call; do
    call=$(printf '%s\n' "$call" | sed -E 's/^[[:space:]]+//')
    case $call in
    cd | cd[[:space:]]* | pushd | pushd[[:space:]]* | popd*) moved=true ;;
    gh[[:space:]]*)
      case $(printf '%s\n' "$call" | sed -E 's/^gh[[:space:]]+//') in auth*) continue ;; esac
      repo=$(named "$call")
      if [ -n "$repo" ]; then
        printf '%s\n' "$repo"
      elif $moved; then
        echo '?'
      else
        origin
      fi
      ;;
    esac
  done
} | sed 's#\.git$##' | sort -u)
[ -n "$repos" ] || exit 0
if printf '%s\n' "$repos" | grep -qx '?'; then
  echo "A gh command here names no repository and runs after a directory change, so which GitHub account it needs is unknown. Name the repository with -R <owner>/<repo>, or prefix the gh command with GH_TOKEN=\$(gh auth token --hostname github.com --user <account>)." >&2
  exit 2
fi

# The username git would send for github.com/$1, with helpers replaced by one
# that answers without asking anything, so nothing leaves the machine.
mapped() {
  printf 'protocol=https\nhost=github.com\npath=%s\n\n' "$1" |
    (cd "$cwd" 2>/dev/null || :; GIT_TERMINAL_PROMPT=0 git -c credential.helper= \
      -c 'credential.helper=!f() { echo password=none; }; f' credential fill 2>/dev/null) |
    sed -n 's/^username=//p'
}
accounts=$(printf '%s\n' "$repos" | while IFS= read -r r; do mapped "$r"; done | sort -u)
[ -n "$accounts" ] || exit 0
if [ "$(printf '%s\n' "$accounts" | wc -l)" -gt 1 ]; then
  echo "This command acts on repositories mapped to different GitHub accounts ($(printf '%s\n' "$accounts" | paste -sd ' ' -)); split it so each gh command runs as one." >&2
  exit 2
fi
active=$(gh auth status --active --hostname github.com --json hosts \
  --jq '.hosts["github.com"][0].login' 2>/dev/null || :)
# Without gh to ask, which account it would use is unknown.
[ -n "$active" ] && [ "$accounts" != "$active" ] || exit 0
echo "gh would act as $active, but this repository maps to $accounts. Run the command as $accounts by prefixing it with: GH_TOKEN=\$(gh auth token --hostname github.com --user $accounts)" >&2
exit 2
