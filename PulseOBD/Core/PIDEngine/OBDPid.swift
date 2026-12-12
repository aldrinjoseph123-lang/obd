import Foundation

enum SensorCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case engine = "Engine"
    case airBoost = "Air & Boost"
    case temps = "Temperatures"
    case fuel = "Fuel & AFR"
    case drivetrain = "Drivetrain"
    case chassis = "Electrical & Chassis"
    case custom = "Custom / Mode 22"

    var id: String { rawValue }
}

enum UnitKind: String, Codable, Sendable {
    case none
    case rpm
    case speedKmh
    case tempC
    case pressureKpa
    case boostKpa
    case percent
    case voltage
    case gramsPerSec
    case degrees
    case lambda
    case torqueNm
    case litersPerHour
}

enum UnitSystem: String, Codable, CaseIterable, Identifiable, Sendable {
    case metric = "All metric"
    case us = "All US"

    var id: String { rawValue }
}

struct OBDSensor: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var name: String
    var shortLabel: String
    var command: String
    var header: String
    var formula: String
    var unit: String
    var unitKind: UnitKind
    var category: SensorCategory
    var minValue: Double
    var maxValue: Double
    var cautionHigh: Double?
    var criticalHigh: Double?
    var cautionLow: Double?
    var criticalLow: Double?
    var decimals: Int
    var isCustom: Bool
    var isElantraNPack: Bool
    var notes: String

    init(
        id: String,
        name: String,
        shortLabel: String,
        command: String,
        header: String,
        formula: String,
        unit: String,
        unitKind: UnitKind,
        category: SensorCategory,
        minValue: Double,
        maxValue: Double,
        cautionHigh: Double? = nil,
        criticalHigh: Double? = nil,
        cautionLow: Double? = nil,
        criticalLow: Double? = nil,
        decimals: Int,
        isCustom: Bool,
        isElantraNPack: Bool,
        notes: String
    ) {
        self.id = id
        self.name = name
        self.shortLabel = shortLabel
        self.command = command
        self.header = header
        self.formula = formula
        self.unit = unit
        self.unitKind = unitKind
        self.category = category
        self.minValue = minValue
        self.maxValue = maxValue
        self.cautionHigh = cautionHigh
        self.criticalHigh = criticalHigh
        self.cautionLow = cautionLow
        self.criticalLow = criticalLow
        self.decimals = decimals
        self.isCustom = isCustom
        self.isElantraNPack = isElantraNPack
        self.notes = notes
    }

    var isStandardMode01: Bool {
        command.uppercased().hasPrefix("01") && command.count == 4 && header.uppercased() == "7DF"
    }

    var mode01PidByte: UInt8? {
        guard isStandardMode01 else { return nil }
        return UInt8(command.dropFirst(2), radix: 16)
    }

    func displayValue(_ metricValue: Double, unitSystem: UnitSystem) -> Double {
        switch (unitKind, unitSystem) {
        case (.speedKmh, .us): return metricValue * 0.621371
        case (.tempC, .us): return metricValue * 9.0 / 5.0 + 32.0
        case (.pressureKpa, .us), (.boostKpa, .us): return metricValue * 0.1450377
        case (.torqueNm, .us): return metricValue * 0.737562
        case (.litersPerHour, .us): return metricValue * 0.264172
        default: return metricValue
        }
    }

    func displayUnit(_ unitSystem: UnitSystem) -> String {
        switch (unitKind, unitSystem) {
        case (.speedKmh, .us): return "mph"
        case (.tempC, .us): return "°F"
        case (.pressureKpa, .us), (.boostKpa, .us): return "psi"
        case (.torqueNm, .us): return "lb-ft"
        case (.litersPerHour, .us): return "gal/h"
        default: return unit
        }
    }

    func displayRange(_ unitSystem: UnitSystem) -> ClosedRange<Double> {
        let lo = displayValue(minValue, unitSystem: unitSystem)
        let hi = displayValue(maxValue, unitSystem: unitSystem)
        return min(lo, hi)...max(lo, hi)
    }

    func formatValue(_ metricValue: Double?, unitSystem: UnitSystem) -> String {
        guard let v = metricValue, v.isFinite else { return "—" }
        let dv = displayValue(v, unitSystem: unitSystem)
        return String(format: "%.\(decimals)f", dv)
    }

    // MARK: - Granular DetailedUnitPrefs Support (Settings Units Parity)

    func displayValue(_ metricValue: Double, units: DetailedUnitPrefs) -> Double {
        switch unitKind {
        case .speedKmh:
            return units.speed == "mph" ? metricValue * 0.621371 : metricValue
        case .tempC:
            return units.temperature == "°F" ? metricValue * 9.0 / 5.0 + 32.0 : metricValue
        case .boostKpa:
            switch units.boost {
            case "bar": return metricValue * 0.01
            case "psi": return metricValue * 0.1450377
            default: return metricValue
            }
        case .pressureKpa:
            switch units.otherPressures {
            case "bar": return metricValue * 0.01
            case "psi": return metricValue * 0.1450377
            default: return metricValue
            }
        case .gramsPerSec:
            return units.airFlow == "lb/min" ? metricValue * 0.13227736 : metricValue
        case .torqueNm:
            return (units.torque == "lb·ft" || units.torque == "lb-ft") ? metricValue * 0.737562 : metricValue
        case .litersPerHour:
            return units.fuelVolume == "US gallons" ? metricValue * 0.264172 : metricValue
        default:
            return metricValue
        }
    }

    func metricValue(fromDisplayValue displayVal: Double, units: DetailedUnitPrefs) -> Double {
        switch unitKind {
        case .speedKmh:
            return units.speed == "mph" ? displayVal / 0.621371 : displayVal
        case .tempC:
            return units.temperature == "°F" ? (displayVal - 32.0) * 5.0 / 9.0 : displayVal
        case .boostKpa:
            switch units.boost {
            case "bar": return displayVal * 100.0
            case "psi": return displayVal / 0.1450377
            default: return displayVal
            }
        case .pressureKpa:
            switch units.otherPressures {
            case "bar": return displayVal * 100.0
            case "psi": return displayVal / 0.1450377
            default: return displayVal
            }
        case .gramsPerSec:
            return units.airFlow == "lb/min" ? displayVal / 0.13227736 : displayVal
        case .torqueNm:
            return (units.torque == "lb·ft" || units.torque == "lb-ft") ? displayVal / 0.737562 : displayVal
        case .litersPerHour:
            return units.fuelVolume == "US gallons" ? displayVal / 0.264172 : displayVal
        default:
            return displayVal
        }
    }

    func displayUnit(_ units: DetailedUnitPrefs) -> String {
        switch unitKind {
        case .speedKmh:
            return units.speed == "mph" ? "mph" : "km/h"
        case .tempC:
            return units.temperature == "°F" ? "°F" : "°C"
        case .boostKpa:
            return units.boost
        case .pressureKpa:
            return units.otherPressures
        case .gramsPerSec:
            return units.airFlow == "lb/min" ? "lb/min" : "g/s"
        case .torqueNm:
            return (units.torque == "lb·ft" || units.torque == "lb-ft") ? "lb·ft" : "N·m"
        case .litersPerHour:
            return units.fuelVolume == "US gallons" ? "gal/h" : "L/h"
        default:
            return unit
        }
    }

    func displayDecimals(_ units: DetailedUnitPrefs) -> Int {
        switch unitKind {
        case .boostKpa:
            switch units.boost {
            case "bar": return 2
            case "psi": return 1
            default: return 0
            }
        case .pressureKpa:
            switch units.otherPressures {
            case "bar": return 2
            case "psi": return 1
            default: return decimals
            }
        case .gramsPerSec:
            return units.airFlow == "lb/min" ? 2 : decimals
        default:
            return decimals
        }
    }

    func displayRange(_ units: DetailedUnitPrefs) -> ClosedRange<Double> {
        let lo = displayValue(minValue, units: units)
        let hi = displayValue(maxValue, units: units)
        return min(lo, hi)...max(lo, hi)
    }

    func formatValue(_ metricValue: Double?, units: DetailedUnitPrefs, decimalsOverride: Int? = nil) -> String {
        guard let v = metricValue, v.isFinite else { return "—" }
        let dv = displayValue(v, units: units)
        let dec = decimalsOverride ?? displayDecimals(units)
        return String(format: "%.\(dec)f", dv)
    }
}

enum SensorCatalog {
    static let standardSensors: [OBDSensor] = [
        OBDSensor(
            id: "01:0C", name: "Engine RPM", shortLabel: "RPM",
            command: "010C", header: "7DF", formula: "(A*256+B)/4",
            unit: "rpm", unitKind: .rpm, category: .engine,
            minValue: 0, maxValue: 7500, cautionHigh: 6500, criticalHigh: 6850,
            decimals: 0, isCustom: false, isElantraNPack: false,
            notes: "Engine speed in revolutions per minute."
        ),
        OBDSensor(
            id: "01:0D", name: "Vehicle speed", shortLabel: "Speed",
            command: "010D", header: "7DF", formula: "A",
            unit: "km/h", unitKind: .speedKmh, category: .drivetrain,
            minValue: 0, maxValue: 280, decimals: 0, isCustom: false, isElantraNPack: false,
            notes: "Road speed reported by the ECU."
        ),
        OBDSensor(
            id: "01:05", name: "Coolant temperature", shortLabel: "Coolant",
            command: "0105", header: "7DF", formula: "A-40",
            unit: "°C", unitKind: .tempC, category: .temps,
            minValue: 20, maxValue: 130, cautionHigh: 105, criticalHigh: 112,
            decimals: 0, isCustom: false, isElantraNPack: false,
            notes: "Thermostat-controlled; long track sessions can touch 105 °C. Above 112 °C, back off and cool down."
        ),
        OBDSensor(
            id: "derived:boost", name: "Boost (MAP − Baro)", shortLabel: "Boost",
            command: "", header: "7DF", formula: "",
            unit: "kPa", unitKind: .boostKpa, category: .airBoost,
            minValue: -100, maxValue: 180, cautionHigh: 145, criticalHigh: 165,
            decimals: 1, isCustom: false, isElantraNPack: false,
            notes: "Intake manifold boost derived from MAP (01:0B) minus Barometric pressure (01:33)."
        ),
        OBDSensor(
            id: "01:0B", name: "Intake manifold pressure (MAP)", shortLabel: "MAP",
            command: "010B", header: "7DF", formula: "A",
            unit: "kPa", unitKind: .pressureKpa, category: .airBoost,
            minValue: 0, maxValue: 260, decimals: 0, isCustom: false, isElantraNPack: false,
            notes: "Absolute manifold air pressure."
        ),
        OBDSensor(
            id: "01:33", name: "Barometric pressure", shortLabel: "Baro",
            command: "0133", header: "7DF", formula: "A",
            unit: "kPa", unitKind: .pressureKpa, category: .airBoost,
            minValue: 70, maxValue: 110, decimals: 0, isCustom: false, isElantraNPack: false,
            notes: "Ambient atmospheric pressure used for boost calculation."
        ),
        OBDSensor(
            id: "01:11", name: "Throttle position", shortLabel: "Throttle",
            command: "0111", header: "7DF", formula: "A*100/255",
            unit: "%", unitKind: .percent, category: .engine,
            minValue: 0, maxValue: 100, decimals: 0, isCustom: false, isElantraNPack: false,
            notes: "Relative throttle valve opening."
        ),
        OBDSensor(
            id: "01:49", name: "Accelerator pedal D", shortLabel: "Pedal",
            command: "0149", header: "7DF", formula: "A*100/255",
            unit: "%", unitKind: .percent, category: .engine,
            minValue: 0, maxValue: 100, decimals: 0, isCustom: false, isElantraNPack: false,
            notes: "Driver accelerator pedal position."
        ),
        OBDSensor(
            id: "01:04", name: "Calculated engine load", shortLabel: "Load",
            command: "0104", header: "7DF", formula: "A*100/255",
            unit: "%", unitKind: .percent, category: .engine,
            minValue: 0, maxValue: 100, decimals: 0, isCustom: false, isElantraNPack: false,
            notes: "Calculated engine load percentage."
        ),
        OBDSensor(
            id: "01:43", name: "Absolute load value", shortLabel: "Abs load",
            command: "0143", header: "7DF", formula: "(A*256+B)*100/255",
            unit: "%", unitKind: .percent, category: .engine,
            minValue: 0, maxValue: 220, decimals: 0, isCustom: false, isElantraNPack: false,
            notes: "Absolute load (can exceed 100% under boost)."
        ),
        OBDSensor(
            id: "01:0F", name: "Intake air temperature", shortLabel: "IAT",
            command: "010F", header: "7DF", formula: "A-40",
            unit: "°C", unitKind: .tempC, category: .temps,
            minValue: 0, maxValue: 90, cautionHigh: 55, criticalHigh: 65,
            decimals: 0, isCustom: false, isElantraNPack: false,
            notes: "Hot intake air pulls timing and power. Heat soak at idle is normal; sustained heat while driving matters."
        ),
        OBDSensor(
            id: "01:46", name: "Ambient air temperature", shortLabel: "Ambient",
            command: "0146", header: "7DF", formula: "A-40",
            unit: "°C", unitKind: .tempC, category: .temps,
            minValue: -20, maxValue: 55, decimals: 0, isCustom: false, isElantraNPack: false,
            notes: "Outside ambient temperature."
        ),
        OBDSensor(
            id: "01:5C", name: "Engine oil temperature", shortLabel: "Oil (SAE)",
            command: "015C", header: "7DF", formula: "A-40",
            unit: "°C", unitKind: .tempC, category: .temps,
            minValue: 20, maxValue: 145, cautionHigh: 118, criticalHigh: 130,
            decimals: 0, isCustom: false, isElantraNPack: false,
            notes: "Standard SAE oil temp PID (many Hyundais use Mode 22 C:n_oil instead)."
        ),
        OBDSensor(
            id: "01:0E", name: "Timing advance", shortLabel: "Timing",
            command: "010E", header: "7DF", formula: "A/2-64",
            unit: "°", unitKind: .degrees, category: .engine,
            minValue: -20, maxValue: 50, decimals: 1, isCustom: false, isElantraNPack: false,
            notes: "Ignition timing advance before TDC (Cylinder 1)."
        ),
        OBDSensor(
            id: "01:10", name: "Mass air flow (MAF)", shortLabel: "MAF",
            command: "0110", header: "7DF", formula: "(A*256+B)/100",
            unit: "g/s", unitKind: .gramsPerSec, category: .airBoost,
            minValue: 0, maxValue: 300, decimals: 1, isCustom: false, isElantraNPack: false,
            notes: "Airflow rate measured by MAF sensor."
        ),
        OBDSensor(
            id: "01:06", name: "Short term fuel trim B1", shortLabel: "STFT",
            command: "0106", header: "7DF", formula: "A*100/128-100",
            unit: "%", unitKind: .percent, category: .fuel,
            minValue: -25, maxValue: 25, cautionHigh: 15, cautionLow: -15,
            decimals: 1, isCustom: false, isElantraNPack: false,
            notes: "Short-term closed-loop fuel correction."
        ),
        OBDSensor(
            id: "01:07", name: "Long term fuel trim B1", shortLabel: "LTFT",
            command: "0107", header: "7DF", formula: "A*100/128-100",
            unit: "%", unitKind: .percent, category: .fuel,
            minValue: -25, maxValue: 25, cautionHigh: 10, cautionLow: -10,
            decimals: 1, isCustom: false, isElantraNPack: false,
            notes: "Long-term learned fuel trim."
        ),
        OBDSensor(
            id: "01:23", name: "Fuel rail gauge pressure", shortLabel: "Fuel rail",
            command: "0123", header: "7DF", formula: "(A*256+B)*10",
            unit: "kPa", unitKind: .pressureKpa, category: .fuel,
            minValue: 0, maxValue: 25000, decimals: 0, isCustom: false, isElantraNPack: false,
            notes: "Direct-injection fuel rail pressure."
        ),
        OBDSensor(
            id: "01:34", name: "O2 sensor 1 wideband λ", shortLabel: "O2S1 λ",
            command: "0134", header: "7DF", formula: "(A*256+B)/32768",
            unit: "λ", unitKind: .lambda, category: .fuel,
            minValue: 0.65, maxValue: 1.5, decimals: 3, isCustom: false, isElantraNPack: false,
            notes: "Actual wideband lambda equivalence ratio."
        ),
        OBDSensor(
            id: "01:44", name: "Commanded equivalence ratio", shortLabel: "Cmd λ",
            command: "0144", header: "7DF", formula: "(A*256+B)/32768",
            unit: "λ", unitKind: .lambda, category: .fuel,
            minValue: 0.65, maxValue: 1.5, decimals: 3, isCustom: false, isElantraNPack: false,
            notes: "Target air-fuel lambda commanded by ECU (full throttle ~0.78–0.85)."
        ),
        OBDSensor(
            id: "01:2F", name: "Fuel tank level", shortLabel: "Fuel",
            command: "012F", header: "7DF", formula: "A*100/255",
            unit: "%", unitKind: .percent, category: .fuel,
            minValue: 0, maxValue: 100, cautionLow: 12, criticalLow: 6,
            decimals: 0, isCustom: false, isElantraNPack: false,
            notes: "Remaining fuel level reported by cluster/ECU."
        ),
        OBDSensor(
            id: "01:3C", name: "Catalyst temp B1S1", shortLabel: "Cat temp",
            command: "013C", header: "7DF", formula: "(A*256+B)/10-40",
            unit: "°C", unitKind: .tempC, category: .temps,
            minValue: 200, maxValue: 950, cautionHigh: 850, criticalHigh: 920,
            decimals: 0, isCustom: false, isElantraNPack: false,
            notes: "Normal catalyst operating band: 400–800 °C."
        ),
        OBDSensor(
            id: "01:42", name: "Control module voltage", shortLabel: "ECU V",
            command: "0142", header: "7DF", formula: "(A*256+B)/1000",
            unit: "V", unitKind: .voltage, category: .chassis,
            minValue: 10.5, maxValue: 16.0, cautionHigh: 15.2, cautionLow: 12.2, criticalLow: 11.6,
            decimals: 2, isCustom: false, isElantraNPack: false,
            notes: "12.2–15.5 V with engine running. Smart charging raises voltage during coasting."
        ),
        OBDSensor(
            id: "01:61", name: "Driver's demand torque", shortLabel: "Dmd torque",
            command: "0161", header: "7DF", formula: "A-125",
            unit: "%", unitKind: .percent, category: .engine,
            minValue: -25, maxValue: 125, decimals: 0, isCustom: false, isElantraNPack: false,
            notes: "Requested engine torque as % of reference torque."
        ),
        OBDSensor(
            id: "01:62", name: "Actual engine torque", shortLabel: "Act torque",
            command: "0162", header: "7DF", formula: "A-125",
            unit: "%", unitKind: .percent, category: .engine,
            minValue: -25, maxValue: 125, decimals: 0, isCustom: false, isElantraNPack: false,
            notes: "Actual engine torque as % of reference torque."
        ),
        OBDSensor(
            id: "01:63", name: "Engine reference torque", shortLabel: "Ref torque",
            command: "0163", header: "7DF", formula: "A*256+B",
            unit: "Nm", unitKind: .torqueNm, category: .engine,
            minValue: 0, maxValue: 500, decimals: 0, isCustom: false, isElantraNPack: false,
            notes: "Reference peak torque in Nm."
        ),
        OBDSensor(
            id: "01:5E", name: "Engine fuel rate", shortLabel: "Fuel rate",
            command: "015E", header: "7DF", formula: "(A*256+B)/20",
            unit: "L/h", unitKind: .litersPerHour, category: .fuel,
            minValue: 0, maxValue: 80, decimals: 1, isCustom: false, isElantraNPack: false,
            notes: "Instantaneous fuel consumption."
        )
    ]

    static let elantraNPack: [OBDSensor] = [
        OBDSensor(
            id: "C:n_oil", name: "Engine oil temperature (N)", shortLabel: "Oil temp",
            command: "22E001", header: "7E0", formula: "G-40",
            unit: "°C", unitKind: .tempC, category: .temps,
            minValue: 20, maxValue: 145, cautionHigh: 120, criticalHigh: 132,
            decimals: 0, isCustom: true, isElantraNPack: true,
            notes: "OBDb (CC-BY-SA-4.0) · Wait for 90 °C before full throttle. 88–100 °C street, up to 120 °C on track."
        ),
        OBDSensor(
            id: "C:n_tp", name: "Turbo charge pressure (N)", shortLabel: "Turbo boost",
            command: "22E001", header: "7E0", formula: "(H*256+I)*0.008291",
            unit: "kPa", unitKind: .boostKpa, category: .airBoost,
            minValue: -30, maxValue: 175, cautionHigh: 150, criticalHigh: 168,
            decimals: 1, isCustom: true, isElantraNPack: true,
            notes: "Turbo outlet charge pressure before throttle. N Grin Shift raises boost for 20 s."
        ),
        OBDSensor(
            id: "C:n_wgp", name: "Wastegate position (N)", shortLabel: "Wastegate",
            command: "22E00A", header: "7E0", formula: "(AZ*256+BA)*0.00305176",
            unit: "%", unitKind: .percent, category: .airBoost,
            minValue: 0, maxValue: 100, decimals: 1, isCustom: true, isElantraNPack: true,
            notes: "Electronic wastegate actuator position."
        ),
        OBDSensor(
            id: "C:n_kr", name: "Knock retard (N)", shortLabel: "Knock retard",
            command: "22E021", header: "7E0", formula: "signed16(BB*256+BC)*0.00610352",
            unit: "°", unitKind: .degrees, category: .engine,
            minValue: -15, maxValue: 5, cautionLow: -3.5, criticalLow: -6.0,
            decimals: 2, isCustom: true, isElantraNPack: true,
            notes: "Ignition timing pull due to knock detection (negative = retard)."
        ),
        OBDSensor(
            id: "C:n_iat", name: "Intake air temp post-IC (N)", shortLabel: "N IAT",
            command: "22E001", header: "7E0", formula: "H-40",
            unit: "°C", unitKind: .tempC, category: .temps,
            minValue: 0, maxValue: 90, cautionHigh: 55, criticalHigh: 65,
            decimals: 0, isCustom: true, isElantraNPack: true,
            notes: "Ambient + 5–25 °C while moving."
        ),
        OBDSensor(
            id: "C:n_dct1", name: "DCT fluid temp 1", shortLabel: "DCT temp 1",
            command: "2201A4", header: "7E1", formula: "AH*0.75-48",
            unit: "°C", unitKind: .tempC, category: .drivetrain,
            minValue: 20, maxValue: 145, cautionHigh: 115, criticalHigh: 130,
            decimals: 0, isCustom: true, isElantraNPack: true,
            notes: "OBDb (CC-BY-SA-4.0) · DCT only. Car's own cluster warning is the authority."
        ),
        OBDSensor(
            id: "C:n_dct2", name: "DCT fluid temp 2", shortLabel: "DCT temp 2",
            command: "2201A4", header: "7E1", formula: "AI*0.75-48",
            unit: "°C", unitKind: .tempC, category: .drivetrain,
            minValue: 20, maxValue: 145, cautionHigh: 115, criticalHigh: 130,
            decimals: 0, isCustom: true, isElantraNPack: true,
            notes: "OBDb (CC-BY-SA-4.0) · DCT clutch 2 / secondary temp."
        ),
        OBDSensor(
            id: "C:n_gear", name: "Current gear (DCT)", shortLabel: "Gear",
            command: "2201A4", header: "7E1", formula: "AA",
            unit: "", unitKind: .none, category: .drivetrain,
            minValue: 0, maxValue: 8, decimals: 0, isCustom: true, isElantraNPack: true,
            notes: "OBDb (CC-BY-SA-4.0) · 8-speed wet DCT gear byte."
        )
    ]
}
