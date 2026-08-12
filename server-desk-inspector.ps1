# Optional detail view used by Server Desk's INFO action.

function Read-InfoHttpResponse {
    param($Response)
    $body = ""
    try {
        $stream = $Response.GetResponseStream()
        # The inspector only needs a preview. Bound the read so a local service cannot make the UI
        # consume an unbounded response body.
        $buffer = New-Object byte[] 32768
        $read = $stream.Read($buffer, 0, $buffer.Length)
        if ($read -gt 0) {
            $body = [System.Text.Encoding]::UTF8.GetString($buffer, 0, $read)
        }
        $stream.Dispose()
    } catch { }

    $title = ""
    if ($body -match '(?is)<title[^>]*>(?<title>.*?)</title>') {
        $title = ($matches.title -replace '\s+', ' ').Trim()
    }
    $preview = ($body -replace '\s+', ' ').Trim()
    if ($preview.Length -gt 220) { $preview = $preview.Substring(0, 217) + "..." }

    [PSCustomObject]@{
        Status = ("{0} {1}" -f [int]$Response.StatusCode, [string]$Response.StatusDescription).Trim()
        ContentType = [string]$Response.ContentType
        Title = $title
        Preview = $preview
    }
}

function Get-LocalHttpProbeSummary {
    param($Row)
    $scheme = "http"
    if ([int]$Row.Port -eq 443) { $scheme = "https" }
    $paths = @("/", "/openapi.json", "/docs", "/swagger/index.html", "/health", "/api")
    $results = @()

    foreach ($path in $paths) {
        $response = $null
        try {
            $request = [System.Net.HttpWebRequest]::Create("$($scheme)://127.0.0.1:$($Row.Port)$path")
            $request.Method = "GET"
            $request.Timeout = 900
            $request.ReadWriteTimeout = 900
            $request.AllowAutoRedirect = $false
            $request.KeepAlive = $false
            $request.Proxy = $null
            $request.UserAgent = "Server Desk inspector"
            $response = $request.GetResponse()
        } catch [System.Net.WebException] {
            $response = $_.Exception.Response
            if (-not $response) {
                if ($path -eq "/") {
                    $results += [PSCustomObject]@{ Path="/"; Status="NO HTTP RESPONSE"; ContentType=""; Title=""; Preview="The listener did not answer an HTTP GET on localhost." }
                }
                break
            }
        } catch {
            if ($path -eq "/") {
                $results += [PSCustomObject]@{ Path="/"; Status="PROBE ERROR"; ContentType=""; Title=""; Preview=$_.Exception.Message }
            }
            break
        }

        if ($response) {
            $summary = Read-InfoHttpResponse -Response $response
            $results += [PSCustomObject]@{
                Path = $path
                Status = $summary.Status
                ContentType = $summary.ContentType
                Title = $summary.Title
                Preview = $summary.Preview
            }
            try { $response.Close() } catch { }
        }
    }

    if ($results.Count -eq 0) {
        $results += [PSCustomObject]@{ Path="/"; Status="NO HTTP RESPONSE"; ContentType=""; Title=""; Preview="The listener did not answer an HTTP GET on localhost." }
    }
    return @($results)
}

function Get-ServerInfoText {
    param($Row)
    $metadata = $script:ProcessIndex[[int]$Row.Pid]
    if (-not $metadata) {
        $script:ProcessIndex = Get-ProcessIndex
        $metadata = $script:ProcessIndex[[int]$Row.Pid]
    }

    $executable = [string]$Row.ExecutablePath
    $commandLine = [string]$Row.CommandLine
    if ($metadata) {
        if ([string]::IsNullOrWhiteSpace($executable)) { $executable = [string]$metadata.ExecutablePath }
        if ([string]::IsNullOrWhiteSpace($commandLine)) { $commandLine = [string]$metadata.CommandLine }
    }
    if ([string]::IsNullOrWhiteSpace($executable)) { $executable = "Executable path unavailable" }
    if ([string]::IsNullOrWhiteSpace($commandLine)) { $commandLine = "Command line unavailable" }

    $projectRoot = Get-RestartDirectory -CommandLine $commandLine -ExecutablePath $executable
    if ([string]::IsNullOrWhiteSpace($projectRoot)) { $projectRoot = "Not inferred from the command line" }

    $parent = "Not available"
    $children = "None detected"
    if ($metadata) {
        $parentId = [int]$metadata.ParentProcessId
        $parentMetadata = $script:ProcessIndex[$parentId]
        if ($parentMetadata) { $parent = "$($parentMetadata.Name)  /  PID $parentId" }
        elseif ($parentId -gt 0) { $parent = "PID $parentId" }

        $childItems = @($script:ProcessIndex.Values | Where-Object { [int]$_.ParentProcessId -eq [int]$Row.Pid } | Sort-Object Name, ProcessId)
        if ($childItems.Count -gt 0) {
            $children = ($childItems | Select-Object -First 6 | ForEach-Object { "$($_.Name)  /  PID $($_.ProcessId)" }) -join "  |  "
            if ($childItems.Count -gt 6) { $children += "  |  ..." }
        }
    }

    $probe = @(Get-LocalHttpProbeSummary -Row $Row)
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("SERVER DESK  /  PROCESS INSPECTOR")
    $lines.Add("PID $($Row.Pid)  /  $($Row.ProcessName)")
    $lines.Add("")
    $lines.Add("SERVICE HINT")
    $lines.Add("$($Row.Service)  /  project: $($Row.Project)")
    $lines.Add("LISTENER")
    $lines.Add("$($Row.Protocol)  /  $($Row.AddressLabel):$($Row.Port)  /  age: $($Row.Age)")
    $lines.Add("")
    $lines.Add("EXECUTABLE")
    $lines.Add($executable)
    $lines.Add("PROJECT ROOT  /  INFERRED")
    $lines.Add($projectRoot)
    $lines.Add("PARENT PROCESS")
    $lines.Add($parent)
    $lines.Add("CHILD PROCESSES")
    $lines.Add($children)
    $lines.Add("")
    $lines.Add("FULL COMMAND LINE")
    $lines.Add($commandLine)
    $lines.Add("")
    $lines.Add("HTTP PROBE  /  GET REQUESTS TO 127.0.0.1 ONLY")
    foreach ($result in $probe) {
        $descriptor = $result.ContentType
        if ($result.Title) { $descriptor += "  /  $($result.Title)" }
        $lines.Add(("{0,-20} {1,-19} {2}" -f $result.Path, $result.Status, $descriptor).TrimEnd())
        if ($result.Preview) { $lines.Add("  $($result.Preview)") }
    }
    return ($lines -join [Environment]::NewLine)
}

function Show-ServerInfo {
    param($Row)
    if (-not $Row) { return }

    $infoWindow = New-Object System.Windows.Window
    $infoWindow.Title = "Server Desk / PID $($Row.Pid)"
    $infoWindow.Width = 820
    $infoWindow.Height = 650
    $infoWindow.MinWidth = 640
    $infoWindow.MinHeight = 460
    $infoWindow.Owner = $script:Window
    $infoWindow.WindowStartupLocation = [System.Windows.WindowStartupLocation]::CenterOwner
    $infoWindow.ResizeMode = [System.Windows.ResizeMode]::CanResizeWithGrip
    $infoWindow.Background = Get-Brush "PanelBg"
    $infoWindow.Foreground = Get-Brush "Text"
    $infoWindow.ShowInTaskbar = $false

    $textBox = New-Object System.Windows.Controls.TextBox
    $textBox.Text = Get-ServerInfoText -Row $Row
    $textBox.IsReadOnly = $true
    $textBox.TextWrapping = [System.Windows.TextWrapping]::Wrap
    $textBox.AcceptsReturn = $true
    $textBox.VerticalScrollBarVisibility = [System.Windows.Controls.ScrollBarVisibility]::Auto
    $textBox.HorizontalScrollBarVisibility = [System.Windows.Controls.ScrollBarVisibility]::Auto
    $textBox.Background = Get-Brush "PanelBg"
    $textBox.BorderBrush = Get-Brush "Edge"
    $textBox.BorderThickness = New-Object System.Windows.Thickness -ArgumentList 1
    $textBox.Foreground = Get-Brush "Text"
    $textBox.FontFamily = New-Object System.Windows.Media.FontFamily -ArgumentList "Consolas"
    $textBox.FontSize = 11
    $textBox.Padding = New-Object System.Windows.Thickness -ArgumentList 18, 16, 18, 16
    $infoWindow.Content = $textBox
    $infoWindow.Add_KeyDown({
        param($sender, $eventArgs)
        if ($eventArgs.Key -eq [System.Windows.Input.Key]::Escape) { $infoWindow.Close() }
    })
    [void]$infoWindow.ShowDialog()
}
