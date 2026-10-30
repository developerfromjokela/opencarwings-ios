//
//  PaginationViewModel.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 25.10.2026.
//

import Foundation
import RestAPI
import SwiftUI
import Get

struct SessionBindings {
    let token: Binding<String>
    let refreshToken: Binding<String>
    let serverUrl: Binding<String>
    let car: Binding<Car?>

    @MainActor
    func authorized<T>(_ request: (APIClient) async throws -> T) async throws -> T {
        func makeClient() -> APIClient {
            return OCWAPIClientFactory.createAPIClient(serverUrl.wrappedValue, token.wrappedValue)
        }

        do {
            return try await request(makeClient())
        } catch let e as OCWAPIError {
            let autCheckResult = await SessionHandler.checkAndRenewSession(makeClient(), e, refreshToken.wrappedValue, token.wrappedValue)
            switch autCheckResult {
            case let .ok(newToken):
                token.wrappedValue = newToken?.access ?? ""
                refreshToken.wrappedValue = newToken?.refresh ?? ""
                WSClient.shared.updateAuthInfo(token: newToken?.access ?? "")
                return try await request(makeClient())
            case .error(_):
                throw e
            case .invalidRefreshToken:
                refreshToken.wrappedValue = ""
                throw e
            }
        }
    }
}

struct Page<Item> {
    let items: [Item]
    let next: URL?
}

@MainActor
class PaginationViewModel<Item>: ObservableObject {
    @Published private(set) var items: [Item] = []
    @Published private(set) var isLoading = false
    @Published private(set) var error: String? = nil

    let session: SessionBindings
    private let loader: @MainActor (SessionBindings, URL?) async throws -> Page<Item>
    private var nextPageURL: URL?
    private var initialLoadingDone = false
    private var task: Task<Void, Never>?

    init(session: SessionBindings,
         loader: @escaping @MainActor (SessionBindings, URL?) async throws -> Page<Item>) {
        self.session = session
        self.loader = loader
    }

    func fetchNextPage() {
        guard !isLoading, !(initialLoadingDone && nextPageURL == nil) else { return }
        isLoading = true
        error = nil

        task = Task { [weak self] in
            guard let self else { return }
            do {
                let page = try await loader(session, nextPageURL)
                withAnimation {
                    self.items += page.items
                }
                nextPageURL = page.next
                initialLoadingDone = true
            } catch is CancellationError {
            } catch let e {
                error = e.localizedDescription
            }
            isLoading = false
        }
    }

    func refresh() {
        task?.cancel()
        items = []
        nextPageURL = nil
        initialLoadingDone = false
        isLoading = false
        fetchNextPage()
    }

    deinit { task?.cancel() }
}
