// TCPLink.swift
//
// One plain TCP connection, made with the system's sockets (POSIX), so the
// same code runs on the Mac and on Linux. It connects to a host and port,
// reads whatever arrives, and sends bytes. It knows nothing about what the
// bytes mean; DXCluster and the others decide that.
//
// How it works: connecting and each write happen on a background queue,
// and a reader thread blocks on recv(). Every event (connected, data,
// closed) is handed to `onEvent` on the main queue, so callers can work
// with windows and state the way they always do.
//
// Why not Apple's Network framework? It exists only on Apple's systems.
// Sockets are the common ground, and they're simple enough to check.

import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

final class TCPLink {
    enum Event {
        case connected
        // Couldn't connect: the system's reason ("Connection refused", ...).
        case failed(String)
        case data(Data)
        // Why it ended: "closed the connection", or the system's error text.
        case closed(String)
    }

    private let onEvent: (Event) -> Void
    private let queue = DispatchQueue(label: "Solid Copy TCP")
    // Guarded by `lock`: set by cancel(), checked before any event is sent,
    // so nothing arrives after the caller has let go of the link.
    private let lock = NSLock()
    private var cancelled = false
    // The open socket, or -1. Written by queue; read under lock.
    private var openSocket: Int32 = -1

    init(onEvent: @escaping (Event) -> Void) {
        self.onEvent = onEvent
    }

    // Connects in the background. Reports .connected, or .failed with why.
    func connectTo(host: String, port: Int) {
        queue.async { [self] in
            switch Self.open(host: host, port: port) {
            case .failed(let why):
                report(.failed(why))
            case .socket(let fd):
                lock.lock()
                let stopped = cancelled
                if !stopped { openSocket = fd }
                lock.unlock()
                guard !stopped else { close(fd); return }
                report(.connected)
                // The reader owns the socket from here and closes it when done.
                let reader = Thread { [self] in readUntilClosed(fd) }
                reader.start()
            }
        }
    }

    // Sends bytes, in the background, in the order given.
    func sendData(_ data: Data) {
        queue.async { [self] in
            lock.lock()
            let fd = cancelled ? -1 : openSocket
            lock.unlock()
            guard fd >= 0 else { return }
            data.withUnsafeBytes { raw in
                var sent = 0
                while sent < raw.count {
                    let n = Self.sendBytes(fd, raw.baseAddress! + sent, raw.count - sent)
                    if n <= 0 { return }   // the reader reports the closed link
                    sent += n
                }
            }
        }
    }

    // Stops for good: the reader wakes and ends, and no more events are sent.
    // Safe to call more than once, and while still connecting.
    func cancel() {
        lock.lock()
        defer { lock.unlock() }
        guard !cancelled else { return }
        cancelled = true
        // shutdown() wakes a blocked recv() without closing the socket under
        // the reader's feet; the reader closes it.
        if openSocket >= 0 { shutdown(openSocket, Self.shutdownBoth) }
    }

    private func readUntilClosed(_ fd: Int32) {
        defer { close(fd) }
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let n = buffer.withUnsafeMutableBytes { recv(fd, $0.baseAddress, $0.count, 0) }
            if n > 0 {
                report(.data(Data(buffer[0..<n])))
            } else {
                // 0 means the other end closed; otherwise the system's reason.
                report(.closed(n == 0 ? "closed the connection." : Self.errorText(errno)))
                return
            }
        }
    }

    private func report(_ event: Event) {
        lock.lock()
        let stopped = cancelled
        lock.unlock()
        guard !stopped else { return }
        DispatchQueue.main.async { [onEvent] in onEvent(event) }
    }

    // MARK: - System calls

    // The socket, or the reason it couldn't be made.
    private enum Opened {
        case socket(Int32)
        case failed(String)
    }

    private static func open(host: String, port: Int) -> Opened {
        guard (1...65_535).contains(port) else {
            return .failed("the port isn't a number from 1 to 65535.")
        }
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = streamType
        var found: UnsafeMutablePointer<addrinfo>?
        let lookup = getaddrinfo(host, String(port), &hints, &found)
        guard lookup == 0, let first = found else {
            return .failed(lookup == 0 ? "no address was found." : String(cString: gai_strerror(lookup)))
        }
        defer { freeaddrinfo(found) }

        // Try each address the name has, in the order getaddrinfo lists them.
        var reason = "no address was found."
        var candidate: UnsafeMutablePointer<addrinfo>? = first
        while let address = candidate {
            let fd = socket(address.pointee.ai_family, address.pointee.ai_socktype, address.pointee.ai_protocol)
            if fd >= 0 {
                if connectSocket(fd, address) {
                    configure(fd)
                    return .socket(fd)
                }
                reason = errorText(errno)
                close(fd)
            }
            candidate = address.pointee.ai_next
        }
        return .failed(reason)
    }

    private static var streamType: Int32 {
        #if os(Linux)
        return Int32(SOCK_STREAM.rawValue)
        #else
        return SOCK_STREAM
        #endif
    }

    // Keep-alives, so a quiet connection isn't dropped along the way (the
    // DX cluster is quiet for long stretches), and no SIGPIPE on a write to
    // a closed socket.
    private static func configure(_ fd: Int32) {
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_KEEPALIVE, &on, socklen_t(MemoryLayout<Int32>.size))
        #if os(Linux)
        var idle: Int32 = 60
        setsockopt(fd, Int32(IPPROTO_TCP), TCP_KEEPIDLE, &idle, socklen_t(MemoryLayout<Int32>.size))
        #else
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var idle: Int32 = 60
        setsockopt(fd, IPPROTO_TCP, TCP_KEEPALIVE, &idle, socklen_t(MemoryLayout<Int32>.size))
        #endif
    }

    private static func connectSocket(_ fd: Int32, _ address: UnsafeMutablePointer<addrinfo>) -> Bool {
        #if os(Linux)
        return Glibc.connect(fd, address.pointee.ai_addr, address.pointee.ai_addrlen) == 0
        #else
        return Darwin.connect(fd, address.pointee.ai_addr, address.pointee.ai_addrlen) == 0
        #endif
    }

    private static func sendBytes(_ fd: Int32, _ bytes: UnsafeRawPointer, _ count: Int) -> Int {
        #if os(Linux)
        return Glibc.send(fd, bytes, count, Int32(MSG_NOSIGNAL))
        #else
        return Darwin.send(fd, bytes, count, 0)
        #endif
    }

    private static var shutdownBoth: Int32 { Int32(SHUT_RDWR) }

    private static func errorText(_ code: Int32) -> String {
        String(cString: strerror(code))
    }
}
