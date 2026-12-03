#!/bin/sh
# Make this clone chezmoi's source and apply it to $HOME. Anything chezmoi
# would overwrite is moved to a timestamped backup first: chezmoi itself only
# guards files it has written before.
set -eu

# Under Git Bash, pwd -W gives the C:/... form chezmoi.exe understands.
repo=$(cd -P "$(dirname "$0")" && { pwd -W 2>/dev/null || pwd; })
backup="$HOME/.local/state/dotfiles/backup/$(date +%Y%m%dT%H%M%S)"

move_aside() {
    mkdir -p "$backup/$(dirname "$1")"
    mv "$HOME/$1" "$backup/$1"
    printf 'moved ~/%s to %s\n' "$1" "$backup/$1"
}

config=${XDG_CONFIG_HOME:-$HOME/.config}/chezmoi
mkdir -p "$config"
# A fixed umask, so a login shell and the sync service, whose umasks may
# differ, agree on file modes.
printf "sourceDir = '%s'\numask = 0o022\n" "$repo" >"$config/chezmoi.toml"

status=$(chezmoi status)
printf '%s\n' "$status" | while IFS= read -r line; do
    # The second column is how the target differs from what chezmoi would write.
    [ "$(printf '%s\n' "$line" | cut -c2)" = M ] || continue
    target=$(printf '%s\n' "$line" | cut -c4-)
    # Real directories are kept; a path may also be gone because a symlinked
    # parent was already moved aside.
    { [ -L "$HOME/$target" ] || [ -f "$HOME/$target" ]; } || continue
    # Files merged in place (modify_) build on what is there.
    case $(basename "$(chezmoi source-path "$HOME/$target")") in
    modify_*) continue ;;
    esac
    move_aside "$target"
done
# Everything that differed is backed up by now. Without --force, chezmoi would
# refuse to recreate a file it wrote before that was just moved aside.
chezmoi apply --no-tty --force
# gh auth setup-git rewrites credential.https://github.com.helper, so this key,
# which matches the same URLs, keeps git-credential-gh-account after gh's.
# --global would write to chezmoi's ~/.config/git/config when ~/.gitconfig does
# not exist yet.
git config --file "$HOME/.gitconfig" --replace-all credential.https://github.com/.helper gh-account
