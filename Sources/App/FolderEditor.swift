import SwiftUI

struct FolderEditor: View {
    @ObservedObject var session: Session
    let action: FolderAction
    @FocusState private var focused: Bool
    @ViewState private var tab: Phrase = .iconGallery
    @ViewState private var choosing = false
    @ViewState private var dropTarget = false

    private var page: Bool { if case .namePage = action { return true }; return false }
    private var divider: Bool { if case .divider = action { return true }; return false }
    private var note: Bool { if case .tileNote = action { return true }; return false }
    private var editorIcon: String {
        switch action {
        case .aliases: return "text.magnifyingglass"
        case .tileNote: return "note.text"
        case .divider: return "rectangle.split.1x2"
        case .namePage: return "rectangle.stack"
        default: return "folder"
        }
    }
    private var styling: Bool {
        switch action {
        case .create, .rename: return true
        default: return false
        }
    }

    private var title: Phrase {
        switch action {
        case .aliases: return .aliases
        case .tileNote: return .tileNote
        case .namePage: return .pageName
        case .divider: return .rowDivider
        case .create: return .newFolder
        case .rename: return .renameFolder
        case .dissolve: return .confirmDissolve
        }
    }

    private var button: Phrase {
        switch action {
        case .create: return .create
        case .rename, .namePage, .divider, .aliases, .tileNote: return .save
        case .dissolve: return .dissolve
        }
    }

    private var children: [String] {
        switch action {
        case .create(_, let items): return items
        case .rename(let id): return session.children(id).filter { !Layout.isGap($0) }
        default: return []
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                if !styling {
                    Image(systemName: editorIcon)
                        .foregroundStyle(session.tint)
                }
                Text(session.t(title))
            }
            .font(.system(size: 19, weight: .semibold))
            if case .dissolve = action {
                Text(session.t(.dissolveInfo, session.draft))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else if styling {
                iconEditor
            } else {
                if case .aliases(let id) = action {
                    Text(session.label(id)).font(.headline)
                    Text(session.t(.aliasesHint)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                nameField
                if case .divider(let group, let origin) = action {
                    Picker(session.t(.rowDivider), selection: $session.dividerRow) {
                        ForEach(Array(session.dividerRows), id: \.self) { row in
                            Text(rowLabel(row)).tag(row)
                                .disabled(row != origin && session.layout.rowTitles?[group]?[row] != nil)
                        }
                    }
                    .labelsHidden().frame(maxWidth: .infinity).controlSize(.large)
                }
            }
            if let message = session.notice {
                Text(session.t(message.key, message.context))
                    .font(.system(size: 13)).foregroundStyle(session.tint).fixedSize(horizontal: false, vertical: true)
            }
            controls
        }
        .padding(24)
        .frame(width: styling ? 482 : (note ? 430 : 382))
        .background {
            RoundedRectangle(cornerRadius: 21).fill(Theme.panel)
                .shadow(color: .black.opacity(0.28), radius: 25, y: 10)
        }
        .overlay(RoundedRectangle(cornerRadius: 21).stroke(Theme.line).allowsHitTesting(false))
    }

    private func rowLabel(_ row: Int) -> String {
        let local = row % session.rows
        let position = session.t(.dividerRow, String(local + 1))
        let cells = session.grid.dropFirst(local * session.columns).prefix(session.columns)
        guard let id = cells.first(where: { !Layout.isGap($0) }) else { return position }
        return position + "  ·  " + session.label(id)
    }

    private var placeholder: Phrase {
        switch action {
        case .aliases: return .aliasesExample
        case .tileNote: return .tileNotePlaceholder
        default: return divider ? .dividerName : (page ? .pageName : .folderName)
        }
    }

    private var nameField: some View {
        TextField(session.t(placeholder), text: $session.draft, axis: note ? .vertical : .horizontal)
            .lineLimit(note ? 3...8 : 1...1)
            .textFieldStyle(.plain)
            .font(.system(size: 15))
            .focused($focused)
            .onSubmit { session.submit() }
            .padding(11)
            .background(Theme.input, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(focused ? session.tint.opacity(0.75) : Theme.line))
            .onAppear {
                DispatchQueue.main.async {
                    guard session.editing == action else { return }
                    focused = true
                }
            }
    }

    private var iconEditor: some View {
        VStack(spacing: 16) {
            HStack(spacing: 16) {
                FolderBadge(session: session, style: session.decoration, children: children, side: 72)
                    .frame(width: 82, height: 82)
                    .shadow(color: .black.opacity(0.17), radius: 5, y: 3)
                VStack(alignment: .leading, spacing: 11) {
                    nameField
                    HStack(spacing: 8) {
                        Text(session.t(.folderColor)).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading).lineLimit(1).minimumScaleFactor(0.9)
                        Button { session.decoration.color = nil } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "link").font(.system(size: 11, weight: .semibold))
                                Text(session.t(.iconAuto)).font(.system(size: 12, weight: .medium))
                            }
                            .foregroundStyle(session.decoration.color == nil ? session.tint : Theme.muted)
                            .padding(.horizontal, 6).frame(height: 25).fixedSize()
                        }
                        .buttonStyle(Press(fill: session.decoration.color == nil ? session.tint.opacity(0.13) : Theme.input,
                                           radius: 8, border: session.decoration.color == nil ? session.tint.opacity(0.45) : Theme.line))
                        .help(session.t(.noColor)).accessibilityLabel(session.t(.noColor))
                        .accessibilityAddTraits(session.decoration.color == nil ? .isSelected : [])
                        ColorChoices(session: session, choice: $session.decoration.color)
                    }
                }
            }
            VStack(spacing: 12) {
                HStack(spacing: 3) {
                    segment(.iconGallery, "square.grid.2x2.fill")
                    segment(.iconEmoji, "face.smiling")
                    segment(.iconPicture, "photo")
                }
                .padding(3).background(Theme.input, in: RoundedRectangle(cornerRadius: 11))
                Group {
                    switch tab {
                    case .iconEmoji: emojis
                    case .iconPicture: picturePanel
                    default: gallery
                    }
                }
                .frame(height: 116)
            }
            .disabled(session.importingPicture != nil)
        }
        .onAppear {
            if case .picture = session.decoration.artwork { tab = .iconPicture }
            else if !session.decoration.symbol.isEmpty { tab = .iconEmoji }
            else { tab = .iconGallery }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: FolderPicture.formats) { result in
            guard session.editing == action else { return }
            switch result {
            case .success(let url): session.importPicture(url)
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled { session.notice = Session.Notice(key: .invalidPicture) }
            }
        }
        #if WINDOW_TESTS
        .fileDialogDefaultDirectory(WindowTests.store.directory)
        #endif
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in
            guard urls.count == 1, let url = urls.first, url.isFileURL, session.importingPicture == nil else { return false }
            tab = .iconPicture
            session.importPicture(url)
            return true
        } isTargeted: { dropTarget = $0 }
        .overlay {
            if dropTarget {
                RoundedRectangle(cornerRadius: 14).strokeBorder(session.tint, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                    .background(session.tint.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                    .padding(-6).allowsHitTesting(false)
            }
        }
    }

    private func segment(_ item: Phrase, _ icon: String) -> some View {
        let active = tab == item
        return Button {
            tab = item
            if session.notice?.key == .invalidPicture || session.notice?.key == .largePicture { session.notice = nil }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(session.t(item))
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(active ? session.tint : Theme.muted)
            .frame(maxWidth: .infinity, minHeight: 31)
        }
        .buttonStyle(Press(fill: active ? session.tint.opacity(0.12) : .clear, radius: 8))
        .accessibilityLabel(session.t(item)).accessibilityAddTraits(active ? .isSelected : [])
    }

    private func selection(_ chosen: Bool) -> Press {
        Press(fill: chosen ? session.tint.opacity(0.13) : .clear, radius: 11, border: chosen ? session.tint : .clear)
    }

    private var gallery: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 6) {
            ForEach(FolderIcon.allCases, id: \.self) { icon in
                let selected = session.decoration.artwork == .preset(icon)
                Button { session.selectIcon(.preset(icon)) } label: {
                    Group {
                        let accent = session.decoration.resolvedAccent(session.preferences.desktop.accent)
                        if let image = FolderImages.preset(icon, accent: accent) {
                            Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                        } else {
                            Image(systemName: "folder")
                        }
                    }
                    .frame(width: 41, height: 41)
                    .frame(maxWidth: .infinity, minHeight: 51)
                }
                .buttonStyle(selection(selected))
                .accessibilityLabel(session.t(icon.title)).help(session.t(icon.title))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private static let symbols = ["💼", "🎮", "📸", "🎵", "✏️", "💻", "🧰", "🪐",
                                  "⚡️", "🚀", "🌐", "💬", "📚", "🎨", "⭐️", "❤️",
                                  "🎬", "🧩", "🏠", "🔒"]

    private var emojis: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 4) {
            ForEach(0..<3, id: \.self) { row in
                GridRow {
                    ForEach(Self.symbols.dropFirst(8 * row).prefix(8), id: \.self) { emoji in
                        let selected = session.decoration.symbol == emoji
                        Button { session.selectIcon(symbol: emoji) } label: {
                            Text(emoji).font(.system(size: 23)).frame(width: 49, height: 36)
                        }
                        .buttonStyle(selection(selected)).accessibilityAddTraits(selected ? .isSelected : [])
                    }
                    if row == 2 {
                        HStack(spacing: 8) {
                            Image(systemName: "keyboard").foregroundStyle(Theme.muted)
                            TextField(session.t(.emoji), text: Binding(
                                get: { session.decoration.symbol },
                                set: { session.selectIcon(symbol: $0) }
                            ))
                            .textFieldStyle(.plain).font(.system(size: session.decoration.symbol.isEmpty ? 13 : 18))
                            .accessibilityLabel(session.t(.emoji))
                        }
                        .padding(.horizontal, 10).frame(height: 34)
                        .background(Theme.input, in: RoundedRectangle(cornerRadius: 9))
                        .gridCellColumns(4)
                    }
                }
            }
        }
    }

    private var picturePanel: some View {
        VStack(spacing: 10) {
            if session.importingPicture != nil {
                ProgressView().controlSize(.small)
            } else if case .picture(let image) = session.decoration.artwork {
                HStack(spacing: 14) {
                    HStack(spacing: 2) {
                        fitButton(image, fill: false)
                        fitButton(image, fill: true)
                    }
                    .padding(3).background(Theme.input, in: RoundedRectangle(cornerRadius: 10))
                    chooseButton(.replacePicture)
                }
                Text(session.t(.dropPicture)).foregroundStyle(Theme.muted)
            } else {
                Text(session.t(.dropPicture)).font(.system(size: 14, weight: .medium))
                chooseButton(.choosePicture)
                Text("PNG · JPG · HEIC · TIFF · WebP · GIF").font(.system(size: 11)).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.surface.opacity(0.025), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.surface.opacity(0.2),
                                                                style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
    }

    private func fitButton(_ image: FolderPicture, fill: Bool) -> some View {
        Button {
            var changed = image
            changed.fill = fill
            session.selectIcon(.picture(changed))
        } label: {
            Text(session.t(fill ? .pictureFill : .pictureFit)).padding(.horizontal, 10).frame(height: 28)
                .foregroundStyle(image.fill == fill ? session.tint : Theme.muted)
        }
        .buttonStyle(Press(fill: image.fill == fill ? session.tint.opacity(0.13) : .clear, radius: 8))
        .accessibilityAddTraits(image.fill == fill ? .isSelected : [])
    }

    private func chooseButton(_ label: Phrase) -> some View {
        Button { choosing = true } label: {
            Label(session.t(label), systemImage: "photo.badge.plus")
                .padding(.horizontal, 13).frame(height: 33).foregroundStyle(session.tint)
        }
        .buttonStyle(Press(fill: session.tint.opacity(0.12), radius: 9))
    }

    private var controls: some View {
        HStack(spacing: 10) {
            if note {
                Text("\(session.draft.count) / 280").font(.caption.monospacedDigit())
                    .foregroundStyle(session.draft.count > 280 ? session.tint : Theme.muted)
            }
            if case .divider(let group, let origin) = action, session.layout.rowTitles?[group]?[origin] != nil {
                Button { session.removeDivider(origin) } label: {
                    Image(systemName: "trash").frame(width: 32, height: 32)
                }
                .buttonStyle(Press()).help(session.t(.removeDivider))
                .accessibilityLabel(session.t(.removeDivider))
            }
            if styling && !session.decoration.isAutomatic {
                Button { session.selectIcon() } label: {
                    Label(session.t(.automaticIcon), systemImage: "square.grid.2x2")
                        .foregroundStyle(Theme.muted).font(.system(size: 12))
                        .padding(.horizontal, 4).frame(height: 30)
                }
                .buttonStyle(Press()).disabled(session.importingPicture != nil)
            }
            Spacer()
            Button(action: session.cancel) {
                Text(session.t(.cancel)).padding(.horizontal, 15).frame(height: 34)
            }
            .buttonStyle(Press(fill: Theme.surface.opacity(0.07)))
            Button(action: session.submit) {
                Text(session.t(button)).foregroundStyle(Theme.base).fontWeight(.semibold)
                    .padding(.horizontal, 16).frame(height: 34)
            }
            .buttonStyle(Press(fill: session.tint)).disabled(session.importingPicture != nil)
        }
    }
}
