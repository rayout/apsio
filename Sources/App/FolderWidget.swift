import SwiftUI
import AppKit

/// Three local directory shortcuts. Never enumerate a directory or access its
/// contents just to draw the widget. Only a deliberate click resolves the path.
struct FolderWidget: View {
    @ObservedObject var session: Session
    let page: BoardPage
    let compact: Bool
    @ViewState private var opening: Int?
    @ViewState private var unavailable = false

    private func title(_ url: URL) -> String {
        if let index = BoardPage.standardFolders.firstIndex(where: { $0.path == url.path }) {
            return session.t([Phrase.quickDownloads, .quickDesktop, .quickDocuments][index])
        }
        return url.lastPathComponent
    }

    private func glyph(_ url: URL) -> String {
        switch url.lastPathComponent.lowercased() {
        case "downloads": return "arrow.down"
        case "desktop": return "macwindow"
        case "documents": return "doc.text.fill"
        case "developer", "projects", "code": return "chevron.left.forwardslash.chevron.right"
        case "pictures": return "photo.fill"
        case "movies": return "film"
        case "music": return "music.note"
        default: return "arrow.up.right"
        }
    }

    private var small: Bool { page.usesCompactWidgets }
    private var stacked: Bool { !small && page.widgets.count == 4 }
    private var horizontal: Bool { compact && !small }

    var body: some View {
        let layout = small || horizontal ? AnyLayout(HStackLayout(spacing: small ? 3 : 20))
                                         : AnyLayout(VStackLayout(spacing: stacked ? 4 : 8))
        let shortcuts = stacked ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(alignment: .top, spacing: 5))
        let urls = page.folderURLs
        layout {
            if !small {
                HStack(spacing: 6) {
                    Text(session.t(.folderWidget)).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    folderMenu(urls)
                }
                .padding(.horizontal, 6).frame(maxWidth: horizontal ? 164 : .infinity)
                if horizontal { Rectangle().fill(Theme.line).frame(width: 1, height: 38) }
            }
            shortcuts {
                ForEach(urls.indices, id: \.self) { i in
                    shortcut(urls[i], slot: i)
                }
            }
            if small { folderMenu(urls) }
        }
        .padding(.horizontal, small ? 7 : 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            let shape = RoundedRectangle(cornerRadius: small ? 15 : 19, style: .continuous)
            shape.fill(Theme.surface.opacity(0.055))
                .overlay(shape.fill(RadialGradient(colors: [session.tint.opacity(0.09), .clear],
                                                    center: .bottom, startRadius: 0, endRadius: 154)))
                .overlay(shape.strokeBorder(Theme.line))
        }
        .alert(session.t(.missingFolder), isPresented: $unavailable) {
            Button(session.t(.done), role: .cancel) {}
        }
    }

    @ViewBuilder private func folderMenu(_ urls: [URL]) -> some View {
        if session.canEditSurface {
            Menu {
                ForEach(urls.indices, id: \.self) { i in
                    Button(session.t(.changeFolder, title(urls[i]))) { choose(i) }
                }
                if page.folderPaths != nil {
                    Divider()
                    Button(session.t(.resetFolders)) { session.resetFolders(on: page.id) }
                }
            } label: {
                Image(systemName: "ellipsis").frame(width: 24, height: 22)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .foregroundStyle(session.tint).help(session.t(.folderWidget))
            .accessibilityLabel(session.t(.folderWidget))
        }
    }

    private func shortcut(_ url: URL, slot: Int) -> some View {
        let item = (horizontal || stacked) ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: small ? 3 : 5))
        let tiny = small || stacked
        let tight = small && page.widgets.count == 5
        return Button { reveal(url, slot: slot) } label: {
            item {
                Image(systemName: "folder.fill").resizable().scaledToFit()
                    .foregroundStyle(LinearGradient(colors: [session.tint, session.tint.opacity(0.68)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: tiny ? 26 : 43, height: tiny ? 22 : 36)
                    .overlay {
                        Image(systemName: glyph(url)).font(.system(size: tiny ? 8.5 : 13, weight: .bold))
                            .foregroundStyle(Theme.base).offset(y: tiny ? 1 : 2)
                    }
                Text(title(url)).font(.system(size: stacked ? 13 : (tight ? 11 : 12), weight: .medium))
                    .lineLimit(tight || (!compact && !tiny) ? 2 : 1).multilineTextAlignment(.center)
                    .truncationMode(.middle).minimumScaleFactor(0.86)
                    .frame(height: tight ? 25 : nil, alignment: .top)
                if stacked {
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, stacked ? 6 : 0)
            .frame(maxWidth: .infinity, minHeight: small ? 51 : (stacked ? 29 : (horizontal ? 46 : 70)),
                   alignment: compact || tiny ? .center : .top)
            .padding(.top, compact || tiny ? 0 : 4)
        }
        .buttonStyle(Press(radius: 10)).help(url.path).accessibilityLabel(title(url))
        .disabled(opening != nil)
        #if WINDOW_TESTS
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.folderButtons[slot] = $0 }
        #endif
    }

    private func choose(_ index: Int) {
        guard session.canEditSurface, let window = NSApp.keyWindow, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.treatsFilePackagesAsDirectories = false
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            session.chooseFolder(url, at: index, on: page.id)
        }
    }

    nonisolated static func directory(_ url: URL) -> URL? {
        guard url.isFileURL else { return nil }
        let target = url.resolvingSymlinksInPath()
        guard target.pathExtension.lowercased() != "app",
              let info = try? target.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]),
              info.isDirectory == true, info.isPackage != true else { return nil }
        return target
    }

    private func reveal(_ url: URL, slot: Int) {
        guard opening == nil, !session.modal else { return }
        opening = slot
        let presentation = session.presentation
        Task { @MainActor in
            defer { opening = nil }
            let target = await Task.detached(priority: .userInitiated) { Self.directory(url) }.value
            guard !session.modal, session.presentation == presentation, let current = session.surfacePage,
                  current.id == page.id, current.widgets.contains(.folders), current.folderURLs[slot] == url,
                  NSApp.keyWindow?.isVisible == true else { return }
            if let target, session.openFolder(target) { session.hide() }
            else { unavailable = true }
        }
    }
}
