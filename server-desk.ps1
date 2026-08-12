param(
    [switch]$Demo
)

# Server Desk is intentionally a small local Windows utility. It does not open a
# listening socket or need a background service. All state comes from the local
# machine at refresh time.

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Xaml
Add-Type -AssemblyName System.Windows.Forms

$inspectorPath = Join-Path $PSScriptRoot "server-desk-inspector.ps1"
if (Test-Path -LiteralPath $inspectorPath -PathType Leaf) {
    . $inspectorPath
}

$libraryScriptPath = Join-Path $PSScriptRoot "server-desk-library.ps1"
if (Test-Path -LiteralPath $libraryScriptPath -PathType Leaf) {
    . $libraryScriptPath
}

$script:PowerShellPid = $PID
$script:ActiveFilter = "all"
$script:ActiveScreen = "live"
$script:SearchText = ""
$script:AutoRefreshEnabled = $true
$script:CurrentRows = @()
$script:ProcessIndex = @{}
$script:RefreshTimer = $null
$script:ToastTimer = $null
$script:LastSweep = $null
$script:PinnedKeys = @{}
$script:SettingsPath = Join-Path $env:APPDATA "Server Desk\settings.json"
$script:LibraryPath = Join-Path $env:APPDATA "Server Desk\library.json"
$script:LibraryItems = @()
$script:LibraryLastBatch = $null
$script:CommonPorts = @(
    3000, 3001, 3002, 4173, 4200, 4321, 5000, 5173, 5174,
    5500, 6006, 8000, 8080, 8081, 8888, 9000, 9229
)

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Server Desk"
        Width="1260"
        Height="820"
        MinWidth="920"
        MinHeight="620"
        WindowStartupLocation="CenterScreen"
        WindowStyle="None"
        AllowsTransparency="True"
        Background="Transparent"
        ResizeMode="CanResizeWithGrip"
        ShowInTaskbar="True">
    <Window.Resources>
        <SolidColorBrush x:Key="WindowBg" Color="#100A16" />
        <SolidColorBrush x:Key="RailBg" Color="#090711" />
        <SolidColorBrush x:Key="PanelBg" Color="#160D20" />
        <SolidColorBrush x:Key="PanelRaised" Color="#21132D" />
        <SolidColorBrush x:Key="Edge" Color="#3B2250" />
        <SolidColorBrush x:Key="EdgeSoft" Color="#271735" />
        <SolidColorBrush x:Key="Text" Color="#FFF2FD" />
        <SolidColorBrush x:Key="Muted" Color="#C2AFC4" />
        <SolidColorBrush x:Key="Subtle" Color="#806A88" />
        <SolidColorBrush x:Key="Signal" Color="#FF4FD8" />
        <SolidColorBrush x:Key="SignalDim" Color="#A64DAB" />
        <SolidColorBrush x:Key="Warning" Color="#F4B95F" />
        <SolidColorBrush x:Key="Danger" Color="#FF7A9D" />
        <SolidColorBrush x:Key="Blue" Color="#9B8CFF" />

        <Style x:Key="Caption" TargetType="TextBlock">
            <Setter Property="FontFamily" Value="Consolas" />
            <Setter Property="FontSize" Value="9" />
            <Setter Property="Foreground" Value="{StaticResource Muted}" />
            <Setter Property="TextWrapping" Value="NoWrap" />
        </Style>
        <Style x:Key="TinyCaption" TargetType="TextBlock" BasedOn="{StaticResource Caption}">
            <Setter Property="FontSize" Value="8" />
            <Setter Property="Foreground" Value="{StaticResource Subtle}" />
            <Setter Property="TextWrapping" Value="NoWrap" />
        </Style>
        <Style x:Key="NavButton" TargetType="Button">
            <Setter Property="Background" Value="Transparent" />
            <Setter Property="Foreground" Value="{StaticResource Muted}" />
            <Setter Property="BorderBrush" Value="Transparent" />
            <Setter Property="BorderThickness" Value="1" />
            <Setter Property="Padding" Value="11,10" />
            <Setter Property="HorizontalContentAlignment" Value="Left" />
            <Setter Property="Cursor" Value="Hand" />
            <Setter Property="FontFamily" Value="Consolas" />
            <Setter Property="FontSize" Value="9" />
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter />
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="FilterButton" TargetType="Button">
            <Setter Property="Background" Value="Transparent" />
            <Setter Property="Foreground" Value="{StaticResource Muted}" />
            <Setter Property="BorderBrush" Value="{StaticResource Edge}" />
            <Setter Property="BorderThickness" Value="1" />
            <Setter Property="Padding" Value="11,8" />
            <Setter Property="Cursor" Value="Hand" />
            <Setter Property="FontFamily" Value="Consolas" />
            <Setter Property="FontSize" Value="8" />
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" />
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="HeaderButton" TargetType="Button">
            <Setter Property="Background" Value="Transparent" />
            <Setter Property="Foreground" Value="{StaticResource Muted}" />
            <Setter Property="BorderBrush" Value="{StaticResource Edge}" />
            <Setter Property="BorderThickness" Value="1" />
            <Setter Property="Padding" Value="11,8" />
            <Setter Property="Cursor" Value="Hand" />
            <Setter Property="FontFamily" Value="Consolas" />
            <Setter Property="FontSize" Value="8" />
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" />
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="RowActionButton" TargetType="Button">
            <Setter Property="Background" Value="Transparent" />
            <Setter Property="Foreground" Value="{StaticResource Muted}" />
            <Setter Property="BorderBrush" Value="{StaticResource Edge}" />
            <Setter Property="BorderThickness" Value="1" />
            <Setter Property="Padding" Value="8,7" />
            <Setter Property="Cursor" Value="Hand" />
            <Setter Property="FontFamily" Value="Consolas" />
            <Setter Property="FontSize" Value="8" />
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" />
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="CloseButton" TargetType="Button" BasedOn="{StaticResource HeaderButton}">
            <Setter Property="Width" Value="30" />
            <Setter Property="Height" Value="28" />
            <Setter Property="Padding" Value="0" />
            <Setter Property="FontSize" Value="15" />
        </Style>
        <Style x:Key="SwitchBox" TargetType="CheckBox">
            <Setter Property="Foreground" Value="{StaticResource Muted}" />
            <Setter Property="FontFamily" Value="Consolas" />
            <Setter Property="FontSize" Value="8" />
            <Setter Property="Cursor" Value="Hand" />
        </Style>
    </Window.Resources>

    <Border Background="{StaticResource WindowBg}"
            BorderBrush="{StaticResource Edge}"
            BorderThickness="1"
            CornerRadius="18">
        <Grid>
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="238" />
                <ColumnDefinition Width="*" />
            </Grid.ColumnDefinitions>

            <Border Grid.Column="0"
                    Background="{StaticResource RailBg}"
                    BorderBrush="{StaticResource Edge}"
                    BorderThickness="0,0,1,0"
                    CornerRadius="18,0,0,18">
                <Grid Margin="19,21,18,18">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto" />
                        <RowDefinition Height="*" />
                        <RowDefinition Height="Auto" />
                    </Grid.RowDefinitions>

                    <StackPanel Grid.Row="0">
                        <StackPanel Orientation="Horizontal">
                            <Border Width="30" Height="30" Background="{StaticResource Signal}">
                                <TextBlock Text="SD"
                                           Foreground="{StaticResource WindowBg}"
                                           FontFamily="Consolas"
                                           FontSize="10"
                                           FontWeight="Bold"
                                           HorizontalAlignment="Center"
                                           VerticalAlignment="Center" />
                            </Border>
                            <StackPanel Margin="11,0,0,0" VerticalAlignment="Center">
                                <TextBlock Text="SERVER DESK"
                                           Foreground="{StaticResource Text}"
                                           FontFamily="Consolas"
                                           FontSize="11"
                                           FontWeight="Bold" />
                                <TextBlock Text="LOCAL CONTROL PLANE" Style="{StaticResource TinyCaption}" Margin="0,4,0,0" />
                            </StackPanel>
                        </StackPanel>

                        <Border Margin="0,30,0,0" Padding="12,11" BorderBrush="{StaticResource Edge}" BorderThickness="1">
                            <StackPanel>
                                <StackPanel Orientation="Horizontal">
                                    <Ellipse Width="7" Height="7" Fill="{StaticResource Signal}" Margin="0,0,8,0" />
                                    <TextBlock Text="DIRECT SYSTEM VIEW" Style="{StaticResource Caption}" Foreground="{StaticResource Signal}" />
                                </StackPanel>
                                <TextBlock Text="No daemon. No local server. Sweep the machine only when you ask." TextWrapping="Wrap" Foreground="{StaticResource Subtle}" FontSize="10" LineHeight="15" Margin="0,10,0,0" />
                            </StackPanel>
                        </Border>

                        <TextBlock Text="NAVIGATION" Style="{StaticResource TinyCaption}" Margin="5,31,0,10" Foreground="{StaticResource SignalDim}" />
                        <Button x:Name="OverviewNavButton" Tag="all" Style="{StaticResource NavButton}">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock Text="O" FontSize="12" Width="25" />
                                <TextBlock Text="All listeners" VerticalAlignment="Center" />
                            </StackPanel>
                        </Button>
                        <Button x:Name="CommonNavButton" Tag="common" Style="{StaticResource NavButton}">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock Text="~" FontSize="15" Width="25" />
                                <TextBlock Text="Common dev ports" VerticalAlignment="Center" />
                            </StackPanel>
                        </Button>
                        <Button x:Name="OtherNavButton" Tag="other" Style="{StaticResource NavButton}">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock Text=":" FontSize="14" Width="25" />
                                <TextBlock Text="Other sockets" VerticalAlignment="Center" />
                            </StackPanel>
                        </Button>
                        <Button x:Name="LibraryNavButton" Tag="library" Style="{StaticResource NavButton}">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock x:Name="LibraryNavIcon" Text="+" FontSize="12" Width="25" FontFamily="Segoe MDL2 Assets" />
                                <TextBlock Text="Project library" VerticalAlignment="Center" />
                            </StackPanel>
                        </Button>

                        <TextBlock Text="WATCH LIST" Style="{StaticResource TinyCaption}" Margin="5,31,0,10" Foreground="{StaticResource SignalDim}" />
                        <Grid Margin="5,0,0,0">
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto" />
                                <RowDefinition Height="Auto" />
                                <RowDefinition Height="Auto" />
                                <RowDefinition Height="Auto" />
                                <RowDefinition Height="Auto" />
                            </Grid.RowDefinitions>
                            <TextBlock Grid.Row="0" Text="3000  /  React, Next" Style="{StaticResource TinyCaption}" Margin="0,0,0,9" />
                            <TextBlock Grid.Row="1" Text="4173  /  Vite preview" Style="{StaticResource TinyCaption}" Margin="0,0,0,9" />
                            <TextBlock Grid.Row="2" Text="5173  /  Vite dev" Style="{StaticResource TinyCaption}" Margin="0,0,0,9" />
                            <TextBlock Grid.Row="3" Text="8000  /  Python tooling" Style="{StaticResource TinyCaption}" Margin="0,0,0,9" />
                            <TextBlock Grid.Row="4" Text="8080  /  Web services" Style="{StaticResource TinyCaption}" />
                        </Grid>
                    </StackPanel>

                    <StackPanel Grid.Row="2">
                        <Border Height="1" Background="{StaticResource Edge}" Margin="0,0,0,13" />
                        <TextBlock Text="SERVER DESK  /  v1" Style="{StaticResource TinyCaption}" />
                        <TextBlock Text="Windows native . PowerShell + WPF" Foreground="{StaticResource Subtle}" FontSize="9" Margin="0,7,0,0" />
                    </StackPanel>
                </Grid>
            </Border>

            <Grid Grid.Column="1">
                <Grid.RowDefinitions>
                    <RowDefinition Height="57" />
                    <RowDefinition Height="Auto" />
                    <RowDefinition Height="Auto" />
                    <RowDefinition Height="*" />
                    <RowDefinition Height="30" />
                </Grid.RowDefinitions>

                <Grid x:Name="DragBar" Grid.Row="0" Margin="25,0,17,0">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*" />
                        <ColumnDefinition Width="Auto" />
                    </Grid.ColumnDefinitions>
                    <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                        <TextBlock Text="MACHINE /" Style="{StaticResource Caption}" Foreground="{StaticResource Subtle}" />
                        <TextBlock Text=" LOCALHOST" Style="{StaticResource Caption}" Foreground="{StaticResource Text}" Margin="4,0,0,0" />
                        <TextBlock Text="  *  " Style="{StaticResource Caption}" Foreground="{StaticResource SignalDim}" />
                        <TextBlock x:Name="TopbarState" Text="LIVE SNAPSHOT" Style="{StaticResource Caption}" Foreground="{StaticResource Signal}" />
                    </StackPanel>
                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                        <Button x:Name="RefreshButton" Content="R  SWEEP NOW" Style="{StaticResource HeaderButton}" Margin="0,0,8,0" />
                        <CheckBox x:Name="AutoRefreshToggle" Content="AUTO / 5 SEC" IsChecked="True" Style="{StaticResource SwitchBox}" VerticalAlignment="Center" Margin="2,0,13,0" />
                        <Button x:Name="MinimizeButton" Content="-" Style="{StaticResource CloseButton}" Margin="0,0,4,0" />
                        <Button x:Name="MaximizeButton" Content="[]" Style="{StaticResource CloseButton}" Margin="0,0,4,0" />
                        <Button x:Name="CloseButton" Content="x" Style="{StaticResource CloseButton}" />
                    </StackPanel>
                </Grid>

                <Border Grid.Row="1" Margin="25,0,25,17" Padding="25,24,25,22" Background="{StaticResource PanelBg}" BorderBrush="{StaticResource Edge}" BorderThickness="1">
                    <Grid>
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*" />
                            <ColumnDefinition Width="285" />
                        </Grid.ColumnDefinitions>
                        <StackPanel Grid.Column="0">
                            <TextBlock x:Name="HeroEyebrow" Text="PORT CONTROL  /  DESKTOP" Style="{StaticResource Caption}" Foreground="{StaticResource Signal}" />
                            <TextBlock x:Name="HeroTitle" Text="See what is listening." Foreground="{StaticResource Text}" FontFamily="Georgia" FontSize="40" FontWeight="Normal" Margin="0,14,0,8" />
                            <TextBlock x:Name="HeroDescription" Text="Identify the process behind each local dev port, then stop, restart, or copy its launch command without opening a terminal hunt." Foreground="{StaticResource Muted}" FontSize="12" TextWrapping="Wrap" LineHeight="18" MaxWidth="560" />
                            <StackPanel Orientation="Horizontal" Margin="0,21,0,0">
                                <Border Padding="9,6" Background="#30142D" BorderBrush="#662458" BorderThickness="1" Margin="0,0,8,0">
                                    <StackPanel Orientation="Horizontal">
                                        <Ellipse Width="6" Height="6" Fill="{StaticResource Signal}" Margin="0,0,7,0" />
                                        <TextBlock Text="LOCAL ONLY" Style="{StaticResource Caption}" Foreground="{StaticResource Signal}" />
                                    </StackPanel>
                                </Border>
                                <Border Padding="9,6" Background="Transparent" BorderBrush="{StaticResource Edge}" BorderThickness="1">
                                    <TextBlock Text="NO BACKGROUND SERVICE" Style="{StaticResource Caption}" Foreground="{StaticResource Subtle}" />
                                </Border>
                            </StackPanel>
                        </StackPanel>

                        <Grid Grid.Column="1" Width="255" Height="142" HorizontalAlignment="Right" VerticalAlignment="Center">
                            <Ellipse Width="154" Height="154" Stroke="{StaticResource Edge}" StrokeThickness="1" HorizontalAlignment="Center" VerticalAlignment="Center" />
                            <Ellipse Width="106" Height="106" Stroke="{StaticResource EdgeSoft}" StrokeThickness="1" HorizontalAlignment="Center" VerticalAlignment="Center" />
                            <Ellipse Width="55" Height="55" Stroke="{StaticResource SignalDim}" StrokeThickness="1" HorizontalAlignment="Center" VerticalAlignment="Center" />
                            <Border Width="8" Height="8" Background="{StaticResource Signal}" HorizontalAlignment="Center" VerticalAlignment="Top" Margin="0,9,0,0" />
                            <StackPanel HorizontalAlignment="Center" VerticalAlignment="Center">
                                <TextBlock Text="PORT MAP" Style="{StaticResource TinyCaption}" HorizontalAlignment="Center" Foreground="{StaticResource Signal}" />
                                <TextBlock x:Name="HeroPortCount" Text="00" Foreground="{StaticResource Text}" FontFamily="Georgia" FontSize="47" HorizontalAlignment="Center" Margin="0,5,0,0" />
                                <TextBlock x:Name="HeroCountLabel" Text="LIVE LISTENERS" Style="{StaticResource TinyCaption}" HorizontalAlignment="Center" />
                            </StackPanel>
                        </Grid>
                    </Grid>
                </Border>

                <Grid Grid.Row="2" Margin="25,0,25,17">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*" />
                        <ColumnDefinition Width="*" />
                        <ColumnDefinition Width="*" />
                        <ColumnDefinition Width="*" />
                    </Grid.ColumnDefinitions>
                    <Border Grid.Column="0" Background="{StaticResource PanelBg}" BorderBrush="{StaticResource Edge}" BorderThickness="1" Padding="14,11" Margin="0,0,7,0">
                        <StackPanel>
                            <TextBlock x:Name="ListeningLabel" Text="LISTENING" Style="{StaticResource TinyCaption}" />
                            <TextBlock x:Name="ListeningValue" Text="00" FontFamily="Georgia" FontSize="25" Foreground="{StaticResource Text}" Margin="0,5,0,0" />
                        </StackPanel>
                    </Border>
                    <Border Grid.Column="1" Background="{StaticResource PanelBg}" BorderBrush="{StaticResource Edge}" BorderThickness="1" Padding="14,11" Margin="0,0,7,0">
                        <StackPanel>
                            <TextBlock x:Name="DevLabel" Text="DEV PORTS" Style="{StaticResource TinyCaption}" />
                            <TextBlock x:Name="DevValue" Text="00" FontFamily="Georgia" FontSize="25" Foreground="{StaticResource Signal}" Margin="0,5,0,0" />
                        </StackPanel>
                    </Border>
                    <Border Grid.Column="2" Background="{StaticResource PanelBg}" BorderBrush="{StaticResource Edge}" BorderThickness="1" Padding="14,11" Margin="0,0,7,0">
                        <StackPanel>
                            <TextBlock x:Name="ProcessLabel" Text="PROCESSES" Style="{StaticResource TinyCaption}" />
                            <TextBlock x:Name="ProcessValue" Text="00" FontFamily="Georgia" FontSize="25" Foreground="{StaticResource Text}" Margin="0,5,0,0" />
                        </StackPanel>
                    </Border>
                    <Border Grid.Column="3" Background="{StaticResource PanelBg}" BorderBrush="{StaticResource Edge}" BorderThickness="1" Padding="14,11">
                        <StackPanel>
                            <TextBlock x:Name="SweepLabel" Text="LAST SWEEP" Style="{StaticResource TinyCaption}" />
                            <TextBlock x:Name="SweepValue" Text="-" FontFamily="Consolas" FontSize="13" Foreground="{StaticResource Text}" Margin="0,10,0,0" />
                        </StackPanel>
                    </Border>
                </Grid>

                <Grid x:Name="LivePanel" Grid.Row="3" Margin="25,0,25,0">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto" />
                        <RowDefinition Height="*" />
                    </Grid.RowDefinitions>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*" />
                        <ColumnDefinition Width="Auto" />
                    </Grid.ColumnDefinitions>

                    <StackPanel Grid.Row="0" Grid.Column="0" Orientation="Horizontal" Margin="0,0,0,11">
                        <TextBlock Text="LIVE SOCKETS  /  PINNED FIRST" Style="{StaticResource Caption}" Foreground="{StaticResource Text}" />
                        <TextBlock x:Name="ResultCount" Text="0 shown" Style="{StaticResource Caption}" Foreground="{StaticResource Subtle}" Margin="11,0,0,0" />
                    </StackPanel>
                    <StackPanel Grid.Row="0" Grid.Column="1" Orientation="Horizontal" HorizontalAlignment="Right">
                        <Button x:Name="FilterAllButton" Tag="all" Content="ALL" Style="{StaticResource FilterButton}" Margin="0,0,4,0" />
                        <Button x:Name="FilterCommonButton" Tag="common" Content="COMMON" Style="{StaticResource FilterButton}" Margin="0,0,4,0" />
                        <Button x:Name="FilterOtherButton" Tag="other" Content="OTHER" Style="{StaticResource FilterButton}" />
                        <Border Width="1" Height="20" Background="{StaticResource Edge}" Margin="13,0,12,0" />
                        <Border Width="190" Height="29" Background="{StaticResource PanelBg}" BorderBrush="{StaticResource Edge}" BorderThickness="1" Padding="9,0">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="Auto" />
                                    <ColumnDefinition Width="*" />
                                </Grid.ColumnDefinitions>
                                <TextBlock Text="?" FontSize="15" Foreground="{StaticResource Subtle}" VerticalAlignment="Center" Margin="0,0,7,2" />
                                <TextBox x:Name="SearchBox" Grid.Column="1" Background="Transparent" BorderThickness="0" Foreground="{StaticResource Text}" FontFamily="Consolas" FontSize="9" VerticalContentAlignment="Center" ToolTip="Search by port, process, PID, or command" />
                            </Grid>
                        </Border>
                    </StackPanel>

                    <Border Grid.Row="1" Grid.Column="0" Grid.ColumnSpan="2" Background="{StaticResource PanelBg}" BorderBrush="{StaticResource Edge}" BorderThickness="1">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="35" />
                                <RowDefinition Height="*" />
                            </Grid.RowDefinitions>
                            <Grid Margin="17,0,17,0">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="25" />
                                    <ColumnDefinition Width="92" />
                                    <ColumnDefinition Width="185" />
                                    <ColumnDefinition Width="*" />
                                    <ColumnDefinition Width="95" />
                                    <ColumnDefinition Width="255" />
                                </Grid.ColumnDefinitions>
                                <TextBlock Grid.Column="1" Text="PORT" Style="{StaticResource TinyCaption}" VerticalAlignment="Center" />
                                <TextBlock Grid.Column="2" Text="SERVICE / ADDRESS" Style="{StaticResource TinyCaption}" VerticalAlignment="Center" />
                                <TextBlock Grid.Column="3" Text="PROCESS / COMMAND" Style="{StaticResource TinyCaption}" VerticalAlignment="Center" />
                                <TextBlock Grid.Column="4" Text="AGE / PID" Style="{StaticResource TinyCaption}" VerticalAlignment="Center" />
                                <TextBlock Grid.Column="5" Text="ACTIONS" Style="{StaticResource TinyCaption}" VerticalAlignment="Center" HorizontalAlignment="Right" />
                            </Grid>
                            <Border Grid.Row="0" Height="1" Background="{StaticResource Edge}" VerticalAlignment="Bottom" />
                            <Grid Grid.Row="1">
                                <ScrollViewer x:Name="PortScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="0,0,3,0">
                                    <StackPanel x:Name="PortList" />
                                </ScrollViewer>
                                <StackPanel x:Name="EmptyState" Visibility="Collapsed" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="35">
                                    <Border Width="52" Height="52" BorderBrush="{StaticResource SignalDim}" BorderThickness="1" HorizontalAlignment="Center">
                                        <TextBlock Text="0" Foreground="{StaticResource Signal}" FontFamily="Georgia" FontSize="31" HorizontalAlignment="Center" VerticalAlignment="Center" />
                                    </Border>
                                    <TextBlock x:Name="EmptyTitle" Text="NO LISTENERS IN VIEW" Foreground="{StaticResource Text}" FontFamily="Georgia" FontSize="22" HorizontalAlignment="Center" Margin="0,15,0,0" />
                                    <TextBlock x:Name="EmptyMessage" Text="Sweep again after starting a project, or clear the filter." Foreground="{StaticResource Muted}" FontSize="11" HorizontalAlignment="Center" Margin="0,8,0,0" />
                                    <Button x:Name="EmptyRefreshButton" Content="R  SWEEP AGAIN" Style="{StaticResource HeaderButton}" Foreground="{StaticResource Signal}" BorderBrush="{StaticResource SignalDim}" HorizontalAlignment="Center" Margin="0,17,0,0" />
                                </StackPanel>
                            </Grid>
                        </Grid>
                    </Border>
                </Grid>

                <Grid x:Name="LibraryPanel" Grid.Row="3" Margin="25,0,25,0" Visibility="Collapsed">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto" />
                        <RowDefinition Height="Auto" />
                        <RowDefinition Height="*" />
                    </Grid.RowDefinitions>

                    <Grid Grid.Row="0" Margin="0,0,0,14">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*" />
                            <ColumnDefinition Width="Auto" />
                        </Grid.ColumnDefinitions>
                        <StackPanel>
                            <TextBlock Text="PROJECT LIBRARY  /  WORKSPACES" Style="{StaticResource Caption}" Foreground="{StaticResource Signal}" />
                            <TextBlock Text="Run what you build." Foreground="{StaticResource Text}" FontFamily="Georgia" FontSize="28" Margin="0,9,0,5" />
                            <TextBlock Text="Keep Codex workspaces one click away. Each card remembers its folder, launch command, last run, and port override." Foreground="{StaticResource Muted}" FontSize="11" TextWrapping="Wrap" LineHeight="16" MaxWidth="610" />
                        </StackPanel>
                        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Bottom">
                            <Button x:Name="LibraryAddFolderButton" Content="+  ADD FOLDER" Style="{StaticResource HeaderButton}" Foreground="{StaticResource Signal}" BorderBrush="{StaticResource SignalDim}" Margin="0,0,7,0" />
                            <Button x:Name="LibraryRunAllButton" Content="R  RUN ALL" Style="{StaticResource HeaderButton}" Foreground="{StaticResource Blue}" Margin="0,0,7,0" />
                            <Button x:Name="LibraryRefreshButton" Content="R  REFRESH" Style="{StaticResource HeaderButton}" />
                        </StackPanel>
                    </Grid>

                    <Grid Grid.Row="1" Margin="0,0,0,14">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*" />
                            <ColumnDefinition Width="*" />
                            <ColumnDefinition Width="*" />
                        </Grid.ColumnDefinitions>
                        <Border Grid.Column="0" Background="{StaticResource PanelBg}" BorderBrush="{StaticResource Edge}" BorderThickness="1" Padding="14,10" Margin="0,0,7,0">
                            <StackPanel>
                                <TextBlock Text="LIBRARY ITEMS" Style="{StaticResource TinyCaption}" />
                                <TextBlock x:Name="LibraryCount" Text="00" FontFamily="Georgia" FontSize="24" Foreground="{StaticResource Text}" Margin="0,4,0,0" />
                            </StackPanel>
                        </Border>
                        <Border Grid.Column="1" Background="{StaticResource PanelBg}" BorderBrush="{StaticResource Edge}" BorderThickness="1" Padding="14,10" Margin="0,0,7,0">
                            <StackPanel>
                                <TextBlock Text="RUNNING NOW" Style="{StaticResource TinyCaption}" />
                                <TextBlock x:Name="LibraryRunningCount" Text="00" FontFamily="Georgia" FontSize="24" Foreground="{StaticResource Signal}" Margin="0,4,0,0" />
                            </StackPanel>
                        </Border>
                        <Border Grid.Column="2" Background="{StaticResource PanelBg}" BorderBrush="{StaticResource Edge}" BorderThickness="1" Padding="14,10">
                            <StackPanel>
                                <TextBlock Text="LAST LIBRARY RUN" Style="{StaticResource TinyCaption}" />
                                <TextBlock x:Name="LibraryLastBatch" Text="-" FontFamily="Consolas" FontSize="13" Foreground="{StaticResource Text}" Margin="0,9,0,0" />
                            </StackPanel>
                        </Border>
                    </Grid>

                    <Border Grid.Row="2" Background="{StaticResource PanelBg}" BorderBrush="{StaticResource Edge}" BorderThickness="1">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="35" />
                                <RowDefinition Height="*" />
                            </Grid.RowDefinitions>
                            <Grid Margin="17,0,17,0">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*" />
                                    <ColumnDefinition Width="Auto" />
                                </Grid.ColumnDefinitions>
                                <StackPanel Orientation="Horizontal">
                                    <TextBlock Text="WORKSPACE QUEUE" Style="{StaticResource Caption}" Foreground="{StaticResource Text}" />
                                    <TextBlock x:Name="LibraryResultCount" Text="0 items" Style="{StaticResource Caption}" Foreground="{StaticResource Subtle}" Margin="11,0,0,0" />
                                </StackPanel>
                                <TextBlock Grid.Column="1" Text="LOCAL FOLDERS  /  DIRECT LAUNCH" Style="{StaticResource TinyCaption}" Foreground="{StaticResource SignalDim}" VerticalAlignment="Center" />
                            </Grid>
                            <Border Grid.Row="0" Height="1" Background="{StaticResource Edge}" VerticalAlignment="Bottom" />
                            <Grid Grid.Row="1">
                                <ScrollViewer x:Name="LibraryScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="0,0,3,0">
                                    <StackPanel x:Name="LibraryList" />
                                </ScrollViewer>
                                <StackPanel x:Name="LibraryEmptyState" Visibility="Collapsed" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="35">
                                    <Border Width="52" Height="52" BorderBrush="{StaticResource SignalDim}" BorderThickness="1" HorizontalAlignment="Center">
                                        <TextBlock Text="+" Foreground="{StaticResource Signal}" FontFamily="Georgia" FontSize="31" HorizontalAlignment="Center" VerticalAlignment="Center" />
                                    </Border>
                                    <TextBlock Text="YOUR BUILD LIBRARY IS EMPTY" Foreground="{StaticResource Text}" FontFamily="Georgia" FontSize="21" HorizontalAlignment="Center" Margin="0,15,0,0" />
                                    <TextBlock Text="Add a workspace folder and Server Desk will look for a runnable project command." Foreground="{StaticResource Muted}" FontSize="11" TextWrapping="Wrap" HorizontalAlignment="Center" TextAlignment="Center" Margin="0,8,0,0" MaxWidth="430" />
                                    <Button x:Name="LibraryEmptyAddButton" Content="+  ADD FIRST FOLDER" Style="{StaticResource HeaderButton}" Foreground="{StaticResource Signal}" BorderBrush="{StaticResource SignalDim}" HorizontalAlignment="Center" Margin="0,17,0,0" />
                                </StackPanel>
                            </Grid>
                        </Grid>
                    </Border>
                </Grid>

                <Grid Grid.Row="4" Margin="25,0,25,0">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*" />
                        <ColumnDefinition Width="Auto" />
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="FooterSummary" Text="0 listeners" Style="{StaticResource TinyCaption}" VerticalAlignment="Center" />
                    <TextBlock Grid.Column="1" Text="SERVER DESK  /  DIRECT SYSTEM VIEW" Style="{StaticResource TinyCaption}" VerticalAlignment="Center" Foreground="{StaticResource SignalDim}" />
                </Grid>
            </Grid>
        </Grid>
    </Border>
</Window>
'@

function Get-Brush {
    param([string]$Name)
    return $script:Window.FindResource($Name)
}

function New-TextBlock {
    param(
        [AllowNull()][string]$Text,
        [double]$FontSize = 11,
        [string]$Brush = "Text",
        [string]$FontFamily = "Segoe UI",
        [System.Windows.FontWeight]$FontWeight = [System.Windows.FontWeights]::Normal,
        [System.Windows.TextWrapping]$Wrapping = [System.Windows.TextWrapping]::NoWrap
    )
    $block = New-Object System.Windows.Controls.TextBlock
    if ($null -eq $Text) { $block.Text = "" } else { $block.Text = $Text }
    $block.FontSize = $FontSize
    $block.Foreground = Get-Brush $Brush
    $block.FontFamily = New-Object System.Windows.Media.FontFamily -ArgumentList $FontFamily
    $block.FontWeight = $FontWeight
    $block.TextWrapping = $Wrapping
    return $block
}

function Get-ProcessIndex {
    $index = @{}
    try {
        foreach ($process in @(Get-CimInstance -ClassName Win32_Process -ErrorAction Stop)) {
            $index[[int]$process.ProcessId] = $process
        }
    } catch {
        # A partially populated index is still useful. Get-Process is used as a fallback.
    }
    return $index
}

function Get-NetstatConnections {
    $items = @()
    try {
        foreach ($line in @(netstat.exe -ano -p tcp 2>$null)) {
            if ($line -match '^\s*TCP\s+(?<address>[^:]+):(?<port>\d+)\s+[^\s]+\s+LISTENING\s+(?<pid>\d+)\s*$') {
                $items += [PSCustomObject]@{
                    LocalAddress = $matches.address
                    LocalPort = [int]$matches.port
                    OwningProcess = [int]$matches.pid
                }
            }
        }
    } catch {
        return @()
    }
    return $items
}

function Get-AddressLabel {
    param([string]$Address)
    if ([string]::IsNullOrWhiteSpace($Address)) { return "local" }
    if ($Address -in @("0.0.0.0", "::")) { return "all interfaces" }
    if ($Address -in @("127.0.0.1", "::1")) { return "localhost" }
    return $Address
}

function Get-ServiceLabel {
    param(
        [int]$Port,
        [string]$CommandLine,
        [string]$ProcessName
    )
    $command = ([string]$CommandLine).ToLowerInvariant()
    if ($command -match 'vite\s+preview') { return "Vite preview" }
    if ($command -match 'vite') { return "Vite dev server" }
    if ($command -match 'next') { return "Next.js dev server" }
    if ($command -match 'astro') { return "Astro dev server" }
    if ($command -match 'webpack') { return "Webpack dev server" }
    if ($command -match 'uvicorn|fastapi') { return "Uvicorn / FastAPI" }
    if ($command -match 'django') { return "Django development" }
    if ($command -match 'flask') { return "Flask development" }
    if ($command -match 'jupyter') { return "Jupyter tooling" }
    if ($command -match 'dotnet') { return ".NET development" }
    if ($command -match 'deno') { return "Deno service" }
    if ($command -match 'bun') { return "Bun service" }

    switch ($Port) {
        3000 { return "React / Next default" }
        3001 { return "Node web service" }
        4173 { return "Vite preview" }
        4200 { return "Angular development" }
        4321 { return "Astro development" }
        5000 { return "Flask / .NET default" }
        5173 { return "Vite development" }
        5174 { return "Vite development" }
        6006 { return "Storybook" }
        8000 { return "Python development" }
        8080 { return "HTTP development" }
        8888 { return "Jupyter / tooling" }
        9229 { return "Node inspector" }
        default {
            if ($ProcessName -match 'node') { return "Node service" }
            if ($ProcessName -match 'python') { return "Python service" }
            if ($ProcessName -match 'dotnet') { return ".NET service" }
            return "Local listener"
        }
    }
}

function Test-CommonDevService {
    param([string]$Service)
    if ([string]::IsNullOrWhiteSpace($Service)) { return $false }
    return $Service -match '(?i)\b(node|vite|python)\b|uvicorn|fastapi|django|flask|jupyter|next\.js|astro|webpack|bun|deno|\.net'
}

function Get-PathCandidates {
    param([string]$CommandLine)
    if ([string]::IsNullOrWhiteSpace($CommandLine)) { return @() }
    $candidates = @()
    $pathPattern = '(?i)(?<path>"[A-Z]:\\[^"]+"|[A-Z]:\\[^\s"]+)'
    foreach ($match in [regex]::Matches($CommandLine, $pathPattern)) {
        $value = $match.Groups["path"].Value.Trim().Trim('"').TrimEnd(',', ';', ')')
        if ($value -and ($candidates -notcontains $value)) { $candidates += $value }
    }
    return $candidates
}

function Get-ProjectLabel {
    param(
        [string]$CommandLine,
        [string]$ExecutablePath
    )
    foreach ($candidate in @(Get-PathCandidates $CommandLine)) {
        if ($ExecutablePath -and ($candidate -ieq $ExecutablePath)) { continue }
        if ($candidate -match '(?i)\\node_modules\\') {
            $root = ($candidate -split '(?i)\\node_modules\\', 2)[0]
            $leaf = Split-Path -Path $root -Leaf
            if ($leaf) { return $leaf }
        }
        if ($candidate -match '(?i)\\.venv\\|(?i)\\venv\\') {
            $root = $candidate -replace '(?i)\\.venv\\.*$','' -replace '(?i)\\venv\\.*$',''
            $leaf = Split-Path -Path $root -Leaf
            if ($leaf) { return $leaf }
        }
        try {
            $parent = Split-Path -Path $candidate -Parent
            $leaf = Split-Path -Path $parent -Leaf
            if ($leaf -and $leaf -notmatch '^(bin|dist|build|scripts)$') { return $leaf }
        } catch { }
    }
    if ($ExecutablePath) {
        try { return "from " + (Split-Path -Path $ExecutablePath -Leaf) } catch { }
    }
    return "process-owned"
}

function Get-RestartDirectory {
    param(
        [string]$CommandLine,
        [string]$ExecutablePath
    )
    foreach ($candidate in @(Get-PathCandidates $CommandLine)) {
        if ($ExecutablePath -and ($candidate -ieq $ExecutablePath)) { continue }
        if ($candidate -match '(?i)\\node_modules\\') {
            return (($candidate -split '(?i)\\node_modules\\', 2)[0])
        }
        if ($candidate -match '(?i)\\.venv\\|(?i)\\venv\\') {
            return ($candidate -replace '(?i)\\.venv\\.*$','' -replace '(?i)\\venv\\.*$','')
        }
        try {
            $parent = Split-Path -Path $candidate -Parent
            if (Test-Path -LiteralPath $parent -PathType Container) { return $parent }
        } catch { }
    }
    if ($ExecutablePath) {
        try { return Split-Path -Path $ExecutablePath -Parent } catch { }
    }
    return $null
}

function Get-ArgumentString {
    param(
        [string]$CommandLine,
        [string]$ExecutablePath
    )
    if ([string]::IsNullOrWhiteSpace($CommandLine)) { return $null }
    if ([string]::IsNullOrWhiteSpace($ExecutablePath)) {
        $firstSpace = $CommandLine.IndexOf(' ')
        if ($firstSpace -lt 0) { return $null }
        return $CommandLine.Substring($firstSpace).Trim()
    }
    $quotedExecutable = '"' + $ExecutablePath + '"'
    if ($CommandLine.StartsWith($quotedExecutable, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $CommandLine.Substring($quotedExecutable.Length).Trim()
    }
    if ($CommandLine.StartsWith($ExecutablePath, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $CommandLine.Substring($ExecutablePath.Length).Trim()
    }
    $firstSpace = $CommandLine.IndexOf(' ')
    if ($firstSpace -lt 0) { return $null }
    return $CommandLine.Substring($firstSpace).Trim()
}

function Get-ProcessAge {
    param(
        [int]$ProcessId,
        $Metadata
    )
    try {
        $start = $null
        if ($Metadata -and $Metadata.CreationDate) {
            $start = [System.Management.ManagementDateTimeConverter]::ToDateTime([string]$Metadata.CreationDate)
        } else {
            $start = (Get-Process -Id $ProcessId -ErrorAction Stop).StartTime
        }
        $span = (Get-Date) - $start
        if ($span.TotalDays -ge 1) { return "{0}d {1}h" -f [int]$span.TotalDays, $span.Hours }
        if ($span.TotalHours -ge 1) { return "{0}h {1}m" -f [int]$span.TotalHours, $span.Minutes }
        if ($span.TotalMinutes -ge 1) { return "{0}m" -f [int]$span.TotalMinutes }
        return "< 1m"
    } catch {
        return "-"
    }
}

function Assert-TargetIdentity {
    param($Row)
    if (-not $Row) { throw "No server row was provided." }

    $processId = [int]$Row.Pid
    try {
        $current = @(Get-CimInstance -ClassName Win32_Process -Filter ("ProcessId = {0}" -f $processId) -ErrorAction Stop) | Select-Object -First 1
    } catch {
        throw "Windows could not verify PID $processId before acting: $($_.Exception.Message)"
    }
    if (-not $current) {
        throw "PID $processId is no longer running. Sweep and try again."
    }

    $rowExecutable = ([string]$Row.ExecutablePath).Trim()
    $currentExecutable = ([string]$current.ExecutablePath).Trim()
    if ($rowExecutable -and $currentExecutable -and $rowExecutable -ine $currentExecutable) {
        throw "PID $processId is now owned by a different executable."
    }

    $rowCommandLine = ([string]$Row.CommandLine).Trim()
    $currentCommandLine = ([string]$current.CommandLine).Trim()
    if ($rowCommandLine -and $currentCommandLine -and $rowCommandLine -ine $currentCommandLine) {
        throw "PID $processId command line changed. Sweep and try again."
    }

    $rowName = ([string]$Row.ProcessName -replace '(?i)\.exe$', '').Trim()
    $currentName = ([string]$current.Name -replace '(?i)\.exe$', '').Trim()
    if ($rowName -and $rowName -notmatch '(?i)^PID\s' -and $currentName -and $rowName -ine $currentName) {
        throw "PID $processId is now a different process."
    }

    return $current
}

function Get-PinKey {
    param(
        [int]$Port,
        [string]$ProcessName,
        [string]$CommandLine,
        [string]$ExecutablePath
    )
    $command = ([string]$CommandLine).Trim()
    $executable = ([string]$ExecutablePath).Trim()
    $process = ([string]$ProcessName).Trim()
    $identity = if ($command) {
        "$executable|$command"
    } elseif ($executable) {
        "$executable|$process"
    } else {
        $process
    }
    return ("{0}|{1}" -f $Port, $identity.ToLowerInvariant())
}

function Load-Settings {
    $script:PinnedKeys = @{}
    try {
        if (-not (Test-Path -LiteralPath $script:SettingsPath -PathType Leaf)) { return }
        $settings = Get-Content -LiteralPath $script:SettingsPath -Raw -ErrorAction Stop | ConvertFrom-Json
        foreach ($key in @($settings.PinnedKeys)) {
            $value = [string]$key
            if (-not [string]::IsNullOrWhiteSpace($value)) {
                $script:PinnedKeys[$value] = $true
            }
        }
    } catch {
        $script:PinnedKeys = @{}
    }
}

function Save-Settings {
    try {
        $directory = Split-Path -Path $script:SettingsPath -Parent
        if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
            New-Item -ItemType Directory -Path $directory -Force | Out-Null
        }
        $payload = [PSCustomObject]@{
            PinnedKeys = @($script:PinnedKeys.Keys)
        }
        $payload | ConvertTo-Json -Depth 2 | Set-Content -LiteralPath $script:SettingsPath -Encoding UTF8
    } catch {
        # Pinning is still useful for the current session if settings cannot be written.
    }
}

function Get-ListeningRows {
    $script:ProcessIndex = Get-ProcessIndex
    $rawConnections = @()
    try {
        $rawConnections = @(Get-NetTCPConnection -State Listen -ErrorAction Stop | Sort-Object LocalPort, OwningProcess, LocalAddress)
    } catch {
        $rawConnections = @(Get-NetstatConnections)
    }

    $rawRows = foreach ($connection in $rawConnections) {
        $port = [int]$connection.LocalPort
        $processId = [int]$connection.OwningProcess
        $metadata = $script:ProcessIndex[$processId]
        $processName = $null
        if ($metadata -and $metadata.Name) {
            $processName = [string]$metadata.Name
        }
        if ([string]::IsNullOrWhiteSpace($processName)) {
            try {
                $processName = (Get-Process -Id $processId -ErrorAction Stop).Name + ".exe"
            } catch {
                $processName = "PID $processId"
            }
        }
        $commandLine = ""
        $executablePath = ""
        if ($metadata) {
            $commandLine = [string]$metadata.CommandLine
            $executablePath = [string]$metadata.ExecutablePath
        }
        $serviceLabel = Get-ServiceLabel -Port $port -CommandLine $commandLine -ProcessName $processName
        $pinKey = Get-PinKey -Port $port -ProcessName $processName -CommandLine $commandLine -ExecutablePath $executablePath
        [PSCustomObject]@{
            Key = "$port-$processId-$($connection.LocalAddress)"
            Port = $port
            PortText = ("{0:D4}" -f $port)
            Protocol = "TCP"
            Pid = $processId
            ProcessName = $processName
            CommandLine = $commandLine
            ExecutablePath = $executablePath
            Service = $serviceLabel
            Address = [string]$connection.LocalAddress
            AddressLabel = Get-AddressLabel ([string]$connection.LocalAddress)
            Project = Get-ProjectLabel -CommandLine $commandLine -ExecutablePath $executablePath
            Age = Get-ProcessAge -ProcessId $processId -Metadata $metadata
            IsCommon = (($script:CommonPorts -contains $port) -or (Test-CommonDevService -Service $serviceLabel))
            PinKey = $pinKey
            IsPinned = $script:PinnedKeys.ContainsKey($pinKey)
            CanControl = ($processId -gt 4 -and $processId -ne $script:PowerShellPid)
        }
    }

    # One row per port/process pair keeps dual-stack listeners readable.
    $grouped = foreach ($group in @($rawRows | Group-Object Port, Pid)) {
        $first = $group.Group[0]
        $addresses = @($group.Group | Select-Object -ExpandProperty AddressLabel -Unique) -join " + "
        $first.AddressLabel = $addresses
        $first.Key = "$($first.Port)-$($first.Pid)"
        $first
    }
    return @($grouped | Sort-Object Port, ProcessName, Pid)
}

function Get-FilteredRows {
    $query = $script:SearchText.Trim().ToLowerInvariant()
    $filtered = foreach ($row in $script:CurrentRows) {
        $matchesFilter = switch ($script:ActiveFilter) {
            "common" { $row.IsCommon }
            "other" { -not $row.IsCommon }
            default { $true }
        }
        if (-not $matchesFilter) { continue }
        $searchable = "$($row.Port) $($row.Service) $($row.ProcessName) $($row.Pid) $($row.Project) $($row.CommandLine)".ToLowerInvariant()
        if ($query -and ($searchable -notlike "*$query*")) { continue }
        $row
    }
    return @($filtered)
}

function New-ActionButton {
    param(
        [string]$Label,
        $Row,
        [scriptblock]$Action,
        [string]$Foreground = "Muted"
    )
    $button = New-Object System.Windows.Controls.Button
    $button.Content = $Label
    $button.Tag = [PSCustomObject]@{ Row = $Row; Action = $Action }
    $button.Style = $script:Window.FindResource("RowActionButton")
    $button.Foreground = Get-Brush $Foreground
    $button.Add_Click({
        param($sender, $eventArgs)
        $payload = $sender.Tag
        & $payload.Action -Row $payload.Row
    })
    return $button
}

function New-PortRow {
    param($Row)

    $outer = New-Object System.Windows.Controls.Border
    $outer.Background = Get-Brush "PanelBg"
    $outer.BorderBrush = Get-Brush "EdgeSoft"
    $outer.BorderThickness = New-Object System.Windows.Thickness -ArgumentList 0, 0, 0, 1

    $grid = New-Object System.Windows.Controls.Grid
    $grid.Margin = New-Object System.Windows.Thickness -ArgumentList 17, 13, 17, 13
    foreach ($width in @("25", "92", "185", "*", "95", "255")) {
        $column = New-Object System.Windows.Controls.ColumnDefinition
        if ($width -eq "*") { $column.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star) }
        else { $column.Width = [System.Windows.GridLength]::new([double]$width, [System.Windows.GridUnitType]::Pixel) }
        $grid.ColumnDefinitions.Add($column)
    }

    $statusStack = New-Object System.Windows.Controls.StackPanel
    $statusStack.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    $status = New-Object System.Windows.Shapes.Ellipse
    $status.Width = 8
    $status.Height = 8
    if ($Row.IsCommon) { $status.Fill = Get-Brush "Signal" } else { $status.Fill = Get-Brush "Blue" }
    $status.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 0, 0, 2
    $statusStack.Children.Add($status) | Out-Null
    [System.Windows.Controls.Grid]::SetColumn($statusStack, 0)
    $grid.Children.Add($statusStack) | Out-Null

    $portStack = New-Object System.Windows.Controls.StackPanel
    $port = New-TextBlock -Text $Row.PortText -FontSize 21 -Brush "Text" -FontFamily "Consolas" -FontWeight ([System.Windows.FontWeights]::SemiBold)
    $kind = New-TextBlock -Text "$($Row.Protocol)  /  $($Row.AddressLabel)" -FontSize 8 -Brush "Subtle" -FontFamily "Consolas"
    $kind.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 3, 0, 0
    $portStack.Children.Add($port) | Out-Null
    $portStack.Children.Add($kind) | Out-Null
    [System.Windows.Controls.Grid]::SetColumn($portStack, 1)
    $grid.Children.Add($portStack) | Out-Null

    $serviceStack = New-Object System.Windows.Controls.StackPanel
    $service = New-TextBlock -Text $Row.Service -FontSize 12 -Brush "Text" -FontWeight ([System.Windows.FontWeights]::SemiBold)
    $service.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
    $project = New-TextBlock -Text "$($Row.Project)  .  $($Row.AddressLabel)" -FontSize 8 -Brush "Muted" -FontFamily "Consolas"
    $project.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 5, 0, 0
    $project.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
    $serviceStack.Children.Add($service) | Out-Null
    $serviceStack.Children.Add($project) | Out-Null
    $serviceStack.ToolTip = $Row.Service
    [System.Windows.Controls.Grid]::SetColumn($serviceStack, 2)
    $grid.Children.Add($serviceStack) | Out-Null

    $processStack = New-Object System.Windows.Controls.StackPanel
    $processLine = New-TextBlock -Text "$($Row.ProcessName)  .  PID $($Row.Pid)" -FontSize 11 -Brush "Text" -FontFamily "Consolas"
    $processLine.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
    $command = "command line unavailable"
    if (-not [string]::IsNullOrWhiteSpace($Row.CommandLine)) { $command = $Row.CommandLine }
    $commandDisplay = $command
    if ($command.Length -gt 95) { $commandDisplay = $command.Substring(0, 92) + "..." }
    $commandLine = New-TextBlock -Text $commandDisplay -FontSize 8 -Brush "Subtle" -FontFamily "Consolas"
    $commandLine.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
    $commandLine.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 5, 0, 0
    $processStack.Children.Add($processLine) | Out-Null
    $processStack.Children.Add($commandLine) | Out-Null
    $processStack.ToolTip = $Row.CommandLine
    [System.Windows.Controls.Grid]::SetColumn($processStack, 3)
    $grid.Children.Add($processStack) | Out-Null

    $ageStack = New-Object System.Windows.Controls.StackPanel
    $age = New-TextBlock -Text $Row.Age -FontSize 11 -Brush "Text" -FontFamily "Consolas"
    $pidLine = New-TextBlock -Text "PID $($Row.Pid)" -FontSize 8 -Brush "Subtle" -FontFamily "Consolas"
    $pidLine.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 5, 0, 0
    $ageStack.Children.Add($age) | Out-Null
    $ageStack.Children.Add($pidLine) | Out-Null
    [System.Windows.Controls.Grid]::SetColumn($ageStack, 4)
    $grid.Children.Add($ageStack) | Out-Null

    $actions = New-Object System.Windows.Controls.StackPanel
    $actions.Orientation = [System.Windows.Controls.Orientation]::Horizontal
    $actions.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Right
    $pinLabel = "PIN"
    $pinForeground = "Muted"
    if ($Row.IsPinned) {
        $pinLabel = "UNPIN"
        $pinForeground = "Signal"
    }
    $pinButton = New-ActionButton -Label $pinLabel -Row $Row -Foreground $pinForeground -Action {
        param($Row)
        Toggle-PinTarget -Row $Row
    }
    $pinButton.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 0, 4, 0
    $actions.Children.Add($pinButton) | Out-Null

    $info = New-ActionButton -Label "INFO" -Row $Row -Foreground "Blue" -Action {
        param($Row)
        Show-ServerInfo -Row $Row
    }
    $info.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 0, 4, 0
    $actions.Children.Add($info) | Out-Null

    if ($Row.CanControl) {
        $stop = New-ActionButton -Label "STOP" -Row $Row -Foreground "Danger" -Action {
            param($Row)
            Stop-ServerTarget -Row $Row
        }
        $stop.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 0, 4, 0
        $restart = New-ActionButton -Label "RESTART" -Row $Row -Foreground "Signal" -Action {
            param($Row)
            Restart-ServerTarget -Row $Row
        }
        $restart.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 0, 4, 0
        $copy = New-ActionButton -Label "COPY" -Row $Row -Foreground "Muted" -Action {
            param($Row)
            Copy-TargetCommand -Row $Row
        }
        $actions.Children.Add($stop) | Out-Null
        $actions.Children.Add($restart) | Out-Null
        $actions.Children.Add($copy) | Out-Null
    } else {
        $protected = New-TextBlock -Text "PROTECTED" -FontSize 8 -Brush "Subtle" -FontFamily "Consolas"
        $actions.Children.Add($protected) | Out-Null
    }
    [System.Windows.Controls.Grid]::SetColumn($actions, 5)
    $grid.Children.Add($actions) | Out-Null

    $outer.Child = $grid
    if ($Row.CommandLine) { $outer.ToolTip = $Row.CommandLine } else { $outer.ToolTip = "No command line available" }
    return $outer
}

function Show-Toast {
    param([string]$Message, [switch]$Error)
    $script:Controls.ToastText.Text = $Message
    if ($Error) { $script:Controls.Toast.BorderBrush = Get-Brush "Danger" } else { $script:Controls.Toast.BorderBrush = Get-Brush "SignalDim" }
    $script:Controls.Toast.Visibility = [System.Windows.Visibility]::Visible
    if ($script:ToastTimer) { $script:ToastTimer.Stop() }
    $script:ToastTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:ToastTimer.Interval = [TimeSpan]::FromSeconds(3.2)
    $script:ToastTimer.Add_Tick({
        $script:Controls.Toast.Visibility = [System.Windows.Visibility]::Collapsed
        $script:ToastTimer.Stop()
    })
    $script:ToastTimer.Start()
}

function Update-LibraryHero {
    if (-not $script:Controls.LibraryCount) { return }
    $itemCount = @($script:LibraryItems).Count
    $runningCount = 0
    $commandCount = 0
    foreach ($item in @($script:LibraryItems)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$item.Command)) { $commandCount++ }
        if ((Get-LibraryStatus -Item $item).Running) { $runningCount++ }
    }
    $script:Controls.HeroEyebrow.Text = "PROJECT LIBRARY  /  LOCAL WORKSPACES"
    $script:Controls.HeroTitle.Text = "Run what you build."
    $script:Controls.HeroDescription.Text = "Keep Codex workspaces one click away. Each configured root is scanned for runnable child projects, with live status, last run, and port override on every card."
    $script:Controls.HeroCountLabel.Text = "LIBRARY ITEMS"
    $script:Controls.HeroPortCount.Text = "{0:D2}" -f $itemCount
    $script:Controls.ListeningLabel.Text = "LIBRARY ITEMS"
    $script:Controls.ListeningValue.Text = "{0:D2}" -f $itemCount
    $script:Controls.DevLabel.Text = "RUNNING NOW"
    $script:Controls.DevValue.Text = "{0:D2}" -f $runningCount
    $script:Controls.ProcessLabel.Text = "READY COMMANDS"
    $script:Controls.ProcessValue.Text = "{0:D2}" -f $commandCount
    $script:Controls.SweepLabel.Text = "LAST BATCH"
    $script:Controls.SweepValue.Text = if ($script:LibraryLastBatch) { $script:LibraryLastBatch.ToString("HH:mm:ss") } else { "-" }
    $script:Controls.TopbarState.Text = "LIBRARY / LOCAL ONLY"
    $script:Controls.FooterSummary.Text = "$itemCount library items  /  $(@($script:LibraryRoots).Count) roots  /  $runningCount running"
}

function Update-LiveHero {
    if (-not $script:Controls.HeroEyebrow) { return }
    $script:Controls.HeroEyebrow.Text = "PORT CONTROL  /  DESKTOP"
    $script:Controls.HeroTitle.Text = "See what is listening."
    $script:Controls.HeroDescription.Text = "Identify the process behind each local dev port, then stop, restart, or copy its launch command without opening a terminal hunt."
    $script:Controls.HeroCountLabel.Text = "LIVE LISTENERS"
    $script:Controls.ListeningLabel.Text = "LISTENING"
    $script:Controls.DevLabel.Text = "DEV PORTS"
    $script:Controls.ProcessLabel.Text = "PROCESSES"
    $script:Controls.SweepLabel.Text = "LAST SWEEP"
}

function Update-FilterButtons {
    foreach ($button in @($script:Controls.OverviewNav, $script:Controls.CommonNav, $script:Controls.OtherNav, $script:Controls.LibraryNav)) {
        if (-not $button) { continue }
        $isActive = if ($button -eq $script:Controls.LibraryNav) {
            $script:ActiveScreen -eq "library"
        } else {
            $script:ActiveScreen -eq "live" -and ([string]$button.Tag -eq $script:ActiveFilter)
        }
        if ($isActive) {
            $button.Background = Get-Brush "PanelRaised"
            $button.Foreground = Get-Brush "Signal"
            $button.BorderBrush = Get-Brush "SignalDim"
        } else {
            $button.Background = Get-Brush "RailBg"
            $button.Foreground = Get-Brush "Muted"
            $button.BorderBrush = Get-Brush "RailBg"
        }
    }
    foreach ($button in @($script:Controls.FilterAll, $script:Controls.FilterCommon, $script:Controls.FilterOther)) {
        $isActive = $script:ActiveScreen -eq "live" -and ([string]$button.Tag -eq $script:ActiveFilter)
        if ($isActive) {
            $button.Background = Get-Brush "Signal"
            $button.Foreground = Get-Brush "WindowBg"
            $button.BorderBrush = Get-Brush "Signal"
        } else {
            $button.Background = Get-Brush "PanelBg"
            $button.Foreground = Get-Brush "Muted"
            $button.BorderBrush = Get-Brush "Edge"
        }
    }
}

function Update-View {
    $visibleRows = @(Get-FilteredRows | Sort-Object @{ Expression = { if ($_.IsPinned) { 0 } else { 1 } } }, Port, Service, ProcessName, Pid)
    $script:Controls.PortList.Children.Clear()
    foreach ($row in $visibleRows) {
        $script:Controls.PortList.Children.Add((New-PortRow -Row $row)) | Out-Null
    }

    $hasRows = $visibleRows.Count -gt 0
    if ($hasRows) {
        $script:Controls.PortScroll.Visibility = [System.Windows.Visibility]::Visible
        $script:Controls.EmptyState.Visibility = [System.Windows.Visibility]::Collapsed
    } else {
        $script:Controls.PortScroll.Visibility = [System.Windows.Visibility]::Collapsed
        $script:Controls.EmptyState.Visibility = [System.Windows.Visibility]::Visible
    }
    $script:Controls.ResultCount.Text = "$($visibleRows.Count) shown"
    if ($script:CurrentRows.Count -eq 0) {
        $script:Controls.EmptyMessage.Text = "No TCP listeners were found. Start a project, then sweep again."
    } elseif ($script:SearchText -or $script:ActiveFilter -ne "all") {
        $script:Controls.EmptyMessage.Text = "Nothing matches this view. Clear the filter or search another port."
    } else {
        $script:Controls.EmptyMessage.Text = "No TCP listeners were found. Start a project, then sweep again."
    }
    Update-FilterButtons
}

function Update-Data {
    try {
        if ($Demo) {
            # Demo mode is useful for reviewing the layout without running a dev server.
            $script:CurrentRows = @(
                [PSCustomObject]@{ Key="3000-8120"; Port=3000; PortText="3000"; Protocol="TCP"; Pid=8120; ProcessName="node.exe"; CommandLine="node C:\\dev\\latropia\\node_modules\\next\\dist\\bin\\next dev"; ExecutablePath="C:\\Program Files\\nodejs\\node.exe"; Service="Next.js dev server"; AddressLabel="localhost"; Project="latropia"; Age="18m"; IsCommon=$true; CanControl=$true },
                [PSCustomObject]@{ Key="5173-15444"; Port=5173; PortText="5173"; Protocol="TCP"; Pid=15444; ProcessName="node.exe"; CommandLine="node C:\\dev\\signal-board\\node_modules\\vite\\bin\\vite.js"; ExecutablePath="C:\\Program Files\\nodejs\\node.exe"; Service="Vite dev server"; AddressLabel="all interfaces"; Project="signal-board"; Age="3h 42m"; IsCommon=$true; CanControl=$true },
                [PSCustomObject]@{ Key="8080-6012"; Port=8080; PortText="8080"; Protocol="TCP"; Pid=6012; ProcessName="python.exe"; CommandLine="python -m uvicorn api:app --port 8080"; ExecutablePath="C:\\Python312\\python.exe"; Service="Uvicorn / FastAPI"; AddressLabel="localhost"; Project="api"; Age="6m"; IsCommon=$true; CanControl=$true }
            )
        } else {
            $script:CurrentRows = @(Get-ListeningRows)
        }
        foreach ($row in @($script:CurrentRows)) {
            if (-not $row.PinKey) {
                $row.PinKey = Get-PinKey -Port $row.Port -ProcessName $row.ProcessName -CommandLine $row.CommandLine -ExecutablePath $row.ExecutablePath
            }
            $row.IsPinned = $script:PinnedKeys.ContainsKey([string]$row.PinKey)
        }
        $script:LastSweep = Get-Date
        $script:Controls.ListeningValue.Text = "{0:D2}" -f $script:CurrentRows.Count
        $script:Controls.HeroPortCount.Text = "{0:D2}" -f $script:CurrentRows.Count
        $script:Controls.DevValue.Text = "{0:D2}" -f @($script:CurrentRows | Where-Object IsCommon).Count
        $processCount = @($script:CurrentRows | Select-Object -ExpandProperty Pid -Unique).Count
        $script:Controls.ProcessValue.Text = "{0:D2}" -f $processCount
        $script:Controls.SweepValue.Text = $script:LastSweep.ToString("HH:mm:ss")
        if ($script:AutoRefreshEnabled) { $script:Controls.TopbarState.Text = "LIVE / AUTO 5 SEC" } else { $script:Controls.TopbarState.Text = "LIVE / MANUAL" }
        $script:Controls.FooterSummary.Text = "$($script:CurrentRows.Count) listeners  /  $processCount processes  /  local machine"
        if ($script:ActiveScreen -eq "library") { Update-LibraryView; Update-LibraryHero } else { Update-View }
    } catch {
        $script:Controls.TopbarState.Text = "QUERY ERROR"
        $script:Controls.SweepValue.Text = "ERROR"
        Show-Toast -Message $_.Exception.Message -Error
    }
}

function Set-ActiveFilter {
    param([string]$Filter)
    if ($Filter -eq "library") {
        $script:ActiveScreen = "library"
        $script:ActiveFilter = "all"
        $script:Controls.LivePanel.Visibility = [System.Windows.Visibility]::Collapsed
        $script:Controls.LibraryPanel.Visibility = [System.Windows.Visibility]::Visible
        Update-LibraryHero
        Update-LibraryView
        Update-FilterButtons
        return
    }
    $script:ActiveScreen = "live"
    $script:ActiveFilter = $Filter
    $script:Controls.LivePanel.Visibility = [System.Windows.Visibility]::Visible
    $script:Controls.LibraryPanel.Visibility = [System.Windows.Visibility]::Collapsed
    Update-LiveHero
    Update-View
}

function Confirm-Action {
    param(
        [string]$Message,
        [string]$Title
    )
    $choice = [System.Windows.MessageBox]::Show($Message, $Title, [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Warning)
    return $choice -eq [System.Windows.MessageBoxResult]::Yes
}

function Toggle-PinTarget {
    param($Row)
    if (-not $Row) { return }
    if (-not $Row.PinKey) {
        $Row.PinKey = Get-PinKey -Port $Row.Port -ProcessName $Row.ProcessName -CommandLine $Row.CommandLine -ExecutablePath $Row.ExecutablePath
    }
    $key = [string]$Row.PinKey
    if ($script:PinnedKeys.ContainsKey($key)) {
        $script:PinnedKeys.Remove($key)
        $message = "Unpinned port $($Row.Port)."
    } else {
        $script:PinnedKeys[$key] = $true
        $message = "Pinned port $($Row.Port) to the top."
    }
    foreach ($currentRow in @($script:CurrentRows)) {
        if (-not $currentRow.PinKey) {
            $currentRow.PinKey = Get-PinKey -Port $currentRow.Port -ProcessName $currentRow.ProcessName -CommandLine $currentRow.CommandLine -ExecutablePath $currentRow.ExecutablePath
        }
        $currentRow.IsPinned = $script:PinnedKeys.ContainsKey([string]$currentRow.PinKey)
    }
    Save-Settings
    Update-View
    Show-Toast -Message $message
}

function Stop-ServerTarget {
    param($Row)
    if (-not $Row -or -not $Row.CanControl) { return }
    if (-not (Confirm-Action -Message "Stop $($Row.ProcessName) on port $($Row.Port)?" -Title "Stop listener")) { return }
    try {
        $null = Assert-TargetIdentity -Row $Row
        Stop-Process -Id ([int]$Row.Pid) -Force -ErrorAction Stop
        Show-Toast -Message "Stopped $($Row.ProcessName) on port $($Row.Port)."
        Start-Sleep -Milliseconds 250
        Update-Data
    } catch {
        Show-Toast -Message "Could not stop PID $($Row.Pid): $($_.Exception.Message)" -Error
    }
}

function Restart-ServerTarget {
    param($Row)
    if (-not $Row -or -not $Row.CanControl) { return }
    if (-not (Confirm-Action -Message "Stop and relaunch $($Row.ProcessName) on port $($Row.Port)?" -Title "Restart listener")) { return }
    try {
        $metadata = Assert-TargetIdentity -Row $Row
        if (-not $metadata) { throw "The process metadata is no longer available. Sweep and try again." }
        $executable = [string]$metadata.ExecutablePath
        if ([string]::IsNullOrWhiteSpace($executable)) { throw "Windows did not expose an executable path for this process." }
        $arguments = Get-ArgumentString -CommandLine ([string]$metadata.CommandLine) -ExecutablePath $executable
        $workingDirectory = Get-RestartDirectory -CommandLine ([string]$metadata.CommandLine) -ExecutablePath $executable
        Stop-Process -Id ([int]$Row.Pid) -Force -ErrorAction Stop
        Start-Sleep -Milliseconds 350
        if ($workingDirectory -and (Test-Path -LiteralPath $workingDirectory -PathType Container)) {
            if ($arguments) { Start-Process -FilePath $executable -ArgumentList $arguments -WorkingDirectory $workingDirectory -ErrorAction Stop | Out-Null }
            else { Start-Process -FilePath $executable -WorkingDirectory $workingDirectory -ErrorAction Stop | Out-Null }
        } elseif ($arguments) {
            Start-Process -FilePath $executable -ArgumentList $arguments -ErrorAction Stop | Out-Null
        } else {
            Start-Process -FilePath $executable -ErrorAction Stop | Out-Null
        }
        Show-Toast -Message "Relaunched $($Row.ProcessName) from its original command."
        Start-Sleep -Milliseconds 450
        Update-Data
    } catch {
        Show-Toast -Message "Could not restart PID $($Row.Pid): $($_.Exception.Message)" -Error
    }
}

function Copy-TargetCommand {
    param($Row)
    try {
        $value = [string]$Row.ExecutablePath
        if ($Row.CommandLine) { $value = [string]$Row.CommandLine }
        if ([string]::IsNullOrWhiteSpace($value)) { throw "No command line is available for this process." }
        [System.Windows.Clipboard]::SetText($value)
        Show-Toast -Message "Copied the launch command for port $($Row.Port)."
    } catch {
        Show-Toast -Message "Could not copy the command: $($_.Exception.Message)" -Error
    }
}

$reader = New-Object System.Xml.XmlNodeReader ([xml]$xaml)
$script:Window = [Windows.Markup.XamlReader]::Load($reader)

$script:Controls = @{
    DragBar = $script:Window.FindName("DragBar")
    RefreshButton = $script:Window.FindName("RefreshButton")
    AutoRefresh = $script:Window.FindName("AutoRefreshToggle")
    MinimizeButton = $script:Window.FindName("MinimizeButton")
    MaximizeButton = $script:Window.FindName("MaximizeButton")
    CloseButton = $script:Window.FindName("CloseButton")
    OverviewNav = $script:Window.FindName("OverviewNavButton")
    CommonNav = $script:Window.FindName("CommonNavButton")
    OtherNav = $script:Window.FindName("OtherNavButton")
    LibraryNav = $script:Window.FindName("LibraryNavButton")
    LibraryNavIcon = $script:Window.FindName("LibraryNavIcon")
    FilterAll = $script:Window.FindName("FilterAllButton")
    FilterCommon = $script:Window.FindName("FilterCommonButton")
    FilterOther = $script:Window.FindName("FilterOtherButton")
    SearchBox = $script:Window.FindName("SearchBox")
    PortList = $script:Window.FindName("PortList")
    PortScroll = $script:Window.FindName("PortScroll")
    EmptyState = $script:Window.FindName("EmptyState")
    EmptyRefreshButton = $script:Window.FindName("EmptyRefreshButton")
    EmptyMessage = $script:Window.FindName("EmptyMessage")
    LivePanel = $script:Window.FindName("LivePanel")
    LibraryPanel = $script:Window.FindName("LibraryPanel")
    LibraryAddFolderButton = $script:Window.FindName("LibraryAddFolderButton")
    LibraryRunAllButton = $script:Window.FindName("LibraryRunAllButton")
    LibraryRefreshButton = $script:Window.FindName("LibraryRefreshButton")
    LibraryScroll = $script:Window.FindName("LibraryScroll")
    LibraryList = $script:Window.FindName("LibraryList")
    LibraryEmptyState = $script:Window.FindName("LibraryEmptyState")
    LibraryEmptyAddButton = $script:Window.FindName("LibraryEmptyAddButton")
    LibraryCount = $script:Window.FindName("LibraryCount")
    LibraryRunningCount = $script:Window.FindName("LibraryRunningCount")
    LibraryLastBatch = $script:Window.FindName("LibraryLastBatch")
    LibraryResultCount = $script:Window.FindName("LibraryResultCount")
    ListeningValue = $script:Window.FindName("ListeningValue")
    HeroPortCount = $script:Window.FindName("HeroPortCount")
    HeroEyebrow = $script:Window.FindName("HeroEyebrow")
    HeroTitle = $script:Window.FindName("HeroTitle")
    HeroDescription = $script:Window.FindName("HeroDescription")
    HeroCountLabel = $script:Window.FindName("HeroCountLabel")
    ListeningLabel = $script:Window.FindName("ListeningLabel")
    DevLabel = $script:Window.FindName("DevLabel")
    ProcessLabel = $script:Window.FindName("ProcessLabel")
    SweepLabel = $script:Window.FindName("SweepLabel")
    DevValue = $script:Window.FindName("DevValue")
    ProcessValue = $script:Window.FindName("ProcessValue")
    SweepValue = $script:Window.FindName("SweepValue")
    ResultCount = $script:Window.FindName("ResultCount")
    TopbarState = $script:Window.FindName("TopbarState")
    FooterSummary = $script:Window.FindName("FooterSummary")
    Toast = $null
    ToastText = $null
}

$toast = New-Object System.Windows.Controls.Border
$toast.Background = Get-Brush "PanelRaised"
$toast.BorderBrush = Get-Brush "SignalDim"
$toast.BorderThickness = New-Object System.Windows.Thickness -ArgumentList 1
$toast.Padding = New-Object System.Windows.Thickness -ArgumentList 13, 10, 13, 10
$toast.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Right
$toast.VerticalAlignment = [System.Windows.VerticalAlignment]::Bottom
$toast.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 0, 24, 24
$toast.Visibility = [System.Windows.Visibility]::Collapsed
$toastText = New-TextBlock -Text "" -FontSize 10 -Brush "Text" -FontFamily "Consolas"
$toast.Child = $toastText
$toastHost = $script:Window.Content.Child
[System.Windows.Controls.Grid]::SetColumn($toast, 1)
$toastHost.Children.Add($toast) | Out-Null
$script:Controls.Toast = $toast
$script:Controls.ToastText = $toastText

function Test-InteractiveDragSource {
    param([object]$Source)
    $current = $Source
    while ($current -is [System.Windows.DependencyObject]) {
        if (
            $current -is [System.Windows.Controls.Primitives.ButtonBase] -or
            $current -is [System.Windows.Controls.Primitives.TextBoxBase] -or
            $current -is [System.Windows.Controls.Primitives.Selector] -or
            $current -is [System.Windows.Controls.Primitives.ScrollBar] -or
            $current -is [System.Windows.Controls.Primitives.Thumb]
        ) {
            return $true
        }
        if ($current -eq $script:Window) { break }
        try {
            $current = [System.Windows.Media.VisualTreeHelper]::GetParent($current)
        } catch {
            break
        }
    }
    return $false
}

$script:Controls.DragBar.Cursor = [System.Windows.Input.Cursors]::SizeAll
$script:Controls.DragBar.ToolTip = "Drag any empty area to move Server Desk"
$script:Window.Add_PreviewMouseLeftButtonDown({
    param($sender, $eventArgs)
    if ($eventArgs.ChangedButton -ne [System.Windows.Input.MouseButton]::Left) { return }
    if (Test-InteractiveDragSource -Source $eventArgs.OriginalSource) { return }
    try {
        $script:Window.DragMove()
    } catch {
        # DragMove can be interrupted by a system window-state transition.
    }
})
$script:Controls.CloseButton.Add_Click({ $script:Window.Close() })
$script:Controls.MinimizeButton.Add_Click({ $script:Window.WindowState = [System.Windows.WindowState]::Minimized })
$script:Controls.MaximizeButton.Add_Click({
    if ($script:Window.WindowState -eq [System.Windows.WindowState]::Maximized) {
        $script:Window.WindowState = [System.Windows.WindowState]::Normal
    } else {
        $script:Window.WindowState = [System.Windows.WindowState]::Maximized
    }
})
if ($script:Controls.LibraryNavIcon) { $script:Controls.LibraryNavIcon.Text = [string][char]0xE8B7 }
$script:Controls.LibraryAddFolderButton.Add_Click({ Add-LibraryFolder })
$script:Controls.LibraryRunAllButton.Add_Click({ Run-AllLibraryItems })
$script:Controls.LibraryRefreshButton.Add_Click({ Refresh-LibraryDiscovery })
$script:Controls.LibraryEmptyAddButton.Add_Click({ Add-LibraryFolder })
$script:Controls.RefreshButton.Add_Click({ Update-Data })
$script:Controls.EmptyRefreshButton.Add_Click({ Update-Data })
$script:Controls.AutoRefresh.Add_Checked({
    $script:AutoRefreshEnabled = $true
    $script:Controls.TopbarState.Text = "LIVE / AUTO 5 SEC"
})
$script:Controls.AutoRefresh.Add_Unchecked({
    $script:AutoRefreshEnabled = $false
    $script:Controls.TopbarState.Text = "LIVE / MANUAL"
})

foreach ($button in @($script:Controls.OverviewNav, $script:Controls.CommonNav, $script:Controls.OtherNav, $script:Controls.LibraryNav, $script:Controls.FilterAll, $script:Controls.FilterCommon, $script:Controls.FilterOther)) {
    $button.Add_Click({
        param($sender, $eventArgs)
        Set-ActiveFilter -Filter ([string]$sender.Tag)
    })
}
$script:Controls.SearchBox.Add_TextChanged({
    param($sender, $eventArgs)
    $script:SearchText = [string]$sender.Text
    Update-View
})

$script:RefreshTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:RefreshTimer.Interval = [TimeSpan]::FromSeconds(5)
$script:RefreshTimer.Add_Tick({
    if ($script:AutoRefreshEnabled) { Update-Data }
})
$script:RefreshTimer.Start()
$script:Window.Add_Closed({
    if ($script:RefreshTimer) { $script:RefreshTimer.Stop() }
    if ($script:ToastTimer) { $script:ToastTimer.Stop() }
})

Load-Settings
Load-Library
Update-Data
[void]$script:Window.ShowDialog()
