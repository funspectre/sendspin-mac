import Foundation

// The messages of this Mac's client side: a Sendspin client with the `source@v1` and `player@v1`
// roles (messaging.md, pairing.md, roles/source/v1.md, roles/player/v1.md). Decoders ignore unknown fields.

// MARK: - Handshake (cleartext)

struct ClientInitMessage: Encodable {
    var clientID: String
    var version = 1
    var suite: String

    enum CodingKeys: String, CodingKey {
        case version, suite
        case clientID = "client_id"
    }
}

struct ServerInitMessage: Decodable {
    var serverID: String
    var version: Int

    enum CodingKeys: String, CodingKey {
        case version
        case serverID = "server_id"
    }
}

/// The payload of Noise message 1: which PSK the server mixes in.
struct NoiseMessage1Received: Decodable {
    var pskID: String
    var pskCategory: String

    enum CodingKeys: String, CodingKey {
        case pskID = "psk_id"
        case pskCategory = "psk_category"
    }
}

// MARK: - Server -> client

struct ServerHelloReceived: Decodable {
    struct SourceSupport: Decodable {
        var supportedCodecs: [String]

        enum CodingKeys: String, CodingKey {
            case supportedCodecs = "supported_codecs"
        }
    }

    var name: String
    var sourceSupport: SourceSupport?

    enum CodingKeys: String, CodingKey {
        case name
        case sourceSupport = "source@v1_support"
    }
}

struct ServerActivateReceived: Decodable {
    struct Pairing: Decodable {
        var method: String
        /// The dynamic code's emission format: "digits" or "qr_code".
        var format: String?
    }

    var activities: [String]
    var activeRoles: [String]?
    var pairing: Pairing?

    enum CodingKeys: String, CodingKey {
        case activities, pairing
        case activeRoles = "active_roles"
    }
}

struct ServerTimeReceived: Decodable {
    var clientTransmitted: Int64
    var serverReceived: Int64
    var serverTransmitted: Int64

    enum CodingKeys: String, CodingKey {
        case clientTransmitted = "client_transmitted"
        case serverReceived = "server_received"
        case serverTransmitted = "server_transmitted"
    }
}

struct ServerCommandReceived: Decodable {
    struct Source: Decodable {
        var command: String
    }

    struct Player: Decodable {
        var command: String
        var volume: Int?
        var mute: Bool?
    }

    var source: Source?
    var player: Player?
}

struct StreamStartReceived: Decodable {
    struct Player: Decodable {
        var codec: String
        var channels: Int
        var sampleRate: Int
        var bitDepth: Int
        var codecHeader: String?

        enum CodingKeys: String, CodingKey {
            case codec, channels
            case sampleRate = "sample_rate"
            case bitDepth = "bit_depth"
            case codecHeader = "codec_header"
        }

        var format: SourceFormat {
            SourceFormat(codec: codec, channels: channels, sampleRate: sampleRate, bitDepth: bitDepth,
                         codecHeader: codecHeader.flatMap { Data(base64Encoded: $0) })
        }
    }

    var player: Player?
}

// Each role's part is a type of its own, decoded only while the role is active: an inactive
// role's object is left unvalidated (messaging.md, server/activate).

/// stream/start for the artwork role.
struct ArtworkStartReceived: Decodable {
    struct Artwork: Decodable {
        struct Channel: Decodable, Equatable {
            var source: String
            var format: String?
            var width: Int?
            var height: Int?
        }

        var channels: [Channel]
    }

    var artwork: Artwork?
}

/// server/state for the metadata role: the group's track.
struct MetadataStateReceived: Decodable {
    var metadata: MetadataReceived?
}

/// server/state for the controller role: what the group can be told.
struct ControllerStateReceived: Decodable {
    struct Controller: Decodable {
        var supportedCommands: [String]
        var seekMaxMs: Int?

        enum CodingKeys: String, CodingKey {
            case supportedCommands = "supported_commands"
            case seekMaxMs = "seek_max_ms"
        }
    }

    var controller: Controller?
}

struct MetadataReceived: Decodable, Equatable {
    struct Progress: Decodable, Equatable {
        var trackProgress: Int
        /// 0 when unknown.
        var trackDuration: Int
        /// Times 1000; 0 is paused.
        var playbackSpeed: Int

        enum CodingKeys: String, CodingKey {
            case trackProgress = "track_progress"
            case trackDuration = "track_duration"
            case playbackSpeed = "playback_speed"
        }
    }

    var timestamp: Int64
    var title: String?
    var artist: String?
    var album: String?
    var progress: Progress?
}

struct ClientCommandMessage: Encodable {
    struct Controller: Encodable {
        var command: String
        var positionMs: Int?

        enum CodingKeys: String, CodingKey {
            case command
            case positionMs = "position_ms"
        }
    }

    var controller: Controller

    init(_ command: NowPlaying.Command, positionMs: Int? = nil) {
        controller = Controller(command: command.rawValue, positionMs: positionMs)
    }
}

/// stream/clear and stream/end: the roles they're for, all of them when it lists none.
struct StreamRolesReceived: Decodable {
    var roles: [String]?
    /// stream/clear only: clear what's due from then on.
    var fromTimestamp: Int64?

    var includesPlayer: Bool { roles?.contains("player") ?? true }
    var includesArtwork: Bool { roles?.contains("artwork") ?? true }

    enum CodingKeys: String, CodingKey {
        case roles
        case fromTimestamp = "from_timestamp"
    }
}

struct PairAbortMessage: Codable {
    var reason: String
}

// Dynamic Pairing Code flow (pairing.md, Messages). Binary values are base64url.

struct ServerPairInitReceived: Codable {
    /// In the first round only.
    var nonceA: String?

    enum CodingKeys: String, CodingKey {
        case nonceA = "nonce_A"
    }
}

struct ServerPairAuthReceived: Codable {
    /// The server's CPace share `Ya`.
    var pakeMsg1: String

    enum CodingKeys: String, CodingKey {
        case pakeMsg1 = "pake_msg_1"
    }
}

struct ServerPairConfirmReceived: Codable {
    /// The server's confirmation tag `Ta`.
    var serverKC: String

    enum CodingKeys: String, CodingKey {
        case serverKC = "server_kc"
    }
}

// MARK: - Client -> server

struct ClientHelloMessage: Encodable {
    struct SourceSupport: Encodable {
        struct Features: Encodable {
            var lineSense = true

            enum CodingKeys: String, CodingKey {
                case lineSense = "line_sense"
            }
        }

        var features = Features()
    }

    struct PlayerSupport: Encodable {
        struct Format: Encodable {
            var codec: String
            var channels: Int
            var sampleRate: Int
            var bitDepth: Int

            enum CodingKeys: String, CodingKey {
                case codec, channels
                case sampleRate = "sample_rate"
                case bitDepth = "bit_depth"
            }
        }

        var supportedFormats = PlayerStream.supportedFormats.map {
            Format(codec: $0.codec, channels: $0.channels, sampleRate: $0.sampleRate, bitDepth: $0.bitDepth)
        }
        var bufferCapacity = PlayerStream.bufferCapacity

        enum CodingKeys: String, CodingKey {
            case supportedFormats = "supported_formats"
            case bufferCapacity = "buffer_capacity"
        }
    }

    /// The pairing PSK: every client implements it, for automated pairing between systems.
    /// No `locations`: the app shows the token nowhere (implementation guide).
    struct PairMethodDescriptor: Encodable {}

    /// The code is shown on this Mac's screen, as six digits.
    struct DynamicCodeDescriptor: Encodable {
        var outChannels = ["display"]
        var formats = ["digits"]

        enum CodingKeys: String, CodingKey {
            case formats
            case outChannels = "out_channels"
        }
    }

    struct PairMethods: Encodable {
        var pairingPSK = PairMethodDescriptor()
        var dynamicPairingCode = DynamicCodeDescriptor()

        enum CodingKeys: String, CodingKey {
            case pairingPSK = "pairing_psk"
            case dynamicPairingCode = "dynamic_pairing_code"
        }
    }

    struct UnpairedAccess: Encodable {
        var enabled: Bool
    }

    var name: String
    var deviceInfo: DeviceInfoMessage
    var supportedRoles = ["player@v1", "source@v1", "metadata@v1", "artwork@v1", "controller@v1"]
    var playerSupport = PlayerSupport()
    var sourceSupport = SourceSupport()
    var supportedPairMethods = PairMethods()
    var unpairedAccess = UnpairedAccess(enabled: false)

    enum CodingKeys: String, CodingKey {
        case name
        case deviceInfo = "device_info"
        case supportedRoles = "supported_roles"
        case playerSupport = "player@v1_support"
        case sourceSupport = "source@v1_support"
        case supportedPairMethods = "supported_pair_methods"
        case unpairedAccess = "unpaired_access"
    }
}

struct DeviceInfoMessage: Encodable {
    var productName: String
    var manufacturer: String
    var softwareVersion: String

    enum CodingKeys: String, CodingKey {
        case manufacturer
        case productName = "product_name"
        case softwareVersion = "software_version"
    }
}

struct ClientTimeMessage: Encodable {
    var clientTransmitted: Int64

    enum CodingKeys: String, CodingKey {
        case clientTransmitted = "client_transmitted"
    }
}

struct ClientStateMessage: Encodable, Equatable {
    struct Source: Encodable, Equatable {
        /// "present" or "absent" (line sensing).
        var signal: String
    }

    struct Player: Encodable, Equatable {
        /// Absent when the output has no volume of its own to set.
        var volume: Int?
        var muted: Bool
        var outputDelayMs = 0
        var requiredLeadTimeMs: Int
        var minBufferMs: Int
        var supportedCommands: [String]

        enum CodingKeys: String, CodingKey {
            case volume, muted
            case outputDelayMs = "output_delay_ms"
            case requiredLeadTimeMs = "required_lead_time_ms"
            case minBufferMs = "min_buffer_ms"
            case supportedCommands = "supported_commands"
        }
    }

    struct Artwork: Encodable, Equatable {
        struct Channel: Encodable, Equatable {
            var source = "album"
            var format = "jpeg"
            var width = 512
            var height = 512
        }

        var channels = [Channel()]
    }

    var available: Bool
    var source: Source?
    var player: Player?
    var artwork: Artwork?
}

struct ClientStreamStartMessage: Encodable {
    struct Source: Encodable {
        var codec: String
        var channels: Int
        var sampleRate: Int
        var bitDepth: Int
        var codecHeader: String?

        enum CodingKeys: String, CodingKey {
            case codec, channels
            case sampleRate = "sample_rate"
            case bitDepth = "bit_depth"
            case codecHeader = "codec_header"
        }
    }

    var source: Source
}

struct ClientPairInitMessage: Codable {
    var pairingIndex: Int
    /// The commitment to nonce_B, in the Dynamic Pairing Code flow.
    var commitB: String?

    enum CodingKeys: String, CodingKey {
        case pairingIndex = "pairing_index"
        case commitB = "commit_B"
    }
}

struct ClientPairAuthMessage: Codable {
    /// This Mac's CPace share `Yb`.
    var pakeMsg2: String

    enum CodingKeys: String, CodingKey {
        case pakeMsg2 = "pake_msg_2"
    }
}

struct ClientPairConfirmMessage: Codable {
    /// This Mac's confirmation tag `Tb`.
    var clientKC: String
    /// In the Dynamic Pairing Code flow only.
    var wrappedNonceB: String?

    enum CodingKeys: String, CodingKey {
        case clientKC = "client_kc"
        case wrappedNonceB = "wrapped_nonce_B"
    }
}

struct ClientPairPendingMessage: Codable {
    var pairingIndex: Int
    var message: String?

    enum CodingKeys: String, CodingKey {
        case message
        case pairingIndex = "pairing_index"
    }
}

/// The new long-term PSK: plain in the Pairing PSK flow, wrapped in the code flows.
struct ClientPairFinalizeMessage: Codable {
    /// base64url, 43 characters.
    var longTermPSK: String?
    /// base64url, 64 characters.
    var wrappedPSK: String?

    enum CodingKeys: String, CodingKey {
        case longTermPSK = "long_term_psk"
        case wrappedPSK = "wrapped_psk"
    }
}

struct ClientGoodbyeMessage: Encodable {
    var reason: String
}

struct EmptyPayload: Codable {}

/// Binary message type of source audio chunks (roles/source/v1.md).
enum SourceAudioChunk {
    static let messageType: UInt8 = 12

    /// What follows the type byte: the capture time of the first sample in the server's
    /// clock (big-endian µs), then the encoded audio.
    static func body(timestampUs: Int64, payload: Data) -> Data {
        var body = Data(capacity: 8 + payload.count)
        withUnsafeBytes(of: timestampUs.bigEndian) { body.append(contentsOf: $0) }
        body.append(payload)
        return body
    }
}
