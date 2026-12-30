import SwiftUI
import TinyDictateCore

struct HistoryView: View {

    @Environment(AppModel.self) private var model

    var body: some View {

        VStack(spacing: 0) {

            if self.model.history.entries.isEmpty {

                Text("No history yet")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {

                List(self.model.history.entries) { entry in

                    self.row(entry)
                }
                .scrollContentBackground(.hidden)
            }
            Hairline()
            Button("Clear History") { self.model.history.clear() }
                .buttonStyle(QuietButtonStyle())
                .disabled(self.model.history.entries.isEmpty)
                .padding(Theme.Spacing.xs)
                .accessibilityIdentifier("main.history.clearButton")
        }
        .background(Theme.Palette.sidebar)
    }

    private func row(_ entry: HistoryEntry) -> some View {

        let isRightToLeft = TextDirection.isRightToLeft(entry.text)
        return VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {

            Text(entry.text)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, isRightToLeft ? .rightToLeft : .leftToRight)
            HStack {

                Text(entry.date, format: .dateTime.month().day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Copy", systemImage: "doc.on.doc") { self.model.copy(entry.text) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("main.history.copyButton")
            }
        }
        .padding(.vertical, Theme.Spacing.xxs)
    }
}
