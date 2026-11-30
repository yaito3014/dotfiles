# Loaded from $PROFILE by a line install.ps1 adds, so it works wherever
# Documents is and for both Windows PowerShell and PowerShell 7.
if (Get-Command mise -ErrorAction SilentlyContinue) {
    mise activate pwsh | Out-String | Invoke-Expression
}
# direnv's hook requires PowerShell 7.2.
if ($PSVersionTable.PSVersion -ge [version]'7.2' -and (Get-Command direnv -ErrorAction SilentlyContinue)) {
    # direnv evaluates .envrc with the first bash on PATH, which is the WSL
    # launcher in System32. Git's usr\bin\bash.exe, unlike its bin\bash.exe
    # wrapper, adds no Git variables or PATH entries for direnv to export.
    $Git = Get-Command git -ErrorAction SilentlyContinue
    if ($Git) { $env:DIRENV_BASH = Join-Path (Split-Path (Split-Path $Git.Source)) 'usr\bin\bash.exe' }
    direnv hook pwsh | Out-String | Invoke-Expression
}
oh-my-posh init pwsh --config "$HOME/.oh-my-posh/config.toml" | Invoke-Expression
$LocalProfile = Join-Path $HOME '.config\powershell\profile.local.ps1'
if (Test-Path $LocalProfile) { . $LocalProfile }
