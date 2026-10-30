//
//  EcoTree.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 26.10.2026.
//

import SwiftUI

struct EcoTreeIcon: View {
    let value: Double
    var size: CGFloat = 36
    var imagePrefix = "eco_tree_"
 
    private var full: Int { Int(max(value, 0)) }
 
    private var segments: Int {
        let remainder = max(value, 0) - Double(full)
        return min(Int(remainder * 5 + 1e-6), 4)
    }
 
    var body: some View {
        HStack(spacing: 2) {
            if full == 0 && segments == 0 {
                tree(0)
            } else {
                if full > 5 {
                    tree(5)
                } else {
                    ForEach(0..<full, id: \.self) { _ in tree(5) }
                }
                if segments > 0 {
                    tree(segments)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value.formatted(.number.precision(.fractionLength(1)))) eco trees")
    }
 
    private func tree(_ variant: Int) -> some View {
        Image("\(imagePrefix)\(variant)")
            .resizable()
            .scaledToFit()
            .frame(height: size)
    }
}
 
struct EcoTreeTile: View {
    let value: Double?
 
    var body: some View {
        VStack(alignment: .center, spacing: 5) {
            EcoTreeIcon(value: value ?? 0, size: 44)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}
