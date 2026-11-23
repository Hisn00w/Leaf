import AppKit
import Foundation
import IOKit

/// Serializes HID queries and retries devices that need time to wake up. A
/// transient empty response does not erase the previous successful reading.
@MainActor
final class AccessoryBatteryPoller {
    static let refreshInterval: TimeInterval = 10 * 60
    struct Snapshot {
        var readings: [AccessoryBattery]
        var isReading: Bool
    }

    private let read: @Sendable () async -> [AccessoryBattery]
    private let retryDelays: [UInt64]
    private let onUpdate: (Snapshot) -> Void
    private var task: Task<Void, Never>?
    private var generation = UUID()
    private var pendingRefresh = false
    private var lastCompletion: Date?
    private(set) var snapshot = Snapshot(readings: [], isReading: false)

    init(retryDelays: [UInt64] = [1_000_000_000, 3_000_000_000, 6_000_000_000],
         read: @escaping @Sendable () async -> [AccessoryBattery] = {
             await Task.detached(priority: .utility) { AccessoryBatteryReader.read() }.value
         }, onUpdate: @escaping (Snapshot) -> Void) {
        self.retryDelays = retryDelays
        self.read = read
        self.onUpdate = onUpdate
    }

    func refreshIfNeeded() {
        guard task == nil else { return }
        let freshness = snapshot.readings.isEmpty ? 2.0 : Self.refreshInterval
        if let lastCompletion, Date().timeIntervalSince(lastCompletion) < freshness { return }
        refresh()
    }

    func refresh(force: Bool = true) {
        guard task == nil else {
            if force { pendingRefresh = true }
            return
        }
        let id = UUID()
        generation = id
        snapshot.isReading = true
        onUpdate(snapshot)
        task = Task { [weak self] in
            guard let self else { return }
            for attempt in 0...self.retryDelays.count {
                let readings = await self.read()
                guard !Task.isCancelled, self.generation == id else { return }
                if !readings.isEmpty {
                    self.snapshot.readings = readings
                    break
                }
                if attempt == self.retryDelays.count {
                    // A disconnected device is removed after the bounded retry
                    // window, rather than preserving a stale percentage forever.
                    self.snapshot.readings = []
                    break
                }
                do { try await Task.sleep(nanoseconds: self.retryDelays[attempt]) }
                catch { return }
            }
            self.snapshot.isReading = false
            self.lastCompletion = Date()
            self.onUpdate(self.snapshot)
            self.task = nil
            if self.pendingRefresh {
                self.pendingRefresh = false
                self.refresh(force: false)
            }
        }
    }

    func cancel() {
        generation = UUID()
        task?.cancel()
        task = nil
        pendingRefresh = false
        snapshot.isReading = false
    }

    func waitUntilIdle() async {
        while let task { await task.value }
    }
}

/// IOKit notifications also cover 2.4 GHz USB receivers, which do not publish
/// Bluetooth connection events. Wake notifications cover sleeping peripherals.
@MainActor
final class AccessoryBatteryConnectionObserver {
    private var port: IONotificationPortRef?
    private var source: CFRunLoopSource?
    private var added: io_iterator_t = 0
    private var removed: io_iterator_t = 0
    private var wakeObserver: NSObjectProtocol?
    private let onChange: () -> Void

    init(onChange: @escaping () -> Void) { self.onChange = onChange }

    func start() {
        guard port == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.onChange() }
            }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        let source = IONotificationPortGetRunLoopSource(port).takeUnretainedValue()
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOServiceMatchingCallback = { context, iterator in
            var changed = false
            var service = IOIteratorNext(iterator)
            while service != IO_OBJECT_NULL {
                changed = true
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            guard changed, let context else { return }
            let observer = Unmanaged<AccessoryBatteryConnectionObserver>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor [weak observer] in observer?.onChange() }
        }
        if IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, IOServiceMatching("IOHIDDevice"), callback, context, &added) == KERN_SUCCESS {
            drain(added)
        }
        if IOServiceAddMatchingNotification(port, kIOTerminatedNotification, IOServiceMatching("IOHIDDevice"), callback, context, &removed) == KERN_SUCCESS {
            drain(removed)
        }
    }

    private func drain(_ iterator: io_iterator_t) {
        var service = IOIteratorNext(iterator)
        while service != IO_OBJECT_NULL {
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
    }

    deinit {
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if added != 0 { IOObjectRelease(added) }
        if removed != 0 { IOObjectRelease(removed) }
        if let port { IONotificationPortDestroy(port) }
    }
}
