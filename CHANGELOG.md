# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.1.0] - 2026-12-24

### Fixed

- Sync no longer appends to the primary sheet a test ID that is already listed in a reference sheet.

### Added

- The report shows where the skip list came from (`source`), lists suppressed tests with the optional `owner`, `issue` and `reason` columns, and adds `expiredToday` and `stale` (`SKIPPER_STALE_DAYS`).
- `SKIPPER_MAX_QUARANTINE_DAYS` / `SKIPPER_MAX_QUARANTINE_FAIL` limit how long a test can be quarantined.

## [1.0.1] - 2026-12-23

### Changed

- CI only: updated GitHub Actions. No library changes.

## [1.0.0] - 2026-12-22

### Added

- `SkipperCore` and `SkipperXCTest`: test-gating for XCTest and XCUITest.
- `SkipperTesting`: the `.skipper` trait for Swift Testing (Swift 6.3+).
