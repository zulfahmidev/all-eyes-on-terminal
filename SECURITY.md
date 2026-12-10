# Security Policy

## Reporting a vulnerability

Please **do not open a public issue** for security problems. Report them privately through
GitHub: open the repository's **Security** tab and choose **Report a vulnerability**.

Include what you found, how to reproduce it (a hostile repository, file or escape sequence is
ideal) and what an attacker could achieve. We aim to acknowledge reports within a week and to
ship a fix, with credit if you want it, as soon as one is ready.

## Supported versions

Only the latest release receives security fixes.

## Threat model

AEOT treats everything that reaches it from outside as untrusted:

- **Terminal output.** Programs can print arbitrary escape sequences. AEOT's own
  shell-integration markers are authenticated with a per-tab nonce that is never exported to
  child processes; clipboard reads (OSC 52 queries) are refused; only `http`/`https` links
  open, and file paths are revealed in Finder or opened in VS Code, never launched.
- **Git repositories.** Branch names, paths and commit messages are attacker-controlled.
  Commands are built with shell quoting and `--` separators, output is parsed with NUL
  separators, and read-only git calls disable hooks, filters, fsmonitor and signature
  programs.
- **Imported files.** `.env` imports are previewed, and risky names (`PATH`, `DYLD_*`,
  `NODE_OPTIONS`, …) are flagged and unchecked by default. Saved data read back from disk is
  size-limited and only displayed.
- **AI providers.** They receive only text AEOT builds, after secrets are redacted, and get
  no tools. AI output can only be inserted into the input box for the user to review.

Secrets on disk (environment values, aliases, history, saved output) are written with 0600
permissions in a 0700 folder; API keys are stored in the macOS Keychain. The app is signed
with the hardened runtime.

The detailed rules contributors must follow are in [AGENTS.md](AGENTS.md#security-rules-must-follow).
