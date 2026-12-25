import CoreAudio
import Testing
@testable import SendspinAudio

struct PlayerOutputOptionTests {
    private static func option(_ uid: String, _ name: String, _ transport: UInt32) -> PlayerOutputOption {
        PlayerOutputOption(uid: uid, name: name, transportType: transport)
    }

    private static let speakers = option("speakers", "MacBook Pro Speakers", kAudioDeviceTransportTypeBuiltIn)
    private static let bluetooth = option("bt", "FiiO BTR5", kAudioDeviceTransportTypeBluetooth)
    private static let usb = option("usb", "FiiO BTR5 ", kAudioDeviceTransportTypeUSB)

    @Test func aNameOfItsOwnStaysAsItIs() {
        #expect(PlayerOutputOption.labels([Self.speakers, Self.bluetooth]) == ["speakers": "MacBook Pro Speakers", "bt": "FiiO BTR5"])
    }

    /// A DAC on Bluetooth and on USB at once has one name, but for a space.
    @Test func sameNamesSayHowTheyConnect() {
        #expect(PlayerOutputOption.labels([Self.speakers, Self.bluetooth, Self.usb])
            == ["speakers": "MacBook Pro Speakers", "bt": "FiiO BTR5 (Bluetooth)", "usb": "FiiO BTR5 (USB)"])
    }

    /// Playing a server's audio into Sendspin would send it out again: this app's device, and
    /// the one of releases before it.
    @Test func neverOffersASendspinDevice() {
        #expect(!PlayerOutputOption.isOffered(uid: AudioDevice.sendspinUID, isHidden: false, canBeDefault: true))
        #expect(!PlayerOutputOption.isOffered(uid: "eu.vooijs.MacOSAudioForSendspin.device", isHidden: false, canBeDefault: true))
        #expect(PlayerOutputOption.isOffered(uid: "speakers", isHidden: false, canBeDefault: true))
    }

    @Test func leavesOutWhatTheSoundMenuDoes() {
        #expect(!PlayerOutputOption.isOffered(uid: "zoom", isHidden: false, canBeDefault: false))
        #expect(!PlayerOutputOption.isOffered(uid: "aggregate", isHidden: true, canBeDefault: true))
    }
}
