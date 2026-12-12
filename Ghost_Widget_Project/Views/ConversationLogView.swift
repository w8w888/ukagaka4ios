import SwiftUI

/// The widget's recent lines, newest first, for catching up on what was said.
struct ConversationLogView: View {
    let groupURL: URL?
    @State private var lines: [LoggedLine] = []
    @State private var confirmClear = false
    /// Each ghost's character names (sakuraname, keroname), looked up once per ghost
    @State private var names: [String: [String]] = [:]

    var body: some View {
        List {
            if lines.isEmpty {
                Text("Nothing yet. Lines appear here once the widget has shown them.").foregroundColor(.secondary)
            } else {
                Text("Press and hold a line to copy, translate or share it.").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(lines) { line in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(speakerName(line)).font(.caption.bold())
                        Spacer()
                        Text(line.date.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundColor(.secondary)
                    }
                    Text(line.text)
                }
                .padding(.vertical, 2)
                .lineActions(line.text)
            }
        }
        .navigationTitle("Conversation Log")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Clear", role: .destructive) { confirmClear = true }.disabled(lines.isEmpty)
            }
        }
        .alert("Clear Conversation Log", isPresented: $confirmClear) {
            Button("Clear", role: .destructive) { ConversationLog.clear(); reload() }
            Button("Cancel", role: .cancel) { }
        } message: { Text("Remove every line from the log?") }
        .refreshable { reload() }
        .onAppear { reload() }
    }

    private func reload() {
        lines = ConversationLog.shown().reversed()
        for ghost in Set(lines.map(\.ghost)) where names[ghost] == nil {
            let entries = GhostDictionary.load(ghostName: ghost, groupURL: groupURL).entries
            names[ghost] = ["sakuraname", "keroname"].map { entries[$0]?.first?.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")) ?? "" }
        }
    }

    /// The character's name from the ghost's dictionary (sakuraname / keroname), else "Character A" / "Character B"
    private func speakerName(_ line: LoggedLine) -> String {
        if line.speaker >= 2 { return "Character \(line.speaker) · \(line.ghost)" }
        let name = names[line.ghost]?[line.speaker == 0 ? 0 : 1] ?? ""
        let fallback = line.speaker == 0 ? "Character A" : "Character B"
        return "\(name.isEmpty ? fallback : name) · \(line.ghost)"
    }
}
