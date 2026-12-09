# Changelog

All notable changes to this project are recorded in this file.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.1.0] - 2026-12-09

### Added

- `unmount-list-drives` shows the external drives under `/Volumes` in a table.
- `unmount-eject` and `unmount-unmount` act on one or more drives chosen with completion.
- `unmount-eject-all` and `unmount-unmount-all` act on every external drive.
- Marking, ejecting, unmounting, and opening drives in Dired from the table buffer.
- Options `unmount-confirm`, `unmount-force`, `unmount-include-disk-images`,
  `unmount-diskutil-program`, and `unmount-volumes-directory`.
- ERT test suite that replaces every `diskutil` call with a fake.
- Makefile targets for byte-compiling, testing, checkdoc, and package-lint.
- MELPA recipe and GitHub Actions workflow.

[Unreleased]: https://github.com/MooersLab/unmount-el/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/MooersLab/unmount-el/releases/tag/v0.1.0
