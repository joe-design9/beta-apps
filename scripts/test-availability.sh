#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
working="$(mktemp -d)"
trap 'rm -rf "$working"' EXIT
{
  echo 'import Foundation'
  sed -n '/^private enum BetaAvailability:/,/^private actor TestFlightAvailability/p' RadarBeta/RadarBetaApp.swift | sed '$d'
  cat <<'SWIFT'
let code = "Ab12Cd34"
func page(_ message: String, _ link: String = "") -> String {
    """
    <section class="section-header"><div class="beta-status"><div class="app-icon"></div><span>\(message)</span></div>
    \(link)</section><section><p>This beta is full.</p></section>
    """
}
let join = "To join the Example beta, open the link on your iPhone."
let action = """
<a class="button button-outline" href="itms-beta://testflight.apple.com/join/Ab12Cd34" target="_self">View in TestFlight</a>
"""
precondition(BetaAvailability.parse(page(join, action), code: code) == .available)
precondition(BetaAvailability.parse(page("This beta is full.", action), code: code) == .full)
precondition(BetaAvailability.parse(page("This beta isn&#39;t accepting any new testers right now.", action), code: code) == .closed)
precondition(BetaAvailability.parse(page(join), code: code) == .unknown)
precondition(BetaAvailability.parse(page("An unexpected response", action), code: code) == .unknown)
precondition(BetaAvailability.parse(page(join, action), code: "Xy12Cd34") == .unknown)
precondition(BetaAvailability.parse("<p>This beta is full.</p>", code: code) == .unknown)
precondition(BetaAvailability.parse(page(join, action.replacingOccurrences(of: "View in TestFlight", with: "")), code: code) == .unknown)
print("8 TestFlight availability cases passed.")
SWIFT
} > "$working/main.swift"
if command -v xcrun >/dev/null; then
  xcrun swift "$working/main.swift"
else
  swift "$working/main.swift"
fi
