import Foundation

public enum RasterType: String, CaseIterable, Codable {
    case png = "public.png"
    case jpeg = "public.jpeg"
    case tiff = "public.tiff"
}
public struct RasterClip: Equatable, Codable {
    public let type: RasterType
    public let data: Data
    public let width: Int
    public let height: Int
    public init(type: RasterType, data: Data, width: Int, height: Int) {
        self.type = type; self.data = data; self.width = width; self.height = height
    }
}
enum Payload: Equatable, Codable {
    case text(String), image(RasterClip)
    var bytes: Int {
        switch self {
        case .text(let s): return s.utf8.count
        case .image(let image): return image.data.count
        }
    }
}

public enum BoardRead {
    case text(String), image(RasterClip), skip, unavailable
}

public protocol ClipboardBoard: AnyObject {
    var changeCount: Int { get }
    func read(maxBytes: Int) -> BoardRead
    @discardableResult func write(_ text: String) -> Bool
    @discardableResult func writeImage(_ image: RasterClip) -> Bool
}

public struct Clip: Equatable {
    public let id = UUID()
    let payload: Payload
    public var text: String? { if case let .text(value) = payload { return value }; return nil }
    public var image: RasterClip? { if case let .image(value) = payload { return value }; return nil }
    public let capturedAt: Double
}

public final class History {
    public enum State: Equatable { case recording, paused, suspended, unavailable, storageUnavailable }

    public private(set) var state: State = .recording
    private let board: ClipboardBoard
    private let persistence: EncryptedHistoryStore?
    private let limit: Int
    private let maxBytes: Int
    private let maxImageBytes: Int
    private let maxTotalBytes: Int
    private var lastChange: Int
    private var recent: [Clip] = []

    public init(board: ClipboardBoard, limit: Int = 30, maxBytes: Int = 65536, maxImageBytes: Int = 8 * 1024 * 1024,
                maxTotalBytes: Int = 32 * 1024 * 1024, persistence: EncryptedHistoryStore? = nil,
                startPaused: Bool = false) {
        self.board = board
        self.persistence = persistence
        self.limit = limit
        self.maxBytes = maxBytes
        self.maxImageBytes = maxImageBytes
        self.maxTotalBytes = maxTotalBytes
        lastChange = board.changeCount
        if startPaused { state = .paused }
        _ = reloadHistory()
    }

    public func poll(now: Double) {
        guard state == .recording else { return }
        let change = board.changeCount
        guard change != lastChange else { return }
        lastChange = change
        let result = board.read(maxBytes: maxBytes)
        if case .unavailable = result { failClosed(); return }
        guard board.changeCount == change else { return }
        let payload: Payload
        switch result {
        case .text(let text):
            guard text.utf8.count <= maxBytes,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            payload = .text(text)
        case .image(let image):
            guard !image.data.isEmpty, image.data.count <= maxImageBytes else { return }
            payload = .image(image)
        case .skip, .unavailable: return
        }
        guard payload.bytes <= maxTotalBytes else { return }
        var next = recent.filter { $0.payload != payload }
        next.insert(Clip(payload: payload, capturedAt: now), at: 0)
        var used = 0
        next = Array(next.prefix(limit).prefix { item in
            used += item.payload.bytes
            return used <= maxTotalBytes
        })
        _ = commit(next)
    }

    public var hasStoredItems: Bool { !recent.isEmpty }

    public func items(now _: Double) -> [Clip] {
        switch state {
        case .suspended, .unavailable, .storageUnavailable: return []
        case .paused, .recording: return recent
        }
    }

    public static let rowOptions = [5, 10, 15, 20, 30]

    public static func displayCount(_ input: Int) -> Int { rowOptions.contains(input) ? input : 30 }

    public func visibleItems(count: Int, now: Double) -> [Clip] {
        Array(items(now: now).prefix(Self.displayCount(count)))
    }

    @discardableResult
    public func delete(targetID: UUID) -> Bool {
        guard state == .recording || state == .paused,
              let index = recent.firstIndex(where: { $0.id == targetID }) else { return false }
        var next = recent
        next.remove(at: index)
        return commit(next)
    }

    public func pause() { state = .paused }
    public func resume() {
        if storageFailed && !reloadHistory() { return }
        lastChange = board.changeCount
        state = .recording
    }
    // Hide old previews and stop reading without discarding the history.
    public func suspend() { if !storageFailed { state = .suspended } }
    public func clear() {
        guard !storageFailed, recent.isEmpty || commit([]) else { return }
        if state == .recording { lastChange = board.changeCount }
    }
    public func invalidate() { pause(); recent.removeAll() }

    @discardableResult
    public func restore(_ clip: Clip, now: Double) -> Bool {
        guard items(now: now).contains(where: { $0.id == clip.id }) else { return false }
        let written: Bool
        switch clip.payload {
        case .text(let text): written = board.write(text)
        case .image(let image): written = board.writeImage(image)
        }
        guard written else { failClosed(); return false }
        lastChange = board.changeCount
        return true
    }

    private var storageFailed: Bool { state == .storageUnavailable }

    private func reloadHistory() -> Bool {
        guard let persistence else { return true }
        do {
            recent = try persistence.read().map { Clip(payload: $0, capturedAt: 0) }
            return true
        } catch {
            state = .storageUnavailable
            return false
        }
    }

    private func commit(_ candidate: [Clip]) -> Bool {
        do {
            try persistence?.write(candidate.map(\.payload))
            recent = candidate
            return true
        } catch {
            state = .storageUnavailable
            return false
        }
    }

    private func failClosed() {
        state = .unavailable
    }
}
