import SwiftUI
import UniformTypeIdentifiers

struct FileShelfView: View {
    @EnvironmentObject var shelf: FileShelfStore
    @EnvironmentObject var hover: HoverController
    @State private var targeted = false

    private let columns = [GridItem(.adaptive(minimum: 92, maximum: 118), spacing: 10)]

    var body: some View {
        VStack(spacing: 10) {
            header
            if shelf.items.isEmpty { prompt } else { grid }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(targeted ? Theme.codex.opacity(0.10) : Theme.surface.opacity(0.72))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(targeted ? Theme.codex.opacity(0.45) : Theme.cardStroke, lineWidth: 1))
        )
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            hover.holdOpen(seconds: 3)
            handleDrop(providers)
            return true
        }
        .onChange(of: targeted) { _, isOver in if isOver { hover.holdOpen(seconds: 3) } }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(L("files.title"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
            if !shelf.items.isEmpty {
                Text("\(shelf.items.count)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.muted)
            }
            Spacer()
            if !shelf.items.isEmpty {
                Button(L("files.clear")) { shelf.clear() }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.quota(1.0))
            }
        }
    }

    private var prompt: some View {
        VStack(spacing: 8) {
            Image(systemName: "arrow.down.doc")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(targeted ? Theme.codex : Theme.muted)
            Text(targeted ? L("files.drop_active") : L("files.drop_prompt"))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
            Text(L("files.subtitle"))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.quiet)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(shelf.items) { item in cell(item) }
            }
            .padding(.vertical, 2)
        }
    }

    private func cell(_ item: ShelfItem) -> some View {
        VStack(spacing: 6) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.storedPath))
                .resizable()
                .frame(width: 38, height: 38)
            Text(item.name)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .truncationMode(.middle)
                .frame(height: 25)
            Text(byteString(item.size))
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(Theme.quiet)
                .lineLimit(1)
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 92)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.06), lineWidth: 0.5))
        .onTapGesture(count: 2) { shelf.open(item) }
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .contextMenu {
            Button(L("files.open")) { shelf.open(item) }
            Button(L("files.reveal")) { shelf.reveal(item) }
            Divider()
            Button(L("files.remove"), role: .destructive) { shelf.remove(item) }
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) {
        for provider in providers where provider.canLoadObject(ofClass: URL.self) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, url.isFileURL else { return }
                DispatchQueue.main.async { shelf.add(urls: [url]) }
            }
        }
    }

    private func byteString(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }
}
