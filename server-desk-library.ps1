# Project library support for Server Desk. The main script owns the window and live socket model;
# this file owns folder profiles, launch discovery, persistence, and library cards.

function Get-LibraryIconGlyph {
    param([string]$Kind)
    switch ($Kind) {
        "node" { return [string][char]0xE943 }
        "python" { return [string][char]0xE943 }
        "dotnet" { return [string][char]0xE943 }
        "docker" { return [string][char]0xE774 }
        "powershell" { return [string][char]0xE756 }
        default { return [string][char]0xE8B7 }
    }
}

function Get-LibraryIconBrushName {
    param($Status)
    if ($Status.Running) { return "Signal" }
    if ($Status.StatusText -eq "MISSING FOLDER") { return "Danger" }
    if ($Status.StatusText -eq "NEEDS SETUP") { return "Warning" }
    return "Blue"
}

function Get-LibraryLaunchProfile {
    param([string]$Folder)

    $folderPath = (Resolve-Path -LiteralPath $Folder -ErrorAction Stop).Path
    $packagePath = Join-Path $folderPath "package.json"
    if (Test-Path -LiteralPath $packagePath -PathType Leaf) {
        try {
            $package = Get-Content -LiteralPath $packagePath -Raw -ErrorAction Stop | ConvertFrom-Json
            if ($package -and $package.scripts) {
                foreach ($scriptName in @("dev", "start", "serve", "preview", "develop")) {
                    $property = $package.scripts.PSObject.Properties[$scriptName]
                    if ($property -and -not [string]::IsNullOrWhiteSpace([string]$property.Value)) {
                        return [PSCustomObject]@{
                            Command = "npm.cmd"
                            Arguments = "run $scriptName"
                            Detection = "package.json / scripts.$scriptName"
                            IconKind = "node"
                            PortStyle = "npm"
                        }
                    }
                }
            }
        } catch { }
    }

    foreach ($scriptName in @("dev.ps1", "start.ps1", "run.ps1")) {
        $scriptPath = Join-Path $folderPath $scriptName
        if (Test-Path -LiteralPath $scriptPath -PathType Leaf) {
            return [PSCustomObject]@{
                Command = "powershell.exe"
                Arguments = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "' + $scriptPath + '"'
                Detection = $scriptName
                IconKind = "powershell"
                PortStyle = "none"
            }
        }
    }

    $compose = @("compose.yaml", "compose.yml", "docker-compose.yml") | ForEach-Object {
        Join-Path $folderPath $_
    } | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
    if ($compose) {
        return [PSCustomObject]@{
            Command = "docker.exe"
            Arguments = "compose up"
            Detection = (Split-Path -Path $compose -Leaf)
            IconKind = "docker"
            PortStyle = "none"
        }
    }

    $project = Get-ChildItem -LiteralPath $folderPath -Filter "*.csproj" -File -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($project) {
        return [PSCustomObject]@{
            Command = "dotnet.exe"
            Arguments = 'run --project "' + $project.FullName + '"'
            Detection = $project.Name
            IconKind = "dotnet"
            PortStyle = "dotnet"
        }
    }

    $manage = Join-Path $folderPath "manage.py"
    if (Test-Path -LiteralPath $manage -PathType Leaf) {
        return [PSCustomObject]@{
            Command = "python.exe"
            Arguments = '"' + $manage + '" runserver'
            Detection = "manage.py"
            IconKind = "python"
            PortStyle = "django"
        }
    }

    $pyprojectPath = Join-Path $folderPath "pyproject.toml"
    $hasUvicorn = $false
    if (Test-Path -LiteralPath $pyprojectPath -PathType Leaf) {
        try { $hasUvicorn = [bool]((Get-Content -LiteralPath $pyprojectPath -Raw -ErrorAction Stop) -match "(?i)uvicorn|fastapi") } catch { }
    }
    $pythonEntry = @("app.py", "main.py") | ForEach-Object {
        Join-Path $folderPath $_
    } | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
    if ($hasUvicorn -and $pythonEntry) {
        $module = (Split-Path -Path $pythonEntry -Leaf) -replace '\.py$', ''
        return [PSCustomObject]@{
            Command = "python.exe"
            Arguments = "-m uvicorn ${module}:app --reload"
            Detection = "pyproject.toml / uvicorn"
            IconKind = "python"
            PortStyle = "python"
        }
    }

    return [PSCustomObject]@{
        Command = ""
        Arguments = ""
        Detection = "No launch command detected"
        IconKind = "folder"
        PortStyle = "none"
    }
}

function New-LibraryItem {
    param([string]$Folder)
    $resolved = (Resolve-Path -LiteralPath $Folder -ErrorAction Stop).Path.TrimEnd('\')
    $profile = Get-LibraryLaunchProfile -Folder $resolved
    $name = Split-Path -Path $resolved -Leaf
    if ([string]::IsNullOrWhiteSpace($name)) { $name = $resolved }
    return [PSCustomObject]@{
        Id = [guid]::NewGuid().ToString("N")
        Name = $name
        Folder = $resolved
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

function Load-Library {
    $script:LibraryItems = @()
    try {
        if (-not (Test-Path -LiteralPath $script:LibraryPath -PathType Leaf)) { return }
        $payload = Get-Content -LiteralPath $script:LibraryPath -Raw -ErrorAction Stop | ConvertFrom-Json
        foreach ($entry in @($payload.Items)) {
            if (-not $entry) { continue }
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
            $folder = [string]$entry.Folder
            if ([string]::IsNullOrWhiteSpace($folder)) { continue }
            $script:LibraryItems += [PSCustomObject]@{
                Id = if ($entry.Id) { [string]$entry.Id } else { [guid]::NewGuid().ToString("N") }
                Name = if ($entry.Name) { [string]$entry.Name } else { Split-Path -Path $folder -Leaf }
                Folder = $folder.TrimEnd('\')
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
    }
}

function Save-Library {
    try {
        $directory = Split-Path -Path $script:LibraryPath -Parent
        if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
            New-Item -ItemType Directory -Path $directory -Force | Out-Null
        }
        $payload = [PSCustomObject]@{ Items = @($script:LibraryItems) }
        $payload | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $script:LibraryPath -Encoding UTF8
    } catch {
        Show-Toast -Message "Could not save the project library: $($_.Exception.Message)" -Error
    }
}

function Get-LibraryCommandDisplay {
    param($Item)
    if ([string]::IsNullOrWhiteSpace([string]$Item.Command)) { return "No launch command detected" }
    $text = ([string]$Item.Command + " " + [string]$Item.Arguments).Trim()
    return $text
}

function Get-LibraryLaunchArguments {
    param($Item)
    $arguments = [string]$Item.Arguments
    $port = 0
    if ($null -ne $Item.PortOverride) { $port = [int]$Item.PortOverride }
    if ($port -le 0) { return $arguments }
    if ($arguments -match '\{port\}') { return $arguments.Replace("{port}", [string]$port) }
    switch ([string]$Item.PortStyle) {
        "npm" { return ($arguments + " -- --port " + $port).Trim() }
        "django" { return ($arguments + " 127.0.0.1:" + $port).Trim() }
        "python" { return ($arguments + " --port " + $port).Trim() }
        "dotnet" { return ($arguments + " -- --urls http://127.0.0.1:" + $port).Trim() }
        default { return $arguments }
    }
}

function Get-LibraryLastRunText {
    param($Item)
    if ([string]::IsNullOrWhiteSpace([string]$Item.LastRun)) { return "never" }
    try {
        $when = [DateTime]::Parse([string]$Item.LastRun)
        if ($when.Date -eq (Get-Date).Date) { return $when.ToString("HH:mm") }
        return $when.ToString("MMM d")
    } catch {
        return "unknown"
    }
}

function Resolve-LibraryPath {
    param([string]$Path)
    try { return [System.IO.Path]::GetFullPath((Resolve-Path -LiteralPath $Path -ErrorAction Stop).Path).TrimEnd('\') } catch { }
    try { return [System.IO.Path]::GetFullPath($Path).TrimEnd('\') } catch { return $Path.TrimEnd('\') }
}

function Test-LibraryPathWithin {
    param(
        [string]$Candidate,
        [string]$Folder
    )
    if ([string]::IsNullOrWhiteSpace($Candidate) -or [string]::IsNullOrWhiteSpace($Folder)) { return $false }
    $candidatePath = Resolve-LibraryPath -Path $Candidate
    $folderPath = Resolve-LibraryPath -Path $Folder
    if ($candidatePath -ieq $folderPath) { return $true }
    return $candidatePath.StartsWith($folderPath + '\', [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-LibraryRowMatch {
    param(
        $Item,
        [object[]]$Rows
    )
    foreach ($row in @($Rows)) {
        if ($Item.LastPid -and ([int]$Item.LastPid -eq [int]$row.Pid)) { return $row }
        $restartDirectory = Get-RestartDirectory -CommandLine ([string]$row.CommandLine) -ExecutablePath ([string]$row.ExecutablePath)
        if ($restartDirectory -and (Test-LibraryPathWithin -Candidate $restartDirectory -Folder ([string]$Item.Folder))) { return $row }
        foreach ($candidate in @(Get-PathCandidates -CommandLine ([string]$row.CommandLine))) {
            if (Test-LibraryPathWithin -Candidate $candidate -Folder ([string]$Item.Folder)) { return $row }
        }
    }
    return $null
}

function Get-LibraryStatus {
    param($Item)
    $status = [PSCustomObject]@{
        Running = $false
        StatusText = "READY"
        DetailText = ""
        PortText = "PORT -"
        PidText = "PID -"
        LastRunText = Get-LibraryLastRunText -Item $Item
        Row = $null
    }
    if (-not (Test-Path -LiteralPath $Item.Folder -PathType Container)) {
        $status.StatusText = "MISSING FOLDER"
        $status.DetailText = "Choose EDIT to repair this path."
        return $status
    }
    if ([string]::IsNullOrWhiteSpace([string]$Item.Command)) {
        $status.StatusText = "NEEDS SETUP"
        $status.DetailText = "Choose EDIT and add a launch command."
        return $status
    }
    $row = Get-LibraryRowMatch -Item $Item -Rows $script:CurrentRows
    if ($row) {
        $status.Running = $true
        $status.StatusText = "RUNNING"
        $status.DetailText = [string]$row.Service
        $status.PortText = "PORT $($row.Port)"
        $status.PidText = "PID $($row.Pid)"
        $status.Row = $row
        return $status
    }
    if ($Item.LastPid -and $script:ProcessIndex.ContainsKey([int]$Item.LastPid)) {
        $status.Running = $true
        $status.StatusText = "STARTING"
        $status.DetailText = "Launcher process is still active."
        $status.PidText = "PID $($Item.LastPid)"
    }
    return $status
}

function Set-LibraryPortOverride {
    param(
        $Item,
        [string]$Text
    )
    $value = $Text.Trim()
    if ([string]::IsNullOrWhiteSpace($value)) {
        $Item.PortOverride = $null
        Save-Library
        Update-LibraryView
        return $true
    }
    $port = 0
    if (-not [int]::TryParse($value, [ref]$port) -or $port -lt 1 -or $port -gt 65535) {
        Show-Toast -Message "Port override must be a number from 1 to 65535." -Error
        Update-LibraryView
        return $false
    }
    $Item.PortOverride = $port
    Save-Library
    Update-LibraryView
    return $true
}

function New-LibraryActionButton {
    param(
        [string]$Label,
        $Item,
        [scriptblock]$Action,
        [string]$Foreground = "Muted"
    )
    $button = New-Object System.Windows.Controls.Button
    $button.Content = $Label
    $button.Tag = [PSCustomObject]@{ Item = $Item; Action = $Action }
    $button.Style = $script:Window.FindResource("RowActionButton")
    $button.Foreground = Get-Brush $Foreground
    $button.Add_Click({
        param($sender, $eventArgs)
        $payload = $sender.Tag
        & $payload.Action -Item $payload.Item
    })
    return $button
}

function New-LibraryCard {
    param($Item)
    $status = Get-LibraryStatus -Item $Item
    $outer = New-Object System.Windows.Controls.Border
    $outer.Background = Get-Brush "PanelBg"
    $outer.BorderBrush = if ($status.Running) { Get-Brush "SignalDim" } else { Get-Brush "EdgeSoft" }
    $outer.BorderThickness = New-Object System.Windows.Thickness -ArgumentList 1
    $outer.Padding = New-Object System.Windows.Thickness -ArgumentList 14, 12, 14, 12
    $outer.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 0, 0, 8

    $grid = New-Object System.Windows.Controls.Grid
    foreach ($width in @("52", "*", "126", "220")) {
        $column = New-Object System.Windows.Controls.ColumnDefinition
        if ($width -eq "*") { $column.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star) }
        else { $column.Width = [System.Windows.GridLength]::new([double]$width, [System.Windows.GridUnitType]::Pixel) }
        $grid.ColumnDefinitions.Add($column)
    }

    $iconBorder = New-Object System.Windows.Controls.Border
    $iconBorder.Width = 38
    $iconBorder.Height = 38
    $iconBorder.Background = Get-Brush "PanelRaised"
    $iconBorder.BorderBrush = Get-Brush "Edge"
    $iconBorder.BorderThickness = New-Object System.Windows.Thickness -ArgumentList 1
    $icon = New-TextBlock -Text (Get-LibraryIconGlyph -Kind $Item.IconKind) -FontSize 19 -Brush (Get-LibraryIconBrushName -Status $status) -FontFamily "Segoe MDL2 Assets"
    $icon.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Center
    $icon.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    $iconBorder.Child = $icon
    [System.Windows.Controls.Grid]::SetColumn($iconBorder, 0)
    $grid.Children.Add($iconBorder) | Out-Null

    $details = New-Object System.Windows.Controls.StackPanel
    $titleLine = New-Object System.Windows.Controls.StackPanel
    $titleLine.Orientation = [System.Windows.Controls.Orientation]::Horizontal
    $name = New-TextBlock -Text $Item.Name -FontSize 14 -Brush "Text" -FontWeight ([System.Windows.FontWeights]::SemiBold)
    $name.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
    $titleLine.Children.Add($name) | Out-Null
    $statusLabel = New-TextBlock -Text ("  " + $status.StatusText) -FontSize 8 -Brush (Get-LibraryIconBrushName -Status $status) -FontFamily "Consolas"
    $statusLabel.Margin = New-Object System.Windows.Thickness -ArgumentList 7, 4, 0, 0
    $titleLine.Children.Add($statusLabel) | Out-Null
    $details.Children.Add($titleLine) | Out-Null
    $folderLine = New-TextBlock -Text $Item.Folder -FontSize 8 -Brush "Muted" -FontFamily "Consolas"
    $folderLine.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
    $folderLine.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 5, 0, 0
    $folderLine.ToolTip = $Item.Folder
    $details.Children.Add($folderLine) | Out-Null
    $commandLine = New-TextBlock -Text (Get-LibraryCommandDisplay -Item $Item) -FontSize 8 -Brush "Subtle" -FontFamily "Consolas"
    $commandLine.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
    $commandLine.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 4, 0, 0
    $commandLine.ToolTip = Get-LibraryCommandDisplay -Item $Item
    $details.Children.Add($commandLine) | Out-Null
    [System.Windows.Controls.Grid]::SetColumn($details, 1)
    $grid.Children.Add($details) | Out-Null

    $meta = New-Object System.Windows.Controls.StackPanel
    $portLabel = New-TextBlock -Text "PORT OVERRIDE" -FontSize 8 -Brush "Subtle" -FontFamily "Consolas"
    $meta.Children.Add($portLabel) | Out-Null
    $portBox = New-Object System.Windows.Controls.TextBox
    $portBox.Text = if ($null -ne $Item.PortOverride) { [string]$Item.PortOverride } else { "" }
    $portBox.Width = 80
    $portBox.Height = 25
    $portBox.Background = Get-Brush "PanelRaised"
    $portBox.BorderBrush = Get-Brush "Edge"
    $portBox.BorderThickness = New-Object System.Windows.Thickness -ArgumentList 1
    $portBox.Foreground = Get-Brush "Text"
    $portBox.FontFamily = New-Object System.Windows.Media.FontFamily -ArgumentList "Consolas"
    $portBox.FontSize = 10
    $portBox.Padding = New-Object System.Windows.Thickness -ArgumentList 7, 3, 7, 3
    $portBox.ToolTip = "Optional. Use {port} in Arguments for a custom port-aware command."
    $targetItem = $Item
    $portBox.Add_LostFocus({
        param($sender, $eventArgs)
        Set-LibraryPortOverride -Item $targetItem -Text ([string]$sender.Text) | Out-Null
    }.GetNewClosure())
    $portBox.Add_KeyDown({
        param($sender, $eventArgs)
        if ($eventArgs.Key -eq [System.Windows.Input.Key]::Enter) {
            Set-LibraryPortOverride -Item $targetItem -Text ([string]$sender.Text) | Out-Null
            $eventArgs.Handled = $true
        }
    }.GetNewClosure())
    $meta.Children.Add($portBox) | Out-Null
    $portBrush = if ($status.Running) { "Signal" } else { "Subtle" }
    $portHint = New-TextBlock -Text "$($status.PortText)  /  $($status.PidText)" -FontSize 8 -Brush $portBrush -FontFamily "Consolas"
    $portHint.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 5, 0, 0
    $meta.Children.Add($portHint) | Out-Null
    $lastRun = New-TextBlock -Text "LAST RUN  $($status.LastRunText)" -FontSize 8 -Brush "Subtle" -FontFamily "Consolas"
    $lastRun.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 4, 0, 0
    $meta.Children.Add($lastRun) | Out-Null
    [System.Windows.Controls.Grid]::SetColumn($meta, 2)
    $grid.Children.Add($meta) | Out-Null

    $actions = New-Object System.Windows.Controls.StackPanel
    $actions.Orientation = [System.Windows.Controls.Orientation]::Horizontal
    $actions.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Right
    $runLabel = if ($status.Running) { "STOP" } else { "RUN" }
    $runBrush = if ($status.Running) { "Danger" } else { "Signal" }
    $runAction = if ($status.Running) { { param($Item) Stop-LibraryItem -Item $Item } } else { { param($Item) Start-LibraryItem -Item $Item | Out-Null } }
    $runButton = New-LibraryActionButton -Label $runLabel -Item $Item -Foreground $runBrush -Action $runAction
    $runButton.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 0, 4, 0
    $editButton = New-LibraryActionButton -Label "EDIT" -Item $Item -Foreground "Blue" -Action { param($Item) Edit-LibraryItem -Item $Item }
    $editButton.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 0, 4, 0
    $openButton = New-LibraryActionButton -Label "OPEN" -Item $Item -Foreground "Muted" -Action { param($Item) Open-LibraryFolder -Item $Item }
    $openButton.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 0, 4, 0
    $removeButton = New-LibraryActionButton -Label "REMOVE" -Item $Item -Foreground "Subtle" -Action { param($Item) Remove-LibraryItem -Item $Item }
    $actions.Children.Add($runButton) | Out-Null
    $actions.Children.Add($editButton) | Out-Null
    $actions.Children.Add($openButton) | Out-Null
    $actions.Children.Add($removeButton) | Out-Null
    [System.Windows.Controls.Grid]::SetColumn($actions, 3)
    $grid.Children.Add($actions) | Out-Null

    $outer.Child = $grid
    return $outer
}

function Update-LibraryView {
    if (-not $script:Controls.LibraryList) { return }
    $script:Controls.LibraryList.Children.Clear()
    $runningCount = 0
    $items = @($script:LibraryItems | Sort-Object Name, Folder)
    foreach ($item in $items) {
        $status = Get-LibraryStatus -Item $item
        if ($status.Running) { $runningCount++ }
        $script:Controls.LibraryList.Children.Add((New-LibraryCard -Item $item)) | Out-Null
    }
    $script:Controls.LibraryCount.Text = "{0:D2}" -f $items.Count
    $script:Controls.LibraryRunningCount.Text = "{0:D2}" -f $runningCount
    $script:Controls.LibraryLastBatch.Text = if ($script:LibraryLastBatch) { $script:LibraryLastBatch.ToString("HH:mm:ss") } else { "-" }
    if ($items.Count -gt 0) {
        $script:Controls.LibraryScroll.Visibility = [System.Windows.Visibility]::Visible
        $script:Controls.LibraryEmptyState.Visibility = [System.Windows.Visibility]::Collapsed
    } else {
        $script:Controls.LibraryScroll.Visibility = [System.Windows.Visibility]::Collapsed
        $script:Controls.LibraryEmptyState.Visibility = [System.Windows.Visibility]::Visible
    }
}

function Add-LibraryFolder {
    try {
        $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
        $dialog.Description = "Choose a local workspace or project folder to add to Server Desk."
        $dialog.ShowNewFolderButton = $true
        if ($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
        $folder = (Resolve-Path -LiteralPath $dialog.SelectedPath -ErrorAction Stop).Path.TrimEnd('\')
        if (@($script:LibraryItems | Where-Object { $_.Folder -ieq $folder }).Count -gt 0) {
            Show-Toast -Message "That folder is already in the library."
            return
        }
        $item = New-LibraryItem -Folder $folder
        $script:LibraryItems += $item
        Save-Library
        Update-LibraryView
        if ([string]::IsNullOrWhiteSpace($item.Command)) {
            Show-Toast -Message "Added $($item.Name). Choose EDIT to add its launch command."
        } else {
            Show-Toast -Message "Added $($item.Name) using $($item.Detection)."
        }
    } catch {
        Show-Toast -Message "Could not add the folder: $($_.Exception.Message)" -Error
    }
}

function Open-LibraryFolder {
    param($Item)
    try {
        if (-not (Test-Path -LiteralPath $Item.Folder -PathType Container)) { throw "The folder does not exist." }
        Start-Process -FilePath "explorer.exe" -ArgumentList ('"' + $Item.Folder + '"') -ErrorAction Stop | Out-Null
    } catch {
        Show-Toast -Message "Could not open the folder: $($_.Exception.Message)" -Error
    }
}

function Remove-LibraryItem {
    param($Item)
    if (-not (Confirm-Action -Message "Remove $($Item.Name) from the project library? This does not delete the folder." -Title "Remove library item")) { return }
    $script:LibraryItems = @($script:LibraryItems | Where-Object { $_.Id -ne $Item.Id })
    Save-Library
    Update-LibraryView
    Show-Toast -Message "Removed $($Item.Name) from the library."
}

function Start-LibraryItem {
    param($Item)
    $result = [PSCustomObject]@{ Started = $false; AlreadyRunning = $false; Error = "" }
    try {
        $status = Get-LibraryStatus -Item $Item
        if ($status.Running) {
            $result.AlreadyRunning = $true
            return $result
        }
        if (-not (Test-Path -LiteralPath $Item.Folder -PathType Container)) { throw "The folder does not exist." }
        if ([string]::IsNullOrWhiteSpace([string]$Item.Command)) { throw "No launch command is configured. Choose EDIT first." }
        $arguments = Get-LibraryLaunchArguments -Item $Item
        $process = if ($arguments) {
            Start-Process -FilePath $Item.Command -ArgumentList $arguments -WorkingDirectory $Item.Folder -PassThru -ErrorAction Stop
        } else {
            Start-Process -FilePath $Item.Command -WorkingDirectory $Item.Folder -PassThru -ErrorAction Stop
        }
        $Item.LastRun = (Get-Date).ToString("o")
        $Item.LastPid = [int]$process.Id
        $Item.LastPort = if ($Item.PortOverride) { [int]$Item.PortOverride } else { 0 }
        Save-Library
        $script:LibraryLastBatch = Get-Date
        $result.Started = $true
        Show-Toast -Message "Started $($Item.Name)."
    } catch {
        $result.Error = $_.Exception.Message
        Show-Toast -Message "Could not start $($Item.Name): $($_.Exception.Message)" -Error
    }
    Update-LibraryView
    return $result
}

function Stop-LibraryItem {
    param($Item)
    $status = Get-LibraryStatus -Item $Item
    if (-not $status.Running) {
        Show-Toast -Message "$($Item.Name) is not running."
        return
    }
    if ($status.Row) {
        Stop-ServerTarget -Row $status.Row
        Update-LibraryView
        return
    }
    if (-not (Confirm-Action -Message "Stop the launcher process for $($Item.Name)?" -Title "Stop library item")) { return }
    try {
        $metadata = $script:ProcessIndex[[int]$Item.LastPid]
        if (-not $metadata) { throw "The launcher process is no longer available." }
        $fakeRow = [PSCustomObject]@{
            Pid = [int]$Item.LastPid
            ProcessName = [string]$metadata.Name
            ExecutablePath = [string]$metadata.ExecutablePath
            CommandLine = [string]$metadata.CommandLine
        }
        $null = Assert-TargetIdentity -Row $fakeRow
        Stop-Process -Id ([int]$Item.LastPid) -Force -ErrorAction Stop
        Show-Toast -Message "Stopped $($Item.Name)."
    } catch {
        Show-Toast -Message "Could not stop $($Item.Name): $($_.Exception.Message)" -Error
    }
    Update-Data
}

function Run-AllLibraryItems {
    $items = @($script:LibraryItems)
    if ($items.Count -eq 0) {
        Show-Toast -Message "Add a folder before running the library."
        return
    }
    if (-not (Confirm-Action -Message "Run all $($items.Count) library items that are not already running?" -Title "Run project library")) { return }
    $started = 0
    $alreadyRunning = 0
    $failed = 0
    foreach ($item in $items) {
        $result = Start-LibraryItem -Item $item
        if ($result.Started) { $started++ }
        elseif ($result.AlreadyRunning) { $alreadyRunning++ }
        else { $failed++ }
    }
    $script:LibraryLastBatch = Get-Date
    Save-Library
    Update-Data
    Show-Toast -Message "Library run: $started started / $alreadyRunning already running / $failed needing attention."
}

function Edit-LibraryItem {
    param($Item)
    $window = New-Object System.Windows.Window
    $window.Title = "Server Desk / Edit $($Item.Name)"
    $window.Width = 650
    $window.Height = 520
    $window.MinWidth = 560
    $window.MinHeight = 430
    $window.Owner = $script:Window
    $window.WindowStartupLocation = [System.Windows.WindowStartupLocation]::CenterOwner
    $window.ResizeMode = [System.Windows.ResizeMode]::CanResizeWithGrip
    $window.Background = Get-Brush "PanelBg"
    $window.Foreground = Get-Brush "Text"
    $stack = New-Object System.Windows.Controls.StackPanel
    $stack.Margin = New-Object System.Windows.Thickness -ArgumentList 24

    $heading = New-TextBlock -Text "LIBRARY PROFILE / EDIT" -FontSize 9 -Brush "Signal" -FontFamily "Consolas"
    $stack.Children.Add($heading) | Out-Null
    $title = New-TextBlock -Text "Make this workspace one-click runnable." -FontSize 24 -Brush "Text" -FontFamily "Georgia"
    $title.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 10, 0, 5
    $stack.Children.Add($title) | Out-Null
    $hint = New-TextBlock -Text "Commands are launched directly in the selected folder. Use {port} in Arguments when you need a custom port placeholder." -FontSize 10 -Brush "Muted" -Wrapping ([System.Windows.TextWrapping]::Wrap)
    $hint.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 0, 0, 18
    $stack.Children.Add($hint) | Out-Null

    $nameLabel = New-TextBlock -Text "DISPLAY NAME" -FontSize 8 -Brush "Subtle" -FontFamily "Consolas"
    $stack.Children.Add($nameLabel) | Out-Null
    $nameBox = New-Object System.Windows.Controls.TextBox
    $nameBox.Text = [string]$Item.Name
    $nameBox.Height = 30
    $nameBox.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 5, 0, 12
    $nameBox.Background = Get-Brush "PanelRaised"
    $nameBox.BorderBrush = Get-Brush "Edge"
    $nameBox.BorderThickness = New-Object System.Windows.Thickness -ArgumentList 1
    $nameBox.Foreground = Get-Brush "Text"
    $nameBox.Padding = New-Object System.Windows.Thickness -ArgumentList 8, 5, 8, 5
    $stack.Children.Add($nameBox) | Out-Null

    $folderLabel = New-TextBlock -Text "FOLDER" -FontSize 8 -Brush "Subtle" -FontFamily "Consolas"
    $stack.Children.Add($folderLabel) | Out-Null
    $folderBox = New-Object System.Windows.Controls.TextBox
    $folderBox.Text = [string]$Item.Folder
    $folderBox.IsReadOnly = $true
    $folderBox.Height = 30
    $folderBox.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 5, 0, 12
    $folderBox.Background = Get-Brush "RailBg"
    $folderBox.BorderBrush = Get-Brush "Edge"
    $folderBox.BorderThickness = New-Object System.Windows.Thickness -ArgumentList 1
    $folderBox.Foreground = Get-Brush "Muted"
    $folderBox.Padding = New-Object System.Windows.Thickness -ArgumentList 8, 5, 8, 5
    $stack.Children.Add($folderBox) | Out-Null

    $commandLabel = New-TextBlock -Text "COMMAND" -FontSize 8 -Brush "Subtle" -FontFamily "Consolas"
    $stack.Children.Add($commandLabel) | Out-Null
    $commandBox = New-Object System.Windows.Controls.TextBox
    $commandBox.Text = [string]$Item.Command
    $commandBox.Height = 30
    $commandBox.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 5, 0, 12
    $commandBox.Background = Get-Brush "PanelRaised"
    $commandBox.BorderBrush = Get-Brush "Edge"
    $commandBox.BorderThickness = New-Object System.Windows.Thickness -ArgumentList 1
    $commandBox.Foreground = Get-Brush "Text"
    $commandBox.FontFamily = New-Object System.Windows.Media.FontFamily -ArgumentList "Consolas"
    $commandBox.Padding = New-Object System.Windows.Thickness -ArgumentList 8, 5, 8, 5
    $stack.Children.Add($commandBox) | Out-Null

    $argumentsLabel = New-TextBlock -Text "ARGUMENTS" -FontSize 8 -Brush "Subtle" -FontFamily "Consolas"
    $stack.Children.Add($argumentsLabel) | Out-Null
    $argumentsBox = New-Object System.Windows.Controls.TextBox
    $argumentsBox.Text = [string]$Item.Arguments
    $argumentsBox.Height = 30
    $argumentsBox.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 5, 0, 12
    $argumentsBox.Background = Get-Brush "PanelRaised"
    $argumentsBox.BorderBrush = Get-Brush "Edge"
    $argumentsBox.BorderThickness = New-Object System.Windows.Thickness -ArgumentList 1
    $argumentsBox.Foreground = Get-Brush "Text"
    $argumentsBox.FontFamily = New-Object System.Windows.Media.FontFamily -ArgumentList "Consolas"
    $argumentsBox.Padding = New-Object System.Windows.Thickness -ArgumentList 8, 5, 8, 5
    $stack.Children.Add($argumentsBox) | Out-Null

    $portLabel = New-TextBlock -Text "PORT OVERRIDE" -FontSize 8 -Brush "Subtle" -FontFamily "Consolas"
    $stack.Children.Add($portLabel) | Out-Null
    $portBox = New-Object System.Windows.Controls.TextBox
    $portBox.Text = if ($Item.PortOverride) { [string]$Item.PortOverride } else { "" }
    $portBox.Width = 110
    $portBox.Height = 30
    $portBox.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Left
    $portBox.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 5, 0, 8
    $portBox.Background = Get-Brush "PanelRaised"
    $portBox.BorderBrush = Get-Brush "Edge"
    $portBox.BorderThickness = New-Object System.Windows.Thickness -ArgumentList 1
    $portBox.Foreground = Get-Brush "Text"
    $portBox.FontFamily = New-Object System.Windows.Media.FontFamily -ArgumentList "Consolas"
    $portBox.Padding = New-Object System.Windows.Thickness -ArgumentList 8, 5, 8, 5
    $stack.Children.Add($portBox) | Out-Null

    $buttons = New-Object System.Windows.Controls.StackPanel
    $buttons.Orientation = [System.Windows.Controls.Orientation]::Horizontal
    $buttons.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Right
    $saveButton = New-Object System.Windows.Controls.Button
    $saveButton.Content = "SAVE PROFILE"
    $saveButton.Style = $script:Window.FindResource("HeaderButton")
    $saveButton.Foreground = Get-Brush "Signal"
    $saveButton.BorderBrush = Get-Brush "SignalDim"
    $cancelButton = New-Object System.Windows.Controls.Button
    $cancelButton.Content = "CANCEL"
    $cancelButton.Style = $script:Window.FindResource("HeaderButton")
    $cancelButton.Margin = New-Object System.Windows.Thickness -ArgumentList 8, 0, 0, 0
    $buttons.Children.Add($cancelButton) | Out-Null
    $buttons.Children.Add($saveButton) | Out-Null
    $stack.Children.Add($buttons) | Out-Null
    $window.Content = $stack

    $cancelButton.Add_Click({ $window.Close() })
    $saveButton.Add_Click({
        $nameValue = ([string]$nameBox.Text).Trim()
        if ([string]::IsNullOrWhiteSpace($nameValue)) {
            Show-Toast -Message "A library item needs a display name." -Error
            return
        }
        $portValue = ([string]$portBox.Text).Trim()
        $parsedPort = 0
        if ($portValue -and (-not [int]::TryParse($portValue, [ref]$parsedPort) -or $parsedPort -lt 1 -or $parsedPort -gt 65535)) {
            Show-Toast -Message "Port override must be a number from 1 to 65535." -Error
            return
        }
        $Item.Name = $nameValue
        $Item.Command = ([string]$commandBox.Text).Trim()
        $Item.Arguments = [string]$argumentsBox.Text
        $Item.PortOverride = if ($portValue) { $parsedPort } else { $null }
        Save-Library
        $window.Close()
        Update-LibraryView
        Show-Toast -Message "Saved $($Item.Name)."
    })
    [void]$window.ShowDialog()
}
