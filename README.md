<div align="center">

# AEOT

**All Eyes On Terminal** — a native macOS terminal that keeps the terminal at the center.

[![CI](https://github.com/zulfahmidev/all-eyes-on-terminal/actions/workflows/ci.yml/badge.svg)](https://github.com/zulfahmidev/all-eyes-on-terminal/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-lightgrey.svg)
![Swift 6.2](https://img.shields.io/badge/Swift-6.2-orange.svg)

<img src=".github/assets/screenshot.png" alt="AEOT: command blocks, a running dev server and the Source Control panel" width="860">

</div>

AEOT is a terminal for people who live in many projects at once. Every command becomes a
block you can scroll, filter, copy and ask about; each tab carries its own environment
variables and aliases; and everything else — git, settings, AI — sits beside the terminal,
never on top of it.

## Features

- **Command blocks.** Each command and its output form a block, with duration and exit
  status. Filter a block's output, find across all of them (⌘F), copy a block, and ⌘-click
  `path:line` to open it in VS Code.
- **A real input box.** Click anywhere to place the caret, edit multi-line commands, get
  inline suggestions from your history and the file system, and search history with ⌃R.
- **Tabs that know their project.** Tabs show the folder and git branch, can be grouped,
  searched and reordered, and come back with their output when you reopen AEOT.
- **Per-tab environments and aliases.** Define global environment sets (or import a `.env`),
  let a tab inherit one, override single values, and switch between alternative values —
  applied before the next command, without restarting the shell.
- **Chips.** One click to change folder, switch git branch or Node version.
- **Source Control and Graph.** Stage, commit, discard, fetch/pull/push, and browse the
  commit graph with merge, cherry-pick and revert — in the panel next to the terminal.
- **Workspaces.** Save a window's tabs as a workspace and reopen it later.
- **Optional AI assistant.** Explain a block or draft a commit message with Claude Code,
  Anthropic or any OpenAI-compatible API. Secrets are redacted first; the AI gets no tools
  and can't run anything.
- **Settings in the window.** Settings open in the right panel, so the terminal stays in view.

## Requirements

- macOS 14 (Sonoma) or later
- Xcode with Swift 6.2 or later (to build from source)
- zsh for full shell integration (command blocks, folder tracking, per-tab environments)

## Install

Download the latest `AEOT-<version>.dmg` from
[Releases](https://github.com/zulfahmidev/all-eyes-on-terminal/releases), open it and drag AEOT to
Applications.

Or build it yourself:

```sh
git clone https://github.com/zulfahmidev/all-eyes-on-terminal.git
cd all-eyes-on-terminal
make app        # → build/AEOT.app
open build/AEOT.app
```

## Development

```sh
make help       # list all tasks
make build      # debug build
make test       # all tests, including real zsh PTY tests
make app-debug  # debug app with the scripted UI driver
make dmg        # release disk image
```

Builds are signed ad-hoc by default. Set `AEOT_SIGN_IDENTITY` to a code-signing identity
from your keychain to keep macOS privacy permissions across rebuilds:

```sh
AEOT_SIGN_IDENTITY="Developer ID Application: …" make dmg
```

Project layout, conventions and the security rules every change must follow are in
[AGENTS.md](AGENTS.md). Contributions are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).

## Security

Terminal output, git repositories and imported files are treated as untrusted input. AEOT
authenticates its shell-integration markers with a per-tab nonce, never runs git hooks or
filters for read-only calls, blocks clipboard reads from escape sequences, keeps secrets in
0600 files and the Keychain, and gives AI providers no tools. Please report vulnerabilities
privately as described in [SECURITY.md](SECURITY.md).

## Upgrading from jterm

AEOT was called *jterm* before 0.5.0. On first launch it moves your environments, aliases,
workspaces, history and saved tab output to `~/Library/Application Support/AEOT` and copies
your preferences. API keys move the first time they are used (macOS may ask once to allow
AEOT to read the old Keychain item).

## License

[MIT](LICENSE) © 2026 AEOT contributors. Built on
[SwiftTerm](https://github.com/migueldeicaza/SwiftTerm).
