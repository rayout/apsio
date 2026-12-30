import SwiftUI

struct ProfileMenu: View {
    @ObservedObject var session: Session

    var body: some View {
        Menu {
            ForEach(session.profiles.entries) { entry in
                Button { session.selectProfile(entry.id) } label: {
                    if session.profiles.selected == entry.id {
                        Label(session.profileName(entry), systemImage: "checkmark")
                    } else { Text(session.profileName(entry)) }
                }
                .disabled(session.profilesLocked || session.busy)
            }
            Divider()
            Button(session.t(.manageProfiles)) {
                session.toggleSettings()
                session.pane = .profileSettings
            }
        } label: {
            Label(session.t(.profileSettings) + " · " + session.profileName(session.profiles.active),
                  systemImage: "person.2")
        }
    }
}

struct ProfileSettings: View {
    @ObservedObject var session: Session
    @ViewState private var selection: UUID?
    @ViewState private var editing = false
    @ViewState private var creating = false
    @ViewState private var name = ""
    @ViewState private var duplicate = true
    @ViewState private var copied = false
    @ViewState private var confirming = false
    @FocusState private var focused: Bool

    private var profile: LayoutProfile {
        session.profiles.entries.first { $0.id == selection } ?? session.profiles.active
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(session.t(.profileSettings), systemImage: "person.2").fontWeight(.semibold)
                Spacer()
                Button { start(create: true) } label: {
                    Label(session.t(.profileNew), systemImage: "plus").font(.callout.bold())
                        .padding(.horizontal, 10).frame(height: 27).foregroundStyle(session.tint)
                }
                .buttonStyle(Press(fill: session.tint.opacity(0.10)))
                .disabled(editing || session.readOnly || session.profilesLocked)
                #if WINDOW_TESTS
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.profileAdd = $0 }
                #endif
            }
            HStack(alignment: .top, spacing: 13) {
                ScrollView {
                    VStack(spacing: 3) {
                        ForEach(session.profiles.entries) { entry in
                            let active = entry.id == session.profiles.selected
                            Button {
                                selection = entry.id
                                copied = false
                                if !session.profilesLocked { session.profileIssue = nil }
                            } label: {
                                HStack(spacing: 7) {
                                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(active ? session.tint : Theme.muted)
                                    Text(session.profileName(entry)).lineLimit(1)
                                    Spacer(minLength: 0)
                                }.padding(.horizontal, 9).frame(height: 34)
                            }
                            .buttonStyle(Press(fill: entry.id == profile.id ? session.tint.opacity(0.13) : .clear, radius: 8))
                            .accessibilityAddTraits(active ? .isSelected : [])
                            .help(session.profileName(entry))
                        }
                    }.padding(4)
                }
                .frame(width: 163).background(Theme.input, in: RoundedRectangle(cornerRadius: 12))
                .disabled(editing)
                VStack(alignment: .leading, spacing: 10) {
                    if editing { editor } else { details }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .disabled(session.profilesLocked)
            }
            .frame(height: 246, alignment: .top)
            Text(session.t(session.profileIssue ?? .profileHint)).font(.callout)
                .foregroundStyle(session.profileIssue == nil ? Theme.muted : session.tint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .confirmationDialog(session.t(.profileTrashConfirm, session.profileName(profile)),
                            isPresented: $confirming, titleVisibility: .visible) {
            Button(session.t(.profileTrash), role: .destructive) {
                session.trashProfile(profile.id)
                selection = nil
            }
            Button(session.t(.cancel), role: .cancel) {}
        }
    }

    private var editor: some View {
        Group {
            Text(session.t(creating ? .profileNew : .profileRename)).font(.headline)
            TextField(session.t(.profileName), text: $name)
                .textFieldStyle(.roundedBorder).controlSize(.large)
                .focused($focused)
                .onSubmit { save() }
                .onAppear { DispatchQueue.main.async { focused = true } }
            if creating {
                Toggle(session.t(.profileDuplicate), isOn: $duplicate)
                Text(session.t(.profileCopyHint)).font(.callout).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button(session.t(.cancel)) { editing = false; session.profileIssue = nil }
                Spacer()
                Button(session.t(.save)) { save() }.buttonStyle(.borderedProminent)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    @ViewBuilder private var details: some View {
        let active = profile.id == session.profiles.selected
        HStack {
            Text(session.profileName(profile)).font(.headline).lineLimit(1).help(session.profileName(profile))
            Spacer()
            Button { start(create: false) } label: { Image(systemName: "pencil").frame(width: 21, height: 23) }
                .buttonStyle(Press()).disabled(session.readOnly).help(session.t(.profileRename))
                .accessibilityLabel(session.t(.profileRename))
            if !active && profile.id != LayoutProfile.primary {
                Button { confirming = true } label: { Image(systemName: "trash").frame(width: 21, height: 23) }
                    .buttonStyle(Press()).disabled(session.readOnly).help(session.t(.profileTrash))
                    .accessibilityLabel(session.t(.profileTrash))
            }
        }
        Button { session.selectProfile(profile.id) } label: {
            Label(session.t(active ? .profileActive : .profileUse), systemImage: active ? "checkmark" : "arrow.right")
                .font(.callout.bold()).padding(.horizontal, 11).frame(height: 29).foregroundStyle(session.tint)
        }
        .buttonStyle(Press(fill: session.tint.opacity(0.09))).disabled(active)
        Divider()
        Toggle(session.t(.profileFocus), isOn: Binding(
            get: { profile.linkID != nil },
            set: { session.enableProfileLink($0, for: profile.id); copied = false }
        )).toggleStyle(.switch).font(.system(size: 13, weight: .medium))
        Text(session.t(.profileFocusHint)).font(.callout).foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
        if let link = profile.link {
            Button {
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(link.absoluteString, forType: .string)
            } label: {
                Label(session.t(copied ? .profileCopied : .profileLink), systemImage: copied ? "checkmark" : "link")
                    .font(.callout).foregroundStyle(session.tint)
            }
            .buttonStyle(.plain)
        }
    }

    private func start(create: Bool) {
        name = create ? "" : session.profileName(profile)
        creating = create
        duplicate = true
        session.profileIssue = nil
        editing = true
    }

    private func save() {
        guard session.saveProfile(name, editing: creating ? nil : profile.id, duplicate: duplicate) else { return }
        if creating { selection = session.profiles.selected }
        copied = false
        editing = false
    }
}
