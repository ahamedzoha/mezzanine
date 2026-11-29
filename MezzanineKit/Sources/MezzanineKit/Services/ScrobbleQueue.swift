import Foundation

/// Listens waiting for one service, kept in a file so they survive quitting, the network going
/// away and the service being down. Sent oldest first in the service's batch size; listens older
/// than `maximumAge` are dropped (Last.fm refuses them after two weeks anyway).
public actor ScrobbleQueue {
    public static let maximumAge: TimeInterval = 14 * 86_400
    public static let maximumCount = 5_000

    public enum FlushResult: Sendable, Equatable {
        case sent(Int)
        /// Kept for later: the service or the network is away, or the key was refused.
        case kept(sent: Int, error: ServiceError)
    }

    private let file: URL
    private let now: @Sendable () -> Date
    private var listens: [Listen]

    public init(file: URL, now: @escaping @Sendable () -> Date = Date.init) {
        self.file = file
        self.now = now
        let stored = (try? Data(contentsOf: file)).flatMap { try? Self.decoder.decode([Listen].self, from: $0) } ?? []
        listens = stored
    }

    public var count: Int { pruned().count }

    public func append(_ listen: Listen) {
        guard listen.isNameable else { return }
        listens = pruned()
        // A song already queued at the same start (a second report of the same play) is one listen.
        guard !listens.contains(where: { $0.startedAt == listen.startedAt && $0.title == listen.title }) else { return }
        listens.append(listen)
        if listens.count > Self.maximumCount { listens.removeFirst(listens.count - Self.maximumCount) }
        save()
    }

    /// Sends what waits. A batch the service refuses outright is tried one listen at a time and
    /// the refused ones dropped, so one bad song can't hold the rest back.
    public func flush(to provider: any ScrobbleProvider) async -> FlushResult {
        listens = pruned()
        var sent = 0
        while !listens.isEmpty {
            let batch = Array(listens.prefix(max(1, provider.batchLimit)))
            do {
                try await provider.submit(batch)
                remove(batch)
                sent += batch.count
            } catch let error as ServiceError where error.isTemporary || error == .keyRefused {
                save()
                return .kept(sent: sent, error: error)
            } catch {
                for listen in batch {
                    do {
                        try await provider.submit([listen])
                        sent += 1
                    } catch let error as ServiceError where error.isTemporary || error == .keyRefused {
                        save()
                        return .kept(sent: sent, error: error)
                    } catch {}
                    remove([listen])
                }
            }
        }
        save()
        return .sent(sent)
    }

    public func clear() {
        listens = []
        try? FileManager.default.removeItem(at: file)
    }

    private func remove(_ batch: [Listen]) {
        for listen in batch {
            if let index = listens.firstIndex(of: listen) { listens.remove(at: index) }
        }
    }

    private func pruned() -> [Listen] {
        let oldest = now().addingTimeInterval(-Self.maximumAge)
        return listens.filter { $0.startedAt >= oldest }
    }

    private func save() {
        if listens.isEmpty {
            try? FileManager.default.removeItem(at: file)
            return
        }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? Self.encoder.encode(listens) else { return }
        try? data.write(to: file, options: .atomic)
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }()
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()
}
