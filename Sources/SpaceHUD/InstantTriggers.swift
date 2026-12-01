import AppKit
import Darwin
import Foundation
import IOKit

private let isDebugLoggingEnabled = CommandLine.arguments.contains("--debug")

/// True when launched with --debug (lets callers skip building expensive log strings).
var hudDebugEnabled: Bool { isDebugLoggingEnabled }

/// --debug only. The message is an autoclosure so release builds never build the string (several calls sit on
/// the 0ms path). Lines come from the main thread, the cache queue and the multitouch thread, so writes go
/// through one serial queue and one file handle (the old open/append/close per line could interleave or
/// truncate the log when two threads created the file at once).
func hudLog(_ msg: @autoclosure () -> String) {
    guard isDebugLoggingEnabled else { return }
    let line = String(format: "[%.3f] ", Date().timeIntervalSince1970) + msg() + "\n"
    HUDDebugLog.queue.async { HUDDebugLog.write(line) }
}

private enum HUDDebugLog {
    static let queue = DispatchQueue(label: "com.bong.spacehud.debuglog")
    /// Per-user log (the old /tmp/spacehud-debug.log was a world-writable shared path).
    static let path: String = {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("SpaceHUD.log").path
    }()
    private static var handle: FileHandle?

    /// queue only.
    static func write(_ line: String) {
        guard let data = line.data(using: .utf8) else { return }
        if handle == nil {
            if !FileManager.default.fileExists(atPath: path) {
                FileManager.default.createFile(atPath: path, contents: nil)
            }
            handle = FileHandle(forWritingAtPath: path)
        }
        guard let fh = handle else { return }
        fh.seekToEndOfFile()
        fh.write(data)
    }
}

// MARK: - 1. Local UDP Listener (receives 0ms pings from Karabiner-Elements)

final class LocalUDPTrigger {
    private var source: DispatchSourceRead?
    private let port: UInt16

    init(port: UInt16 = 49271) {
        self.port = port
    }

    /// false when the port could not be opened (e.g. another SpaceHUD already listens): keyboard 0ms is off.
    @discardableResult
    func start(onCommand: @escaping (String) -> Void) -> Bool {
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return false }

        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindResult = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            hudLog("UDP bind failed errno=\(errno)")
            close(fd)
            return false
        }

        _ = fcntl(fd, F_SETFL, O_NONBLOCK)

        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: DispatchQueue.main)
        src.setEventHandler {
            var buf = [UInt8](repeating: 0, count: 32)
            let n = recv(fd, &buf, buf.count, 0)
            if n > 0, let cmd = String(bytes: buf[0..<n], encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines), !cmd.isEmpty {
                hudLog("UDP recv cmd=\(cmd)")
                onCommand(cmd)
            }
        }
        src.setCancelHandler {
            close(fd)
        }
        src.resume()
        source = src
        hudLog("UDP listening on 127.0.0.1:\(port)")
        return true
    }

    func stop() {
        source?.cancel()
        source = nil
    }
}

// MARK: - 2. Magic Trackpad 3/4-Finger Horizontal Swipe Detector (0ms, no permissions required)

private struct MTPoint {
    var x: Float
    var y: Float
}

private struct MTVector {
    var position: MTPoint
    var velocity: MTPoint
}

private struct MTTouch {
    var frame: Int32
    var timestamp: Double
    var identifier: Int32
    var state: Int32
    var fingerId: Int32
    var handId: Int32
    var normalized: MTVector
    var size: Float
    var zero1: Int32
    var angle: Float
    var majorAxis: Float
    var minorAxis: Float
    var mm: MTVector
    var zero2a: Int32
    var zero2b: Int32
    var unk2: Float
}

private typealias MTContactCallback = @convention(c) (
    UnsafeMutableRawPointer?,
    UnsafeMutableRawPointer?,
    Int32,
    Double,
    Int32
) -> Int32

private typealias MTDeviceCreateListFn = @convention(c) () -> Unmanaged<CFArray>?
private typealias MTRegisterCallbackFn = @convention(c) (UnsafeMutableRawPointer, MTContactCallback) -> Void
private typealias MTDeviceStartFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void
private typealias MTDeviceStopFn = @convention(c) (UnsafeMutableRawPointer) -> Void

final class TrackpadSwipeTrigger {
    static let shared = TrackpadSwipeTrigger()

    // Retain CFArray and dlopen handle for the lifetime of the app so devices are never deallocated!
    private var frameworkHandle: UnsafeMutableRawPointer?
    private var retainedDeviceList: CFArray?
    private var devices: [UnsafeMutableRawPointer] = []
    private var stopFn: MTDeviceStopFn?
    private var unregisterFn: MTRegisterCallbackFn?
    private var onSwipe: ((Int) -> Void)?
    private var onVerticalGesture: ((Bool) -> Void)?

    // Gesture state: written by the multitouch callback thread, reset from the main thread on stop/restart.
    // gestureLock guards it (and serialises frames if several trackpads deliver on different threads).
    private let gestureLock = NSLock()
    private var trackingActive = false
    private var triggeredForGesture = false
    private var lowFingerFrames = 0
    private var startX: Float = 0
    private var startY: Float = 0
    private var lastTriggerTime: Double = 0
    private var loggedFirstFrame = false

    // New-device watch (main thread)
    private var hotplugPort: IONotificationPortRef?
    private var hotplugIterator: io_iterator_t = 0
    private var hotplugWork: DispatchWorkItem?

    func start(onSwipe: @escaping (Int) -> Void, onVerticalGesture: @escaping (Bool) -> Void) {
        self.onSwipe = onSwipe
        self.onVerticalGesture = onVerticalGesture
        attachDevices()
        watchForNewDevices()
    }

    /// MTDeviceCreateList only lists the trackpads present at that moment. A trackpad that connects later
    /// (Bluetooth Magic Trackpad turned on after a login launch, a USB plug-in) used to get no 0ms swipes until
    /// the next wake. Watch IOKit for new multitouch devices and re-attach shortly after one appears.
    private func watchForNewDevices() {
        guard hotplugPort == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        IONotificationPortSetDispatchQueue(port, DispatchQueue.main)
        let callback: IOServiceMatchingCallback = { _, iterator in
            let fresh = TrackpadSwipeTrigger.drain(iterator)
            if fresh > 0 { TrackpadSwipeTrigger.shared.scheduleHotplugRestart(newDevices: fresh) }
        }
        var iterator: io_iterator_t = 0
        let kr = IOServiceAddMatchingNotification(
            port, kIOFirstMatchNotification, IOServiceMatching("AppleMultitouchDevice"), callback, nil, &iterator
        )
        guard kr == KERN_SUCCESS else {
            IONotificationPortDestroy(port)
            hudLog("MT hotplug watch failed kr=\(kr)")
            return
        }
        hotplugPort = port
        hotplugIterator = iterator
        // Draining arms the notification. These devices are already attached above.
        let existing = Self.drain(iterator)
        hudLog("MT hotplug watch on (existing devices=\(existing))")
    }

    private static func drain(_ iterator: io_iterator_t) -> Int {
        var n = 0
        var obj = IOIteratorNext(iterator)
        while obj != 0 {
            IOObjectRelease(obj)
            n += 1
            obj = IOIteratorNext(iterator)
        }
        return n
    }

    private func scheduleHotplugRestart(newDevices: Int) {
        hudLog("MT new device(s) matched: \(newDevices), re-attaching in 0.8s")
        hotplugWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.restart() }
        hotplugWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    /// Multitouch devices stop delivering frames after sleep or a Bluetooth trackpad reconnect;
    /// re-create the device list and re-register the callback.
    func restart() {
        guard onSwipe != nil else { return }
        stop()
        attachDevices()
        hudLog("MT devices re-attached")
    }

    private func attachDevices() {
        guard let handle = frameworkHandle ?? dlopen(
            "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
            RTLD_LAZY
        ) else {
            hudLog("MT dlopen failed")
            return
        }
        self.frameworkHandle = handle

        guard let createSym = dlsym(handle, "MTDeviceCreateList"),
              let regSym = dlsym(handle, "MTRegisterContactFrameCallback"),
              let startSym = dlsym(handle, "MTDeviceStart") else {
            hudLog("MT dlsym failed")
            return
        }

        let createList = unsafeBitCast(createSym, to: MTDeviceCreateListFn.self)
        let registerCB = unsafeBitCast(regSym, to: MTRegisterCallbackFn.self)
        let startDev = unsafeBitCast(startSym, to: MTDeviceStartFn.self)
        if let stopSym = dlsym(handle, "MTDeviceStop") {
            self.stopFn = unsafeBitCast(stopSym, to: MTDeviceStopFn.self)
        }
        if let unregSym = dlsym(handle, "MTUnregisterContactFrameCallback") {
            self.unregisterFn = unsafeBitCast(unregSym, to: MTRegisterCallbackFn.self)
        }

        guard let cfList = createList()?.takeRetainedValue() else {
            hudLog("MTDeviceCreateList returned nil")
            return
        }
        self.retainedDeviceList = cfList

        let count = CFArrayGetCount(cfList)
        hudLog("MT devices found: \(count)")
        for i in 0..<count {
            guard let ptr = CFArrayGetValueAtIndex(cfList, i) else { continue }
            let dev = UnsafeMutableRawPointer(mutating: ptr)
            registerCB(dev, trackpadFrameCallback)
            startDev(dev, 0)
            devices.append(dev)
        }
    }

    /// App quit: also drop the new-device watch.
    func shutdown() {
        hotplugWork?.cancel()
        if hotplugIterator != 0 { IOObjectRelease(hotplugIterator); hotplugIterator = 0 }
        if let port = hotplugPort { IONotificationPortDestroy(port); hotplugPort = nil }
        stop()
    }

    func stop() {
        // Unregister and stop every device first; only then drop the list that keeps the devices alive.
        for dev in devices {
            unregisterFn?(dev, trackpadFrameCallback)
            stopFn?(dev)
        }
        devices.removeAll()
        retainedDeviceList = nil

        // A re-attached device (wake, Bluetooth reconnect) can restart its timestamps from a smaller value.
        // A stale lastTriggerTime would then keep `timestamp - lastTriggerTime < 0.20` true and swallow every swipe.
        gestureLock.lock()
        trackingActive = false
        triggeredForGesture = false
        lowFingerFrames = 0
        lastTriggerTime = 0
        gestureLock.unlock()
    }

    fileprivate func handleFrame(touches: UnsafeMutablePointer<MTTouch>?, count: Int32, timestamp: Double) {
        guard let touches = touches, count >= 0, count <= 15 else { return }
        gestureLock.lock()
        defer { gestureLock.unlock() }
        if timestamp < lastTriggerTime { lastTriggerTime = 0 }  // clock restarted

        if !loggedFirstFrame && count > 0 {
            loggedFirstFrame = true
            let t0 = touches[0]
            hudLog("MT first frame: count=\(count) state=\(t0.state) x=\(t0.normalized.position.x) y=\(t0.normalized.position.y)")
        }

        var activeCount = 0
        var sumX: Float = 0
        var sumY: Float = 0
        for i in 0..<Int(count) {
            let t = touches[i]
            // Accept active touching/moving states (exclude lifting/ended states to prevent double-triggers)
            if t.state >= 2 && t.state <= 4 {
                let x = t.normalized.position.x
                let y = t.normalized.position.y
                if x.isFinite && y.isFinite && x >= 0 && x <= 1 && y >= 0 && y <= 1 {
                    sumX += x
                    sumY += y
                    activeCount += 1
                }
            }
        }

        if activeCount < 3 {
            lowFingerFrames += 1
            // Require 4 consecutive frames (~35ms) below 3 fingers before resetting gesture
            if lowFingerFrames >= 4 {
                trackingActive = false
                triggeredForGesture = false
            }
            return
        }
        lowFingerFrames = 0

        let avgX = sumX / Float(activeCount)
        let avgY = sumY / Float(activeCount)

        if !trackingActive {
            trackingActive = true
            triggeredForGesture = false
            startX = avgX
            startY = avgY
            return
        }

        if triggeredForGesture { return }
        if timestamp - lastTriggerTime < 0.20 { return }

        let dx = avgX - startX
        let dy = avgY - startY

        // 1) Vertical 3/4-finger swipe (dy > 0 = swipe UP to open Mission Control, dy < 0 = swipe DOWN to close)
        if abs(dy) >= 0.024 && abs(dy) > abs(dx) * 1.15 {
            triggeredForGesture = true
            lastTriggerTime = timestamp
            let isUp = (dy > 0)
            hudLog("MT vertical gesture (isUp=\(isUp)): fingers=\(activeCount) dx=\(String(format: "%.3f", dx)) dy=\(String(format: "%.3f", dy))")
            DispatchQueue.main.async { [weak self] in
                self?.onVerticalGesture?(isUp)
            }
            return
        }

        // 2) Horizontal 3/4-finger swipe -> instant Space switch HUD
        if abs(dx) >= 0.025 && abs(dx) > abs(dy) * 1.3 {
            triggeredForGesture = true
            lastTriggerTime = timestamp

            let natural = UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true
            let delta: Int
            if natural {
                delta = (dx < 0) ? 1 : -1
            } else {
                delta = (dx < 0) ? -1 : 1
            }

            hudLog("MT swipe detected: fingers=\(activeCount) dx=\(String(format: "%.3f", dx)) dy=\(String(format: "%.3f", dy)) delta=\(delta)")
            DispatchQueue.main.async { [weak self] in
                self?.onSwipe?(delta)
            }
        }
    }
}

private let trackpadFrameCallback: MTContactCallback = { _, rawTouches, count, timestamp, _ in
    let typed = rawTouches?.assumingMemoryBound(to: MTTouch.self)
    TrackpadSwipeTrigger.shared.handleFrame(touches: typed, count: count, timestamp: timestamp)
    return 0
}
