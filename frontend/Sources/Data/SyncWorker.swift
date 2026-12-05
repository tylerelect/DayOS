import DayCore

struct SyncWorkerDenial: Sendable {
    let mutation: Mutation
    let rejection: RecoveryItem.Rejection
    let reason: String?
}

struct SyncWorkerBatch: Sendable {
    let acknowledged: [(Mutation, SyncResult)]
    let denied: [SyncWorkerDenial]
    let history: String
    let failure: SyncWorkerFailure?
}

enum SyncWorkerFailure: Sendable {
    case historyChanged
    case cancelled
    case request(String)
}

/// Owns sequential network mutation batches; AppStore alone commits their receipts.
actor SyncWorker {
    func changes(using api: APIClient, after cursor: Int64, history: String?) async throws -> Page {
        try await api.changes(after: cursor, history: history)
    }

    func send(_ mutations: [Mutation], using api: APIClient, history: String) async -> SyncWorkerBatch {
        var currentHistory = history
        var acknowledged: [(Mutation, SyncResult)] = []
        var denied: [SyncWorkerDenial] = []
        for mutation in mutations {
            do {
                try Task.checkCancellation()
                let result = try await api.send(mutation, history: currentHistory)
                acknowledged.append((mutation, result))
                if let next = result.history { currentHistory = next }
            } catch let error as DayOSHTTPError where error.status == 400 || error.status == 409 {
                denied.append(SyncWorkerDenial(mutation: mutation,
                    rejection: error.status == 400 ? .invalid : .duplicate, reason: error.reason))
            } catch SyncTransportError.historyChanged {
                return SyncWorkerBatch(acknowledged: acknowledged, denied: denied, history: currentHistory, failure: .historyChanged)
            } catch is CancellationError {
                return SyncWorkerBatch(acknowledged: acknowledged, denied: denied, history: currentHistory, failure: .cancelled)
            } catch {
                return SyncWorkerBatch(acknowledged: acknowledged, denied: denied, history: currentHistory,
                    failure: .request(error.localizedDescription))
            }
        }
        return SyncWorkerBatch(acknowledged: acknowledged, denied: denied, history: currentHistory, failure: nil)
    }
}
