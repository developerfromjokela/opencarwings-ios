//
//  ABSEventsViewModel.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 25.10.2026.
//

import Foundation
import SwiftUI
import RestAPI
import Get

class ExcessiveIdlingViewModel: PaginationViewModel<CRMExcessiveIdlingRecord> {
    public init(session: SessionBindings) {
        super.init(session: session, loader: { session, page in
            try await session.authorized { client in
                let trips = Paths.api.car.vin(session.car.wrappedValue?.vin ?? "").probe.excessiveIdling
                let reqResult = try await client.send(page != nil ? trips.getPage(url: page!) : trips.get())
                return Page(items: reqResult.value.results, next: reqResult.value.next)
            }
        })
    }
}
