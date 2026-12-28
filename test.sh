#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build
export MACOSX_DEPLOYMENT_TARGET=27.0
swiftc -module-cache-path .build/Cache Sources/Discovery.swift Tests/main.swift -o .build/tests
.build/tests
clang -fobjc-arc -Wall -c Sources/Bridge.m -o .build/TestBridge.o
swiftc -D RECOVERY_TESTS -swift-version 5 -module-cache-path .build/Cache -import-objc-header Sources/Bridge.h Sources/*.swift Tests/RecoveryTests.swift .build/TestBridge.o -framework CoreMediaIO -o .build/recovery-tests
.build/recovery-tests
