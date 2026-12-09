import XCTest
import SwiftUI
@testable import PulseOBD

final class AldrinDesignSystemTests: XCTestCase {
    func testThemePrefsDefaultsMatchCarInstrumentPreset() {
        let prefs = ThemePrefs()
        XCTAssertEqual(prefs.appearanceMode, .opsDark)
        XCTAssertEqual(prefs.appearanceMode.displayName, "Night")
        XCTAssertEqual(prefs.activeSignal, .lime)
    }

    func testBackwardCompatibleThemePrefsDecodingWithoutSignalField() throws {
        let legacyJSON = """
        {
            "appearanceMode": "Calm Light",
            "shiftLight": true,
            "shiftFlash": false,
            "shiftRpm": 6200,
            "smoothGauges": true,
            "keepScreenOn": false
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(ThemePrefs.self, from: legacyJSON)
        XCTAssertEqual(decoded.appearanceMode, .calmLight)
        XCTAssertEqual(decoded.appearanceMode.displayName, "Day")
        XCTAssertEqual(decoded.activeSignal, .lime)
    }

    func testPaletteResolvesAllSignalsAndRadii() {
        for sig in AldrinSignal.allCases {
            let night = DCFPalette.palette(for: .opsDark, signalChoice: sig)
            let day = DCFPalette.palette(for: .calmLight, signalChoice: sig)
            XCTAssertTrue(night.isDark)
            XCTAssertFalse(day.isDark)
        }
        XCTAssertEqual(DCFRadius.sm, 16)
        XCTAssertEqual(DCFRadius.md, 28)
        XCTAssertEqual(DCFRadius.lg, 40)
        XCTAssertEqual(DCFRadius.nestedInTray, 32)
    }
}
