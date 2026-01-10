# Issue 09: Rust GitHub Actions CI/CD

## Goal

Set up GitHub Actions workflows for continuous integration of the ESP32 Rust project, including linting, testing, and build verification.

## Description

This issue replaces the deprecated Python CI workflow with Rust-specific GitHub Actions. The workflow will verify code quality, run tests on the host, and ensure the ESP32 build compiles successfully.

## Priority

**Medium** - Important for code quality and collaboration, but not blocking development.

## Acceptance Criteria

- [ ] Python pylint workflow removed
- [ ] Rust formatting check (cargo fmt)
- [ ] Rust linting (cargo clippy)
- [ ] Unit tests run on host target
- [ ] ESP32 build compilation verified
- [ ] Workflow runs on push and pull requests
- [ ] Build status badge added to README
- [ ] Caching configured for faster builds

## Implementation Notes

### Step 1: Create Rust CI Workflow

Create `.github/workflows/rust.yml`:

```yaml
name: Rust CI

on:
  push:
    branches: [main, develop]
    paths:
      - 'rust-esp32/**'
      - '.github/workflows/rust.yml'
  pull_request:
    branches: [main]
    paths:
      - 'rust-esp32/**'
      - '.github/workflows/rust.yml'

env:
  CARGO_TERM_COLOR: always

jobs:
  # Fast checks that don't need ESP toolchain
  lint:
    name: Lint & Format
    runs-on: ubuntu-latest
    defaults:
      run:
        working-directory: rust-esp32
    steps:
      - uses: actions/checkout@v4

      - name: Install Rust toolchain
        uses: dtolnay/rust-action@stable
        with:
          components: rustfmt, clippy

      - name: Cache cargo registry
        uses: actions/cache@v4
        with:
          path: |
            ~/.cargo/registry
            ~/.cargo/git
            rust-esp32/target
          key: ${{ runner.os }}-cargo-lint-${{ hashFiles('rust-esp32/Cargo.lock') }}
          restore-keys: |
            ${{ runner.os }}-cargo-lint-

      - name: Check formatting
        run: cargo fmt -- --check

      - name: Run clippy (host target)
        run: cargo clippy -- -D warnings

  # Unit tests run on host
  test:
    name: Unit Tests
    runs-on: ubuntu-latest
    defaults:
      run:
        working-directory: rust-esp32
    steps:
      - uses: actions/checkout@v4

      - name: Install Rust toolchain
        uses: dtolnay/rust-action@stable

      - name: Cache cargo registry
        uses: actions/cache@v4
        with:
          path: |
            ~/.cargo/registry
            ~/.cargo/git
            rust-esp32/target
          key: ${{ runner.os }}-cargo-test-${{ hashFiles('rust-esp32/Cargo.lock') }}
          restore-keys: |
            ${{ runner.os }}-cargo-test-

      - name: Run unit tests
        run: cargo test --lib

      - name: Run integration tests
        run: cargo test --tests

  # ESP32 build verification
  build-esp32:
    name: ESP32 Build
    runs-on: ubuntu-latest
    defaults:
      run:
        working-directory: rust-esp32
    steps:
      - uses: actions/checkout@v4

      - name: Install ESP-IDF prerequisites
        run: |
          sudo apt-get update
          sudo apt-get install -y git wget flex bison gperf python3 python3-pip \
            python3-venv cmake ninja-build ccache libffi-dev libssl-dev dfu-util \
            libusb-1.0-0

      - name: Install Rust toolchain
        uses: dtolnay/rust-action@stable

      - name: Install espup and ESP toolchain
        run: |
          cargo install espup
          espup install
          source ~/export-esp.sh
        shell: bash

      - name: Cache cargo registry
        uses: actions/cache@v4
        with:
          path: |
            ~/.cargo/registry
            ~/.cargo/git
            rust-esp32/target
            ~/.espup
          key: ${{ runner.os }}-cargo-esp32-${{ hashFiles('rust-esp32/Cargo.lock') }}
          restore-keys: |
            ${{ runner.os }}-cargo-esp32-

      - name: Build for ESP32
        run: |
          source ~/export-esp.sh
          cargo build --release
        shell: bash
```

### Step 2: Alternative Simpler Workflow

If the full ESP toolchain setup is too slow, use a simpler workflow that only checks host-compatible code:

```yaml
name: Rust CI (Lite)

on:
  push:
    branches: [main]
    paths: ['rust-esp32/**']
  pull_request:
    paths: ['rust-esp32/**']

jobs:
  check:
    runs-on: ubuntu-latest
    defaults:
      run:
        working-directory: rust-esp32
    steps:
      - uses: actions/checkout@v4
      - uses: dtolnay/rust-action@stable
        with:
          components: rustfmt, clippy

      - name: Format check
        run: cargo fmt -- --check

      - name: Clippy
        run: cargo clippy -- -D warnings

      - name: Tests
        run: cargo test
```

### Step 3: Add Build Badge to README

Add to `rust-esp32/README.md`:

```markdown
# Deauth Detector ESP32

![Rust CI](https://github.com/markuskreitzer/deauth_detector/actions/workflows/rust.yml/badge.svg)

...
```

### Step 4: Pre-commit Hook (Optional)

Create `.github/hooks/pre-commit`:

```bash
#!/bin/bash
cd rust-esp32
cargo fmt -- --check || exit 1
cargo clippy -- -D warnings || exit 1
cargo test --lib || exit 1
```

## Testing & Validation

1. **Workflow Trigger Test**: Push to branch and verify workflow runs
2. **Format Failure Test**: Push unformatted code, verify CI fails
3. **Clippy Failure Test**: Push code with warnings, verify CI fails
4. **Test Failure Test**: Push failing test, verify CI fails
5. **Build Verification**: Verify ESP32 build step passes
6. **Cache Test**: Run workflow twice, verify second run is faster

## Troubleshooting

### Common Issues

**Issue**: ESP toolchain installation timeout
**Solution**: Use caching aggressively, or use the lite workflow

**Issue**: `espup install` fails in CI
**Solution**: May need to pin espup version: `cargo install espup@0.11`

**Issue**: Build succeeds locally but fails in CI
**Solution**: Ensure same Rust/ESP-IDF versions, check environment variables

**Issue**: Tests pass locally but fail in CI
**Solution**: Check for time-dependent tests, ensure no hardcoded paths

## Resources

- [GitHub Actions for Rust](https://github.com/actions-rs)
- [dtolnay/rust-action](https://github.com/dtolnay/rust-toolchain)
- [ESP-RS GitHub Actions](https://github.com/esp-rs/esp-idf-template/blob/master/.github/workflows/ci.yml)
- [Caching in GitHub Actions](https://docs.github.com/en/actions/using-workflows/caching-dependencies-to-speed-up-workflows)

## Dependencies

- Issue 01 (Project Setup) should be completed
- Issue 08 (Testing) provides the tests to run

## Blocks

None - this is an infrastructure enhancement.

## Estimated Effort

2-3 hours

## Notes

- ESP32 toolchain installation is slow (~5-10 min); caching is essential
- Consider using a Docker image with ESP toolchain pre-installed for faster builds
- The lite workflow is recommended for PRs; full ESP32 build for main branch only
- Self-hosted runners could significantly speed up ESP32 builds
- Consider nightly builds for more thorough testing
- Matrix builds across ESP32 variants (ESP32, ESP32-S3) can be added later
- Secrets (Pushover credentials) should never be in CI; use mock tests

## Background Context

**Why CI Matters:**

- Catches formatting issues before merge
- Ensures tests pass on clean environment
- Verifies ESP32 build doesn't break
- Enables confident refactoring
- Documents build requirements

**Workflow Strategy:**

```
PR Opened → Lint + Test (fast) → Review → Merge
                                           ↓
Main Branch ──────────────────→ Full ESP32 Build
```

The lite workflow runs on every PR (~1-2 min), while the full ESP32 build runs on main branch merges (~10-15 min with caching).
