<#
.SYNOPSIS
  Backs up everything that defines the keyboard layout before a firmware deploy.

.DESCRIPTION
  Copies config/ (keymap, conf, west.yml), build.yaml and the dongle shield config to a
  timestamped folder OUTSIDE the repo, records the git commit, the fork revision and the
  SHA-256 of the keymap, and creates a local git tag so the exact state can be restored.

  Limit: layout edits made live with ZMK Studio are stored only in the dongle's flash and
  cannot be read back by this script. Keep durable changes in config/sofle.keymap.

.PARAMETER OutDir
  Root folder for backups. Defaults to ~/zmk-backups/sofle.

.PARAMETER NoTag
  Do not create the git tag.

.EXAMPLE
  .\scripts\backup-keymap.ps1
#>
[CmdletBinding()]
param(
    [string]$OutDir = (Join-Path $HOME 'zmk-backups\sofle'),
    [switch]$NoTag
)

$ErrorActionPreference = 'Stop'

$repo = (& git -C $PSScriptRoot rev-parse --show-toplevel).Trim()
if (-not $repo) { throw 'Not inside a git repository.' }
$keymap = Join-Path $repo 'config\sofle.keymap'
if (-not (Test-Path -LiteralPath $keymap)) { throw "Keymap not found: $keymap" }

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$dest = Join-Path $OutDir $stamp
New-Item -ItemType Directory -Force -Path $dest | Out-Null

Copy-Item -LiteralPath (Join-Path $repo 'config') -Destination (Join-Path $dest 'config') -Recurse
Copy-Item -LiteralPath (Join-Path $repo 'build.yaml') -Destination $dest
$shield = Join-Path $repo 'boards\shields\sofle'
if (Test-Path -LiteralPath $shield) {
    Copy-Item -LiteralPath $shield -Destination (Join-Path $dest 'sofle-shield') -Recurse
}

$commit = (& git -C $repo rev-parse HEAD).Trim()
$dirty = [bool](& git -C $repo status --porcelain -- config boards build.yaml)
$hash = (Get-FileHash -LiteralPath $keymap -Algorithm SHA256).Hash
$west = Get-Content -LiteralPath (Join-Path $repo 'config\west.yml') -Raw
$rev = if ($west -match 'revision:\s*(\S+)') { $Matches[1] } else { 'unknown' }

@(
    "created:        $stamp"
    "repo commit:    $commit"
    "uncommitted:    $dirty"
    "fork revision:  $rev"
    "keymap sha256:  $hash"
    ''
    'To restore: copy config\ back into the repo, or: git checkout <tag> -- config'
) | Set-Content -LiteralPath (Join-Path $dest 'metadata.txt') -Encoding utf8

if (-not $NoTag) {
    $tag = "backup/keymap-$stamp"
    & git -C $repo tag $tag $commit
    Write-Host "Git tag: $tag"
}

Write-Host "Backup saved to $dest"
Write-Host "Keymap SHA-256: $hash"
if ($dirty) { Write-Warning 'There are uncommitted changes in config/boards/build.yaml; the copy contains them but the tag does not.' }
