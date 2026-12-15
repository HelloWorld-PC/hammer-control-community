import SwiftUI

/// A small Markdown renderer for release notes. It handles the block syntax
/// the notes use (headings, bullets, paragraphs) and lets AttributedString
/// handle inline styles such as bold, code spans and links.
struct MarkdownText: View {
    let markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private enum Block {
        case heading(Int, String)
        case bullet(String)
        case paragraph(String)
        case spacer
    }

    private var blocks: [Block] {
        markdown.components(separatedBy: .newlines).map { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                return .spacer
            }

            if trimmed.hasPrefix("### ") {
                return .heading(3, String(trimmed.dropFirst(4)))
            }

            if trimmed.hasPrefix("## ") {
                return .heading(2, String(trimmed.dropFirst(3)))
            }

            if trimmed.hasPrefix("# ") {
                return .heading(1, String(trimmed.dropFirst(2)))
            }

            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                return .bullet(String(trimmed.dropFirst(2)))
            }

            return .paragraph(trimmed)
        }
    }

    @ViewBuilder
    private func view(for block: Block) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(inline(text))
                .font(
                    .system(
                        size: level == 1 ? 15 : (level == 2 ? 13 : 11),
                        weight: .semibold
                    )
                )
                .foregroundStyle(.primary)
                .padding(.top, level == 1 ? 6 : 3)
                .fixedSize(horizontal: false, vertical: true)

        case .bullet(let text):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Circle()
                    .fill(Brand.forge)
                    .frame(width: 3, height: 3)

                Text(inline(text))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

        case .paragraph(let text):
            Text(inline(text))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

        case .spacer:
            Color.clear.frame(height: 2)
        }
    }

    private func inline(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }
}
