//
//  ExcessiveIdlingJournalView.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 25.10.2026.
//

import SwiftUI
import RestAPI

struct ExcessiveIdlingJournalView: View {
    @StateObject private var viewModel: ExcessiveIdlingViewModel
    
    init(token: Binding<String>, refreshToken: Binding<String>,
         serverUrl: Binding<String>, car: Binding<Car?>) {
        _viewModel = StateObject(
            wrappedValue: ExcessiveIdlingViewModel(
                session: SessionBindings(
                    token: token,
                    refreshToken: refreshToken,
                    serverUrl: serverUrl,
                    car: car
                )
            )
        )
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .center, spacing: 16) {
                ForEach(viewModel.items) { event in
                    ExcessiveIdlingRecord(record: event)
                        .onAppear { loadMoreIfNeeded(current: event) }
                    Divider().overlay(.blue)
                }

                if viewModel.isLoading {
                    ProgressView().padding()
                } else if viewModel.error != nil {
                    Text(viewModel.error!)
                    Button("Retry") { viewModel.fetchNextPage() }
                } else if viewModel.items.isEmpty {
                    NoDataView("No Excessive Idling History", warning: .for(viewModel.session.car.wrappedValue, baseUrl: viewModel.session.serverUrl.wrappedValue))
                }
            }
            .padding(.horizontal)
            .listStyle(.plain)
        }
        .task { viewModel.fetchNextPage() }
        .refreshable { viewModel.refresh() }
    }

    private func loadMoreIfNeeded(current item: CRMExcessiveIdlingRecord) {
        let threshold = viewModel.items.suffix(5)
        guard threshold.contains(where: { $0.id == item.id }) else { return }
        withAnimation {
            viewModel.fetchNextPage()
        }
    }
}
