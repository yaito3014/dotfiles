# dotfiles

On a fresh Debian or Ubuntu machine:

```sh
sh -c "$(curl -fsSL https://sh.yai.to)"
```

`sh.yai.to` and `ps.yai.to` redirect to `install.sh` and `install.ps1` on
`main`; keep the `https://`, since the script is piped into a shell.

This installs what is missing (git, zsh, jq, chezmoi, mise, oh-my-posh), clones
this repository into `~/.local/share/dotfiles`, applies `home/` to `$HOME` with
[chezmoi](https://www.chezmoi.io) (moving files it would overwrite to
`~/.local/state/dotfiles/backup/`), makes zsh the login shell, and registers
this machine as a self-hosted runner of `yaito3014/ops`. Re-running it is safe.

After that, every push to `main` reaches each machine within seconds: the
`notify` workflow dispatches to `yaito3014/ops`, which runs a job on every
online runner that touches `/run/dotfiles-sync/trigger`, and
`dotfiles-sync.path` fast-forwards the clone and runs `chezmoi apply`. A
5-minute timer covers missed triggers.

Files are copies, so change them here and push rather than editing them in
`$HOME`. A file edited in place is left alone and fails the sync until
resolved: `chezmoi diff` shows the difference, and `chezmoi apply --force
<file>` discards the edit. `~/.claude/settings.json` is the exception: Claude
Code writes it, so its own keys are kept and only the keys in
`home/.chezmoitemplates/claude-settings.json` are overwritten.

Git pushes to GitHub as `yaito3014` whichever `gh` account is active. To use
another logged-in account for an owner, map it in `~/.config/git/config.local`,
which stays on the machine:

```ini
[credential "https://github.com/<owner>"]
	username = <account>
```

For a single command, `git -c credential.username=<account> push`. gh's own
credential helper only hands out the active account's token, so `apply.sh`
registers `git-credential-gh-account` after it to fetch any other with `gh
auth token --user`. `gh` itself still acts as the active account, so a Claude
Code hook stops `gh` commands that would act as the wrong one and says which
`GH_TOKEN` to run them with.

Set `DOTFILES_RUNNER=0` to skip the runner (the timer still syncs), or
`DOTFILES_DIR` to apply from another clone.

## Windows

From an elevated PowerShell (or a normal one with `$env:DOTFILES_RUNNER = '0'`):

```powershell
irm https://ps.yai.to | iex
```

This installs what is missing with winget (Git for Windows, jq, mise,
oh-my-posh, direnv) and chezmoi into `~\.local\bin`, applies the same files
minus the zsh, bash and systemd ones, adds a line to the PowerShell profiles
that loads `~\.config\powershell\profile.ps1`, and allows local scripts for
the current user so that profile can run. It also sets `HOME` to the user
profile when it is unset, which direnv needs. In PowerShell 7.2 and later the
profile hooks direnv up with `DIRENV_BASH` pointing at Git's bash, since the
first `bash` on PATH starts WSL. `apply.sh` and `dotfiles-sync` run under Git
Bash, which the Claude Code hook needs anyway.

Syncing works as on Linux: the runner service, as NETWORK SERVICE, writes
`C:\ProgramData\dotfiles-sync\trigger`, and the `dotfiles-sync` scheduled
task, started at logon as the user, runs `dotfiles-sync` when that file changes
and at least every 5 minutes, logging to `~\.local\state\dotfiles\sync.log`.
