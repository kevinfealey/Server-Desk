# Contributing

Server Desk targets Windows PowerShell 5.1 and WPF. It intentionally has no package-manager or
runtime dependency. Keep the app local-only and preserve the hidden-console launcher behavior.

## Validate locally

Run the dependency-free validation script from the repository root:

    powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File .\tests\Validate-ServerDesk.ps1

For a manual UI smoke test, use the layout-only demo mode:

    powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -STA -File .\server-desk.ps1 -Demo

The demo window is still modal, so close it when the visual check is complete.

## Changes

- Keep process-control actions behind confirmation and identity checks.
- Keep library discovery best effort and make custom launch behavior explicit in the project card.
- Preserve port override behavior for built-in profiles and document any new profile type.
- Keep nested discovery bounded to configured roots and update the validator when adding a launch profile.
- Do not add telemetry, a local server, or network access beyond the documented localhost probes.
- Keep user-facing behavior and setup instructions synchronized with `README.md`.
- If the package is moved, run `Install-DesktopShortcut.ps1` to recreate the desktop shortcut.
