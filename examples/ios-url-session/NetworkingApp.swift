import Foundation
import SwiftUI

@main
struct NetworkingApp: App {
    var body: some Scene {
        WindowGroup("URLSession") { NetworkingScreen() }
    }
}

private struct NetworkingScreen: View {
    @StateObject private var checks: NetworkingChecks

    init() {
        _checks = StateObject(wrappedValue: MainActor.assumeIsolated { NetworkingChecks() })
    }

    var body: some View {
        let checks = self.checks
        let (data, timeout, callbacks, async) = MainActor.assumeIsolated {
            (checks.dataResult, checks.timeoutResult, checks.callbacks.sorted(), checks.asyncResult)
        }
        return VStack {
            Button("Run data requests") { Task { await checks.runDataRequests() } }
            Text(data)
            Button("Run timeouts") { Task { await checks.runTimeouts() } }
            Text(timeout)
            Button("Prepare tasks") { Task { @MainActor in checks.prepareTasks() } }
            Button("Resume tasks") { Task { @MainActor in checks.resumeTasks() } }
            Button("Cancel tasks") { Task { @MainActor in checks.cancelTasks() } }
            Text("Completion results: \(callbacks.joined(separator: ", "))")
            Text(async)
        }
    }
}

@MainActor
private final class NetworkingChecks: ObservableObject {
    @Published var dataResult = "Data requests ready"
    @Published var timeoutResult = "Timeouts ready"
    @Published var callbacks: [String] = []
    @Published var asyncResult = "Async task ready"

    private var success: URLSessionDataTask?
    private var cancelRunning: URLSessionDataTask?
    private var cancelSuspended: URLSessionDataTask?
    private var asyncTask: Task<Void, Never>?

    private static func endpoint(_ path: String) -> URL {
        let base = Bundle.main.object(forInfoDictionaryKey: "API_BASE_URL") as? String
            ?? "http://127.0.0.1:8122"
        return URL(string: base)!.appendingPathComponent(path)
    }

    func runDataRequests() async {
        do {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpAdditionalHeaders = ["X-Session": "configured", "X-ECHO": "overridden"]
            let session = URLSession(configuration: configuration)
            configuration.httpAdditionalHeaders = ["X-Session": "changed"]
            var request = URLRequest(url: Self.endpoint("echo"))
            request.httpMethod = "post"
            request.setValue("application/octet-stream", forHTTPHeaderField: "content-type")
            request.setValue("first", forHTTPHeaderField: "X-Echo")
            request.addValue("second", forHTTPHeaderField: "x-echo")
            let body = Data([0, 1, 255, 2])
            request.httpBody = body
            let (echo, response) = try await session.data(for: request)
            guard echo == body, let http = response as? HTTPURLResponse, http.statusCode == 422,
                  http.value(forHTTPHeaderField: "X-ECHO") == "first,second",
                  http.value(forHTTPHeaderField: "X-Session") == "configured",
                  http.mimeType == "application/octet-stream", http.expectedContentLength == 4 else {
                dataResult = "POST response mismatch"
                return
            }

            let (bytes, redirect) = try await URLSession.shared.data(from: Self.endpoint("redirect"))
            guard bytes == Data("final".utf8), redirect.url == Self.endpoint("final"),
                  redirect.mimeType == "text/plain", redirect.textEncodingName == "utf-8",
                  (redirect as? HTTPURLResponse)?.statusCode == 200 else {
                dataResult = "Redirect response mismatch"
                return
            }

            let (empty, responseWithoutBody) = try await URLSession.shared.data(from: Self.endpoint("empty"))
            guard empty.isEmpty, (responseWithoutBody as? HTTPURLResponse)?.statusCode == 204 else {
                dataResult = "Empty response mismatch"
                return
            }

            var oversized = URLRequest(url: Self.endpoint("oversized-upload"))
            oversized.httpMethod = "POST"
            oversized.httpBody = Data(repeating: 0, count: 4 * 1024 * 1024 + 1)
            guard await fails(with: .dataLengthExceedsMaximum, { try await session.data(for: oversized) }),
                  await fails(with: .dataLengthExceedsMaximum, { try await session.data(from: Self.endpoint("oversized")) }),
                  await fails(with: .resourceUnavailable, { try await session.data(from: Self.endpoint("cors-denied")) }) else {
                dataResult = "Transfer error mismatch"
                return
            }
            dataResult = "POST, redirect and empty response passed"
        } catch {
            dataResult = "Data request failed \((error as NSError).code)"
        }
    }

    func runTimeouts() async {
        do {
            let configuration = URLSessionConfiguration.default
            configuration.timeoutIntervalForRequest = 0.35
            configuration.timeoutIntervalForResource = 5
            let session = URLSession(configuration: configuration)
            configuration.timeoutIntervalForRequest = 2

            let (chunks, _) = try await session.data(from: Self.endpoint("chunks"))
            guard chunks == Data(repeating: 65, count: 8),
                  await fails(with: .timedOut, { try await session.data(from: Self.endpoint("idle")) }) else {
                timeoutResult = "Idle timeout mismatch"
                return
            }
            let override = URLRequest(url: Self.endpoint("idle"), timeoutInterval: 2)
            let (bytes, _) = try await session.data(for: override)
            guard bytes == Data("done".utf8) else {
                timeoutResult = "Request timeout override mismatch"
                return
            }
            configuration.timeoutIntervalForResource = 0.45
            let limited = URLSession(configuration: configuration)
            guard await fails(with: .timedOut, { try await limited.data(from: Self.endpoint("chunks")) }) else {
                timeoutResult = "Resource timeout mismatch"
                return
            }
            timeoutResult = "Idle, override and resource timeouts passed"
        } catch {
            timeoutResult = "Timeout check failed \((error as NSError).code)"
        }
    }

    private func fails(
        with code: URLError.Code, _ operation: () async throws -> (Data, URLResponse)
    ) async -> Bool {
        do {
            _ = try await operation()
            return false
        } catch {
            return (error as? URLError)?.code == code
        }
    }

    func prepareTasks() {
        var request = URLRequest(url: Self.endpoint("callback"))
        request.httpMethod = "head"
        success = URLSession.shared.dataTask(with: request) { [self] data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode
            let result = data?.isEmpty == true && status == 200 && error == nil ? "success" : "failure"
            Task { @MainActor in callbacks.append(result) }
        }
        cancelRunning = cancellationTask("cancel-running")
        cancelSuspended = cancellationTask("cancel-suspended")
    }

    private func cancellationTask(_ path: String) -> URLSessionDataTask {
        URLSession.shared.dataTask(with: Self.endpoint(path)) { [self] data, response, error in
            let cancelled = data == nil && response == nil && (error as? URLError)?.code == .cancelled
            Task { @MainActor in callbacks.append(cancelled ? path : "failure") }
        }
    }

    func resumeTasks() {
        success?.resume()
        success?.resume()
        cancelRunning?.resume()
        cancelRunning?.resume()
        guard asyncTask == nil else { return }
        asyncTask = Task {
            do {
                _ = try await URLSession.shared.data(from: Self.endpoint("cancel-async"))
                asyncResult = "Async task unexpectedly completed"
            } catch {
                asyncResult = (error as? URLError)?.code == .cancelled ? "Async task cancelled" : "Wrong async error"
            }
        }
    }

    func cancelTasks() {
        asyncTask?.cancel()
        cancelRunning?.cancel()
        cancelRunning?.cancel()
        cancelSuspended?.cancel()
        cancelSuspended?.cancel()
        cancelSuspended?.resume()
        success?.cancel()
    }
}
