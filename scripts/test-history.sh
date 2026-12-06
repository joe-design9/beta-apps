#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
working="$(mktemp -d)"
trap 'rm -rf "$working"' EXIT
{
  echo 'import Foundation'
  sed -n '/^private enum BetaAvailability:/,/^private actor TestFlightAvailability/p' RadarBeta/RadarBetaApp.swift | sed '$d'
  sed -n '/^private struct TrackerEvent:/,/^@MainActor/p' RadarBeta/RadarBetaApp.swift | sed '$d'
  cat <<'SWIFT'
let decoder = JSONDecoder()
decoder.dateDecodingStrategy = .iso8601
let historic = """
{"schemaVersion":1,"generatedAt":"2026-12-06T14:00:00Z","entries":{
"Ab12Cd34":{"status":"full","checkedAt":"2026-12-06T14:00:00Z","lastOpenAt":"2026-12-06T13:00:00Z","lastNotOpenAt":"2026-12-06T14:00:00Z","lastFullAt":"2026-12-06T14:00:00Z","history":[{"status":"full","observedAt":"2026-12-06T14:00:00Z"},{"status":"open","observedAt":"2026-12-06T13:00:00Z"}]}
}}
"""
private let feed = try decoder.decode(TrackerFeed.self, from: Data(historic.utf8))
private let remote = feed.entries["Ab12Cd34"]!
let recent = Date()
private let local = TrackerRecord.merge(
    TrackerRecord.observation(.closed, at: recent.addingTimeInterval(-60)),
    TrackerRecord.observation(.available, at: recent)
)!
private let merged = TrackerRecord.merge(remote, local)!
precondition(merged.history.map(\.status) == [.available, .closed, .full, .available])
precondition(merged.current == .available && merged.lastOpenAt == recent)
precondition(merged.lastClosedAt == recent.addingTimeInterval(-60) && merged.lastFullAt == remote.checkedAt)
precondition(TrackerRecord.merge(merged, TrackerRecord.observation(.available, at: recent.addingTimeInterval(1)))!.history.count == 4)
precondition(TrackerRecord.observation(.closed, at: .distantPast).current == .unknown)
precondition(TrackerRecord.merge(TrackerRecord.observation(.available, at: recent.addingTimeInterval(-600)), local)!.history.count == 3)
print("Status history and freshness cases passed.")
SWIFT
} >"$working/main.swift"
if command -v xcrun >/dev/null; then xcrun swift "$working/main.swift"; else swift "$working/main.swift"; fi
