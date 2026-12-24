// SPDX-License-Identifier: GPL-3.0-or-later
//
// Copyright (C) 2026 Neo
//
// This file is part of NetSpeed, distributed under the terms of the
// GNU General Public License version 3 or later. See LICENSE.

import Foundation

/// Formats a network byte rate as a magnitude plus a one-letter unit
/// (e.g. "87.7 K") for the menu-bar readout. The "B" and "/s" are omitted
/// on purpose: the sampler ticks once a second, so every reading is
/// implicitly a per-second rate, and in a personal utility "M" reads as
/// megabytes without ceremony.
///
/// This replaces `ByteCountFormatter` / `.byteCount`, whose output width is
/// not bounded: for values in [1000, 1024) of any unit it switches to a
/// thousands-separated mantissa ("1,009 kB") that is wider than the plain
/// form, which would force the status item to change width — shoving
/// neighbouring menu-bar icons — as readings tick. Instead any mantissa in
/// [1000, 1024) is rounded *up* into the next unit (1001 kB → "1 M"), so
/// the mantissa is always < 1000 and a thousands separator never appears.
///
/// Mantissas at or above 100 round to whole numbers ("128 M", "298 K") —
/// a decimal there adds width without information — while anything below
/// 100 keeps one decimal ("87.7 K"). The widest possible output is then
/// the "99.9" mantissa shape (three digits plus a decimal point narrower
/// than a digit, so wider than a whole "999"), and
/// `StatusBarController.reservedTextWidth` reserves that shape plus a
/// one-letter unit as a constant text-field width.
enum SpeedFormatter {

    /// Units, smallest first — 1024-based kilobytes, megabytes, … Each is
    /// a single letter, so the output width is set entirely by the mantissa.
    private static let units = ["K", "M", "G", "T", "P"]

    /// Formats `bytesPerSecond` as "magnitude unit", e.g. "1.2 M".
    ///
    /// Rates below 1 KiB/s round up to at least "1 K" so the readout never
    /// shows raw byte rates like "960 bytes/s". Mantissas below 100 keep
    /// one decimal place; at or above 100 they round to whole numbers.
    static func rate(_ bytesPerSecond: Double) -> String {
        // Below 1 KiB/s: round up to at least 1 K so we never show raw bytes.
        guard bytesPerSecond >= 1_024 else {
            let kilobytes = Int(ceil(bytesPerSecond / 1_024))
            return "\(kilobytes) \(units[0])"
        }

        // Start at K and roll into larger units while the mantissa stays
        // >= 1000 — this is what rounds the [1000, 1024) band up to the next
        // unit instead of widening it with a thousands separator.
        var value = bytesPerSecond / 1_024
        var unitIndex = 0
        while value >= 1_000 && unitIndex < units.count - 1 {
            value /= 1_024
            unitIndex += 1
        }

        // Round the mantissa for display: below 100 keep one decimal place
        // ("87.7 K"); at or above 100 round to a whole number ("128 M"),
        // since a decimal there just adds width without information.
        var mantissa = value < 100 ? (value * 10).rounded() / 10 : value.rounded()

        // Rounding can push the mantissa to 1000 (999.6 M → 1000): roll
        // into the next unit once more so it stays < 1000 and never needs a
        // thousands separator. The rolled value is < 1, so one decimal
        // applies again.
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