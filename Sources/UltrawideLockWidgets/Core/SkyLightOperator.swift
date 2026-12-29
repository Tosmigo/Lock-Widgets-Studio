import AppKit
import Darwin
import Foundation

/// SkyLight space absolute levels (from Apple's private SkyLight.framework).
enum SkyLightSpaceLevel: Int32 {
    case defaultLevel = 0
    case setupAssistant = 100
    case securityAgent = 200
    case screenLock = 300
    case notificationCenterAtScreenLock = 400
    case bootProgress = 500
    case voiceOver = 600
}

/// Manages a dedicated SkyLight virtual Space pinned at absolute level 400
/// (`kSLSSpaceAbsoluteLevelNotificationCenterAtScreenLock`) so assigned windows
/// remain visible on the macOS Lock Screen and Screen Saver.
final class SkyLightOperator {
    static let shared = SkyLightOperator()

    private typealias F_SLSMainConnectionID = @convention(c) () -> Int32
    private typealias F_SLSSpaceCreate = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias F_SLSSpaceSetAbsoluteLevel = @convention(c) (Int32, Int32, Int32) -> Void
    private typealias F_SLSSpaceGetAbsoluteLevel = @convention(c) (Int32, Int32) -> Int32
    private typealias F_SLSShowSpaces = @convention(c) (Int32, CFArray) -> Void
    private typealias F_SLSHideSpaces = @convention(c) (Int32, CFArray) -> Void
    private typealias F_SLSSpaceAddWindowsAndRemoveFromSpaces = @convention(c) (Int32, Int32, CFArray, Int32) -> Void
    private typealias F_SLSSpaceDestroy = @convention(c) (Int32, Int32) -> Void

    private var fnMainConnectionID: F_SLSMainConnectionID?
    private var fnSpaceCreate: F_SLSSpaceCreate?
    private var fnSpaceSetAbsoluteLevel: F_SLSSpaceSetAbsoluteLevel?
    private var fnSpaceGetAbsoluteLevel: F_SLSSpaceGetAbsoluteLevel?
    private var fnShowSpaces: F_SLSShowSpaces?
    private var fnHideSpaces: F_SLSHideSpaces?
    private var fnAddWindowsAndRemove: F_SLSSpaceAddWindowsAndRemoveFromSpaces?
    private var fnSpaceDestroy: F_SLSSpaceDestroy?

    private(set) var isAvailable: Bool = false
    private(set) var connectionID: Int32 = 0
    private(set) var spaceID: Int32 = 0
    private(set) var verifiedLevel: Int32 = 0
    private(set) var isSpaceVisible: Bool = false
    private var delegatedWindowNumbers: Set<Int> = []

    private init() {
        let paths = [
            "/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight",
            "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
        ]

        var handle: UnsafeMutableRawPointer?
        for path in paths {
            if let h = dlopen(path, RTLD_NOW) {
                handle = h
                break
            }
        }

        guard let h = handle else {
            NSLog("[SkyLightOperator] Failed to dlopen SkyLight.framework")
            return
        }

        func load<T>(_ symbol: String, as type: T.Type) -> T? {
            guard let sym = dlsym(h, symbol) else {
                NSLog("[SkyLightOperator] Missing symbol: %@", symbol)
                return nil
            }
            return unsafeBitCast(sym, to: type)
        }

        fnMainConnectionID = load("SLSMainConnectionID", as: F_SLSMainConnectionID.self)
        fnSpaceCreate = load("SLSSpaceCreate", as: F_SLSSpaceCreate.self)
        fnSpaceSetAbsoluteLevel = load("SLSSpaceSetAbsoluteLevel", as: F_SLSSpaceSetAbsoluteLevel.self)
        fnSpaceGetAbsoluteLevel = load("SLSSpaceGetAbsoluteLevel", as: F_SLSSpaceGetAbsoluteLevel.self)
        fnShowSpaces = load("SLSShowSpaces", as: F_SLSShowSpaces.self)
        fnHideSpaces = load("SLSHideSpaces", as: F_SLSHideSpaces.self)
        fnAddWindowsAndRemove = load("SLSSpaceAddWindowsAndRemoveFromSpaces", as: F_SLSSpaceAddWindowsAndRemoveFromSpaces.self)
        fnSpaceDestroy = load("SLSSpaceDestroy", as: F_SLSSpaceDestroy.self)

        guard let getCID = fnMainConnectionID,
              let createSpace = fnSpaceCreate,
              let setLevel = fnSpaceSetAbsoluteLevel,
              fnShowSpaces != nil,
              fnAddWindowsAndRemove != nil
        else { return }

        let targetLevel = SkyLightSpaceLevel.notificationCenterAtScreenLock.rawValue
        connectionID = getCID()
        spaceID = createSpace(connectionID, 1, 0)
        setLevel(connectionID, spaceID, targetLevel)

        if let getLevel = fnSpaceGetAbsoluteLevel {
            verifiedLevel = getLevel(connectionID, spaceID)
        } else {
            verifiedLevel = targetLevel
        }

        isAvailable = (spaceID != 0 && verifiedLevel == targetLevel)
        NSLog("[SkyLightOperator] Initialized cid=%d space=%d verifiedLevel=%d available=%d",
              connectionID, spaceID, verifiedLevel, isAvailable ? 1 : 0)

        hideSpace()
    }

    @discardableResult
    func delegateWindow(_ window: NSWindow) -> Bool {
        guard isAvailable,
              let addFn = fnAddWindowsAndRemove,
              let setLevel = fnSpaceSetAbsoluteLevel
        else { return false }

        let num = window.windowNumber
        guard num > 0 else { return false }

        setLevel(connectionID, spaceID, SkyLightSpaceLevel.notificationCenterAtScreenLock.rawValue)
        let windowNumbers: CFArray = [NSNumber(value: num)] as CFArray
        addFn(connectionID, spaceID, windowNumbers, 7)
        delegatedWindowNumbers.insert(num)
        return true
    }

    func forgetWindow(_ window: NSWindow) {
        delegatedWindowNumbers.remove(window.windowNumber)
    }

    func showSpace() {
        guard isAvailable, let showFn = fnShowSpaces, let setLevel = fnSpaceSetAbsoluteLevel else { return }
        setLevel(connectionID, spaceID, SkyLightSpaceLevel.notificationCenterAtScreenLock.rawValue)
        let spaces: CFArray = [NSNumber(value: spaceID)] as CFArray
        showFn(connectionID, spaces)
        isSpaceVisible = true
    }

    func hideSpace() {
        guard isAvailable, let hideFn = fnHideSpaces else { return }
        let spaces: CFArray = [NSNumber(value: spaceID)] as CFArray
        hideFn(connectionID, spaces)
        isSpaceVisible = false
    }

    func ensureDelegated(_ window: NSWindow) {
        if window.windowNumber > 0 && !delegatedWindowNumbers.contains(window.windowNumber) {
            delegateWindow(window)
        }
    }

    func destroySpace() {
        guard spaceID != 0, let destroyFn = fnSpaceDestroy else { return }
        hideSpace()
        destroyFn(connectionID, spaceID)
        NSLog("[SkyLightOperator] Destroyed space=%d", spaceID)
        spaceID = 0
        isAvailable = false
    }
}
