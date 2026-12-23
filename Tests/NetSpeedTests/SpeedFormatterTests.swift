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

    @Test("Rounding to one decimal that reaches 1000 rolls into the next unit")
    func decimalRollover() {
        // 999.99 MB rounds its mantissa to 1000.0 at one decimal, so it must
        // roll up into GB rather than render "1000.0 MB".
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
