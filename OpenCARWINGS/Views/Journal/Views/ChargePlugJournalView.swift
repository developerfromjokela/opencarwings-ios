//
//  ChargePlugJournalView.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 25.10.2026.
//

import SwiftUI
import RestAPI

struct ChargePlugJournalView: View {
    @StateObject private var viewModel: ChargePlugViewModel
    
    init(token: Binding<String>, refreshToken: Binding<String>,
         serverUrl: Binding<String>, car: Binding<Car?>) {
        _viewModel = StateObject(
            wrappedValue: ChargePlugViewModel(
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
                ForEach(viewModel.items) { charge in
                    ChargePlug(record: charge)
                        .onAppear { loadMoreIfNeeded(current: charge) }
                }

                if viewModel.isLoading {
                    ProgressView().padding()
                } else if viewModel.error != nil {
                    Text(viewModel.error!)
                    Button("Retry") { viewModel.fetchNextPage() }
                } else if viewModel.items.isEmpty {
                    NoDataView("No Charge Plug Records", warning: .for(viewModel.session.car.wrappedValue, baseUrl: viewModel.session.serverUrl.wrappedValue))
                }
            }
            .padding(.horizontal)
        }
        .task { viewModel.fetchNextPage() }
        .refreshable { viewModel.refresh() }
    }

    private func loadMoreIfNeeded(current item: CRMChargeRecord) {
        let threshold = viewModel.items.suffix(5)
        guard threshold.contains(where: { $0.id == item.id }) else { return }
        withAnimation {
            viewModel.fetchNextPage()
        }
    }
}
