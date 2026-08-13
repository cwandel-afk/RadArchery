# Stage RadArchery into the Steam Workshop upload folder.
#
# WHY THIS EXISTS. The upload folder used to be one junction pointing at the whole mod
# directory, which meant `planning/` and `tools/` shipped to subscribers. It is now a real
# directory containing a junction to `42/` (all actual game content, so it is always live)
# plus COPIES of the root files in $rootFiles. Copies drift -- `preview.png` silently shipped
# a stale 256x256 thumbnail twice because the Workshop copy is not part of any junction. Run
# this before every upload and that cannot happen.
#
# Dropping a name from $rootFiles is enough to stop shipping it: the prune step below deletes
# any loose file in the destination that is no longer listed. Without that prune, removing a
# name would leave the last copy sitting in the upload folder and it would ship forever --
# the same silent-staleness bug in a new costume.
#
# Idempotent: safe to run any number of times. Re-creates the junction if it is missing.
#
#   powershell -ExecutionPolicy Bypass -File tools\sync-workshop.ps1

$ErrorActionPreference = "Stop"

$repo     = Split-Path $PSScriptRoot -Parent
$workshop = Join-Path $repo "..\..\Workshop\RadArchery"
$dest     = Join-Path $workshop "Contents\mods\RadArchery"

# Root files that ship. Everything not listed here (planning/, tools/, and anything an editor
# leaves behind such as preview.png~) is deliberately excluded from the upload.
# CLAUDE.md is deliberately NOT shipped: it is the authoring guide for this repo, not player
# documentation, and it is full of decompiled-engine notes and TODOs that mean nothing to a
# subscriber. README.md is the player-facing one.
$rootFiles = @("mod.info", "preview.png", "README.md")

if (-not (Test-Path $workshop)) { throw "Workshop folder not found: $workshop" }

if (-not (Test-Path $dest)) {
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    Write-Output "created $dest"
}

# `42/` is a junction, not a copy, so game content is never stale.
$anims = Join-Path $dest "42"
if (Test-Path $anims) {
    $link = Get-Item $anims -Force
    if ($link.LinkType -ne "Junction") {
        throw "$anims exists but is not a junction. Remove it by hand and re-run."
    }
} else {
    # /J junctions do not require elevation; symlinks would.
    cmd /c mklink /J "$anims" "$(Join-Path $repo '42')" | Out-Null
    Write-Output "junction 42 -> $(Join-Path $repo '42')"
}

foreach ($f in $rootFiles) {
    $src = Join-Path $repo $f
    if (-not (Test-Path $src)) { throw "missing root file: $src" }
    Copy-Item $src (Join-Path $dest $f) -Force
}

# Prune anything previously shipped that is no longer listed, so removing a name from
# $rootFiles actually stops shipping it instead of freezing the last copy in place.
# Files only -- `42` is the junction and must never be touched here.
$pruned = @()
foreach ($old in Get-ChildItem $dest -File -Force) {
    if ($rootFiles -notcontains $old.Name) {
        Remove-Item $old.FullName -Force
        $pruned += $old.Name
    }
}

# preview.png also lives at the Workshop ROOT -- that is the copy Steam uses for the listing
# thumbnail, and it is the one that has gone stale before.
Copy-Item (Join-Path $repo "preview.png") (Join-Path $workshop "preview.png") -Force

# Verify rather than assume: every shipped file must match its source byte for byte.
$bad = @()
foreach ($f in $rootFiles) {
    $a = (Get-FileHash (Join-Path $repo $f) -Algorithm MD5).Hash
    $b = (Get-FileHash (Join-Path $dest $f) -Algorithm MD5).Hash
    if ($a -ne $b) { $bad += "Contents\mods\RadArchery\$f" }
}
$a = (Get-FileHash (Join-Path $repo "preview.png") -Algorithm MD5).Hash
$b = (Get-FileHash (Join-Path $workshop "preview.png") -Algorithm MD5).Hash
if ($a -ne $b) { $bad += "preview.png (Workshop root)" }

if ($bad.Count -gt 0) {
    Write-Output "MISMATCH after sync:"
    $bad | ForEach-Object { Write-Output "  $_" }
    exit 1
}

$excluded = Get-ChildItem $repo -Force |
    Where-Object { $_.Name -ne "42" -and $rootFiles -notcontains $_.Name } |
    ForEach-Object { $_.Name }

Write-Output "synced -> $dest"
Write-Output "  shipped:  42\ (junction), $($rootFiles -join ', ')"
if ($excluded) { Write-Output "  excluded: $($excluded -join ', ')" }
if ($pruned)   { Write-Output "  pruned:   $($pruned -join ', ') (no longer shipped)" }
Write-Output "OK"
