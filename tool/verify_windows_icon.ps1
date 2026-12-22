# Fails the build when an executable carries no icon at all.
# Usage: powershell -File tool/verify_windows_icon.ps1 <exe>
param(
    [Parameter(Mandatory = $true)]
    [string]$Path
)

Add-Type -AssemblyName System.Drawing
$resolved = (Resolve-Path -LiteralPath $Path).Path
$icon = [System.Drawing.Icon]::ExtractAssociatedIcon($resolved)
if ($null -eq $icon) {
    throw "No icon could be extracted from $resolved"
}
Write-Host "Icon present in $resolved ($($icon.Width)x$($icon.Height))"
