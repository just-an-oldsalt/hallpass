# Hallpass. The .xcodeproj is generated from project.yml and not committed.
.PHONY: open project test app release package install update icon bench clean install-test-list harness-publish-dev harness-sweep harness-perf-socket

## Generate the project and open it.
open: project
	open Hallpass.xcodeproj

project:
	xcodegen generate

## HallpassCore tests. Need no signing and no project.
#
# The scratch path is outside the repo because ~/Documents is iCloud-synced,
# and synced files carry FinderInfo that codesign refuses on test bundles.
SPM_SCRATCH ?= $(HOME)/Library/Caches/hallpass/spm

test:
	swift test --scratch-path "$(SPM_SCRATCH)"

## Debug build of app and extension (signed with Apple Development).
app: project
	xcodebuild -project Hallpass.xcodeproj -scheme Hallpass \
		-destination 'platform=macOS' -allowProvisioningUpdates build

## Developer ID archive, notarize and staple. Identity: Config/Identity.xcconfig
## and Config/signing.local.

## DEV_CONTROLS=1 keeps the app's proxy buttons and -TestPolicy (not for fleets).
DEV_CONTROLS ?= 0

release:
	DEV_CONTROLS="$(DEV_CONTROLS)" tools/release.sh

## Copy release apps from ~/Library/Caches/hallpass/release to /Applications (sudo).
## Dev only — run make release first.
install:
	sh tools/install-dev.sh

## Developer ID rebuild, then install into /Applications.
update: release install

## Upload harness rules + list overlay to cookbook-dev R2.
harness-publish-dev:
	sh tools/harness/publish-dev-cookbook.sh

## On-Mac enforcement sweep (apply-dev-policy.sh first).
harness-sweep:
	sh tools/harness/sweep.sh

## Socket/DNS workload sampling (see docs/planning/socket-perf-benchmark.md).
harness-perf-socket:
	sh tools/harness/perf-socket.sh burst-tcp 200

## Installer package for MDM, from the release app.
package:
	tools/package.sh

## Root-owned test blocklist for monitor-mode local testing in the app.
install-test-list:
	sh tools/install-test-list.sh

## The scale benchmark behind docs/performance.md: one process per size.
BENCH_SIZES ?= 250000:1692 1000000:1692 3000000:1692 5000000:1692 250000:100000 250000:1000000

## Redraw the app icon from tools/make-icon.swift.
icon:
	tools/icon.sh

bench:
	swift build -c release --package-path Benchmarks --scratch-path "$(HOME)/Library/Caches/hallpass/bench"
	@for s in $(BENCH_SIZES); do \
		"$$(swift build -c release --package-path Benchmarks --scratch-path "$(HOME)/Library/Caches/hallpass/bench" --show-bin-path)/bench" $${s%%:*} $${s##*:}; \
	done

clean:
	rm -rf Hallpass.xcodeproj .build
