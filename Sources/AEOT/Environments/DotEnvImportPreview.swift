import AEOTCore
import SwiftUI

/// A .env file picked for import, waiting for the user's check (inline, not a sheet).
struct PendingDotEnvImport: Identifiable {
    let id = UUID()
    let fileName: String
    let pairs: [(String, String)]
    let skipped: Int

    /// The variable names in file order, once each.
    var names: [String] {
        var seen = Set<String>()
        return pairs.map(\.0).filter { seen.insert($0).inserted }
    }

    init?(_ picked: (pairs: [(String, String)], skipped: Int, fileName: String)?) {
        guard let picked else { return nil }
        fileName = picked.fileName
        pairs = picked.pairs
        skipped = picked.skipped
    }
}

/// Inline preview of a .env import: the names (never the values), risky ones flagged and
/// unchecked; only the checked names are imported.
struct DotEnvImportPreview: View {
    let pending: PendingDotEnvImport
    let onImport: (_ pairs: [(String, String)], _ skipped: Int) -> Void
    let onCancel: () -> Void
    @State private var chosen: Set<String> = []

    var body: some View {
        let names = pending.names
        VStack(alignment: .leading, spacing: 6) {
            Text("Import \(pending.fileName) \u{2014} \(names.count) variable\(names.count == 1 ? "" : "s")")
                .font(.system(size: 12, weight: .semibold))
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(names, id: \.self) { name in
                        Toggle(isOn: binding(name)) {
                            HStack(spacing: 6) {
                                if EnvRisk.reason(for: name) != nil {
                                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.system(size: 10))
                                }
                                Text(name).font(.system(size: 11, design: .monospaced))
                                if let reason = EnvRisk.reason(for: name) {
                                    Text(reason).font(.system(size: 10)).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 220)
            if pending.skipped > 0 {
                Text("\(pending.skipped) line\(pending.skipped == 1 ? "" : "s") can\u{2019}t be read and will be skipped.")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button("Import \(chosen.count)") {
                    onImport(pending.pairs.filter { chosen.contains($0.0) }, pending.skipped)
                }
                .disabled(chosen.isEmpty)
                // No Return/Esc shortcuts: keys typed in the terminal beside it stay there.
                Button("Cancel", action: onCancel)
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
        .onExitCommand(perform: onCancel)
        .onAppear { chosen = Set(names.filter { EnvRisk.reason(for: $0) == nil }) }
    }

    private func binding(_ name: String) -> Binding<Bool> {
        Binding(get: { chosen.contains(name) }, set: { on in if on { chosen.insert(name) } else { chosen.remove(name) } })
    }
}
