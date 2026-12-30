import SwiftUI

/// The folder stays a normal navigation destination, so keyboard navigation,
/// drag handling, browser buttons and context menus share the original paths.
struct FolderPanel<Actions: View>: View {
    @ObservedObject var session: Session
    let pointer: GridPointer
    @ViewBuilder var actions: () -> Actions
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let parent = session.parent(of: session.group) ?? Layout.home
        ZStack {
            if !opaque {
                FolderBackdrop(session: session, parent: parent).blur(radius: 13).opacity(0.30)
                    .accessibilityHidden(true).allowsHitTesting(false)
            }
            Color.black.opacity(0.19)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            VStack(spacing: 10) {
                HStack(spacing: 6) {
                    Button { session.back() } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "chevron.left").font(.body.bold()).foregroundStyle(session.tint)
                            Text(session.label(session.group)).font(.title3.bold()).lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 9).frame(height: 36).contentShape(Rectangle())
                    }
                    .buttonStyle(Press())
                    .gridTarget(.group(parent))
                    .help(session.t(.back) + "  Esc")
                    if session.editingLayout {
                        Button { session.begin(.rename(session.group)) } label: {
                            Image(systemName: "pencil").frame(width: 30, height: 32)
                        }.buttonStyle(Press()).accessibilityLabel(session.t(.styleFolder))
                    }
                    Button {
                        session.expandedFolder = session.group
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 30, height: 32)
                    }
                    .buttonStyle(Press()).help(session.t(.expandFolder)).accessibilityLabel(session.t(.expandFolder))
                    #if WINDOW_TESTS
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.expandFolderFrame = $0 }
                    #endif
                    actions()
                }.padding(.horizontal, 5)
                GridPage(session: session, screen: GridScreen(session), leaving: false)
                    .frame(height: CGFloat(session.rows) * 114)
                if let notice = session.notice {
                    HStack {
                        Text(session.t(notice.key, notice.context)).font(.callout).lineLimit(3)
                        if notice.key == .accessRequired {
                            Button(session.t(.settings), action: SystemActions.openAccessibility)
                                .buttonStyle(.plain).fontWeight(.semibold)
                        }
                        Button { session.notice = nil } label: {
                            Image(systemName: "xmark.circle").frame(width: 24, height: 24)
                        }.buttonStyle(.plain).accessibilityLabel(session.t(.close))
                    }.foregroundStyle(session.tint)
                }
            }
            .padding(17).frame(width: 426)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("ApsioGrid")) } action: {
                pointer.folderFrame = $0
            }
            .onDisappear { pointer.folderFrame = .null }
            .background {
                if session.preferences.liquidGlass {
                    GlassSurface(tint: session.tint, radius: 32, depth: 0.88)
                } else {
                    RoundedRectangle(cornerRadius: 32, style: .continuous)
                        .fill(Theme.panel.opacity(opaque ? 1 : 0.94))
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 32, style: .continuous).strokeBorder(Theme.line).allowsHitTesting(false))
            .shadow(color: .black.opacity(0.24), radius: 28, y: 12)
        }
    }
}

private struct FolderBackdrop: View {
    let session: Session
    let parent: String

    var body: some View {
        let columns = session.preferences.desktop.columns
        let rows = session.preferences.desktop.rows
        let list = parent == Layout.home ? session.homeProjection?.items ?? session.homeOrder : session.children(parent)
        let index = list.firstIndex(of: session.group) ?? 0
        let visible = list.dropFirst(index / (columns * rows) * columns * rows).prefix(columns * rows)
        GeometryReader { proxy in
            let cell = proxy.size.width / CGFloat(columns)
            let row = proxy.size.height / CGFloat(rows)
            let side = min(cell * 0.76, row * 0.72, session.preferences.iconSize)
            ZStack {
                ForEach(Array(visible.enumerated()), id: \.offset) { slot, item in
                    Group {
                        if let app = session.apps[item] {
                            Image(nsImage: Icons.image(app)).resizable()
                        } else if !Layout.isGap(item) {
                            FolderBadge(session: session, style: session.layout.styles?[item] ?? FolderStyle(),
                                        children: session.children(item), side: side * 0.81)
                        }
                    }
                    .frame(width: side, height: side)
                    .position(x: (CGFloat(slot % columns) + 0.5) * cell, y: (CGFloat(slot / columns) + 0.5) * row)
                }
            }
        }
        .padding(.horizontal, 32).padding(.top, 56).padding(.bottom, 34)
    }
}
