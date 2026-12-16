import Foundation
import XCTest

@testable import HammerMenuCore

final class DeviceHealthTests: XCTestCase {
    func testBatteryHealthParsesAppleSiliconProperties() throws {
        let battery = try XCTUnwrap(
            BatteryHealth.from(properties: [
                "BatteryInstalled": true,
                "CycleCount": 120,
                "DesignCapacity": 5000,
                "NominalChargeCapacity": 4500,
                "MaxCapacity": 100,
                "CurrentCapacity": 80,
                "Temperature": 2981,
                "ExternalConnected": true,
                "IsCharging": false,
                "FullyCharged": true,
                "PermanentFailureStatus": 0,
            ])
        )

        XCTAssertEqual(battery.maxCapacityPercent, 90)
        XCTAssertEqual(battery.cycleCount, 120)
        XCTAssertEqual(battery.condition, "Normal")
        XCTAssertEqual(battery.temperatureCelsius ?? 0, 24.95, accuracy: 0.1)
        XCTAssertTrue(battery.isPluggedIn)
        XCTAssertFalse(battery.isCharging)
    }

    func testBatteryHealthFlagsAWornBattery() throws {
        let battery = try XCTUnwrap(
            BatteryHealth.from(properties: [
                "BatteryInstalled": true,
                "DesignCapacity": 5000,
                "NominalChargeCapacity": 3500,
                "PermanentFailureStatus": 0,
            ])
        )

        XCTAssertEqual(battery.maxCapacityPercent, 70)
        XCTAssertEqual(battery.condition, "Service recommended")
    }

    func testBatteryHealthSkipsAMacWithoutABattery() {
        XCTAssertNil(BatteryHealth.from(properties: ["BatteryInstalled": false]))
    }

    func testSystemProfilerValuesProvideMaximumCapacity() {
        let values = BatteryHealth.parseSystemProfiler(
            """
                      Cycle Count: 371
                      Condition: Normal
                      Maximum Capacity: 83%
            """
        )

        XCTAssertEqual(values.cycleCount, 371)
        XCTAssertEqual(values.maximumCapacity, 83)
        XCTAssertEqual(values.condition, "Normal")
    }

    func testStorageHealthParsesDiskutilInfo() {
        let storage = StorageHealth.from(
            plist: [
                "SMARTStatus": "Verified",
                "MediaName": "APPLE SSD AP0512Z",
                "SolidState": true,
            ],
            totalBytes: 500_000_000_000,
            freeBytes: 200_000_000_000
        )

        XCTAssertEqual(storage.smartStatus, "Verified")
        XCTAssertEqual(storage.mediaName, "APPLE SSD AP0512Z")
        XCTAssertEqual(storage.isSolidState, true)
        XCTAssertEqual(storage.usedBytes, 300_000_000_000)
        XCTAssertEqual(storage.usedPercent, 60)
    }

    func testTheReportSummaryNamesBothSections() throws {
        let battery = try XCTUnwrap(
            BatteryHealth.from(properties: [
                "BatteryInstalled": true,
                "DesignCapacity": 5000,
                "NominalChargeCapacity": 4500,
                "CycleCount": 42,
            ])
        )
        let storage = StorageHealth.from(
            plist: ["SMARTStatus": "Verified", "MediaName": "APPLE SSD"],
            totalBytes: 500_000_000_000,
            freeBytes: 200_000_000_000
        )
        let report = DeviceHealthReport(
            battery: battery,
            storage: storage,
            collectedAt: Date(timeIntervalSince1970: 0)
        )

        XCTAssertTrue(report.summary.contains("Battery"))
        XCTAssertTrue(report.summary.contains("Storage"))
        XCTAssertTrue(report.summary.contains("APPLE SSD"))
    }
}
