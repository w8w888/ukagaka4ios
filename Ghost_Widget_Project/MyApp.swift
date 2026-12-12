import SwiftUI
import WidgetKit

@main
struct MyApp: App {
    init() {
        // The app's own plugins for ghosts (the clipboard), before any ghost runs here
        StagePlugins.register()
    }

    var body: some Scene {
        WindowGroup {
            // A splash, the welcome tour the first time, then the stage; Settings opens from its menu
            AppRoot()
                .onAppear {
                    WidgetCenter.shared.reloadAllTimelines()
                }
                .modifier(OpensGhostLinks())
        }
    }
}

/// A ghost's link tapped in the widget (SakuraScript.link) comes to the app when the system hands it over rather than
/// opening it: open the page. A `ukagaka://` link (Shortcuts, other apps) is an SSTP request for the stage; a .nar
/// opened in the app, a package to install.
struct OpensGhostLinks: ViewModifier {
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content.onOpenURL { url in
            if url.scheme == "https" || url.scheme == "http" { openURL(url) }
            else if let request = SSTPRequest(link: url) { SSTPLinks.shared.pending.append(request) }
            // A .nar opened in the app (Files, Safari, Mail, AirDrop): installed once the stage is up
            else if url.isFileURL, ["nar", "zip"].contains(url.pathExtension.lowercased()) { OpenedPackages.shared.pending.append(url) }
        }
    }
}
