// SPDX-License-Identifier: GPL-3.0-or-later
//
// Copyright (C) 2026 Neo
//
// This file is part of NetSpeed, distributed under the terms of the
// GNU General Public License version 3 or later. See LICENSE.

import Testing
@testable import NetSpeed

@Suite("SpeedFormatter")
struct SpeedFormatterTests {

    // MARK: - Sub-K floor

    @Test("Rates below 1 KiB/s round up to 1 K instead of showing raw bytes")
    func subKilobyteRoundsUp() {
        #expect(SpeedFormatter.rate(1) == "1 K")
        #expect(SpeedFormatter.rate(500) == "1 K")
        #expect(SpeedFormatter.rate(1_023) == "1 K")
    }

    @Test("Exactly 1 KiB/s renders as 1 K")
    func exactlyOneKilobyte() {
        #expect(SpeedFormatter.rate(1_024) == "1 K")
    }

    // MARK: - Unit boundaries and the round-up rule

    @Test("999 K stays in K (mantissa below 1000)")
    func nineHundredNinetyNineKilobytes() {
        #expect(SpeedFormatter.rate(999 * 1_024) == "999 K")
    }

    @Test("The [1000, 1024) band rounds up to the next unit, not a comma")
    func commaBandRoundsUp() {
        // The motivating example: 1001 kB must read as "1 M", never
        // "1,001 kB".
        #expect(SpeedFormatter.rate(1_001 * 1_024) == "1 M")
        #expect(SpeedFormatter.rate(1_023 * 1_024) == "1 M")
    }

    @Test("Rounding that reaches 1000 rolls into the next unit")
    func roundingRollover() {
        // 999.99 MB rounds its whole-number mantissa (≥ 100) to 1000, so it
        // must roll up into G rather than render "1000 M".
        #expect(SpeedFormatter.rate(999.99 * 1_024 * 1_024) == "1 G")
    }

    // MARK: - Mantissa formatting

    @Test("A trailing .0 is dropped so 1 M reads as '1 M'")
    func trailingZeroDropped() {
        #expect(SpeedFormatter.rate(1_024 * 1_024) == "1 M")
        #expect(SpeedFormatter.rate(1.5 * 1_024 * 1_024) == "1.5 M")
    }

    @Test("Larger units roll over correctly")
    func unitRollover() {
        #expect(SpeedFormatter.rate(1_024 * 1_024 * 1_024) == "1 G")
        #expect(SpeedFormatter.rate(1.5 * 1_024 * 1_024 * 1_024) == "1.5 G")
        #expect(SpeedFormatter.rate(1_024 * 1_024 * 1_024 * 1_024) == "1 T")
    }

    // MARK: - The precision rule: decimals below 100, whole numbers at/above

    @Test("Mantissas below 100 keep one decimal place")
    func belowHundredKeepsDecimal() {
        #expect(SpeedFormatter.rate(87.7 * 1_024) == "87.7 K")
        #expect(SpeedFormatter.rate(99.9 * 1_024) == "99.9 K")
    }

    @Test("Mantissas at or above 100 round to whole numbers")
    func atOrAboveHundredRoundsToWhole() {
        // The motivating examples: 127.7 must never render as "127.7",
        // 298.1 must never render as "298.1".
        #expect(SpeedFormatter.rate(127.7 * 1_024 * 1_024) == "128 M")
        #expect(SpeedFormatter.rate(298.1 * 1_024) == "298 K")
    }

    @Test("One-decimal rounding that reaches 100 renders as a whole number")
    func decimalRoundingReachingHundred() {
        // 99.96 kB rounds its one-decimal mantissa to 100.0 — at that point
        // the whole-number rule applies, so it reads "100 K".
        #expect(SpeedFormatter.rate(99.96 * 1_024) == "100 K")
    }

    // MARK: - The invariant that makes fixed-width rendering work

    @Test("No rate ever produces a thousands separator")
    func noThousandsSeparatorEver() {
        // Scan a wide multiplicative range and assert the comma — the sole
        // source of width variability under ByteCountFormatter — never
        // appears. If this ever fails, the reserved text width is no longer
        // provably constant and the status item would jump again.
        var bytes = 1.0
        let upperBound = 1_000.0 * 1_024 * 1_024 * 1_024 * 1_024 // 1 TB/s
        while bytes < upperBound {
            let formatted = SpeedFormatter.rate(bytes)
            #expect(!formatted.contains(","), "comma in \(formatted) for \(bytes) B/s")
            bytes *= 1.02
        }
    }
}