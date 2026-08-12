# Security

Server Desk is a local Windows utility. It does not expose a listening port, run a background
service, collect telemetry, or send data to a remote service.

Project library profiles are kept per user in %APPDATA%\Server Desk\library.json. Library
commands run directly with Windows Start-Process from the configured folder. Server Desk does not
evaluate the command as shell text, but a configured executable or script can still change files,
start child processes, or bind a port. Add only folders and launch commands you trust. Nested
discovery reads project marker files below configured roots and refuses paths that resolve outside
those roots.

The **INFO** action sends bounded HTTP GET requests to `127.0.0.1` on the selected listener port.
That is intentional local inspection. It may trigger application logging or other behavior in the
local service, so use it only against services you control.

The **STOP** and **RESTART** actions are destructive process-management operations. They require
confirmation and re-check the process identity immediately before acting.

Please do not include private command lines, tokens, credentials, or local file paths in a public
issue. For a security vulnerability, use a private GitHub Security Advisory for this repository
when that feature is available.
