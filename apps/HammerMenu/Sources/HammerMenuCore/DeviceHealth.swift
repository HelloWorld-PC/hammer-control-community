import Foundation
import IOKit

public struct BatteryHealth: Sendable, Equatable {
    public let isPresent: Bool
    public let cycleCount: Int?
    public let designCapacity: Int?
    public let maxCapacity: Int?
    public let currentCapacity: Int?
    public let maxCapacityPercent: Int?
    public let temperatureCelsius: Double?
    public let isCharging: Bool
    public let isPluggedIn: Bool
    public let isFullyCharged: Bool
    public let condition: String

    public init(
        isPresent: Bool,
        cycleCount: Int?,
        designCapacity: Int?,
        maxCapacity: Int?,
        currentCapacity: Int?,
        maxCapacityPercent: Int?,
        temperatureCelsius: Double?,
        isCharging: Bool,
        isPluggedIn: Bool,
        isFullyCharged: Bool,
        condition: String
    ) {
        self.isPresent = isPresent
        self.cycleCount = cycleCount
        self.designCapacity = designCapacity
        self.maxCapacity = maxCapacity
        self.currentCapacity = currentCapacity
        self.maxCapacityPercent = maxCapacityPercent
        self.temperatureCelsius = temperatureCelsius
        self.isCharging = isCharging
        self.isPluggedIn = isPluggedIn
        self.isFullyCharged = isFullyCharged
        self.condition = condition
    }

    public static func current() -> BatteryHealth? {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching("AppleSmartBattery")
        )

        guard service != 0 else {
            return nil
        }

        defer { IOObjectRelease(service) }

        var unmanaged: Unmanaged<CFMutableDictionary>?

        guard
            IORegistryEntryCreateCFProperties(
                service,
                &unmanaged,
                kCFAllocatorDefault,
                0
            ) == KERN_SUCCESS,
            let properties = unmanaged?.takeRetainedValue() as? [String: Any]
        else {
            return nil
        }

        guard let health = from(properties: properties) else {
            return nil
        }

        let profiler = systemProfilerValues()

        return BatteryHealth(
            isPresent: health.isPresent,
            cycleCount: profiler.cycleCount ?? health.cycleCount,
            designCapacity: health.designCapacity,
            maxCapacity: health.maxCapacity,
            currentCapacity: health.currentCapacity,
            maxCapacityPercent: profiler.maximumCapacity ?? health.maxCapacityPercent,
            temperatureCelsius: health.temperatureCelsius,
            isCharging: health.isCharging,
            isPluggedIn: health.isPluggedIn,
            isFullyCharged: health.isFullyCharged,
            condition: profiler.condition ?? health.condition
        )
    }

    /// Apple silicon does not expose DesignCapacity or NominalChargeCapacity in
    /// AppleSmartBattery, so IOKit's MaxCapacity is just 100. system_profiler
    /// carries the real Maximum Capacity percentage.
    private static func systemProfilerValues() -> (
        cycleCount: Int?,
        maximumCapacity: Int?,
        condition: String?
    ) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPPowerDataType"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return (nil, nil, nil)
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0,
              let text = String(data: data, encoding: .utf8)
        else {
            return (nil, nil, nil)
        }

        return parseSystemProfiler(text)
    }

    static func parseSystemProfiler(_ text: String) -> (
        cycleCount: Int?,
        maximumCapacity: Int?,
        condition: String?
    ) {
        var cycleCount: Int?
        var maximumCapacity: Int?
        var condition: String?

        for line in text.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1)

            guard parts.count == 2 else {
                continue
            }

            let key = parts[0].trimmingCharacters(in: .whitespaces)
            let value = parts[1].trimmingCharacters(in: .whitespaces)

            switch key {
            case "Cycle Count":
                cycleCount = Int(value)
            case "Maximum Capacity":
                maximumCapacity = Int(value.replacingOccurrences(of: "%", with: ""))
            case "Condition":
                condition = value
            default:
                break
            }
        }

        return (cycleCount, maximumCapacity, condition)
    }

    public static func from(properties: [String: Any]) -> BatteryHealth? {
        let installed = properties["BatteryInstalled"] as? Bool ?? true

        guard installed else {
            return nil
        }

        let cycleCount = int(properties["CycleCount"])
        let designCapacity = int(properties["DesignCapacity"])
        let nominal = int(properties["NominalChargeCapacity"])
        let maxCapacity = int(properties["MaxCapacity"])
        let currentCapacity = int(properties["CurrentCapacity"])
        let permanentFailure = int(properties["PermanentFailureStatus"]) ?? 0

        let percent: Int?

        if let designCapacity, designCapacity > 0, let nominal, nominal > 0 {
            percent = Int((Double(nominal) / Double(designCapacity) * 100).rounded())
        } else if let maxCapacity, maxCapacity <= 100 {
            percent = maxCapacity
        } else if let designCapacity, designCapacity > 0, let maxCapacity {
            percent = Int((Double(maxCapacity) / Double(designCapacity) * 100).rounded())
        } else {
            percent = nil
        }

        let temperature: Double?

        if let raw = int(properties["Temperature"]) {
            let celsius = Double(raw) / 10 - 273.15
            temperature = (celsius > -20 && celsius < 120)
                ? celsius
                : Double(raw) / 100 - 273.15
        } else {
            temperature = nil
        }

        let condition: String

        if permanentFailure != 0 {
            condition = "Service recommended"
        } else if let percent, percent < 80 {
            condition = "Service recommended"
        } else {
            condition = "Normal"
        }

        return BatteryHealth(
            isPresent: true,
            cycleCount: cycleCount,
            designCapacity: designCapacity,
            maxCapacity: maxCapacity,
            currentCapacity: currentCapacity,
            maxCapacityPercent: percent,
            temperatureCelsius: temperature,
            isCharging: properties["IsCharging"] as? Bool ?? false,
            isPluggedIn: properties["ExternalConnected"] as? Bool ?? false,
            isFullyCharged: properties["FullyCharged"] as? Bool ?? false,
            condition: condition
        )
    }

    private static func int(_ value: Any?) -> Int? {
        if let value = value as? Int {
            return value
        }

        if let value = value as? NSNumber {
            return value.intValue
        }

        return nil
    }
}

public struct StorageHealth: Sendable, Equatable {
    public let totalBytes: Int64
    public let freeBytes: Int64
    public let smartStatus: String?
    public let mediaName: String?
    public let isSolidState: Bool?

    public init(
        totalBytes: Int64,
        freeBytes: Int64,
        smartStatus: String?,
        mediaName: String?,
        isSolidState: Bool?
    ) {
        self.totalBytes = totalBytes
        self.freeBytes = freeBytes
        self.smartStatus = smartStatus
        self.mediaName = mediaName
        self.isSolidState = isSolidState
    }

    public var usedBytes: Int64 {
        max(0, totalBytes - freeBytes)
    }

    public var usedPercent: Int {
        guard totalBytes > 0 else {
            return 0
        }

        return Int((Double(usedBytes) / Double(totalBytes) * 100).rounded())
    }

    public static func current() -> StorageHealth? {
        guard let space = DiskSpace.current() else {
            return nil
        }

        let info = diskutilInfo()

        return StorageHealth(
            totalBytes: space.totalBytes,
            freeBytes: space.freeBytes,
            smartStatus: info?["SMARTStatus"] as? String,
            mediaName: info?["MediaName"] as? String,
            isSolidState: info?["SolidState"] as? Bool
        )
    }

    public static func from(
        plist: [String: Any],
        totalBytes: Int64,
        freeBytes: Int64
    ) -> StorageHealth {
        StorageHealth(
            totalBytes: totalBytes,
            freeBytes: freeBytes,
            smartStatus: plist["SMARTStatus"] as? String,
            mediaName: plist["MediaName"] as? String,
            isSolidState: plist["SolidState"] as? Bool
        )
    }

    private static func diskutilInfo() -> [String: Any]? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        process.arguments = ["info", "-plist", "/"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            return nil
        }

        return try? PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
        ) as? [String: Any]
    }
}

public struct DeviceHealthReport: Sendable, Equatable {
    public let battery: BatteryHealth?
    public let storage: StorageHealth?
    public let collectedAt: Date

    public init(battery: BatteryHealth?, storage: StorageHealth?, collectedAt: Date) {
        self.battery = battery
        self.storage = storage
        self.collectedAt = collectedAt
    }

    public var summary: String {
        var lines = ["Hammer Control device health", "Collected \(Format.timestamp(collectedAt))", ""]

        if let battery {
            lines.append("Battery")
            lines.append("  Condition: \(battery.condition)")
            lines.append("  Maximum capacity: \(battery.maxCapacityPercent.map { "\($0)%" } ?? "Unknown")")
            lines.append("  Cycle count: \(battery.cycleCount.map(String.init) ?? "Unknown")")
            lines.append("  Temperature: \(battery.temperatureCelsius.map { String(format: "%.1f C", $0) } ?? "Unknown")")
            lines.append("  Charging: \(battery.isCharging ? "Yes" : "No")")
            lines.append("  Plugged in: \(battery.isPluggedIn ? "Yes" : "No")")
            lines.append("")
        }

        if let storage {
            lines.append("Storage")
            lines.append("  Media: \(storage.mediaName ?? "Unknown")")
            lines.append("  SMART: \(storage.smartStatus ?? "Unknown")")
            lines.append("  Total: \(Format.bytes(storage.totalBytes))")
            lines.append("  Used: \(Format.bytes(storage.usedBytes)) (\(storage.usedPercent)%)")
            lines.append("  Free: \(Format.bytes(storage.freeBytes))")
        }

        return lines.joined(separator: "\n")
    }
}

public struct DeviceHealthReader: Sendable {
    public init() {}

    public func read() -> DeviceHealthReport {
        DeviceHealthReport(
            battery: BatteryHealth.current(),
            storage: StorageHealth.current(),
            collectedAt: Date()
        )
    }
}
