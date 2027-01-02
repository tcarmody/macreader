import Foundation

// MARK: - Server Management
extension AppState {

    /// Connect to the hosted backend. (The app no longer runs an embedded local
    /// server — it talks to the shared Railway backend so featuring, reading
    /// state, etc. are visible to every user.)
    func startServer() async {
        serverError = nil
        #if os(iOS)
        loadOfflineChanges()
        #endif
        guard await connect() else {
            #if os(iOS)
            // Without a network the app shows what it saved last time, and
            // keeps checking so it can catch up when the backend answers.
            await refresh()
            if !articles.isEmpty { error = nil }
            waitForBackend()
            #endif
            return
        }
        #if os(iOS)
        Task.detached(priority: .utility) { OfflineResponseCache.shared.prune() }
        #endif
        await renewSession()
        await loadAccount()
        await loadInitialData()
    }

    /// Health-check the hosted backend and start periodic checks. Returns whether
    /// the connection is healthy. Fast — does not refresh feeds/articles.
    @discardableResult
    private func connect() async -> Bool {
        await checkServerHealth()
        guard serverRunning else {
            // Unreachable or missing/invalid API key — surfaced via serverStatus.
            // The user can set the backend API key in Settings, then reconnect.
            if case .unhealthy = serverStatus {} else {
                serverStatus = .unhealthy(error: "Can't reach the backend. Check the API key in Settings → AI.")
            }
            return false
        }
        startHealthChecks()
        return true
    }

    /// Load existing feeds/articles/settings from the shared backend. Does NOT
    /// trigger a server-side feed refresh on connect: the backend is shared and
    /// single-worker, so forcing a 110-feed refresh on every launch would
    /// saturate it and 502 concurrent requests. Feeds still refresh via the
    /// background-refresh timer and the manual refresh button.
    private func loadInitialData() async {
        await refresh()
        await archiveOldArticlesIfEnabled()
        #if os(macOS)
        backgroundRefreshService.configure(with: self)
        #endif
    }

    #if os(iOS)
    /// Checks every 15 seconds until the backend answers, then loads fresh
    /// data and hands over to the regular health checks.
    private func waitForBackend() {
        healthCheckTask?.cancel()
        healthCheckTask = Task {
            while !Task.isCancelled && !serverRunning {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard !Task.isCancelled else { return }
                await checkServerHealth()
            }
            guard !Task.isCancelled, serverRunning else { return }
            await loadInitialData()
            startHealthChecks()
        }
    }

    /// The last health check failed: what is on screen is a saved copy.
    var isShowingSavedCopies: Bool {
        if case .unhealthy = serverStatus { return true }
        return false
    }
    #endif

    func stopServer() {
        healthCheckTask?.cancel()
        healthCheckTask = nil
        #if os(macOS)
        backgroundRefreshService.invalidate()
        #endif
        serverRunning = false
        serverStatus = .unknown
    }

    /// Re-create the API client (picking up any backend API key change) and
    /// reconnect. The (potentially long) data refresh runs in the background so
    /// callers — e.g. a settings sheet — return promptly and don't hang.
    func restartServer() async {
        serverStatus = .checking
        apiClient = APIClient()
        account = .assumed(for: apiClient.credential)
        guard await connect() else { return }
        await loadAccount()
        Task { await self.loadInitialData() }
    }

    /// Persist a new backend API key and rebuild the API client to use it.
    /// Does NOT reconnect/refresh — call `startServer()` (e.g. in a detached
    /// Task) afterwards so the UI never blocks on a long feed refresh.
    func updateBackendAPIKey(_ key: String) throws {
        try KeychainService.shared.saveBackendAPIKey(key)
        apiClient = APIClient()
        account = .assumed(for: apiClient.credential)
    }

    func checkServerHealth() async {
        serverStatus = .checking
        do {
            let status = try await apiClient.healthCheck()
            if status.isHealthy {
                serverStatus = .healthy(summarizationEnabled: status.summarizationEnabled)
                serverRunning = true
                serverError = nil
                #if os(iOS)
                if !pendingOfflineChanges.isEmpty {
                    Task { await self.syncOfflineChanges() }
                }
                #endif
            } else {
                serverStatus = .unhealthy(error: "Server reported unhealthy status")
            }
        } catch {
            serverStatus = .unhealthy(error: error.localizedDescription)
        }
    }

    internal func startHealthChecks() {
        healthCheckTask?.cancel()
        healthCheckTask = Task {
            while !Task.isCancelled {
                await checkServerHealth()
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }
}
