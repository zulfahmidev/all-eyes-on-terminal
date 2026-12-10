import SwiftUI

/// Search box for variable lists (matches names and values).
struct VariableSearchField: View {
    @Binding var text: String
    var placeholder = "Search variables"

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.hoverPlain)
                .help("Clear search")
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.06)))
    }
}

/// "No variables match …" placeholder.
struct NoVariableMatches: View {
    let query: String

    var body: some View {
        Text("No variables match \u{201C}\(query.trimmingCharacters(in: .whitespaces))\u{201D}.")
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.vertical, 6)
    }
}
