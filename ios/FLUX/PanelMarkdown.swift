import Foundation
import SwiftUI

struct PanelMarkdownContent {
    enum Fragment {
        case text(AttributedString)
        case image(URL, alt: String)
    }

    struct Block: Identifiable {
        let id: Int
        let components: [PresentationIntent.IntentType]
        var text: AttributedString

        var kind: PresentationIntent.Kind? { components.first?.kind }

        var tableID: Int? {
            components.first {
                if case .table = $0.kind { return true }
                return false
            }?.identity
        }

        var rowID: Int? {
            components.first {
                switch $0.kind {
                case .tableHeaderRow, .tableRow: true
                default: false
                }
            }?.identity
        }

        var isTableHeader: Bool {
            components.contains { $0.kind == .tableHeaderRow }
        }

        var quote: Bool {
            components.contains { $0.kind == .blockQuote }
        }

        var listPrefix: String? {
            guard let item = components.firstIndex(where: {
                if case .listItem = $0.kind { return true }
                return false
            }), case .listItem(let number) = components[item].kind else { return nil }

            let containers = components.suffix(from: item + 1)
            let list = containers.first { [.orderedList, .unorderedList].contains($0.kind) }
            return list?.kind == .orderedList ? "\(number)." : "•"
        }

        var listDepth: Int {
            components.count {
                if case .listItem = $0.kind { return true }
                return false
            }
        }

        var fragments: [Fragment] {
            var result: [Fragment] = []
            var inline = AttributedString()
            for run in text.runs {
                let value = AttributedString(text[run.range])
                if let url = run.imageURL?.absoluteURL, ["http", "https"].contains(url.scheme?.lowercased()) {
                    if !inline.characters.isEmpty {
                        result.append(.text(inline))
                        inline = AttributedString()
                    }
                    result.append(.image(url, alt: String(value.characters)))
                } else {
                    inline.append(value)
                }
            }
            if !inline.characters.isEmpty { result.append(.text(inline)) }
            return result
        }
    }

    struct Row: Identifiable {
        let id: Int
        var cells: [Block]
        var heading: Bool { cells.first?.isTableHeader == true }
    }

    enum Section: Identifiable {
        case block(Block)
        case table(Int, [Row])

        var id: Int {
            switch self {
            case .block(let block): block.id
            case .table(let id, _): id
            }
        }
    }

    let sections: [Section]

    init(_ source: String, baseURL: URL? = nil) {
        guard let parsed = try? AttributedString(markdown: source, baseURL: baseURL), !parsed.characters.isEmpty else {
            sections = [.block(Block(id: -1, components: [], text: AttributedString(source)))]
            return
        }

        var blocks: [Block] = []
        for run in parsed.runs {
            let components = run.presentationIntent?.components ?? []
            let text = AttributedString(parsed[run.range])
            if let last = blocks.indices.last, blocks[last].components == components {
                blocks[last].text.append(text)
            } else {
                blocks.append(Block(id: components.first?.identity ?? -(blocks.count + 1), components: components, text: text))
            }
        }

        var output: [Section] = []
        for block in blocks {
            if let table = block.tableID, let row = block.rowID {
                if let existing = output.last, case .table(let id, var rows) = existing, id == table {
                    if let last = rows.indices.last, rows[last].id == row {
                        rows[last].cells.append(block)
                    } else {
                        rows.append(Row(id: row, cells: [block]))
                    }
                    output[output.count - 1] = .table(id, rows)
                } else {
                    output.append(.table(table, [Row(id: row, cells: [block])]))
                }
            } else {
                output.append(.block(block))
            }
        }
        sections = output
    }

    var excerpt: AttributedString {
        switch sections.first {
        case .block(let block): block.text
        case .table(_, let rows): rows.first?.cells.first?.text ?? AttributedString()
        case nil: AttributedString()
        }
    }
}

struct PanelMarkdown: View {
    @Environment(\.native) private var palette
    let source: String
    let panel: URL
    var excerpt = false

    var body: some View {
        let content = PanelMarkdownContent(source, baseURL: panel.appending(path: "", directoryHint: .isDirectory))
        Group {
            if excerpt {
                Text(content.excerpt)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(content.sections) { section in
                        switch section {
                        case .block(let block): bodyForBlock(block)
                        case .table(_, let rows): table(rows)
                        }
                    }
                }
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            switch url.scheme?.lowercased() {
            case "https", "http", "mailto": return .systemAction(url.absoluteURL)
            default: return .discarded
            }
        })
    }

    @ViewBuilder
    private func bodyForBlock(_ block: PanelMarkdownContent.Block) -> some View {
        switch block.kind {
        case .header(let heading):
            blockContent(block).font(heading < 3 ? .title3.weight(.semibold) : .headline)
                .accessibilityAddTraits(.isHeader)
        case .codeBlock:
            ScrollView(.horizontal) {
                Text(block.text).font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(10)
            }
            .background(palette.canvas, in: RoundedRectangle(cornerRadius: 12))
        case .thematicBreak:
            NativeDivider()
        default:
            if let prefix = block.listPrefix {
                HStack(alignment: .top, spacing: 6) {
                    Text(prefix).foregroundStyle(palette.secondary)
                    blockContent(block)
                }
                .padding(.leading, CGFloat(max(0, block.listDepth - 1)) * 12)
            } else if block.quote {
                blockContent(block).foregroundStyle(palette.secondary).italic().padding(.leading, 10)
            } else {
                blockContent(block)
            }
        }
    }

    private func table(_ rows: [PanelMarkdownContent.Row]) -> some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                ForEach(rows) { row in
                    GridRow {
                        ForEach(row.cells) { cell in
                            blockContent(cell)
                                .font(.subheadline.weight(row.heading ? .semibold : .regular))
                                .accessibilityAddTraits(row.heading ? .isHeader : [])
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func blockContent(_ block: PanelMarkdownContent.Block) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(block.fragments.enumerated()), id: \.offset) { _, fragment in
                switch fragment {
                case .text(let value):
                    Text(value)
                case .image(let url, let alt):
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFit()
                                .frame(maxHeight: 280)
                                .accessibilityLabel(alt)
                        } else if phase.error != nil {
                            if !alt.isEmpty { Label(alt, systemImage: "photo").foregroundStyle(palette.secondary) }
                        } else {
                            ProgressView().accessibilityLabel(alt.isEmpty ? "正在加载图片" : alt)
                        }
                    }
                }
            }
        }
    }
}
