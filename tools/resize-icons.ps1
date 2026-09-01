<#
.SYNOPSIS
    Downsample RadArchery inventory icons to the 32x32 the vanilla hotbar requires.

.DESCRIPTION
    ISHotbar:render() draws an attached item's icon with the UNSCALED drawTexture overload
    and derives both position terms from the texture's own dimensions (ISHotbar.lua:51-52).
    The arithmetic is exact only for a 32px icon: at slotWidth 60 / height 82, a 32x32 icon
    lands at y = (82-32)/2 = 25, precisely the slot's vertical centre. A 256x256 icon lands
    two slots right and 87px above the panel at 4.3x the slot size.

    Nothing is lost by shrinking: ISInventoryPane.lua:2289 scales item icons to
    math.min(itemHgt - 2, 32), hard-capped at 32px regardless of UI scale.

    Run this after adding any new icon, then verify with:
        (icon sizes are no longer audited -- check 32x32 by hand)

.PARAMETER Size
    Target edge length. Defaults to 32 and there is no good reason to change it.

.NOTES
    Neither PIL nor ImageMagick is available in this environment, and
    C:\Windows\system32\convert.exe is the Windows FAT-conversion utility, NOT ImageMagick.
    This uses System.Drawing, matching tools/sync-workshop.ps1.
#>
[CmdletBinding()]
param(
    [int]$Size = 32
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Drawing

$texturesDir = Join-Path (Split-Path -Parent $PSScriptRoot) "42\media\textures"
if (-not (Test-Path $texturesDir)) {
    Write-Error "Textures directory not found: $texturesDir"
    exit 1
}

function Resize-Bitmap {
    param(
        [System.Drawing.Image]$Source,
        [int]$Width,
        [int]$Height
    )
    $dest = New-Object System.Drawing.Bitmap $Width, $Height, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($dest)
    try {
        $g.InterpolationMode  = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.PixelOffsetMode    = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
        # SourceCopy so the destination alpha is REPLACED rather than blended. With the
        # default SourceOver, transparent pixels blend toward the empty destination and
        # every icon picks up a dark halo along its edges.
        $g.CompositingMode    = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
        $rect = New-Object System.Drawing.Rectangle 0, 0, $Width, $Height
        $g.DrawImage($Source, $rect)
    } finally {
        $g.Dispose()
    }
    return $dest
}

$changed    = 0
$skipped    = 0
$undersized = 0
$failed     = 0

foreach ($file in Get-ChildItem -Path $texturesDir -Filter "Item_*.png" | Sort-Object Name) {
    $stream = $null
    $image  = $null

    try {
        # Read the whole file into memory FIRST. Image.FromFile keeps a lock on the source for
        # the lifetime of the Image, so saving back over the same path throws the notoriously
        # unhelpful "A generic error occurred in GDI+". This read is wrapped separately so a
        # corrupt/non-PNG/locked file is reported by name and reason, then the batch moves on
        # instead of dying on the first bad file with a raw .NET stack trace.
        try {
            $bytes  = [System.IO.File]::ReadAllBytes($file.FullName)
            $stream = New-Object System.IO.MemoryStream (,$bytes)
            $image  = [System.Drawing.Image]::FromStream($stream)
        } catch {
            Write-Host ("  {0,-44} FAILED to read: {1}" -f $file.Name, $_.Exception.Message)
            $failed++
            continue
        }

        if ($image.Width -eq $Size -and $image.Height -eq $Size) {
            Write-Host ("  {0,-44} already {1}x{1}" -f $file.Name, $Size)
            $skipped++
            continue
        }

        if ($image.Width -lt $Size -or $image.Height -lt $Size) {
            # Never upscale. An image smaller than the target on either axis would otherwise
            # skip the halving loop below and go straight to a bicubic ENLARGE in the final
            # step -- blurry, and worse, it would then LOOK correct at 32x32, hiding a
            # real defect behind a passing audit.
            Write-Host ("  {0,-44} {1}x{2} is smaller than {3}x{3}; skipping, will not upscale" -f $file.Name, $image.Width, $image.Height, $Size)
            $undersized++
            continue
        }

        $original = "{0}x{1}" -f $image.Width, $image.Height

        # Halve repeatedly rather than reducing in one step. GDI+'s HighQualityBicubic does
        # not prefilter adequately at an 8:1 reduction (256 -> 32) and the single-step
        # result aliases badly on the thin bow limbs and string. Loop while EITHER dimension
        # is still more than 2x the target -- with -and, a non-square source like 256x64
        # would stop halving as soon as its short axis (64) dropped to 2x target, then take
        # its long axis (256) down to 32 in one uncontrolled 8:1 jump.
        $current = $image
        $owned = $false
        try {
            while ($current.Width -gt $Size * 2 -or $current.Height -gt $Size * 2) {
                # Clamp each axis at $Size while halving. Without this, an extreme-aspect
                # source (e.g. 100000x50) marches its short axis straight through $Size to
                # 0 while the long axis still has halvings left to do, and
                # `New-Object System.Drawing.Bitmap w, 0, ...` throws. Once an axis hits the
                # clamp it stops changing (half of $Size clamps right back to $Size), while
                # the still-oversized axis keeps halving until the loop condition goes
                # false, so this still terminates -- it just never reaches zero.
                $w = [Math]::Max($Size, [int]($current.Width / 2))
                $h = [Math]::Max($Size, [int]($current.Height / 2))
                $next = Resize-Bitmap -Source $current -Width $w -Height $h
                if ($owned) { $current.Dispose() }
                $current = $next
                $owned = $true
            }

            $final = Resize-Bitmap -Source $current -Width $Size -Height $Size
        } finally {
            # Runs on the success path too (replacing the old post-loop dispose), and also
            # if Resize-Bitmap throws mid-loop or on the final step, so a failure on one
            # file can no longer leak the intermediate GDI+ bitmap.
            if ($owned) { $current.Dispose() }
        }

        try {
            $final.Save($file.FullName, [System.Drawing.Imaging.ImageFormat]::Png)
        } finally {
            $final.Dispose()
        }

        Write-Host ("  {0,-44} {1} -> {2}x{2}" -f $file.Name, $original, $Size)
        $changed++
    } catch {
        Write-Host ("  {0,-44} FAILED: {1}" -f $file.Name, $_.Exception.Message)
        $failed++
    } finally {
        if ($image)  { $image.Dispose() }
        if ($stream) { $stream.Dispose() }
    }
}

Write-Host ""
Write-Host ("{0} resized, {1} already correct." -f $changed, $skipped)
if ($undersized -gt 0) {
    Write-Host ("{0} skipped: smaller than {1}x{1}, not upscaled." -f $undersized, $Size)
}
if ($failed -gt 0) {
    Write-Host ("{0} failed to process; see errors above." -f $failed)
}
Write-Host "Icons are no longer audited (retired 2026-09-01) -- confirm 32x32 by hand."

if ($failed -gt 0) {
    exit 1
}
