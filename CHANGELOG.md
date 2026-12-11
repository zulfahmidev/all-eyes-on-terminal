# Changelog

All notable changes to AEOT are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.5.1] — 2026-12-11

### Fixed
- On macOS 15 (and possibly 14), a tab whose folder isn't inside a git repository no longer
  keeps a CPU core busy forever looking for one, and its branch chip updates again.

## [0.5.0] — 2026-12-11

First open-source release.

### Changed
- The project is now **AEOT** everywhere: modules, bundle identifier
  (`io.github.zulfahmidev.aeot`), data folder (`~/Library/Application Support/AEOT`) and
  environment variables (`AEOT_*`).
- Builds are signed ad-hoc unless `AEOT_SIGN_IDENTITY` names a code-signing identity.
- A `Makefile` wraps the build, test and packaging scripts.

### Added
- Migration from jterm: the data folder moves and preferences are copied on first launch;
  API keys move from the old Keychain item when first used.
- MIT license, README, contributing guide, security policy and CI.

## [0.4.1] — 2026-12-11

### Changed
- The Tab Panel icon in the terminal header is now a wrench and screwdriver; both panel icons
  show their name and shortcut on hover.

## [0.4.0] — 2026-12-10

### Changed
- Settings moved from their own window into the main window's right panel. Two icons in the
  terminal header (and ⌥⌘I / ⌘,) switch the panel between the tab panel and Settings for all
  tabs.
- Return and Esc typed in the terminal never act on content beside it (inline confirmations,
  forms, import previews).
