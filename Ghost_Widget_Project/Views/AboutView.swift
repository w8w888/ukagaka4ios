import SwiftUI

/// About the app, and the licences of the software it includes (the ghosts' engines, and the libraries they and the
/// app use). Their licences ask for these notices to ship with the app.
struct AboutView: View {
    var body: some View {
        List {
            Section(footer: Text("Ghosts run on their own engines (Kawari, Satori and YAYA), built into the app from their open-source code. Ghosts, shells and balloons belong to their authors.")) {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            }
            Section(header: Text("Open-Source Software and Photos")) {
                ForEach(Licenses.all) { entry in
                    NavigationLink {
                        ScrollView {
                            Text(entry.text)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding()
                        }
                        .navigationTitle(entry.name)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.name)
                            Text("\(entry.use) · \(entry.licence)").font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("About")
    }
}
