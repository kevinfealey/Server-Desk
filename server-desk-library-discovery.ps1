# Nested workspace discovery extension for Server Desk.
# A configured folder is a library root. Runnable child folders become individual cards.

function Get-LibraryProjectFolders {
    param(
        [string]$Root,
        [int]$MaxDepth = 6
    )
    if ([string]::IsNullOrWhiteSpace($Root)) { return @() }
    if (-not (Test-Path -LiteralPath $Root -PathType Container)) { return @() }
    $resolvedRoot = (Resolve-Path -LiteralPath $Root -ErrorAction SilentlyContinue).Path
    if ([string]::IsNullOrWhiteSpace($resolvedRoot)) { return @() }

    $excludedNames = @{}
    foreach ($name in @(
        ".git", ".hg", ".svn", ".next", ".nuxt", ".turbo", ".cache", ".parcel-cache",
        "node_modules", "dist", "build", "out", "coverage", "test-results", ".venv",
        "venv", "__pycache__", "bin", "obj", "target", "vendor"
    )) {
        $excludedNames[$name] = $true
    }

    $queue = New-Object System.Collections.Queue
    $queue.Enqueue([PSCustomObject]@{ Path = $resolvedRoot.TrimEnd('\'); Depth = 0 })
    $seen = @{}
    $projects = @()

    while ($queue.Count -gt 0) {
        $current = $queue.Dequeue()
        $currentPath = [string]$current.Path
        $pathKey = $currentPath.ToLowerInvariant()
        if ($seen.ContainsKey($pathKey)) { continue }
        $seen[$pathKey] = $true

        $profile = Get-LibraryLaunchProfile -Folder $currentPath
        if ($profile -and -not [string]::IsNullOrWhiteSpace([string]$profile.Command)) {
            $projects += [PSCustomObject]@{
                Folder = $currentPath.TrimEnd('\')
                Profile = $profile
            }
        }

        if ([int]$current.Depth -ge $MaxDepth) { continue }
        foreach ($child in @(Get-ChildItem -LiteralPath $currentPath -Directory -Force -ErrorAction SilentlyContinue)) {
            if ($excludedNames.ContainsKey($child.Name.ToLowerInvariant())) { continue }
            $childPath = $child.FullName.TrimEnd('\')
            try { $childPath = (Resolve-Path -LiteralPath $childPath -ErrorAction Stop).Path.TrimEnd('\') } catch { continue }
            if (-not (Test-LibraryPathWithin -Candidate $childPath -Folder $resolvedRoot)) { continue }
            if ($seen.ContainsKey($childPath.ToLowerInvariant())) { continue }
            $queue.Enqueue([PSCustomObject]@{
                Path = $childPath
                Depth = [int]$current.Depth + 1
            })
        }
    }
    return @($projects)
}

function Get-LibraryScopeText {
    param($Item)
    $rootPath = [string]$Item.RootFolder
    if ([string]::IsNullOrWhiteSpace($rootPath)) { $rootPath = [string]$Item.Folder }
    $rootResolved = Resolve-LibraryPath -Path $rootPath
    $itemResolved = Resolve-LibraryPath -Path ([string]$Item.Folder)
    if ($rootResolved -ieq $itemResolved) {
        return "CONFIGURED ROOT  /  $rootResolved"
    }
    if ($itemResolved.StartsWith($rootResolved + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
        $relative = $itemResolved.Substring($rootResolved.Length + 1)
        return "DISCOVERED  /  $rootResolved  >  $relative"
    }
    return "LIBRARY FOLDER  /  $itemResolved"
}

function New-LibraryItem {
    param(
        [string]$Folder,
        [string]$RootFolder,
        [switch]$AutoDiscovered
    )
    $resolved = (Resolve-Path -LiteralPath $Folder -ErrorAction Stop).Path.TrimEnd('\')
    if ([string]::IsNullOrWhiteSpace($RootFolder)) { $RootFolder = $resolved }
    else { $RootFolder = (Resolve-Path -LiteralPath $RootFolder -ErrorAction Stop).Path.TrimEnd('\') }
    $profile = Get-LibraryLaunchProfile -Folder $resolved
    $name = Split-Path -Path $resolved -Leaf
    if ([string]::IsNullOrWhiteSpace($name)) { $name = $resolved }
    return [PSCustomObject]@{
        Id = [guid]::NewGuid().ToString("N")
        Name = $name
        Folder = $resolved
        RootFolder = $RootFolder
        AutoDiscovered = [bool]$AutoDiscovered
        Command = $profile.Command
        Arguments = $profile.Arguments
        Detection = $profile.Detection
        IconKind = $profile.IconKind
        PortStyle = $profile.PortStyle
        PortOverride = $null
        LastRun = ""
        LastPid = 0
        LastPort = 0
    }
}

function Save-Library {
    try {
        $directory = Split-Path -Path $script:LibraryPath -Parent
        if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
            New-Item -ItemType Directory -Path $directory -Force | Out-Null
        }
        $payload = [PSCustomObject]@{
            Version = 2
            Roots = @($script:LibraryRoots)
            ExcludedFolders = @($script:LibraryExclusions)
            Items = @($script:LibraryItems)
        }
        $payload | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $script:LibraryPath -Encoding UTF8
    } catch {
        Show-Toast -Message "Could not save the project library: $($_.Exception.Message)" -Error
    }
}

function Load-Library {
    $script:LibraryItems = @()
    $script:LibraryRoots = @()
    $script:LibraryExclusions = @()
    if (-not (Test-Path -LiteralPath $script:LibraryPath -PathType Leaf)) { return }
    try {
        $payload = Get-Content -LiteralPath $script:LibraryPath -Raw -ErrorAction Stop | ConvertFrom-Json
        foreach ($rootValue in @($payload.Roots)) {
            if ([string]::IsNullOrWhiteSpace([string]$rootValue)) { continue }
            $rootPath = Resolve-LibraryPath -Path ([string]$rootValue)
            if (-not (@($script:LibraryRoots | Where-Object { $_ -ieq $rootPath }).Count)) {
                $script:LibraryRoots += $rootPath
            }
        }
        foreach ($excludedValue in @($payload.ExcludedFolders)) {
            if ([string]::IsNullOrWhiteSpace([string]$excludedValue)) { continue }
            $excludedPath = Resolve-LibraryPath -Path ([string]$excludedValue)
            if (-not (@($script:LibraryExclusions | Where-Object { $_ -ieq $excludedPath }).Count)) {
                $script:LibraryExclusions += $excludedPath
            }
        }
        foreach ($entry in @($payload.Items)) {
            if (-not $entry) { continue }
            $folder = [string]$entry.Folder
            if ([string]::IsNullOrWhiteSpace($folder)) { continue }
            $rootFolder = $folder
            if ($entry.PSObject.Properties["RootFolder"] -and -not [string]::IsNullOrWhiteSpace([string]$entry.RootFolder)) {
                $rootFolder = [string]$entry.RootFolder
            }
            $rootFolder = Resolve-LibraryPath -Path $rootFolder
            $folder = Resolve-LibraryPath -Path $folder
            if (-not (@($script:LibraryRoots | Where-Object { $_ -ieq $rootFolder }).Count)) {
                $script:LibraryRoots += $rootFolder
            }
            $portOverride = $null
            if ($null -ne $entry.PortOverride -and -not [string]::IsNullOrWhiteSpace([string]$entry.PortOverride)) {
                $parsedPort = 0
                if ([int]::TryParse([string]$entry.PortOverride, [ref]$parsedPort) -and $parsedPort -ge 1 -and $parsedPort -le 65535) {
                    $portOverride = $parsedPort
                }
            }
            $lastPid = 0
            if ($null -ne $entry.LastPid) { [int]::TryParse([string]$entry.LastPid, [ref]$lastPid) | Out-Null }
            $lastPort = 0
            if ($null -ne $entry.LastPort) { [int]::TryParse([string]$entry.LastPort, [ref]$lastPort) | Out-Null }
            $autoDiscovered = $false
            if ($entry.PSObject.Properties["AutoDiscovered"]) { $autoDiscovered = [bool]$entry.AutoDiscovered }
            $script:LibraryItems += [PSCustomObject]@{
                Id = if ($entry.Id) { [string]$entry.Id } else { [guid]::NewGuid().ToString("N") }
                Name = if ($entry.Name) { [string]$entry.Name } else { Split-Path -Path $folder -Leaf }
                Folder = $folder
                RootFolder = $rootFolder
                AutoDiscovered = $autoDiscovered
                Command = [string]$entry.Command
                Arguments = [string]$entry.Arguments
                Detection = [string]$entry.Detection
                IconKind = if ($entry.IconKind) { [string]$entry.IconKind } else { "folder" }
                PortStyle = if ($entry.PortStyle) { [string]$entry.PortStyle } else { "none" }
                PortOverride = $portOverride
                LastRun = [string]$entry.LastRun
                LastPid = $lastPid
                LastPort = $lastPort
            }
        }
    } catch {
        $script:LibraryItems = @()
        $script:LibraryRoots = @()
        $script:LibraryExclusions = @()
        return
    }

    if ($script:LibraryRoots.Count -eq 0) {
        foreach ($item in @($script:LibraryItems)) {
            $rootPath = if ($item.RootFolder) { [string]$item.RootFolder } else { [string]$item.Folder }
            if (-not (@($script:LibraryRoots | Where-Object { $_ -ieq $rootPath }).Count)) {
                $script:LibraryRoots += $rootPath
            }
        }
    }
    $changed = Sync-LibraryDiscovery
    if ($changed -gt 0) { Save-Library }
}

function Sync-LibraryDiscovery {
    $changes = 0
    if (-not $script:LibraryRoots) { return 0 }
    $items = @($script:LibraryItems)
    foreach ($rootValue in @($script:LibraryRoots)) {
        $root = Resolve-LibraryPath -Path ([string]$rootValue)
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
        $projects = @(Get-LibraryProjectFolders -Root $root)
        $usableProjects = @($projects | Where-Object {
            $folder = Resolve-LibraryPath -Path ([string]$_.Folder)
            -not (@($script:LibraryExclusions | Where-Object { $_ -ieq $folder }).Count)
        })
        if ($usableProjects.Count -gt 0) {
            $placeholders = @($items | Where-Object {
                $itemRoot = if ($_.RootFolder) { [string]$_.RootFolder } else { [string]$_.Folder }
                ([string]$_.Folder -ieq $root) -and ([string]$itemRoot -ieq $root) -and [string]::IsNullOrWhiteSpace([string]$_.Command)
            })
            foreach ($placeholder in $placeholders) {
                $items = @($items | Where-Object { $_.Id -ne $placeholder.Id })
                $changes++
            }
        }
        foreach ($project in $usableProjects) {
            $folder = Resolve-LibraryPath -Path ([string]$project.Folder)
            $existing = @($items | Where-Object { [string]$_.Folder -ieq $folder } | Select-Object -First 1)
            if ($existing.Count -gt 0) {
                $item = $existing[0]
                if (-not $item.RootFolder) { $item.RootFolder = $root; $changes++ }
                if ($item.AutoDiscovered) {
                    $profile = $project.Profile
                    $item.Command = $profile.Command
                    $item.Arguments = $profile.Arguments
                    $item.Detection = $profile.Detection
                    $item.IconKind = $profile.IconKind
                    $item.PortStyle = $profile.PortStyle
                }
            } else {
                $items += (New-LibraryItem -Folder $folder -RootFolder $root -AutoDiscovered)
                $changes++
            }
        }
        if ($usableProjects.Count -eq 0) {
            $rootItem = @($items | Where-Object { [string]$_.Folder -ieq $root } | Select-Object -First 1)
            if ($rootItem.Count -eq 0) {
                $items += (New-LibraryItem -Folder $root -RootFolder $root)
                $changes++
            }
        }
    }
    $script:LibraryItems = @($items)
    return $changes
}

function Refresh-LibraryDiscovery {
    $changes = Sync-LibraryDiscovery
    Save-Library
    Update-Data
    if ($changes -gt 0) {
        Show-Toast -Message "Library scan updated $changes workspace item(s)."
    } else {
        Show-Toast -Message "Library scan is up to date."
    }
}

function Add-LibraryFolder {
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = "Choose a project root or workspace folder"
    $dialog.ShowNewFolderButton = $false
    if ($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
    try {
        $folder = (Resolve-Path -LiteralPath $dialog.SelectedPath -ErrorAction Stop).Path.TrimEnd('\')
        if (@($script:LibraryRoots | Where-Object { $_ -ieq $folder }).Count -gt 0) {
            Show-Toast -Message "That folder is already a library root."
            return
        }
        $script:LibraryRoots += $folder
        $script:LibraryExclusions = @($script:LibraryExclusions | Where-Object {
            -not (Test-LibraryPathWithin -Candidate $_ -Folder $folder)
        })
        $before = @($script:LibraryItems).Count
        Sync-LibraryDiscovery | Out-Null
        Save-Library
        Update-Data
        $added = @($script:LibraryItems).Count - $before
        Show-Toast -Message "Added $([System.IO.Path]::GetFileName($folder)). Found $added runnable workspace item(s)."
    } catch {
        Show-Toast -Message "Could not add the folder: $($_.Exception.Message)" -Error
    }
}

function Remove-LibraryItem {
    param($Item)
    if (-not (Confirm-Action -Message "Remove $($Item.Name) from the project library? This does not delete the folder." -Title "Remove library item")) { return }
    $folder = Resolve-LibraryPath -Path ([string]$Item.Folder)
    $root = if ($Item.RootFolder) { Resolve-LibraryPath -Path ([string]$Item.RootFolder) } else { $folder }
    if ($Item.AutoDiscovered -and $folder -ieq $root) {
        $script:LibraryRoots = @($script:LibraryRoots | Where-Object { $_ -ine $root })
        $script:LibraryItems = @($script:LibraryItems | Where-Object {
            $itemRoot = if ($_.RootFolder) { [string]$_.RootFolder } else { [string]$_.Folder }
            $itemRoot -ine $root
        })
    } elseif ($Item.AutoDiscovered) {
        if (-not (@($script:LibraryExclusions | Where-Object { $_ -ieq $folder }).Count)) {
            $script:LibraryExclusions += $folder
        }
        $script:LibraryItems = @($script:LibraryItems | Where-Object { [string]$_.Folder -ine $folder })
    } else {
        $script:LibraryItems = @($script:LibraryItems | Where-Object { $_.Id -ne $Item.Id })
        if (@($script:LibraryItems | Where-Object { [string]$_.RootFolder -ieq $root }).Count -eq 0) {
            $script:LibraryRoots = @($script:LibraryRoots | Where-Object { $_ -ine $root })
        }
    }
    Save-Library
    Update-Data
    Show-Toast -Message "Removed $($Item.Name) from the library."
}
