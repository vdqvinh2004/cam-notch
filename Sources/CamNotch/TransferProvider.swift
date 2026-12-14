import Foundation
import Observation
import CamNotchCore

struct Transfer: Identifiable, Equatable {
    enum Kind: Equatable { case download, airDrop, copy }
    let id: UUID
    let name: String
    let kind: Kind
    let url: URL?
    var fraction: Double? // nil while the size is unknown
}

/// File progress that browsers, AirDrop and Finder publish for items in Downloads (the same progress Finder draws on icons).
/// Subscribing reads no file contents, so it needs no Downloads permission.
@MainActor @Observable
final class TransferProvider {
    /// Oldest first; the newest is shown.
    private(set) var transfers: [Transfer] = []
    var current: Transfer? { transfers.last }
    @ObservationIgnored var finished: ((Transfer) -> Void)?
    @ObservationIgnored private var token: Any?
    @ObservationIgnored private var progresses: [UUID: Progress] = [:]

    func start() {
        guard token == nil, let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
        token = Progress.addSubscriber(forFileURL: downloads) { [weak self] progress in
            let id = UUID()
            nonisolated(unsafe) let progress = progress // a cross-process proxy; its properties are safe to read from any thread
            DispatchQueue.main.async { self?.add(id, progress) }
            return { DispatchQueue.main.async { self?.remove(id) } }
        }
    }

    func stop() {
        if let token { Progress.removeSubscriber(token) }
        token = nil; progresses.removeAll(); transfers.removeAll()
    }

    /// Called once a second; per-byte change notifications would redraw the notch far more often than anyone can read.
    func refresh() {
        for index in transfers.indices {
            guard let progress = progresses[transfers[index].id] else { continue }
            let fraction = Self.fraction(progress)
            if transfers[index].fraction != fraction { transfers[index].fraction = fraction }
        }
    }

    private func add(_ id: UUID, _ progress: Progress) {
        guard token != nil else { return }
        let url = progress.userInfo[.fileURLKey] as? URL ?? progress.fileURL
        let operation = progress.userInfo[.fileOperationKindKey] as? Progress.FileOperationKind ?? progress.fileOperationKind
        let kind: Transfer.Kind = switch operation {
        case .receiving?: .airDrop
        case .downloading?, .decompressingAfterDownloading?: .download
        default: .copy
        }
        let name = url.map { TransferName.display($0.lastPathComponent) } ?? progress.localizedDescription ?? ""
        progresses[id] = progress
        transfers.append(Transfer(id: id, name: name, kind: kind, url: url, fraction: Self.fraction(progress)))
    }

    private func remove(_ id: UUID) {
        guard let index = transfers.firstIndex(where: { $0.id == id }) else { return }
        var transfer = transfers.remove(at: index)
        if let progress = progresses.removeValue(forKey: id) { transfer.fraction = Self.fraction(progress) }
        // A cancelled transfer also unpublishes; only a full one is announced.
        if (transfer.fraction ?? 0) >= 0.99 { finished?(transfer) }
    }

    private static func fraction(_ progress: Progress) -> Double? {
        progress.isIndeterminate || !progress.fractionCompleted.isFinite ? nil : min(1, max(0, progress.fractionCompleted))
    }
}

#if CAMNOTCH_QA
extension TransferProvider {
    /// QA builds only: one download part way, without a real one.
    func qaShow(_ fraction: Double) {
        transfers = [Transfer(id: UUID(), name: "CamNotch-0.2.0.dmg", kind: .download, url: nil, fraction: fraction)]
    }
}
#endif
