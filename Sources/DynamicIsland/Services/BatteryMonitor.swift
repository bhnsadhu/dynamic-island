import Foundation
import IOKit.ps
import Observation

@MainActor
@Observable
final class BatteryMonitor {
    private(set) var percent: Int?
    private(set) var isCharging = false
    private(set) var isPluggedIn = false
    @ObservationIgnored private var source: CFRunLoopSource?

    init() {
        refresh()
        let context = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            // The source is installed exclusively on the main run loop.
            MainActor.assumeIsolated {
                Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue().refresh()
            }
        }, context)?.takeRetainedValue()
        if let source {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    isolated deinit {
        if let source { CFRunLoopSourceInvalidate(source) }
    }

    var statusText: String {
        guard let percent else { return "No internal battery" }
        if isCharging { return "Charging" }
        if isPluggedIn { return percent >= 100 ? "Fully charged" : "Power connected" }
        return percent <= 20 ? "Low battery" : "On battery"
    }

    var symbolName: String {
        guard let percent else { return "powerplug.fill" }
        if isCharging { return "battery.100percent.bolt" }
        return switch percent {
        case 88...: "battery.100percent"
        case 63..<88: "battery.75percent"
        case 38..<63: "battery.50percent"
        case 13..<38: "battery.25percent"
        default: "battery.0percent"
        }
    }

    func refresh() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else {
            percent = nil
            isCharging = false
            isPluggedIn = false
            return
        }

        for powerSource in sources {
            guard let description = IOPSGetPowerSourceDescription(info, powerSource)?.takeUnretainedValue()
                as? [String: Any],
                description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
            else { continue }

            if let current = description[kIOPSCurrentCapacityKey] as? Int,
               let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 {
                percent = min(100, max(0, Int((Double(current) / Double(maximum) * 100).rounded())))
            } else {
                percent = nil
            }
            isCharging = description[kIOPSIsChargingKey] as? Bool ?? false
            isPluggedIn = description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            return
        }
        percent = nil
        isCharging = false
        isPluggedIn = false
    }
}
