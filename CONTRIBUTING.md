# Contributing to AEOT

Thanks for helping! Bug reports, ideas and pull requests are all welcome.

## Before you start

- For bugs, open an issue with steps to reproduce, what you expected and your macOS version.
- For larger changes, open an issue first so we can agree on the approach.
- Security problems: follow [SECURITY.md](SECURITY.md) instead of opening an issue.

## Setup

You need macOS 14+ and Xcode with Swift 6.2 or later.

```sh
git clone https://github.com/zulfahmidev/all-eyes-on-terminal.git
cd all-eyes-on-terminal
make test       # build and run all tests
make app        # build/AEOT.app
```

`make help` lists every task. [AGENTS.md](AGENTS.md) describes the layout, conventions and
the scripted UI driver.

## Making a change

1. Create a branch from `main`.
2. Put new logic in `Sources/AEOTCore` with tests in `Tests/AEOTCoreTests`; keep views thin.
3. If your change touches terminal output, git, imported files, secrets on disk or AI, add a
   test that shows hostile input is harmless — see the
   [security rules](AGENTS.md#security-rules-must-follow).
4. Keep UI text in English and prefer inline UI over modal dialogs.
5. Run `make test` and make sure everything passes.
6. Add a line to the *Unreleased* section of [CHANGELOG.md](CHANGELOG.md) for user-facing
   changes.
7. Open a pull request describing what changed and why, with a screenshot for UI changes.

Commit messages follow a light [Conventional Commits](https://www.conventionalcommits.org/)
style: `feat: …`, `fix: …`, `docs: …`, `refactor: …`, `test: …`, `chore: …`.

## Code of conduct

This project follows the [Code of Conduct](CODE_OF_CONDUCT.md). By participating you agree to
uphold it.

## License

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
