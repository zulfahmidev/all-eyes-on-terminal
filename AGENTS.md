# AGENTS.md

Guidance for AI coding agents (and humans) working on **AEOT — All Eyes On Terminal**, a
native macOS terminal written in Swift (SwiftUI + AppKit). Read this before changing code.

## Project at a glance

- Warp-style command blocks, a click-to-edit input box, a tab sidebar with groups,
  per-tab environments and aliases, chips (folder / branch / Node version), autocomplete,
  Source Control and Graph pages, and an optional AI assistant.
- Swift Package Manager project; there is no Xcode project. `scripts/bundle.sh` wraps the
  executable into `AEOT.app`.
- All in-app UI text is **English**. Prefer inline UI over modal sheets and alerts
  (Settings included).
- The app was called *jterm* before 0.5.0. `LegacyMigration` (AEOTCore) and `AppMigration`
  move the old data folder, preferences and Keychain items; keep the legacy identifiers there
  and nowhere else.

## Build, test, run

```sh
make build        # swift build (debug)
make test         # swift test: all tests, including real zsh PTY tests
make app          # release app → build/AEOT.app
make app-debug    # debug app with the scripted DebugDriver → build/AEOT-debug.app
make dmg          # release disk image → build/AEOT-<version>.dmg
make icon         # regenerate Resources/AppIcon.icns from scripts/make-icon.swift
```

- Requirements: macOS 14+, Xcode with Swift 6.2 or newer.
- Signing: `AEOT_SIGN_IDENTITY="<identity>"` signs the app and DMG; without it the app is
  signed ad-hoc. Never remove the hardened runtime (`--options runtime`).
- Releases: bump `CFBundleShortVersionString` in `Resources/Info.plist` and add an entry to
  `CHANGELOG.md`. The build number is the commit count (set by `scripts/bundle.sh`).
- SwiftTerm is pinned `exact: "1.20.0"`; don't bump it casually.

## Layout

| Path | What lives there |
| --- | --- |
| `Sources/AEOTCore` | Pure logic, unit-tested: parsers, stores, env/alias scripts, shell integration, git parsers, autocomplete, block emulation, AI prompt building and redaction. |
| `Sources/AEOT` | The app: SwiftUI views, `TerminalSession`, inspector pages, Settings, the DEBUG-only `DebugDriver`. |
| `Tests/AEOTCoreTests` | Swift Testing tests for AEOTCore. |
| `Resources` | `Info.plist`, app icon, DMG background. |
| `scripts` | Bundling, DMG packaging, icon and background generators (wrapped by the Makefile). |

New logic goes in **AEOTCore with a test**. Views stay thin.

## Conventions

- Swift 6 toolchain, Swift 5 language mode; 4-space indentation (`.editorconfig`).
- Comments explain *why*; keep them short. Doc comments on non-obvious types and functions.
- Commit messages: `feat:`, `fix:`, `docs:`, `refactor:`, `test:`, `chore:` + an imperative
  summary.
- Run `make test` before every commit; keep the suite green.

## Checking the UI with the DebugDriver

`DebugDriver` (`Sources/AEOT/Debug/DebugDriver.swift`, DEBUG builds only) runs a script of
commands and takes window snapshots without accessibility or screen-recording permission.
Always run it **in the background with isolated data**:

```sh
open -g -W -n -F \
  --env AEOT_DEBUG_SCRIPT=<script.txt> \
  --env AEOT_SUPPORT_DIR=<scratch dir> \
  --env AEOT_WORKSPACES_FILE=<scratch dir>/ws.json \
  --stdout <out.txt> --stderr <err.txt> build/AEOT-debug.app
```

- `-g` keeps the window from taking keystrokes; `-F` stops macOS restoring a previous window.
- Real mouse hover, clicks, key equivalents (Return/Esc shortcuts) and full screen can't be
  exercised this way: the window stays inactive. Say so instead of claiming them verified.
- With `AEOT_SUPPORT_DIR` set, migration never touches the real data folder;
  `AEOT_LEGACY_SUPPORT_DIR` names a fake old folder to migrate.
- Debug and release share UserDefaults. The driver restores the panel preferences it changes
  at `quit`; other scripts must not change real preferences unless they restore them.
- Test AI flows with `AEOT_AI_FAKE=1` (no network, no quota).

## Security rules (must follow)

Terminal output, git repositories and imported files are **untrusted input**. A change that
touches any area below needs a test showing hostile input is harmless. See also
[SECURITY.md](SECURITY.md).

1. **Shell markers.** AEOT's private OSC 6973 markers must carry the per-tab nonce
   (`ShellIntegration` / `ShellEventParser(nonce:)`). Never accept unauthenticated markers,
   never export the nonce to child processes, and never add a marker that makes the app run
   something.
2. **Commands built by the app** (`runCommand`, chips, Source Control, Graph):
   - Quote every dynamic value with `ShellQuote.quote`; never interpolate raw strings.
   - Values from git (hashes, branch names, paths, subjects) are attacker-controlled.
     Validate hashes as hex (`GitLogParser.isHash`), reject names starting with `-`
     (`GitBranches.isSafeName`), and put paths after `--`.
   - Parse git output with NUL separators (`-z`, `%x00`), never with printable separators a
     commit message could contain.
3. **Running git in the background** (`GitRunner`): keep `core.fsmonitor=false`, never let
   git prompt (`GIT_TERMINAL_PROMPT=0`), keep stdin closed, and never run hooks or configured
   programs for read-only calls. `GitRunner.run` is read-only by default: `GitSafety` empties
   every filter driver and sets `log.showSignature=false` through `GIT_CONFIG_COUNT/KEY/VALUE`.
   Only actions the user asked for (stage, commit, discard…) pass `readOnly: false`.
4. **Terminal escape sequences:**
   - OSC 52 clipboard *queries* stay blocked: `ShellEventParser` drops them, and
     `ClipboardGuard` answers every clipboard read with nothing.
   - Links in output: only `http`/`https` may open. Files are revealed in Finder, never
     opened with their default app or launched.
   - The one exception: ⌘-click on `path[:line[:col]]` opens an existing regular file in
     VS Code only (`FileOpener`: `code --goto`, argv only, absolute path, minimal env).
     Folders, `.code-workspace` files and "no VS Code" are revealed in Finder.
   - Never use `NSWorkspace.open` on a path that came from output or a repository.
5. **Secrets on disk:**
   - Env values, aliases, history, workspaces, saved tab output (`tablogs/`) and
     `lastsession.json` are written only through `PrivateFile.write` (0600 file, 0700 folder,
     atomic rename).
   - Tab env files are deleted when the tab closes and at quit; a closed tab's output is
     deleted; folders nothing refers to are removed at launch.
   - Files read back are untrusted (`SavedBlockCodec` / `TabLogStore` limits, safe keys);
     their text is only displayed.
   - Never log env values (no `print`/`NSLog` of variables, even in DEBUG).
6. **Env / alias names:** `EnvName.isReserved` keeps covering `ZDOTDIR`, `AEOT_*`, `_aeot_*`,
   zsh specials and hook arrays. Generated scripts stay single-quoted (`EnvScript` /
   `AliasScript`).
7. **Signing:** keep the hardened runtime. Don't add entitlements that weaken it
   (disable-library-validation, allow-dyld-environment-variables, get-task-allow in release).
8. **AI:**
   - Providers get **no tools**. They receive only text AEOT builds (blocks, or the diff AEOT
     reads itself) after `Redactor`.
   - No run actions for AI output. The only action is **Insert**: it puts the code into the
     input box after `InsertText.clean` (no control or bidi characters); the user reviews it
     and presses Enter.
   - The Claude Code flags in `ClaudeCodeWire.arguments` stay locked down: `--tools ""`, no
     MCP/settings/slash commands, no saved sessions, never `--bare`.
   - API keys live in the Keychain (`AIKeychain`), never in `ai.json`.
   - Git commands that feed AI use `--no-ext-diff --no-textconv`.
9. **Debug code:** everything in `DebugDriver` and every `AEOT_*` override stays behind
   `#if DEBUG`. Confirmations may be skipped only while a debug script is actually running.
10. **Keys stay with the terminal.** Content shown beside the terminal (Settings, the tab
    panel, inline confirmations) must not hold always-on Return/Esc shortcuts: use
    `onSubmit` in text fields and `onExitCommand` (fires only with focus inside).

## Working on a developer's machine

- Never read or print credentials (`~/.ssh`, `~/.aws`, `~/.gnupg`, `~/.netrc`, keychains,
  `~/.config/gh`, other projects' `.env` files). Don't copy secret values seen in screenshots
  into code, tests or messages.
- Ask before anything hard to undo or outside the repository: keychain or certificate changes,
  privacy permissions (`tccutil`, System Settings), `sudo`, editing dotfiles, deleting files
  outside the repo, installing global tools.
- Keep temporary files out of the repository.
- Don't ask users to grant AEOT Full Disk Access, Screen Recording or Accessibility.
