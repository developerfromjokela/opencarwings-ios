//
//  StatusPageView.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 27.11.2026.
//

import SwiftUI
import WebKit

// The public status page shown inside the app
struct StatusPageView: View {
    let url: URL

    @State private var loading = true
    @State private var failed = false
    @State private var reloadID = UUID()

    var body: some View {
        ZStack {
            StatusWebView(url: url, loading: $loading, failed: $failed)
                .id(reloadID)
            if failed {
                VStack(spacing: 12) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 32))
                        .foregroundStyle(ModernTheme.tertiary)
                    Text("Couldn't load the status page")
                        .font(.system(size: 15, weight: .medium))
                    Button("Try again") {
                        failed = false
                        loading = true
                        reloadID = UUID()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(ModernTheme.background)
            } else if loading {
                ProgressView()
            }
        }
        .background(ModernTheme.background.ignoresSafeArea())
        .navigationTitle(Text("Status page"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Link(destination: url) {
                    Image(systemName: "safari")
                }
                .accessibilityLabel(Text("Open in Safari"))
            }
        }
    }
}

private struct StatusWebView: UIViewRepresentable {
    let url: URL
    @Binding var loading: Bool
    @Binding var failed: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.load(URLRequest(url: url))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let parent: StatusWebView

        init(_ parent: StatusWebView) { self.parent = parent }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.loading = false
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            parent.loading = false
            parent.failed = true
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            parent.loading = false
            parent.failed = true
        }

        // Links off the status page go to Safari
        @MainActor
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            if navigationAction.navigationType == .linkActivated, let target = navigationAction.request.url,
               target.host != parent.url.host {
                await UIApplication.shared.open(target)
                return .cancel
            }
            return .allow
        }
    }
}
