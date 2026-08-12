# Server Desk

Server Desk is a standalone Windows desktop utility for local development servers. It reads
listening TCP sockets directly from Windows, identifies the owning process, and gives you quick
controls to inspect, stop, restart, copy, and pin listeners. It also keeps a launchable library
of project workspaces.

It does not run a web server, open a management port, collect telemetry, or require a background
daemon.

## Requirements

- Windows with Windows PowerShell 5.1 and WPF.
- Permission to read local process and socket metadata.
- Administrator rights may be needed to stop or restart a process owned by another account.

There are no package-manager or runtime dependencies.

## Run it

Double-click 'Server Desk.vbs' to start the app without leaving a console window.

To create or recreate the desktop shortcut for the folder you are currently using:

    powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File .\Install-DesktopShortcut.ps1

For a visible PowerShell session, run:

    powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -STA -File .\server-desk.ps1

The app refreshes every five seconds by default. Turn off 'AUTO / 5 SEC' in the header to switch to
manual sweeps.

## Controls

- 'ALL', 'COMMON', and 'OTHER' filter the live socket list.
- Search matches port, service label, process name, PID, project hint, and command line.
- 'STOP' asks for confirmation, re-checks the PID identity, and terminates the owning process.
- 'RESTART' asks for confirmation, re-checks the PID identity, and reconstructs the original
  executable, arguments, and inferred working directory when Windows exposes them.
- 'COPY' places the original command line on the clipboard.
- 'PIN / UNPIN' moves a listener to the top and remembers it between launches.
- 'INFO' opens the executable path, inferred project root, parent and child processes, full command
  line, listener age, and HTTP response hints.
- 'PROJECT LIBRARY' stores workspace folders, discovers common launch commands, and gives each
  project RUN, STOP, EDIT, OPEN, and REMOVE actions.
- 'RUN ALL' starts every configured project that is not already running. Each card shows its
  current status, port, PID, and last run time.

The INFO view sends bounded GET requests to 127.0.0.1 only. It checks '/', '/openapi.json',
'/docs', '/swagger/index.html', '/health', and '/api', showing status, content type, title, and a
short response preview. It is a heuristic inspection, not a complete API route inventory. A
non-HTTP service or a service that rejects those routes will report no useful HTTP response.

## Project library

Open 'PROJECT LIBRARY' and choose 'ADD FOLDER' to add one or more project or workspace folders.
Each selected folder becomes a configured root. Server Desk scans that root and its child folders,
then creates one card for each runnable project it finds. Choose 'REFRESH' to rescan existing roots.
Discovered cards show the root path and relative project path so nested Codex workspaces stay easy to
recognize.

Server Desk discovers common launch profiles in this order:

- 'package.json' scripts named 'dev', 'start', 'serve', 'preview', or 'develop'.
- 'dev.ps1', 'start.ps1', or 'run.ps1'.
- 'compose.yaml', 'compose.yml', or 'docker-compose.yml'.
- The first '.csproj' file, 'manage.py', or a FastAPI/Uvicorn project with 'app.py' or 'main.py'.

'RUN' starts the saved command with the project folder as its working directory. 'RUN ALL'
starts every configured item that is not already running. 'EDIT' lets you repair the display name,
command, arguments, and optional port override. Use '{port}' in custom arguments when a command
needs the selected port in a specific position. Built-in profiles inject the override for common
Node, Django, Python, and .NET commands.

Library status is best effort. Server Desk matches live listeners using process identity and
command-line paths inside the discovered project folder. It follows OneDrive workspace folders while
refusing links that escape the configured root. It also remembers the launcher PID and last run time.
Windows does not expose the current working directory for every process, so a process that hides
its project path may need to be identified from the live listener screen.

The common-port view also includes recognized development services such as Node, Vite, Python,
Uvicorn, Django, Flask, Jupyter, and .NET when they listen on custom ports.

## How identification works

Server Desk combines:

- 'Get-NetTCPConnection', with 'netstat.exe' as a fallback.
- Windows 'Win32_Process' metadata for process name, executable path, command line, parent PID,
  and creation time.
- Port and command-line hints for common development frameworks.
- A local HTTP probe when you open INFO.

Process metadata may be incomplete when Windows denies access to a protected or elevated process.

## Files

| File | Purpose |
| --- | --- |
| 'server-desk.ps1' | Main WPF interface, socket discovery, process controls, pin persistence, and refresh loop. |
| 'server-desk-inspector.ps1' | INFO view and bounded localhost HTTP probes, loaded by the main script. |
| 'server-desk-library.ps1' | Workspace discovery, launch profiles, project cards, and port override behavior. |
| 'server-desk-library-discovery.ps1' | Nested workspace scanning, root persistence, and discovered-item matching. |
| 'Server Desk.vbs' | Hidden-console launcher. |
| 'Install-DesktopShortcut.ps1' | Creates a desktop shortcut for the current package location. |
| 'tests/Validate-ServerDesk.ps1' | Dependency-free parser and package-shape validation. |
| '.github/workflows/validate.yml' | Runs validation on pushes and pull requests. |
| 'SECURITY.md' | Local security model and reporting guidance. |
| 'CONTRIBUTING.md' | Development and release checks. |

## Data and permissions

Pinned listener keys are stored at:

    %APPDATA%\Server Desk\settings.json

That file contains only the saved pin identities. If it cannot be written, pinning still works for
the current session.

Project library profiles are stored at:

    %APPDATA%\Server Desk\library.json

The library file contains the folders and launch settings you choose. Commands run directly with
Windows Start-Process from those folders. Add only folders and commands you trust.

## Validate changes

From the repository root:

    powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File .\tests\Validate-ServerDesk.ps1

For a layout-only review:

    powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -STA -File .\server-desk.ps1 -Demo

The demo window is modal. Close it when the visual check is complete.

## Packaging notes

The repository contains the portable app folder. The Windows .lnk desktop shortcut is generated
for a specific folder location and is intentionally not tracked. Library profiles remain in your
user AppData folder when you move or copy the package. If you move or copy the package, run
Install-DesktopShortcut.ps1 from its new location.