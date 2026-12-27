import SwiftUI

struct UnreadableFilesSheet: View {
    let paths: [String]
    var movie: String?
    var sources: [String] = []
    let onContinue: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PromptMovieLine(movie: movie, cards: PromptMovieLine.cards(holding: paths, among: sources))
            Text(LeftOutItem.question(paths))
                .font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(paths, id: \.self) { path in
                        Text((path as NSString).lastPathComponent)
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 200)
            HStack {
                Button("Cancel", role: .cancel, action: onCancel)
                Spacer()
                Button("Continue Anyway", action: onContinue)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 420)
    }
}
