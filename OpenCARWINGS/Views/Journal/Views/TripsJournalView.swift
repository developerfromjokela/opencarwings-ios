//
//  TripsJournalView.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 25.10.2026.
//

import SwiftUI
import RestAPI

struct TripsJournalView: View {
    @StateObject private var viewModel: TripsViewModel
    
    init(token: Binding<String>, refreshToken: Binding<String>,
         serverUrl: Binding<String>, car: Binding<Car?>) {
        _viewModel = StateObject(
            wrappedValue: TripsViewModel(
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
                ForEach(viewModel.items) { trip in
                    NavigationLink(destination: TripInfoView(trip: trip, car: viewModel.session.car, session: viewModel.session)) {
                        TripPreview(trip: trip)
                    }.buttonStyle(.plain).navigationLinkIndicatorVisibility(.visible).onAppear { loadMoreIfNeeded(current: trip) }
                }

                if viewModel.isLoading {
                    ProgressView().padding()
                } else if viewModel.error != nil {
                    Text(viewModel.error!)
                    Button("Retry") { viewModel.fetchNextPage() }
                } else if viewModel.items.isEmpty {
                    NoDataView("No Trips", warning: .for(viewModel.session.car.wrappedValue, baseUrl: viewModel.session.serverUrl.wrappedValue))
                }
                
            }
            .padding(.horizontal)
        }
        .task { viewModel.fetchNextPage() }
        .refreshable { viewModel.refresh() }
    }

    private func loadMoreIfNeeded(current trip: CRMTrip) {
        let threshold = viewModel.items.suffix(5)
        guard threshold.contains(where: { $0.id == trip.id }) else { return }
        withAnimation {
            viewModel.fetchNextPage()
        }
    }
}
