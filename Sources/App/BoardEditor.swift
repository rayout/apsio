import SwiftUI

struct BoardEditor: View {
    @ObservedObject var session: Session
    @ObservedObject var draft: BoardDraft
    private enum Field { case primary, websiteName }
    @FocusState private var focus: Field?
    @ViewState private var choosing = false
    @ViewState private var dropping = false

    private var title: Phrase {
        switch draft.action {
        case .page: return draft.target == nil ? .boardNew : .boardRename
        case .group: return draft.target == nil ? .boardNewGroup : .boardRenameGroup
        case .note: return .boardNote
        case .widgetHelp: return .boardAppleWidgets
        case .website: return draft.target == nil ? .boardAddSite : .boardEditSite
        case .application: return .boardChooseApp
        case .favorite: return .favorite
        case .deletePage: return .boardDelete
        case .deleteGroup: return .boardDeleteGroup
        }
    }

    private var removing: Bool { draft.action == .deletePage || draft.action == .deleteGroup }

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 9) {
                Image(systemName: symbol).foregroundStyle(session.tint)
                Text(session.t(title)).lineLimit(1).minimumScaleFactor(0.85)
            }
            .font(.system(size: 19, weight: .semibold))

            if draft.action == .widgetHelp {
                widgetHelp
            } else if removing {
                Text(session.t(draft.action == .deletePage ? .boardConfirmDelete : .boardConfirmGroup, draft.name))
                    .foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            } else {
                if draft.action == .website || draft.action == .application { groupPicker }
                switch draft.action {
                case .website: website
                case .application, .favorite: application
                case .note: note
                default: nameField
                }
            }

            if let error = draft.problem {
                Text(session.t(error)).font(.system(size: 13)).foregroundStyle(session.tint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                if draft.action == .note {
                    Text("\(draft.name.count) / \(BoardPage.maxNoteLength)").monospacedDigit()
                        .foregroundStyle(draft.name.count > BoardPage.maxNoteLength ? session.tint : Theme.muted)
                        .font(.system(size: 12))
                }
                if draft.action == .widgetHelp {
                    Button(action: openWidgetGuide) {
                        Label(session.t(.boardAppleGuide), systemImage: "arrow.up.right")
                            .foregroundStyle(session.tint)
                    }.buttonStyle(.plain)
                }
                Spacer()
                if draft.action != .widgetHelp {
                    Button(action: session.cancelBoardEditor) {
                        Text(session.t(.cancel)).padding(.horizontal, 15).frame(height: 34)
                    }
                    .buttonStyle(Press(fill: Theme.surface.opacity(0.07)))
                }
                if draft.action != .application && draft.action != .favorite {
                    Button { session.saveBoardEditor() } label: {
                        Text(session.t(draft.action == .widgetHelp ? .done : (removing ? .boardDeleteAction : .save)))
                            .fontWeight(.semibold)
                            .foregroundStyle(removing ? Color.white : Theme.base)
                            .padding(.horizontal, 20).frame(height: 34)
                    }
                    .buttonStyle(Press(fill: removing ? Color(red: 0.79, green: 0.15, blue: 0.19) : session.tint))
                    .disabled(draft.loading)
                    .help(draft.action == .note ? "⌘↩" : "↩")
                }
            }
        }
        .font(.system(size: 14))
        .frame(width: 414)
        .padding(24)
        .background {
            RoundedRectangle(cornerRadius: 22).fill(Theme.panel)
                .shadow(color: .black.opacity(0.36), radius: 32, y: 12)
        }
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Theme.line).allowsHitTesting(false))
        .onAppear {
            guard !removing, draft.action != .widgetHelp else { return }
            // AppKit restores the menu's old responder as tracking ends. Request focus
            // once the new text control is mounted, unless the user already picked one.
            DispatchQueue.main.async {
                guard session.boardDraft === draft, focus == nil else { return }
                focus = .primary
            }
        }
    }

    private var symbol: String {
        switch draft.action {
        case .website: return "globe"
        case .application: return "app.dashed"
        case .favorite: return "star.fill"
        case .note: return "note.text"
        case .widgetHelp: return "rectangle.3.group"
        case .page: return "rectangle.stack"
        case .group: return "rectangle.grid.1x2"
        default: return "trash"
        }
    }

    private var widgetHelp: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .center, spacing: 14) {
                HStack(spacing: 5) {
                    ForEach(["fn", "N"], id: \.self) { key in
                        Text(key).font(.system(size: 16, weight: .semibold, design: .rounded))
                            .frame(width: 32, height: 34).foregroundStyle(session.tint)
                            .background(session.tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(session.tint.opacity(0.28)))
                    }
                }
                Text(session.t(.boardSystemHint))
            }
            Divider()
            HStack(spacing: 14) {
                Image(systemName: "iphone").font(.system(size: 33, weight: .light))
                    .foregroundStyle(session.tint).frame(width: 69)
                Text(session.t(.boardPhoneHint))
            }
        }
        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
    }

    private func openWidgetGuide() {
        let locales: [Language: String] = [.en: "en-us", .ru: "ru-ru", .es: "es-es", .de: "de-de"]
        let language = locales[session.strings.language] ?? "en-us"
        if let page = try? BoardSite(name: "Apple", address: "https://support.apple.com/\(language)/guide/mac-help/mchl52be5da5/mac") {
            session.cancelBoardEditor()
            session.visit(page)
        }
    }

    @ViewBuilder private var groupPicker: some View {
        if let page = session.surfacePage, page.groups.count > 1 {
            HStack {
                Text(session.t(.boardGroup)).foregroundStyle(Theme.muted)
                Spacer()
                Picker(session.t(.boardGroup), selection: $draft.group) {
                    ForEach(page.groups) { group in Text(session.groupTitle(group)).tag(Optional(group.id)) }
                }
                .labelsHidden().frame(width: 260)
                .accessibilityLabel(session.t(.boardGroup))
                .onChange(of: draft.group) { _, _ in draft.problem = nil }
            }
        }
    }

    private func border(_ field: Field) -> Color {
        focus == field ? session.tint.opacity(0.75) : Theme.line
    }

    private var nameField: some View {
        let prompt: Phrase = draft.action == .page ? .boardName : .boardGroupName
        return TextField(session.t(prompt), text: $draft.name)
            .focused($focus, equals: .primary)
            .modifier(BoardField(border: border(.primary)))
            .accessibilityLabel(session.t(prompt))
            .onChange(of: draft.name) { _, _ in draft.problem = nil }
    }

    private var website: some View {
        HStack(alignment: .top, spacing: 19) {
            Group {
                if let site = try? BoardSite(name: draft.name, address: draft.address, picture: draft.picture) {
                    WebsiteBadge(site: site, tint: session.tint, side: 65)
                } else {
                    Image(systemName: "globe").font(.system(size: 32, weight: .light)).foregroundStyle(session.tint)
                        .frame(width: 65, height: 65).background(session.tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .frame(width: 72, height: 80)
            .overlay {
                if dropping { RoundedRectangle(cornerRadius: 16).strokeBorder(session.tint, style: StrokeStyle(lineWidth: 2, dash: [4, 4])) }
            }
            VStack(alignment: .leading, spacing: 10) {
                TextField("https://example.com", text: $draft.address).focused($focus, equals: .primary)
                    .modifier(BoardField(border: border(.primary))).accessibilityLabel(session.t(.boardAddress))
                TextField(session.t(.boardNameHint), text: $draft.name)
                    .focused($focus, equals: .websiteName)
                    .modifier(BoardField(border: border(.websiteName))).accessibilityLabel(session.t(.boardSiteName))
                    .onChange(of: draft.name) { _, _ in draft.problem = nil }
                HStack(spacing: 8) {
                    if draft.loading {
                        ProgressView().controlSize(.small)
                    } else if draft.picture != nil {
                        Button { draft.picture = nil } label: {
                            Label(session.t(.boardResetIcon), systemImage: "arrow.counterclockwise")
                        }.buttonStyle(.plain)
                    } else {
                        let origin = SiteIcon.origin(for: draft.address)
                        Button { draft.loadIcon() } label: {
                            Label(session.t(.boardIcon), systemImage: "arrow.down.circle")
                        }
                        .buttonStyle(.plain).disabled(origin == nil)
                        .help(origin.map { session.t(.boardIconHint, $0.host ?? "") } ?? session.t(.boardIcon))
                    }
                    if !draft.loading {
                        Spacer(minLength: 2)
                        Button { choosing = true } label: {
                            Label(session.t(draft.picture == nil ? .choosePicture : .replacePicture),
                                  systemImage: "photo.badge.plus")
                        }
                        .buttonStyle(.plain)
                        .disabled(BoardSite.url(draft.address) == nil)
                        .help(session.t(.dropPicture))
                    }
                }
                .font(.system(size: 12.5, weight: .medium)).foregroundStyle(session.tint)
                .lineLimit(1).minimumScaleFactor(0.82).frame(height: 20)
            }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: FolderPicture.formats) { result in
            guard session.boardDraft === draft else { return }
            switch result {
            case .success(let file): draft.importIcon(file)
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled { draft.problem = .invalidPicture }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard urls.count == 1, let file = urls.first, file.isFileURL, !draft.loading,
                  session.boardDraft === draft, BoardSite.url(draft.address) != nil else { return false }
            draft.importIcon(file)
            return true
        } isTargeted: { hovering in dropping = hovering && BoardSite.url(draft.address) != nil }
    }

    private var application: some View {
        let apps = session.boardApps(matching: draft.name)
        return VStack(spacing: 10) {
            TextField(session.t(.search), text: $draft.name).focused($focus, equals: .primary)
                .modifier(BoardField(border: border(.primary))).accessibilityLabel(session.t(.search))
                .onChange(of: draft.name) { _, _ in draft.problem = nil }
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(apps) { app in
                        Button { session.saveBoardEditor(app: app) } label: {
                            HStack(spacing: 10) {
                                Image(nsImage: Icons.image(app)).resizable().frame(width: 32, height: 32)
                                Text(app.name).lineLimit(1)
                                Spacer()
                                Image(systemName: "plus").foregroundStyle(session.tint)
                            }.padding(.horizontal, 9).frame(height: 38).contentShape(Rectangle())
                        }
                        .buttonStyle(Press(fill: app.id == apps.first?.id ? session.tint.opacity(0.085) : .clear))
                        .help(app.url.path)
                    }
                }
            }
            .frame(height: 240)
            .overlay {
                if apps.isEmpty { Text(session.t(.noResults)).foregroundStyle(Theme.muted) }
            }
        }
    }

    private var note: some View {
        TextEditor(text: $draft.name)
            .focused($focus, equals: .primary).scrollContentBackground(.hidden).frame(height: 140)
            .padding(9).background(Theme.input, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(border(.primary)).allowsHitTesting(false))
            .accessibilityLabel(session.t(.boardNote))
            .onChange(of: draft.name) { _, new in
                draft.problem = new.count > BoardPage.maxNoteLength ? .boardNoteLimit : nil
            }
    }
}

private struct BoardField: ViewModifier {
    let border: Color

    func body(content: Content) -> some View {
        content.textFieldStyle(.plain).font(.system(size: 14)).padding(.horizontal, 12).frame(height: 36)
            .background(Theme.input, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(border).allowsHitTesting(false))
    }
}
