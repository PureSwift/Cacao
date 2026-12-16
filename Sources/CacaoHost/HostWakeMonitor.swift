//
//  HostWakeMonitor.swift
//  CacaoHost
//
//  Created by Alsey Coleman Miller on 12/16/26.
//

#if os(Linux)
import Foundation
import Glibc

/// Watches, on a thread of its own, for work the loop wakes for that SDL
/// doesn't see: blocks and tasks for the main queue, and file descriptors
/// clients add. SDL wakes only for its own events, so without this the
/// loop would have to wake every so often to look.
final class HostWakeMonitor: @unchecked Sendable {

    /// The shortest time between wakes, in seconds: what isn't read when
    /// the loop goes around, or work that makes more work for the main
    /// queue each time, wakes it no more often than a frame.
    static let shortestInterval = 1.0 / 60

    /// Written to by the loop's thread: a byte to look again at what's
    /// watched, or to stop.
    private let control: (read: Int32, write: Int32)

    private let lock = NSLock()

    /// What's watched, besides `control`.
    private var watched: [Int32] = []

    private var isStopping = false

    private let onWake: @Sendable () -> Void

    private let stopped = DispatchSemaphore(value: 0)

    /// Starts watching, calling `onWake` from the monitor's thread when any
    /// of what it watches can be read; with `watchesMainQueue`, the main
    /// queue among them.
    init?(watchesMainQueue: Bool = true, onWake: @escaping @Sendable () -> Void) {
        var ends: [Int32] = [0, 0]
        guard pipe(&ends) == 0 else { return nil }
        for end in ends {
            _ = fcntl(end, F_SETFD, FD_CLOEXEC)
            _ = fcntl(end, F_SETFL, fcntl(end, F_GETFL) | O_NONBLOCK)
        }
        control = (ends[0], ends[1])
        self.onWake = onWake
        if watchesMainQueue, let handle = Self.mainQueueHandle() {
            watched.append(handle)
        }
        let thread = Thread { [self] in
            run()
        }
        thread.name = "Cacao wake monitor"
        thread.start()
    }

    /// Watches a file descriptor too: while it can be read, the monitor
    /// wakes the loop. It's never read here.
    func add(_ fileDescriptor: Int32) {
        lock.withLock {
            if !watched.contains(fileDescriptor) {
                watched.append(fileDescriptor)
            }
        }
        var byte: UInt8 = 0x72
        _ = write(control.write, &byte, 1)
    }

    /// Stops watching, and waits for the thread to end.
    func stop() {
        let wasStopping = lock.withLock {
            defer { isStopping = true }
            return isStopping
        }
        guard !wasStopping else { return }
        var byte: UInt8 = 0x73
        _ = write(control.write, &byte, 1)
        // The pipe stays open if the thread never ended, as it might still
        // use it.
        guard stopped.wait(timeout: .now() + 1) == .success else { return }
        close(control.read)
        close(control.write)
    }

    private func run() {
        defer { stopped.signal() }
        var descriptors: [pollfd] = []
        while true {
            let (watched, isStopping) = lock.withLock { (self.watched, self.isStopping) }
            if isStopping { return }
            descriptors = [pollfd(fd: control.read, events: Int16(POLLIN), revents: 0)]
                + watched.map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
            let count = poll(&descriptors, nfds_t(descriptors.count), -1)
            if count < 0 {
                if errno == EINTR { continue }
                return
            }
            if descriptors[0].revents != 0 {
                // Emptied: what it says is read from the state.
                var bytes = [UInt8](repeating: 0, count: 64)
                while read(control.read, &bytes, bytes.count) > 0 { }
            }
            // A descriptor closed under the monitor is let go of.
            let closed = descriptors.dropFirst().filter { $0.revents & Int16(POLLNVAL) != 0 }.map(\.fd)
            if !closed.isEmpty {
                lock.withLock { self.watched.removeAll(where: closed.contains) }
            }
            guard descriptors.dropFirst().contains(where: { $0.revents & Int16(POLLIN | POLLHUP | POLLERR) != 0 }) else {
                continue
            }
            onWake()
            // The loop reads what it was woken for meanwhile; what comes
            // meanwhile wakes it once after.
            usleep(UInt32(Self.shortestInterval * 1_000_000))
        }
    }

    /// The file descriptor libdispatch signals each time it's given work
    /// for the main queue, which Foundation's run loop waits on and reads.
    static func mainQueueHandle() -> Int32? {
        guard let symbol = dlsym(nil, "_dispatch_get_main_queue_handle_4CF") else { return nil }
        let handle = unsafeBitCast(symbol, to: (@convention(c) () -> Int32).self)()
        return handle >= 0 ? handle : nil
    }
}
#endif
