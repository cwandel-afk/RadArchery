# Stage RadArcheryReforged into the Steam Workshop upload folder.
#
# WHY THIS EXISTS. The upload folder used to be one junction pointing at the whole mod
# directory, which meant the then-existing `planning/` and `tools/` shipped to subscribers. It
# is now a real directory containing a junction to `42/` (all game content, so it is always live)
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
$workshop = Join-Path $repo "..\..\Workshop\RadArcheryReforged"
$dest     = Join-Path $workshop "Contents\mods\RadArcheryReforged"

# Root files that ship. Everything not listed here (tools/, omcp/, and anything an editor
# leaves behind such as preview.png~) is deliberately excluded from the upload.
# CLAUDE.md is deliberately NOT shipped: it is the authoring guide for this repo, not player
# documentation, and it is full of decompiled-engine notes and TODOs that mean nothing to a
# subscriber. README.md is the player-facing one.
$rootFiles = @("mod.info", "preview.png", "README.md")

# Files that ship to the WORKSHOP ROOT rather than into Contents\mods\RadArcheryReforged. Steam reads
# both of these from there: `preview.png` is the listing thumbnail and `workshop.txt` is the
# listing DESCRIPTION, title and tags. Neither is under the `42` junction, so both drift.
# `workshop.txt` was authored only in the Workshop folder until 2026-08-13 and went stale
# exactly as `preview.png` had -- it was still advertising three arrows carved from twigs long
# after the crafting rework shipped six. It now lives in the repo and is copied and verified
# here like everything else.
$workshopRootFiles = @("preview.png", "workshop.txt")

if (-not (Test-Path $workshop)) { throw "Workshop folder not found: $workshop" }

# Refuse to stage source the comment audit rejects. Run before any copying, so a blocked run
# leaves the upload folder exactly as it was.
#
# IT NOW GATES ON LUA TOO (--all), since 2026-09-04. It gated on scripts/*.txt alone while
# 42/media/lua still carried a backlog: a stray `//` or an unpaired `/*` in a script makes
# ScriptParser drop the WHOLE file, so the items in it cease to exist with nothing in
# console.txt, while a malformed Lua comment cannot break anything. That backlog is cleared,
# so the Lua defects are blocking rather than advisory. `/cleanup-comments` clears them.
Write-Output "running comment audit..."
$auditOut = & python (Join-Path $PSScriptRoot "comment-audit.py") --all
if ($LASTEXITCODE -ne 0) {
    $auditOut | ForEach-Object { Write-Output $_ }
    Write-Output ""
    Write-Output "comment audit failed -- run /cleanup-comments, or python tools\comment-audit.py to see why."
    exit 1
}

# Refuse to stage anything while the description still holds an unfilled placeholder. Checked
# before any copying so a blocked run leaves the upload folder exactly as it was. A placeholder
# that reaches Steam is published text, and nothing downstream would catch it.
$placeholders = Select-String -Path (Join-Path $repo "workshop.txt") -Pattern 'PASTE_[A-Z_]+_HERE' -AllMatches
if ($placeholders) {
    Write-Output "workshop.txt still contains a placeholder -- fill it in before uploading:"
    $placeholders | ForEach-Object { Write-Output "  line $($_.LineNumber): $($_.Matches[0].Value)" }
    exit 1
}

# Refuse to stage a description Steam will reject. SubmitItemUpdate fails with EResult 8
# (k_EResultInvalidParam) when the description exceeds 8000 characters, and the failure surfaces
# in-game only as "result=8" -- which reads like a bad workshop ID and sends you hunting the
# wrong thing. That cost a release on 2026-08-17: the 1.2 listing came to 9094 characters and
# every upload attempt bounced.
#
# The submitted string is NOT just the description= lines. SteamWorkshopItem.getSubmitDescription
# joins them with newlines and then APPENDS "\n\n" + "Workshop ID: <id>" + "\nMod ID: <modid>"
# per mod (verified against projectzomboid.jar), so the real budget is ~44 characters tighter
# than the file suggests. Reproduce that here rather than measuring the file alone.
$lines = Get-Content (Join-Path $repo "workshop.txt") -Encoding UTF8
$descBody = ($lines | Where-Object { $_ -like "description=*" } |
             ForEach-Object { $_.Substring("description=".Length) }) -join "`n"
$wsId = ($lines | Where-Object { $_ -like "id=*" } | Select-Object -First 1)
if ($wsId) { $wsId = $wsId.Substring(3) }
$modId = (Get-Content (Join-Path $repo "mod.info") -Encoding UTF8 |
          Where-Object { $_ -like "id=*" } | Select-Object -First 1)
if ($modId) { $modId = $modId.Substring(3) }
$submitted = "$descBody`n`nWorkshop ID: $wsId`nMod ID: $modId"
if ($submitted.Length -gt 8000) {
    Write-Output "workshop.txt description is too long for Steam -- the upload would fail with result=8:"
    Write-Output "  description= lines : $($descBody.Length) chars"
    Write-Output "  submitted to Steam : $($submitted.Length) chars (Steam appends the Workshop ID and Mod ID)"
    Write-Output "  limit              : 8000 chars"
    Write-Output "  over by            : $($submitted.Length - 8000) chars"
    exit 1
}

# Refuse to stage a preview.png the game's uploader will reject. PZ validates the image BEFORE
# it submits anything: SteamWorkshopItem.validatePreviewImage requires a PNG that is square and
# exactly 256x256 or 512x512, at most 1024000 bytes, and validateContents returns that error
# ahead of the upload -- so an oversized preview does not "fail to update", it refuses the whole
# item with "PreviewDimensions".
#
# This is checked here because the byte-for-byte verify at the end of this script only proves the
# staged copy matches the source; it cannot tell you the source itself is unusable. On 2026-09-09
# both mods' art was replaced with a 1024x1024 export and the listing thumbnails simply stopped
# changing -- the staged copies were still the Aug 7 512x512 image, and the `42` junction kept
# content current, so every upload looked like it worked.
#
# Dimensions are read straight out of the PNG IHDR chunk (bytes 16-23, big-endian) rather than
# through System.Drawing, which keeps this script dependency-free.
$previewSrc = Join-Path $repo "preview.png"
if (-not (Test-Path $previewSrc)) { throw "missing preview: $previewSrc" }
$previewLen = (Get-Item $previewSrc).Length
$hdr = New-Object byte[] 24
$fs = [System.IO.File]::OpenRead($previewSrc)
try { $null = $fs.Read($hdr, 0, 24) } finally { $fs.Close() }
$isPng = ($hdr[0] -eq 0x89) -and ($hdr[1] -eq 0x50) -and ($hdr[2] -eq 0x4E) -and ($hdr[3] -eq 0x47) -and
         ($hdr[12] -eq 0x49) -and ($hdr[13] -eq 0x48) -and ($hdr[14] -eq 0x44) -and ($hdr[15] -eq 0x52)
if (-not $isPng) {
    Write-Output "preview.png is not a PNG -- the upload would fail with PreviewFormat."
    exit 1
}
$pw = [BitConverter]::ToUInt32($hdr[19..16], 0)
$ph = [BitConverter]::ToUInt32($hdr[23..20], 0)
if ($previewLen -gt 1024000) {
    Write-Output "preview.png is too large for Steam -- the upload would fail with PreviewFileSize:"
    Write-Output "  file  : $previewLen bytes"
    Write-Output "  limit : 1024000 bytes"
    exit 1
}
if ($pw -ne $ph -or ($pw -ne 256 -and $pw -ne 512)) {
    Write-Output "preview.png is the wrong size -- the upload would fail with PreviewDimensions:"
    Write-Output "  file  : ${pw}x${ph}"
    Write-Output "  allowed: 256x256 or 512x512 (square only)"
    exit 1
}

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

# `common/` is a junction too, for one file: SpriteModelManager reads spriteModels.txt from
# common/media/ ONLY, never 42/media/, so without this the archery target reaches subscribers
# as a flat sprite with no error on either side (2026-09-14-archery-target-v3-plan.md, Task 8).
$commonLink = Join-Path $dest "common"
if (Test-Path $commonLink) {
    $link = Get-Item $commonLink -Force
    if ($link.LinkType -ne "Junction") {
        throw "$commonLink exists but is not a junction. Remove it by hand and re-run."
    }
} else {
    cmd /c mklink /J "$commonLink" "$(Join-Path $repo 'common')" | Out-Null
    Write-Output "junction common -> $(Join-Path $repo 'common')"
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

# These live at the Workshop ROOT -- the copies Steam reads for the listing thumbnail and the
# listing description. Both have gone stale before.
foreach ($f in $workshopRootFiles) {
    $src = Join-Path $repo $f
    if (-not (Test-Path $src)) { throw "missing workshop root file: $src" }
    Copy-Item $src (Join-Path $workshop $f) -Force
}

# Verify rather than assume: every shipped file must match its source byte for byte.
$bad = @()
foreach ($f in $rootFiles) {
    $a = (Get-FileHash (Join-Path $repo $f) -Algorithm MD5).Hash
    $b = (Get-FileHash (Join-Path $dest $f) -Algorithm MD5).Hash
    if ($a -ne $b) { $bad += "Contents\mods\RadArcheryReforged\$f" }
}
foreach ($f in $workshopRootFiles) {
    $a = (Get-FileHash (Join-Path $repo $f) -Algorithm MD5).Hash
    $b = (Get-FileHash (Join-Path $workshop $f) -Algorithm MD5).Hash
    if ($a -ne $b) { $bad += "$f (Workshop root)" }
}

if ($bad.Count -gt 0) {
    Write-Output "MISMATCH after sync:"
    $bad | ForEach-Object { Write-Output "  $_" }
    exit 1
}

$excluded = Get-ChildItem $repo -Force |
    Where-Object { $_.Name -ne "42" -and $_.Name -ne "common" -and $rootFiles -notcontains $_.Name -and $workshopRootFiles -notcontains $_.Name } |
    ForEach-Object { $_.Name }

Write-Output "synced -> $dest"
Write-Output "  shipped:  42\ (junction), common\ (junction), $($rootFiles -join ', ')"
Write-Output "  listing:  $($workshopRootFiles -join ', ') -> $workshop"
Write-Output "  descr:    $($submitted.Length)/8000 chars submitted to Steam ($(8000 - $submitted.Length) spare)"
if ($excluded) { Write-Output "  excluded: $($excluded -join ', ')" }
if ($pruned)   { Write-Output "  pruned:   $($pruned -join ', ') (no longer shipped)" }
Write-Output "OK"
