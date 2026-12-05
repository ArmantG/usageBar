import CodexBarCore
import Foundation
import Network

// MARK: - UsageBarMCPServer

final class UsageBarMCPServer: @unchecked Sendable {
    static let defaultPort: UInt16 = 48123
    static let readTimeoutSeconds: TimeInterval = 5

    private let port: UInt16
    private let dispatcher: UsageBarMCPDispatcher
    private let queue = DispatchQueue(label: "com.steipete.codexbar.mcp")
    private let lock = NSLock()
    private let logger = CodexBarLog.logger(LogCategories.app)

    private var listener: NWListener?
    private var connections: [ObjectIdentifier: UsageBarMCPConnection] = [:]
    private var isStopped = false
    private var currentBoundPort: UInt16?
    private var readyContinuations: [CheckedContinuation<UInt16?, Never>] = []

    init(port: UInt16 = UsageBarMCPServer.defaultPort, dispatcher: UsageBarMCPDispatcher) {
        self.port = port
        self.dispatcher = dispatcher
    }

    var boundPort: UInt16? {
        self.lock.withLock { self.currentBoundPort }
    }

    func start() {
        self.lock.withLock {
            guard !self.isStopped, self.listener == nil else { return }
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            let nwPort: NWEndpoint.Port = self.port == 0
                ? .any
                : (NWEndpoint.Port(rawValue: self.port) ?? .any)
            parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)

            let createdListener: NWListener
            do {
                createdListener = try NWListener(using: parameters)
            } catch {
                self.logger.warning(
                    "Local MCP listener creation failed",
                    metadata: ["error": error.localizedDescription])
                self.resumeReadyContinuationsLocked(with: nil)
                return
            }

            createdListener.stateUpdateHandler = { [weak self] state in
                self?.handleListenerState(state, listener: createdListener)
            }
            createdListener.newConnectionHandler = { [weak self] connection in
                self?.handleNewConnection(connection)
            }
            self.listener = createdListener
            createdListener.start(queue: self.queue)
        }
    }

    func startAndWaitUntilReady() async -> UInt16? {
        await withCheckedContinuation { continuation in
            let immediatePort: UInt16?
            let shouldStart: Bool
            self.lock.lock()
            if self.isStopped {
                immediatePort = nil
                shouldStart = false
                self.lock.unlock()
                continuation.resume(returning: immediatePort)
                return
            } else if let port = self.currentBoundPort {
                immediatePort = port
                shouldStart = false
                self.lock.unlock()
                continuation.resume(returning: immediatePort)
                return
            } else {
                self.readyContinuations.append(continuation)
                shouldStart = self.listener == nil
                self.lock.unlock()
            }
            if shouldStart {
                self.start()
            }
        }
    }

    func stop() {
        let (listenerToCancel, connectionsToCancel, continuations): (
            NWListener?, [UsageBarMCPConnection], [CheckedContinuation<UInt16?, Never>]) = self.lock.withLock {
            self.isStopped = true
            self.currentBoundPort = nil
            let listener = self.listener
            self.listener = nil
            let active = Array(self.connections.values)
            self.connections.removeAll()
            let pending = self.readyContinuations
            self.readyContinuations.removeAll()
            return (listener, active, pending)
        }
        listenerToCancel?.cancel()
        for connection in connectionsToCancel {
            connection.cancel()
        }
        for continuation in continuations {
            continuation.resume(returning: nil)
        }
    }

    static func resolvePort(environment: [String: String] = ProcessInfo.processInfo.environment) -> UInt16 {
        guard let raw = environment["USAGEBAR_MCP_PORT"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              let parsed = UInt16(raw)
        else {
            return self.defaultPort
        }
        return parsed
    }

    private func handleListenerState(_ state: NWListener.State, listener: NWListener) {
        switch state {
        case .ready:
            let port = listener.port?.rawValue
            let continuations: [CheckedContinuation<UInt16?, Never>] = self.lock.withLock {
                guard self.listener === listener, !self.isStopped else { return [] }
                self.currentBoundPort = port
                let pending = self.readyContinuations
                self.readyContinuations.removeAll()
                return pending
            }
            if let port {
                self.logger.info("Local MCP server listening", metadata: ["url": "http://127.0.0.1:\(port)/mcp"])
            }
            for continuation in continuations {
                continuation.resume(returning: port)
            }
        case let .failed(error):
            self.logger.warning("Local MCP listener failed", metadata: ["error": error.localizedDescription])
            self.lock.withLock {
                if self.listener === listener {
                    self.listener = nil
                    self.currentBoundPort = nil
                }
                self.resumeReadyContinuationsLocked(with: nil)
            }
            listener.cancel()
        case .cancelled:
            self.lock.withLock {
                if self.listener === listener {
                    self.listener = nil
                    self.currentBoundPort = nil
                }
                self.resumeReadyContinuationsLocked(with: nil)
            }
        default:
            break
        }
    }

    private func resumeReadyContinuationsLocked(with port: UInt16?) {
        let pending = self.readyContinuations
        self.readyContinuations.removeAll()
        for continuation in pending {
            continuation.resume(returning: port)
        }
    }

    private func handleNewConnection(_ nwConnection: NWConnection) {
        let session = UsageBarMCPConnection(
            connection: nwConnection,
            queue: self.queue,
            dispatcher: self.dispatcher,
            readTimeoutSeconds: Self.readTimeoutSeconds,
            onFinish: { [weak self] id in
                self?.removeConnection(id: id)
            })
        let shouldStart: Bool = self.lock.withLock {
            guard !self.isStopped else { return false }
            self.connections[ObjectIdentifier(session)] = session
            return true
        }
        if shouldStart {
            session.start()
        } else {
            nwConnection.cancel()
        }
    }

    private func removeConnection(id: ObjectIdentifier) {
        _ = self.lock.withLock {
            self.connections.removeValue(forKey: id)
        }
    }
}

// MARK: - UsageBarMCPConnection

private final class UsageBarMCPConnection: @unchecked Sendable {
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let dispatcher: UsageBarMCPDispatcher
    private let readTimeoutSeconds: TimeInterval
    private let onFinish: (ObjectIdentifier) -> Void

    private var buffer = Data()
    private var timeoutWorkItem: DispatchWorkItem?
    private var isCompleted = false

    init(
        connection: NWConnection,
        queue: DispatchQueue,
        dispatcher: UsageBarMCPDispatcher,
        readTimeoutSeconds: TimeInterval,
        onFinish: @escaping (ObjectIdentifier) -> Void)
    {
        self.connection = connection
        self.queue = queue
        self.dispatcher = dispatcher
        self.readTimeoutSeconds = readTimeoutSeconds
        self.onFinish = onFinish
    }

    func start() {
        let workItem = DispatchWorkItem { [weak self] in
            self?.handleReadTimeout()
        }
        self.timeoutWorkItem = workItem
        self.queue.asyncAfter(deadline: .now() + self.readTimeoutSeconds, execute: workItem)

        self.connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.finish()
            default:
                break
            }
        }
        self.connection.start(queue: self.queue)
        self.receiveNextChunk()
    }

    func cancel() {
        self.queue.async { [weak self] in
            self?.finish()
        }
    }

    private func receiveNextChunk() {
        guard !self.isCompleted else { return }
        self.connection
            .receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
                guard let self, !self.isCompleted else { return }
                if error != nil {
                    self.finish()
                    return
                }
                if let data, !data.isEmpty {
                    self.buffer.append(data)
                }
                switch UsageBarMCPHTTPParser.parse(self.buffer) {
                case .incomplete:
                    if isComplete {
                        let response = UsageBarMCPHTTPResponse.httpError(
                            statusCode: 400,
                            reasonPhrase: "Bad Request",
                            message: "Incomplete HTTP request.")
                        self.sendAndClose(response)
                    } else {
                        self.receiveNextChunk()
                    }
                case let .error(response):
                    self.sendAndClose(response)
                case let .complete(request):
                    self.timeoutWorkItem?.cancel()
                    self.timeoutWorkItem = nil
                    let dispatcher = self.dispatcher
                    let queue = self.queue
                    Task { [weak self] in
                        let response = await dispatcher.handleHTTPRequest(request)
                        queue.async { [weak self] in
                            self?.sendAndClose(response)
                        }
                    }
                }
            }
    }

    private func handleReadTimeout() {
        guard !self.isCompleted else { return }
        let response = UsageBarMCPHTTPResponse.httpError(
            statusCode: 408,
            reasonPhrase: "Request Timeout",
            message: "Timed out waiting for request.")
        self.sendAndClose(response)
    }

    private func sendAndClose(_ response: UsageBarMCPHTTPResponse) {
        guard !self.isCompleted else { return }
        self.isCompleted = true
        self.timeoutWorkItem?.cancel()
        self.timeoutWorkItem = nil
        let payload = response.serializedData()
        self.connection.send(content: payload, completion: .contentProcessed { [weak self] _ in
            self?.connection.cancel()
            if let self {
                self.onFinish(ObjectIdentifier(self))
            }
        })
    }

    private func finish() {
        guard !self.isCompleted else { return }
        self.isCompleted = true
        self.timeoutWorkItem?.cancel()
        self.timeoutWorkItem = nil
        self.connection.cancel()
        self.onFinish(ObjectIdentifier(self))
    }
}
