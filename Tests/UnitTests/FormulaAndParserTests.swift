import XCTest
@testable import PulseOBD

final class FormulaAndParserTests: XCTestCase {
    func testRPMAndHyundaiMode22Formulas() throws {
        // RPM: (A*256+B)/4 -> A=0x1A, B=0xF8 => (6656 + 248)/4 = 1726.0
        let rpm = try FormulaEvaluator.evaluate("(A*256+B)/4", bytes: [0x1A, 0xF8])
        XCTAssertEqual(rpm, 1726.0, accuracy: 0.001)

        // Hyundai DCT fluid temp: AH*0.75-48 (AH = index 33)
        var bytes40 = [UInt8](repeating: 0, count: 40)
        bytes40[33] = 176 // 176*0.75 - 48 = 84.0 C
        let dct = try FormulaEvaluator.evaluate("AH*0.75-48", bytes: bytes40)
        XCTAssertEqual(dct, 84.0, accuracy: 0.001)

        // Hyundai Knock Retard: signed16(BB*256+BC)*0.00610352 (BB=53, BC=54)
        var bytes60 = [UInt8](repeating: 0, count: 60)
        let rawSigned: Int16 = -200
        let rawUnsigned = UInt16(bitPattern: rawSigned)
        bytes60[53] = UInt8((rawUnsigned >> 8) & 0xFF)
        bytes60[54] = UInt8(rawUnsigned & 0xFF)
        let kr = try FormulaEvaluator.evaluate("signed16(BB*256+BC)*0.00610352", bytes: bytes60)
        XCTAssertEqual(kr, -1.2207, accuracy: 0.001)
    }

    func testBatchedMode01AndISOTPMultiFrameParsing() throws {
        // Batched RPM (010C=1726), Speed (010D=85 km/h), Coolant (0105=90 C => 130)
        let batched = "7E8 10 08 41 0C 1A F8 0D 55\r7E8 21 05 82 00 00 00 00"
        let map = CANFrameParser.parseBatchedMode01Reply(rawReply: batched, requestedPIDs: [0x0C, 0x0D, 0x05])
        XCTAssertEqual(map[0x0C], [0x1A, 0xF8])
        XCTAssertEqual(map[0x0D], [0x55])
        XCTAssertEqual(map[0x05], [0x82])

        // DTC parsing (ISO 15765-4 Mode 03 includes DTC count byte after 0x43)
        let dtcs = CANFrameParser.parseDTCs(rawReply: "7E8 04 43 01 01 03", isPending: false)
        XCTAssertEqual(dtcs.map(\.code), ["P0103"])

        let misfire = CANFrameParser.parseDTCs(rawReply: "7E8 04 43 01 03 00", isPending: false)
        XCTAssertEqual(misfire.map(\.code), ["P0300"])
    }

    func testNoDataProducesTypedError() {
        XCTAssertThrowsError(try CANFrameParser.parseSingleCommandBytes(rawReply: "NO DATA", command: "22E001")) { err in
            XCTAssertEqual(err as? OBDError, OBDError.noData(command: "22E001"))
        }
    }

    func testDCFThemeTokensLoad() {
        let doc = DCFThemeDocument.loaded
        XCTAssertEqual(doc.theme.mode, "instrument")
        XCTAssertEqual(doc.theme.defaultSignal, "lime")
        XCTAssertEqual(doc.color.opsDark.bg, "#000000")
        XCTAssertEqual(doc.color.calmLight.bg, "#e7e8ea")
    }
}
