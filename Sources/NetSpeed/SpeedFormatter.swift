// SPDX-License-Identifier: GPL-3.0-or-later
//
// Copyright (C) 2026 Neo
//
// This file is part of NetSpeed, distributed under the terms of the
// GNU General Public License version 3 or later. See LICENSE.

import Foundation

/// Formats a network byte rate as a magnitude plus a binary unit
/// (e.g. "117.7 MB") for the menu-bar readout.
///
/// This replaces `ByteCountFormatter` / `.byteCount`, whose output width is
/// not bounded: for values in [1000, 1024) of any unit it switches to a
/// thousands-separated mantissa ("1,009 kB") that is wider than the plain
/// form, which would force the status item to change width — shoving
/// neighbouring menu-bar icons — as readings tick. Instead any mantissa in
/// [1000, 1024) is rounded *up* into the next unit (1001 kB → "1 MB"), so
/// the mantissa is always < 1000 and a thousands separator never appears.
/// The rendered width is therefore bounded by the fixed "999.9 MB" shape
/// (every unit is two letters), which `StatusBarController.reservedTextWidth`
/// reserves as a constant text-field width.
enum SpeedFormatter {

    /// Binary units, smallest first. Every unit is exactly two letters, so
    /// the widest possible output is set by the mantissa, not the unit.
    private static let units = ["kB", "MB", "GB", "TB", "PB"]

    /// Formats `bytesPerSecond` as "magnitude unit", e.g. "117.7 MB".
    ///
    /// Rates below 1 kB/s round up to at least "1 kB" so the readout never
    /// shows raw byte rates like "960 bytes/s".
    static func rate(_ bytesPerSecond: Double) -> String {
        // Below 1 kB/s: round up to at least 1 kB so we never show raw bytes.
        guard bytesPerSecond >= 1_024 else {
            let kilobytes = Int(ceil(bytesPerSecond / 1_024))
            return "\(kilobytes) \(units[0])"
        }

        // Start at kB and roll into larger units while the mantissa stays
        // >= 1000 — this is what rounds the [1000, 1024) band up to the next
        // unit instead of widening it with a thousands separator.
        var value = bytesPerSecond / 1_024
        var unitIndex = 0
        while value >= 1_000 && unitIndex < units.count - 1 {
            value /= 1_024
            unitIndex += 1
        }

        // Round to one decimal place; if that pushes the mantissa to 1000,
        // roll into the next unit once more so it still stays < 1000.
        var mantissa = (value * 10).rounded() / 10
        if mantissa >= 1_000 && unitIndex < units.count - 1 {
            unitIndex += 1
            mantissa = ((value / 1_024) * 10).rounded() / 10
        }

        return "\(mantissaText(mantissa)) \(units[unitIndex])"
    }

    /// Renders a mantissa, dropping a trailing ".0" so 1.0 reads as "1".
    /// Uses format specifiers rather than `Int(...)` so an absurdly large
    /// value can't trap on integer overflow.
    private static func mantissaText(_ value: Double) -> String {
        if value == value.rounded() {
            return String(format: "%.0f", value)
        }
        return String(format: "%.1f", value)
    }
}