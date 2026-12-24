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

    // MARK: - Sub-kB floor

    @Test("Rates below 1 kB/s round up to 1 kB instead of showing raw bytes")
    func subKilobyteRoundsUp() {
        #expect(SpeedFormatter.rate(1) == "1 kB")
        #expect(SpeedFormatter.rate(500) == "1 kB")
        #expect(SpeedFormatter.rate(1_023) == "1 kB")
    }

    @Test("Exactly 1 kB/s renders as 1 kB")
    func exactlyOneKilobyte() {
        #expect(SpeedFormatter.rate(1_024) == "1 kB")
    }

    // MARK: - Unit boundaries and the round-up rule

    @Test("999 kB stays in kB (mantissa below 1000)")
    func nineHundredNinetyNineKilobytes() {
        #expect(SpeedFormatter.rate(999 * 1_024) == "999 kB")
    }

    @Test("The [1000, 1024) band rounds up to the next unit, not a comma")
    func commaBandRoundsUp() {
        // The motivating example: 1001 kB must read as "1 MB", never
        // "1,001 kB".
        #expect(SpeedFormatter.rate(1_001 * 1_024) == "1 MB")
        #expect(SpeedFormatter.rate(1_023 * 1_024) == "1 MB")
    }

    @Test("Rounding that reaches 1000 rolls into the next unit")
    func roundingRollover() {
        // 999.99 MB rounds its whole-number mantissa (≥ 100) to 1000, so it
        // must roll up into GB rather than render "1000 MB".
        #expect(SpeedFormatter.rate(999.99 * 1_024 * 1_024) == "1 GB")
    }

    // MARK: - Mantissa formatting

    @Test("A trailing .0 is dropped so 1 MB reads as '1 MB'")
    func trailingZeroDropped() {
        #expect(SpeedFormatter.rate(1_024 * 1_024) == "1 MB")
        #expect(SpeedFormatter.rate(1.5 * 1_024 * 1_024) == "1.5 MB")
    }

    @Test("Larger units roll over correctly")
    func unitRollover() {
        #expect(SpeedFormatter.rate(1_024 * 1_024 * 1_024) == "1 GB")
        #expect(SpeedFormatter.rate(1.5 * 1_024 * 1_024 * 1_024) == "1.5 GB")
        #expect(SpeedFormatter.rate(1_024 * 1_024 * 1_024 * 1_024) == "1 TB")
    }

    // MARK: - The precision rule: decimals below 100, whole numbers at/above

    @Test("Mantissas below 100 keep one decimal place")
    func belowHundredKeepsDecimal() {
        #expect(SpeedFormatter.rate(87.7 * 1_024) == "87.7 kB")
        #expect(SpeedFormatter.rate(99.9 * 1_024) == "99.9 kB")
    }

    @Test("Mantissas at or above 100 round to whole numbers")
    func atOrAboveHundredRoundsToWhole() {
        // The motivating examples: 127.7 must never render as "127.7",
        // 298.1 must never render as "298.1".
        #expect(SpeedFormatter.rate(127.7 * 1_024 * 1_024) == "128 MB")
        #expect(SpeedFormatter.rate(298.1 * 1_024) == "298 kB")
    }

    @Test("One-decimal rounding that reaches 100 renders as a whole number")
    func decimalRoundingReachingHundred() {
        // 99.96 kB rounds its one-decimal mantissa to 100.0 — at that point
        // the whole-number rule applies, so it reads "100 kB".
        #expect(SpeedFormatter.rate(99.96 * 1_024) == "100 kB")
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
