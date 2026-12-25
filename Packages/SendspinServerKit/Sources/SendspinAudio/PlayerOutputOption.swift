import CoreAudio
import Foundation

/// An output of this Mac that a server's audio can play on, for the user to choose.
public struct PlayerOutputOption: Sendable, Equatable {
    public let uid: String
    public let name: String
    public let transportType: UInt32?

    public init(uid: String, name: String, transportType: UInt32?) {
        self.uid = uid
        self.name = name
        self.transportType = transportType
    }

    /// Those the Sound menu lists too, but for Sendspin's own device: a server's audio played
    /// into it would go out again. Releases up to 0.10.1 had it under another UID.
    static func isOffered(uid: String, isHidden: Bool, canBeDefault: Bool) -> Bool {
        canBeDefault && !isHidden && uid != AudioDevice.sendspinUID && !uid.hasPrefix("eu.vooijs.MacOSAudioForSendspin")
    }

    /// By UID: the names, those that are the same with how the device connects.
    public static func labels(_ options: [PlayerOutputOption]) -> [String: String] {
        let names = options.map { $0.name.trimmingCharacters(in: .whitespaces) }
        let labels = zip(options, names).map { option, name in
            let isShared = names.filter { $0 == name }.count > 1
            return (option.uid, isShared ? option.connection.map { "\(name) (\($0))" } ?? name : name)
        }
        return Dictionary(labels) { first, _ in first }
    }

    private var connection: String? {
        switch transportType {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: "Bluetooth"
        case kAudioDeviceTransportTypeUSB: "USB"
        case kAudioDeviceTransportTypeAirPlay: "AirPlay"
        case kAudioDeviceTransportTypeHDMI: "HDMI"
        case kAudioDeviceTransportTypeDisplayPort: "DisplayPort"
        case kAudioDeviceTransportTypeThunderbolt: "Thunderbolt"
        case kAudioDeviceTransportTypeBuiltIn: "Built-in"
        case kAudioDeviceTransportTypeVirtual: "Virtual"
        case kAudioDeviceTransportTypeAggregate: "Aggregate"
        default: nil
        }
    }
}

extension AudioDevice {
    /// The outputs a server's audio can play on.
    public static func playerOutputs() -> [AudioDevice] {
        all().filter { device in
            guard device.channelCount(scope: kAudioObjectPropertyScopeOutput) > 0, let uid = device.uid else { return false }
            return PlayerOutputOption.isOffered(
                uid: uid,
                isHidden: device.scalar(kAudioDevicePropertyIsHidden, kAudioObjectPropertyScopeGlobal, as: UInt32.self) == 1,
                canBeDefault: device.scalar(kAudioDevicePropertyDeviceCanBeDefaultDevice,
                                            kAudioObjectPropertyScopeOutput, as: UInt32.self) == 1)
        }
    }
}
