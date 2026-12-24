# skipper-swift

Test-gating for Swift and iOS via Google Spreadsheet. Disable a test without changing code: set a date in a Google Sheet.

A Swift port of [get-skipper/skipper](https://github.com/get-skipper/skipper), for XCTest, XCUITest and Swift Testing.

## How it works

| testId | disabledUntil | notes |
|--------|---------------|-------|
| `AppTests > AuthTests > testLogin` | | |
| `AppTests > PaymentTests > testCheckout` | `2099-12-31` | Flaky on CI |

A test with a future `disabledUntil` (the whole day, UTC) is reported as skipped. Empty or past dates, and tests not listed, run.

## Installation

```swift
.package(url: "https://github.com/get-skipper/skipper-swift", from: "1.0.0")
```

Add `SkipperXCTest` or `SkipperTesting` (or both) to your **test** target.

## Usage

Inherit from `SkipperTestCase`:

```swift
import SkipperXCTest

final class AuthTests: SkipperTestCase {
    func testLogin() { }
}
```

If you override `setUpWithError`, call `super`. If the class cannot change its base class:

```swift
override func setUpWithError() throws {
    try skipIfDisabled()
}
```

## Swift Testing

Requires Swift 6.3 (Xcode 26.4): older toolchains cannot cancel a running test, so `.skipper` does not exist there.

```swift
import SkipperTesting
import Testing

@Suite(.skipper) struct AuthTests {
    @Test func login() {}
}

@Test(.skipper) func freeFunction() {}
```

A disabled test is reported as cancelled, with the date as the reason. The suite trait applies to nested suites too. Report and sync run when the test process exits.

## Test ID format

`Module > Class > method`, for example `AppTests > AuthTests > testLogin`. Nested classes and suites add one part each. In Swift Testing it is `Module > Suite > function`, without parentheses: display names are ignored, and parameterized cases or overloads share one ID.

Unlike the other Skipper ports there is no file path: XCTest does not know the source file of a test at runtime, and Swift Testing follows the same scheme.

## Quarantine report

`skipper-report.json` includes where the skip list came from (`source`: `api`, `cache` or
`fail-open`), the suppressed tests (`tests`), those that run again from today (`expiredToday`) and,
when `SKIPPER_STALE_DAYS` is set, those expired longer than that (`stale`).

Optional spreadsheet columns `owner`, `issue` and `reason` are listed per test; rename them with
`ownerColumn`, `issueColumn` and `reasonColumn` on `SkipperConfig`.

`SKIPPER_MAX_QUARANTINE_DAYS` warns when a date is further away than that many days; with
`SKIPPER_MAX_QUARANTINE_FAIL=true` loading the sheet fails instead. Both are off by default.

## Credential variables

Every Skipper port and [`doctor`](https://github.com/get-skipper/doctor) use the same names. Some integrations read them on their own; where configuration is written in code, pass these variables to it.

| Variable | Value |
|---|---|
| `SKIPPER_SPREADSHEET_ID` | Spreadsheet ID |
| `SKIPPER_CREDENTIALS_FILE` | Path to the service-account JSON file (local development) |
| `GOOGLE_CREDS_B64` | Base64-encoded service-account JSON (CI secrets) |
| `SKIPPER_ACCESS_TOKEN` | Pre-issued OAuth access token; replaces the service-account key |
| `SKIPPER_SHEET_NAME` | Sheet tab name |

## Configuration

Set up the sheet with the columns `testId`, `disabledUntil`, `notes`, and share it with a Google Cloud service account.

| Variable | Purpose |
|----------|---------|
| `SKIPPER_SPREADSHEET_ID` | Spreadsheet to read. Without it every test runs |
| `SKIPPER_CREDENTIALS_FILE` | Service-account JSON file (wins over `GOOGLE_CREDS_B64`) |
| `GOOGLE_CREDS_B64` | Base64-encoded service-account JSON |
| `SKIPPER_ACCESS_TOKEN` | Pre-issued OAuth token; replaces the key |
| `SKIPPER_SHEET_NAME` | Primary sheet (default: the first) |
| `SKIPPER_REFERENCE_SHEETS` | Comma-separated read-only sheets to merge in |
| `SKIPPER_MODE` | `sync` adds new tests to the sheet at the end of the run |
| `SKIPPER_SYNC_ALLOW_DELETE` | `true`: sync also deletes rows of tests gone from the classes that ran |
| `SKIPPER_FAIL_OPEN` | `false`: fail the tests when the sheet cannot be loaded |
| `SKIPPER_CACHE_FILE`, `SKIPPER_CACHE_TTL` | On-disk fallback cache (default `.skipper-cache.json`, 300 s) |
| `SKIPPER_DEBUG` | Verbose logging |

### Passing variables to the simulator

`xcodebuild` forwards to the test process only variables prefixed with `TEST_RUNNER_`:

```bash
TEST_RUNNER_SKIPPER_SPREADSHEET_ID=... \
TEST_RUNNER_GOOGLE_CREDS_B64=... \
xcodebuild test -scheme App -destination 'platform=iOS Simulator,name=iPhone 16'
```

In Xcode, set them in the scheme's test environment (never commit the key in a shared scheme).

## Limits

- **Physical devices:** the test process reads the sheet, so the credentials end up on the device. Prefer a short-lived `SKIPPER_ACCESS_TOKEN`.
- **Parallel testing:** each simulator clone is a separate process that reports and syncs on its own. Run sync with parallel testing off.
- **Sync with deletion:** run whole test classes. With `-only-testing` on single methods, the other rows of that class look removed.
- When the working directory is not writable (the simulator), the cache and `skipper-report.json` go to the temporary directory.

## License

[MIT](LICENSE)
