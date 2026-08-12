param(
    [string]$ShortcutName = "Server Desk"
)

$ErrorActionPreference = "Stop"
$packageRoot = $PSScriptRoot
$launcher = Join-Path $packageRoot "Server Desk.vbs"
if (-not (Test-Path -LiteralPath $launcher -PathType Leaf)) {
    throw "Server Desk.vbs was not found beside this installer."
}

$desktop = [Environment]::GetFolderPath("Desktop")
$shortcutPath = Join-Path $desktop ($ShortcutName + ".lnk")
$wscript = Join-Path $env:WINDIR "System32\wscript.exe"
$powershell = (Get-Command powershell.exe -ErrorAction Stop).Source

$shell = New-Object -ComObject WScript.Shell
$link = $shell.CreateShortcut($shortcutPath)
$link.TargetPath = $wscript
$link.Arguments = '"' + $launcher + '"'
$link.WorkingDirectory = $packageRoot
$link.Description = "Open Server Desk, the local development server manager"
$link.IconLocation = $powershell + ",0"
$link.Save()

Write-Output ("Created " + $shortcutPath)
