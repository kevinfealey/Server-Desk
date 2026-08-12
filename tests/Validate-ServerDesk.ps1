$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$requiredFiles = @(
    "README.md",
    "CONTRIBUTING.md",
    "SECURITY.md",
    "Server Desk.vbs",
    "Install-DesktopShortcut.ps1",
    "server-desk.ps1",
    "server-desk-inspector.ps1",
    "server-desk-library.ps1"
)

function Assert-Condition {
    param(
        [bool]$Condition,
        [string]$Message
    )
    if (-not $Condition) { throw $Message }
}

foreach ($file in $requiredFiles) {
    $path = Join-Path $repoRoot $file
    Assert-Condition (Test-Path -LiteralPath $path -PathType Leaf) ("Missing required file: " + $file)
}

foreach ($file in @("server-desk.ps1", "server-desk-inspector.ps1", "server-desk-library.ps1", "Install-DesktopShortcut.ps1")) {
    $path = Join-Path $repoRoot $file
    $tokens = $null
    $errors = $null
    [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$errors) | Out-Null
    Assert-Condition ($errors.Count -eq 0) ("PowerShell parse failure in " + $file + ": " + (($errors | ForEach-Object Message) -join "; "))
}

$mainPath = Join-Path $repoRoot "server-desk.ps1"
$tokens = $null
$parseErrors = $null
$mainAst = [System.Management.Automation.Language.Parser]::ParseFile($mainPath, [ref]$tokens, [ref]$parseErrors)
$pathAst = $mainAst.Find({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq "Get-PathCandidates"
}, $true)
Assert-Condition ($null -ne $pathAst) "Get-PathCandidates was not found."
. ([scriptblock]::Create($pathAst.Extent.Text))
$sampleCommand = '"C:\Users\Public\Projects\My API\node_modules\vite\bin\vite.js" --host 127.0.0.1'
$candidates = @(Get-PathCandidates -CommandLine $sampleCommand)
Assert-Condition ($candidates -contains 'C:\Users\Public\Projects\My API\node_modules\vite\bin\vite.js') "Quoted paths with spaces are not detected."

$identityAst = $mainAst.Find({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq "Assert-TargetIdentity"
}, $true)
Assert-Condition ($null -ne $identityAst) "Assert-TargetIdentity was not found."
. ([scriptblock]::Create($identityAst.Extent.Text))
$currentProcess = Get-CimInstance -ClassName Win32_Process -Filter ("ProcessId = {0}" -f $PID)
$currentRow = [PSCustomObject]@{
    Pid = $PID
    ProcessName = [string]$currentProcess.Name
    ExecutablePath = [string]$currentProcess.ExecutablePath
    CommandLine = [string]$currentProcess.CommandLine
}
Assert-Condition ($null -ne (Assert-TargetIdentity -Row $currentRow)) "Current process identity did not verify."
$mismatch = $currentRow.PSObject.Copy()
$mismatch.ProcessName = "definitely-not-this-process.exe"
$rejected = $false
try { $null = Assert-TargetIdentity -Row $mismatch } catch { $rejected = $true }
Assert-Condition $rejected "Mismatched process identity was not rejected."

$launcher = Get-Content -LiteralPath (Join-Path $repoRoot "Server Desk.vbs") -Raw
Assert-Condition ($launcher -match "server-desk\.ps1") "The launcher does not reference server-desk.ps1."

$inspectorLoad = Get-Content -LiteralPath (Join-Path $repoRoot "server-desk.ps1") -Raw
Assert-Condition ($inspectorLoad -match "server-desk-inspector\.ps1") "The main script does not load the inspector helper."
Assert-Condition ($inspectorLoad -match "server-desk-library\.ps1") "The main script does not load the library helper."
Assert-Condition ($inspectorLoad -match "LibraryPanel") "The main script does not define the project library view."

$libraryLoad = Get-Content -LiteralPath (Join-Path $repoRoot "server-desk-library.ps1") -Raw
Assert-Condition ($libraryLoad -match "Get-LibraryLaunchProfile") "The library helper does not define launch discovery."
Assert-Condition ($libraryLoad -match "PortOverride") "The library helper does not define port overrides."

. (Join-Path $repoRoot "server-desk-library.ps1")
$fixtureRoot = Join-Path $env:TEMP ("server-desk-library-validation-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $fixtureRoot -Force | Out-Null
try {
    Set-Content -LiteralPath (Join-Path $fixtureRoot "package.json") -Value '{"scripts":{"dev":"vite"}}' -Encoding UTF8
    $profile = Get-LibraryLaunchProfile -Folder $fixtureRoot
    Assert-Condition ($profile.Command -eq "npm.cmd") "Package discovery did not select npm.cmd."
    Assert-Condition ($profile.Arguments -eq "run dev") "Package discovery did not select the dev script."
    $item = New-LibraryItem -Folder $fixtureRoot
    $item.PortOverride = 4317
    $launchArguments = Get-LibraryLaunchArguments -Item $item
    Assert-Condition ($launchArguments -match "--port 4317") "The npm port override was not injected."
    $nestedFolder = Join-Path $fixtureRoot "nested"
    New-Item -ItemType Directory -Path $nestedFolder -Force | Out-Null
    Assert-Condition (Test-LibraryPathWithin -Candidate $nestedFolder -Folder $fixtureRoot) "Library path containment failed."
} finally {
    if (Test-Path -LiteralPath $fixtureRoot) {
        Remove-Item -LiteralPath $fixtureRoot -Recurse -Force
    }
}

Write-Output "Server Desk validation passed."
