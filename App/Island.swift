import BackgroundTasks
import UIKit

/// The current request in the Dynamic Island. iOS draws it, with a stop button, and while it is there
/// lets Proxy work in the background without the microphone.
@MainActor
final class Island {
    /// The user stopped the request from the Island, or iOS ended it.
    var onStop: () -> Void = {}
    private var expected: String?
    private var task: BGContinuedProcessingTask?
    private var request = ""
    private var clock: Task<Void, Never>?

    /// False when iOS did not start it, so something else has to keep Proxy awake.
    func show(_ request: String, status: @escaping @MainActor () -> String) async -> Bool {
        end(nil)
        // iOS accepts new ones only from the app on screen.
        guard UIApplication.shared.applicationState != .background, let app = Bundle.main.bundleIdentifier else { return false }
        // LiveContainer passes on only names that start with "bgtask.". A name can be registered once, hence the UUID.
        let id = "\(app).bgtask.\(UUID().uuidString)"
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { [weak self] received in
            MainActor.assumeIsolated {
                guard let self, let work = received as? BGContinuedProcessingTask, received.identifier == self.expected else {
                    received.setTaskCompleted(success: false)
                    return
                }
                self.run(work, status: status)
            }
        }
        guard registered else { return false }
        self.request = request
        expected = id
        let order = BGContinuedProcessingTaskRequest(identifier: id, title: request, subtitle: status())
        order.strategy = .fail
        do { try await BGTaskScheduler.shared.submitTaskRequest(order) } catch {
            expected = nil
            return false
        }
        // LiveContainer without "Fix Background Processing Tasks" accepts the order and silently never starts it.
        for _ in 0..<20 where task == nil { try? await Task.sleep(for: .milliseconds(100)) }
        if task == nil {
            expected = nil
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id)
        }
        return task != nil
    }

    func end(_ reply: String?) {
        expected = nil
        clock?.cancel(); clock = nil
        guard let task else { return }
        self.task = nil
        task.expirationHandler = nil
        if let reply { task.updateTitle(request, subtitle: reply) }
        task.setTaskCompleted(success: true)
    }

    private func run(_ work: BGContinuedProcessingTask, status: @escaping @MainActor () -> String) {
        task = work
        work.expirationHandler = { @Sendable [weak self] in Task { @MainActor in self?.onStop() } }
        let total: Int64 = 1_000_000_000
        work.progress.totalUnitCount = total
        clock = Task { [weak self] in
            while !Task.isCancelled, let self, let task = self.task {
                // iOS ends a task whose progress stands still, and nobody knows how many steps are left,
                // so the bar keeps slowing down and never arrives.
                task.progress.completedUnitCount += (total - task.progress.completedUnitCount) / 60
                task.updateTitle(self.request, subtitle: status())
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}
