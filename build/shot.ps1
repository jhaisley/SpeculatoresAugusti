# Focus a window and capture the primary screen to a JPEG, without the computer-use screenshot
# tool (its window hiding knocks the fullscreen game out of focus).
# Usage: shot.ps1 <out.jpg> [ProcessName] [width]
param([Parameter(Mandatory)][string]$Out, [string]$Name = 'FalloutNV', [int]$Width = 1456)
& (Join-Path $PSScriptRoot 'focus.ps1') $Name | Out-Null
Start-Sleep -Milliseconds 600
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
$h = [int]($b.Height * $Width / $b.Width)
$small = New-Object System.Drawing.Bitmap $bmp, $Width, $h
$small.Save($Out, [System.Drawing.Imaging.ImageFormat]::Jpeg)
$g.Dispose(); $bmp.Dispose(); $small.Dispose()
Write-Output $Out
