import Foundation

/// Sends transport commands through the private MediaRemote framework.
/// Sending commands still works for unentitled apps on macOS 15.4+; only *reading* is restricted.
enum MediaRemoteCommands {
    enum Command: UInt32 {
        case play = 0
        case pause = 1
        case togglePlayPause = 2
        case nextTrack = 4
        case previousTrack = 5
    }

    private typealias SendCommandFn = @convention(c) (UInt32, CFDictionary?) -> UInt8
    private typealias SetElapsedFn = @convention(c) (Double) -> Void

    private static let bundle: CFBundle? = CFBundleCreate(
        kCFAllocatorDefault,
        URL(fileURLWithPath: "/System/Library/PrivateFrameworks/MediaRemote.framework") as CFURL
    )

    private static let sendCommandFn: SendCommandFn? = {
        guard let bundle, let pointer = CFBundleGetFunctionPointerForName(bundle, "MRMediaRemoteSendCommand" as CFString) else { return nil }
        return unsafeBitCast(pointer, to: SendCommandFn.self)
    }()

    private static let setElapsedFn: SetElapsedFn? = {
        guard let bundle, let pointer = CFBundleGetFunctionPointerForName(bundle, "MRMediaRemoteSetElapsedTime" as CFString) else { return nil }
        return unsafeBitCast(pointer, to: SetElapsedFn.self)
    }()

    static var isAvailable: Bool { sendCommandFn != nil }

    @discardableResult
    static func send(_ command: Command) -> Bool {
        guard let sendCommandFn else { return false }
        return sendCommandFn(command.rawValue, nil) != 0
    }

    @discardableResult
    static func seek(to seconds: Double) -> Bool {
        guard let setElapsedFn else { return false }
        setElapsedFn(seconds)
        return true
    }
}
