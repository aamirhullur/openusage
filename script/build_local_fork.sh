#!/usr/bin/env bash
set -euo pipefail

# Builds a locally signed, independently identified OpenUsage fork. It intentionally has no
# Sparkle feed, uses no upstream iCloud container, sends no upstream telemetry, and does not terminate
# the installed beta while building. The beta keeps com.robinebers.openusage + port 6736; this build
# uses its own defaults/keychain namespace + port 6737 and stages as dist/OpenUsage Stable.app.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

export APP_DISPLAY="OpenUsage Stable"
export APP_EXECUTABLE="OpenUsageFork"
export BUNDLE_ID="local.openusage.fork"
export APP_VERSION="0.7.7-beta.1-fork.5"
export APP_BUILD="49705"
export ICLOUD_CONTAINER_ID="iCloud.local.openusage.fork"
export LOCAL_API_PORT="6737"
export LOG_DIRECTORY_NAME="OpenUsageFork"
export DISABLE_TELEMETRY="true"
export TERMINATE_RUNNING="0"

# Main currently needs Swift 6.2, but this Mac's Command Line Tools compiler and SDK are mismatched.
# The installed Xcode 16 compiler can build the fork after the compatibility gates in this branch.
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export SWIFT_EXECUTABLE="${SWIFT_EXECUTABLE:-$DEVELOPER_DIR/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift}"
export SWIFT_SCRATCH_PATH="${SWIFT_SCRATCH_PATH:-/private/tmp/openusage-fork-local-build}"
export SWIFT_JOBS="${SWIFT_JOBS:-2}"

exec "$ROOT_DIR/script/build_and_run.sh" "${1:-build}"
