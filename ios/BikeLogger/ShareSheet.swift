import SwiftUI
import UIKit

extension View {
    /// Opens the system share sheet for `url` while it's set, and calls `closed` when the
    /// sheet goes away.
    func shareSheet(for url: URL?, closed: @escaping () -> Void) -> some View {
        background(SharePresenter(url: url, closed: closed))
    }
}

/// An empty view controller behind the page that presents the share sheet.
private struct SharePresenter: UIViewControllerRepresentable {
    let url: URL?
    let closed: () -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        UIViewController()
    }

    func updateUIViewController(_ host: UIViewController, context: Context) {
        guard let url, host.presentedViewController == nil else { return }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, _, _, _ in
            closed()
        }
        host.present(sheet, animated: true)
    }
}
