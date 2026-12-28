#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build
export MACOSX_DEPLOYMENT_TARGET=27.0
swiftc -module-cache-path .build/Cache Sources/Discovery.swift Sources/Switches.swift Tests/main.swift -o .build/tests
.build/tests
swiftc -D RECOVERY_TESTS -swift-version 5 -module-cache-path .build/Cache Sources/*.swift Tests/RecoveryTests.swift -o .build/recovery-tests
.build/recovery-tests
