#!/bin/bash
# Create GitHub issues from documentation
# Run this script from the repository root after authenticating with: gh auth login

set -e

echo "Creating GitHub issues for ESP32 Deauth Detector..."
echo "=================================================="

# Issue 01: Project Setup
echo "Creating Issue 01: Project Setup..."
gh issue create \
  --title "Issue 01: Project Setup and Toolchain Installation" \
  --label "setup,priority:critical" \
  --body "$(cat <<'ISSUE_EOF'
## Goal

Set up the Rust development environment for ESP32 and create the initial project structure with all necessary configuration files.

## Priority

**Critical** - Must be completed first as all other issues depend on this setup.

## Acceptance Criteria

- [ ] Rust toolchain (1.70+) installed on development machine
- [ ] `espup` installed and ESP toolchain configured
- [ ] `cargo-espflash` installed for flashing ESP32 devices
- [ ] `Cargo.toml` created with appropriate ESP32 dependencies
- [ ] `.cargo/config.toml` configured for ESP32 target
- [ ] `src/main.rs` created with minimal "Hello World" example
- [ ] Project successfully compiles for ESP32 target
- [ ] Project successfully flashes to ESP32 hardware
- [ ] Serial monitor displays output from ESP32

## Hardware Requirements

- ESP32 development board (ESP32-DevKitC, ESP32-WROOM, etc.)
- USB cable for programming and power
- 2.4GHz WiFi network for testing

## Recommended ESP32 Variants

- ESP32 (original) - Full support for promiscuous mode
- ESP32-S3 - Good alternative with more memory
- Avoid: ESP32-C3/C6 for this project (different WiFi implementation)

## Estimated Effort

2-4 hours

## Dependencies

None - this is the foundation issue.

## Blocks

All other issues depend on this issue being completed.

---
:page_facing_up: Full implementation details: `rust-esp32/docs/issues/01-project-setup.md`
ISSUE_EOF
)"

sleep 1

# Issue 02: WiFi Initialization
echo "Creating Issue 02: WiFi Initialization..."
gh issue create \
  --title "Issue 02: ESP32 WiFi Initialization" \
  --label "wifi,priority:high" \
  --body "$(cat <<'ISSUE_EOF'
## Goal

Initialize the ESP32 WiFi subsystem in station mode and establish a connection to the target network.

## Priority

**High** - Required before promiscuous mode can be enabled.

## Acceptance Criteria

- [ ] WiFi driver initialized with proper configuration
- [ ] ESP32 successfully connects to specified WiFi network
- [ ] Connection status is logged (IP address obtained)
- [ ] Reconnection logic handles temporary disconnections
- [ ] WiFi credentials are configurable (hardcoded for now, see Issue 06 for NVS)
- [ ] Application continues running after WiFi initialization
- [ ] WiFi event handlers properly respond to connection/disconnection events
- [ ] NTP time synchronization configured (required for TLS certificate validation)
- [ ] Credentials stored safely during development (not committed to git)

## Key Implementation Notes

- **NTP sync is mandatory** before any HTTPS operations - TLS will fail without correct time
- Use environment variables or credentials.toml (gitignored) for development
- ESP32 only supports 2.4GHz WiFi (802.11 b/g/n)

## Estimated Effort

2-3 hours

## Dependencies

- Issue 01 (Project Setup) must be completed

## Blocks

- Issue 03 (Promiscuous Mode) depends on WiFi initialization
- Issue 05 (Pushover Integration) depends on network connectivity

---
:page_facing_up: Full implementation details: `rust-esp32/docs/issues/02-wifi-initialization.md`
ISSUE_EOF
)"

sleep 1

# Issue 03: Promiscuous Mode
echo "Creating Issue 03: Promiscuous Mode..."
gh issue create \
  --title "Issue 03: Promiscuous Mode and Frame Capture" \
  --label "core,priority:high" \
  --body "$(cat <<'ISSUE_EOF'
## Goal

Enable WiFi promiscuous mode on the ESP32 to capture raw 802.11 frames, including management frames like deauthentication packets.

## Priority

**High** - Core functionality for deauth detection.

## Acceptance Criteria

- [ ] Promiscuous mode successfully enabled on ESP32 WiFi interface
- [ ] Promiscuous callback registered and receiving frame data
- [ ] Raw 802.11 frames captured and logged
- [ ] Frame metadata extracted (RSSI, channel, timestamp, length)
- [ ] Management frames identified and separated from data frames
- [ ] No significant frame drops under normal load
- [ ] Promiscuous mode can be enabled/disabled without crashing
- [ ] Frame buffer properly handled to prevent memory leaks
- [ ] Frame processing moved out of callback via queue (prevents watchdog resets)
- [ ] Callback performs minimal work (copy to queue only)

## Critical Architecture Note

:warning: **The promiscuous callback runs in the WiFi driver's task context with a limited stack (~3KB).** Heavy processing in the callback will cause watchdog resets, missed frames, and system instability.

**Solution**: Use a queue to move frame data out of the callback for processing in a separate task.

**Data Flow:**
\`\`\`
WiFi Hardware → Promiscuous Callback → Frame Queue → Frame Processor Task → Detection Logic (Issue 04)
\`\`\`

## Estimated Effort

3-5 hours

## Dependencies

- Issue 01 (Project Setup) must be completed
- Issue 02 (WiFi Initialization) must be completed

## Blocks

- Issue 04 (Deauth Detection) depends on frame capture

---
:page_facing_up: Full implementation details: `rust-esp32/docs/issues/03-promiscuous-mode.md`
ISSUE_EOF
)"

sleep 1

# Issue 04: Deauth Detection
echo "Creating Issue 04: Deauth Detection..."
gh issue create \
  --title "Issue 04: Deauth Frame Detection Logic" \
  --label "core,priority:critical" \
  --body "$(cat <<'ISSUE_EOF'
## Goal

Implement parsing and detection of 802.11 deauthentication frames targeting specific ESSIDs.

## Priority

**Critical** - Core functionality of the deauth detector.

## Acceptance Criteria

- [ ] 802.11 management frame header correctly parsed
- [ ] Deauthentication frames identified by frame type and subtype
- [ ] BSSID (AP MAC address) extracted from frames
- [ ] Destination MAC address extracted (target of deauth)
- [ ] Deauth reason code parsed and logged
- [ ] Target ESSID matched against detected deauth frames
- [ ] Detection threshold implemented (multiple deauths trigger alert)
- [ ] Rate limiting prevents alert spam
- [ ] Statistics tracked (total deauths, deauths per ESSID)
- [ ] False positives minimized (legitimate disconnections vs attacks)
- [ ] Frame parsing handles unaligned memory access safely
- [ ] BSSID cache uses lock-free or safe concurrency patterns

## Critical Implementation Notes

:warning: **ESP32 may fault on unaligned memory access.** Never cast raw pointers to packed structs. Use byte-by-byte parsing instead.

**For prototype**: Use direct BSSID matching to avoid beacon parsing complexity.

## Estimated Effort

4-6 hours

## Dependencies

- Issue 01 (Project Setup) must be completed
- Issue 02 (WiFi Initialization) must be completed
- Issue 03 (Promiscuous Mode) must be completed

## Blocks

- Issue 05 (Pushover Integration) will use detection results

---
:page_facing_up: Full implementation details: `rust-esp32/docs/issues/04-deauth-detection.md`
ISSUE_EOF
)"

sleep 1

# Issue 05: Pushover Integration
echo "Creating Issue 05: Pushover Integration..."
gh issue create \
  --title "Issue 05: Pushover API Integration" \
  --label "integration,priority:high" \
  --body "$(cat <<'ISSUE_EOF'
## Goal

Integrate Pushover API to send real-time push notifications when deauthentication attacks are detected.

## Priority

**High** - Required for alerting functionality.

## Acceptance Criteria

- [ ] HTTPS client configured with proper TLS certificates
- [ ] Pushover API credentials configured (user key, API token)
- [ ] HTTP POST request to Pushover API successfully sent
- [ ] Pushover API response parsed and validated
- [ ] Error handling for network failures
- [ ] Retry logic for transient failures
- [ ] Message formatting includes relevant attack details
- [ ] Message priority configurable (normal, high, emergency)
- [ ] Rate limiting prevents excessive API calls
- [ ] API call latency does not block frame processing
- [ ] HTTP thread has adequate stack size for TLS operations (8KB+)

## Critical Implementation Notes

:warning: **TLS certificate validation requires accurate time** - NTP must be configured (Issue 02)

:warning: **Thread stack size is critical**: Use \`thread::Builder::new().stack_size(8192)\` minimum. Default thread stack (4KB) is insufficient for HTTPS+TLS.

**Thread Stack Sizing Guide:**
| Operation | Minimum Stack |
|-----------|---------------|
| Simple HTTP (no TLS) | 4KB |
| HTTPS with TLS | 8KB |
| HTTPS + JSON parsing | 10KB |
| Conservative/safe | 12KB |

## Estimated Effort

4-6 hours

## Dependencies

- Issue 01 (Project Setup) must be completed
- Issue 02 (WiFi Initialization) must be completed for network connectivity
- Issue 04 (Deauth Detection) provides events to trigger notifications

---
:page_facing_up: Full implementation details: `rust-esp32/docs/issues/05-pushover-integration.md`
ISSUE_EOF
)"

sleep 1

# Issue 06: Configuration
echo "Creating Issue 06: Configuration Management..."
gh issue create \
  --title "Issue 06: Configuration Management" \
  --label "enhancement,priority:medium" \
  --body "$(cat <<'ISSUE_EOF'
## Goal

Implement a robust configuration system using ESP32 Non-Volatile Storage (NVS) to store WiFi credentials, Pushover API keys, and detection parameters.

## Priority

**Medium** - Important for deployment flexibility, but functional code can work with hardcoded values initially.

## Acceptance Criteria

- [ ] Configuration structure defined with all required parameters
- [ ] NVS partition configured in build system
- [ ] Configuration can be written to NVS
- [ ] Configuration can be read from NVS on boot
- [ ] Default configuration used when NVS is empty
- [ ] Configuration validation prevents invalid values
- [ ] Configuration can be updated via serial commands
- [ ] Configuration changes take effect after restart
- [ ] Sensitive data (passwords, API keys) stored securely
- [ ] Configuration version managed for future compatibility

## What Gets Configured

| Setting | Description | Example |
|---------|-------------|---------|
| wifi.ssid | Network to connect to | "HomeNetwork" |
| wifi.password | WiFi password | "secret123" |
| wifi.target_essid | Network to monitor for attacks | "HomeNetwork" |
| pushover.user_key | Pushover user key | "u..." |
| pushover.api_token | Pushover API token | "a..." |
| detection.threshold | Deauths to trigger alert | 3 |
| detection.window_seconds | Time window | 10 |
| detection.cooldown_seconds | Cooldown between alerts | 60 |

## Estimated Effort

3-5 hours

## Dependencies

- Issue 01 (Project Setup) must be completed

---
:page_facing_up: Full implementation details: `rust-esp32/docs/issues/06-configuration.md`
ISSUE_EOF
)"

sleep 1

# Issue 07: Error Handling
echo "Creating Issue 07: Error Handling..."
gh issue create \
  --title "Issue 07: Error Handling and Logging" \
  --label "enhancement,priority:medium" \
  --body "$(cat <<'ISSUE_EOF'
## Goal

Implement comprehensive error handling, logging, and diagnostic capabilities for production deployment.

## Priority

**Medium** - Critical for production, but functional code can work with basic error handling.

## Acceptance Criteria

- [ ] Structured logging with multiple log levels (trace, debug, info, warn, error)
- [ ] Log output includes timestamps and module information
- [ ] Custom panic handler prevents device lockup
- [ ] Watchdog timer configured to reset on hangs
- [ ] Error types defined for different failure modes
- [ ] Result types used consistently throughout codebase
- [ ] Network errors handled gracefully with retries
- [ ] WiFi disconnection triggers reconnection logic
- [ ] Diagnostic information available via serial command
- [ ] Stack overflow detection configured
- [ ] Memory usage monitoring implemented
- [ ] Uptime and statistics tracking

## Error Categories

| Category | Example | Recovery Strategy |
|----------|---------|-------------------|
| Transient | WiFi hiccup, API timeout | Retry with backoff |
| Configuration | Invalid credentials | Enter config mode |
| Hardware | No WiFi module | Log and halt |
| Memory | Heap exhausted | Restart device |
| Logic | Unexpected frame format | Log and continue |

## Estimated Effort

4-6 hours

## Dependencies

- Issue 01 (Project Setup) must be completed

---
:page_facing_up: Full implementation details: `rust-esp32/docs/issues/07-error-handling.md`
ISSUE_EOF
)"

sleep 1

# Issue 08: Testing
echo "Creating Issue 08: Testing..."
gh issue create \
  --title "Issue 08: Testing and Validation" \
  --label "testing,priority:medium" \
  --body "$(cat <<'ISSUE_EOF'
## Goal

Implement comprehensive testing strategy including unit tests, integration tests, and field validation procedures to ensure reliability and correctness.

## Priority

**Medium** - Important for production quality, but can be implemented incrementally.

## Acceptance Criteria

- [ ] Unit tests for frame parsing logic
- [ ] Unit tests for deauth detection algorithm
- [ ] Unit tests for configuration validation
- [ ] Mock objects for WiFi and network interfaces
- [ ] Integration tests for component interaction
- [ ] Hardware test procedures documented
- [ ] Field validation checklist created
- [ ] Performance benchmarks established
- [ ] Test coverage measured and documented
- [ ] Continuous integration configured (if applicable)
- [ ] Test utilities for generating test frames
- [ ] Automated test execution script

## Testing Architecture

:warning: **Unit tests run on the HOST machine (x86_64/aarch64), not on ESP32.** The ESP32 build cannot execute tests - it can only verify compilation.

\`\`\`
┌─────────────────────────────────────────────────────────────┐
│                    Test Environment                          │
├─────────────────────────────────────────────────────────────┤
│  HOST (x86_64/aarch64)           │  ESP32 Hardware          │
│  ─────────────────────           │  ─────────────────       │
│  • Unit tests (cargo test)       │  • Integration tests     │
│  • Frame parsing logic           │  • WiFi functionality    │
│  • Detection algorithms          │  • Promiscuous mode      │
│  • Configuration validation      │  • Pushover API calls    │
│  • Mock-based HTTP tests         │  • Performance metrics   │
│                                  │  • Long-duration tests   │
└─────────────────────────────────────────────────────────────┘
\`\`\`

## Estimated Effort

5-8 hours for initial test suite, ongoing maintenance

## Dependencies

- Issue 01-07: All previous issues should be substantially complete

---
:page_facing_up: Full implementation details: `rust-esp32/docs/issues/08-testing.md`
ISSUE_EOF
)"

sleep 1

# Issue 09: GitHub Actions
echo "Creating Issue 09: GitHub Actions..."
gh issue create \
  --title "Issue 09: Rust GitHub Actions CI/CD" \
  --label "ci,priority:medium" \
  --body "$(cat <<'ISSUE_EOF'
## Goal

Set up GitHub Actions workflows for continuous integration of the ESP32 Rust project, including linting, testing, and build verification.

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

## Workflow Strategy

\`\`\`
PR Opened → Lint + Test (fast, ~1-2 min) → Review → Merge
                                                      ↓
Main Branch ────────────────────────────→ Full ESP32 Build (~10-15 min)
\`\`\`

**Key Points:**
- Lite workflow for PRs (fast feedback)
- Full ESP32 build on main branch only
- Aggressive caching for ESP toolchain
- Consider Docker image with pre-installed toolchain for speed

## Estimated Effort

2-3 hours

## Dependencies

- Issue 01 (Project Setup) should be completed
- Issue 08 (Testing) provides the tests to run

---
:page_facing_up: Full implementation details: \`rust-esp32/docs/issues/09-github-actions.md\`
ISSUE_EOF
)"

echo ""
echo "=================================================="
echo "All 9 issues created successfully!"
echo "=================================================="
echo ""
echo "Issue Dependency Graph:"
echo ""
echo "  Issue 01 (Setup) ─┬─► Issue 02 (WiFi) ─┬─► Issue 03 (Promiscuous) ─► Issue 04 (Detection)"
echo "                    │                    │                                      │"
echo "                    │                    └─► Issue 05 (Pushover) ◄──────────────┘"
echo "                    │"
echo "                    ├─► Issue 06 (Config) - can be done in parallel"
echo "                    ├─► Issue 07 (Error Handling) - can be done in parallel"
echo "                    ├─► Issue 08 (Testing) - after core functionality"
echo "                    └─► Issue 09 (GitHub Actions) - can be done in parallel"
