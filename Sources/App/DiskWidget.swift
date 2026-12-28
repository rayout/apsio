import SwiftUI
import Combine

struct DiskWidget: View {
    @ObservedObject var session: Session
    let page: BoardPage
    let compact: Bool
    private var small: Bool { page.usesCompactWidgets }
    @ViewState private var volumes: [DiskVolume]?
    @ViewState private var revision = 0
    @ViewState private var working = false
    @ViewState private var confirmation: DiskVolume?
    @ViewState private var issue: Phrase?

    #if WINDOW_TESTS
    private static let service = WindowTests.diskService
    #else
    private static let service = DiskService(list: { DiskVolume.mounted() }, unmount: { url in
        try NSWorkspace.shared.unmountAndEjectDevice(at: url)
    })
    #endif

    private var selected: DiskVolume? {
        DiskVolume.selected(in: volumes ?? [], preference: page.preferredDisk)
    }

    private var changes: AnyPublisher<Notification, Never> {
        let center = NSWorkspace.shared.notificationCenter
        return Publishers.MergeMany([NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                                     NSWorkspace.didRenameVolumeNotification, NSWorkspace.didWakeNotification]
            .map { center.publisher(for: $0) })
            .receive(on: RunLoop.main).eraseToAnyPublisher()
    }

    var body: some View {
        let horizontal = compact && !small
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 20)) :
                                  AnyLayout(VStackLayout(alignment: .leading, spacing: small ? 0 : 9))
        let disk = selected
        layout {
            HStack(spacing: 5) {
                chooser(disk)
                if let disk, disk.canEject {
                    Button { confirmation = disk } label: {
                        Image(systemName: "eject.fill").font(.system(size: 12, weight: .medium))
                            .frame(width: 27, height: 27)
                    }
                    .buttonStyle(Press(fill: Theme.surface.opacity(0.06), radius: 8))
                    .help(session.t(.diskEject)).accessibilityLabel(session.t(.diskEject))
                }
            }
            .frame(maxWidth: horizontal ? 250 : .infinity, alignment: .leading)
            if horizontal { Rectangle().fill(Theme.line).frame(width: 1, height: 38) }
            if let disk {
                Button { reveal(disk) } label: {
                    if small { summary(disk) } else { reading(disk) }
                }
                    .buttonStyle(Press(radius: 9))
                    .help(session.t(.diskOpen, disk.name) + (small ? "\n" + capacityText(disk) : ""))
                    .accessibilityLabel(session.t(.diskOpen, disk.name))
                    .accessibilityValue(capacityText(disk))
            } else {
                Button { revision &+= 1 } label: {
                    Label(session.t(volumes == nil ? .diskLoading : .diskUnavailable),
                          systemImage: volumes == nil ? "ellipsis" : "arrow.clockwise")
                        .font(.system(size: 13)).foregroundStyle(Theme.muted)
                        .lineLimit(1).frame(maxWidth: .infinity, minHeight: small ? 24 : 40, alignment: .leading)
                }
                .buttonStyle(Press()).help(session.t(.refresh))
            }
        }
        .padding(.horizontal, small ? 12 : 15)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            let shape = RoundedRectangle(cornerRadius: small ? 15 : 19, style: .continuous)
            shape.fill(Theme.surface.opacity(0.055))
                .overlay(shape.fill(RadialGradient(colors: [session.tint.opacity(0.12), .clear],
                                                    center: .topTrailing, startRadius: 0, endRadius: 166)))
                .overlay(shape.strokeBorder(Theme.line))
        }
        .disabled(working)
        .task(id: revision) {
            let list = await Self.service.snapshot()
            if !Task.isCancelled { volumes = list }
        }
        .onReceive(changes) { _ in
            if NSApp.isActive { revision &+= 1 }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { event in
            if let window = event.object as? NSWindow, window.sheetParent == nil { revision &+= 1 }
        }
        .alert(session.t(.diskConfirm, confirmation?.name ?? ""),
               isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
               presenting: confirmation) { target in
            Button(session.t(.cancel), role: .cancel) {}
            Button(session.t(.diskEject), role: .destructive) { eject(target) }
        } message: { _ in Text(session.t(.diskEjectInfo)) }
        .alert(session.t(issue ?? .diskUnavailable),
               isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) {
            Button(session.t(.done), role: .cancel) {}
        }
    }

    private func chooser(_ disk: DiskVolume?) -> some View {
        Menu {
            if session.canEditSurface {
                option(nil, title: session.t(.diskAutomatic))
                Divider()
                ForEach(volumes ?? []) { volume in
                    option(volume.id, title: volume.name)
                }
                Divider()
            }
            Button(session.t(.refresh)) { revision &+= 1 }
        } label: {
            Label(disk?.name ?? session.t(.boardDisks),
                  systemImage: disk?.external == true ? "externaldrive.fill" : "internaldrive.fill")
                .font(.system(size: small ? 13 : 14, weight: .semibold))
                .lineLimit(1).truncationMode(.middle)
        }
        .menuStyle(.borderlessButton).menuIndicator(.visible)
        .frame(maxWidth: .infinity, minHeight: 27, alignment: .leading)
        .accessibilityLabel(session.t(.boardDisks))
        .accessibilityValue(disk?.name ?? session.t(.diskUnavailable))
        .help(disk?.name ?? session.t(.boardDisks))
    }

    private func option(_ id: String?, title: String) -> some View {
        Button { session.chooseDisk(id, on: page.id) } label: {
            if id == page.preferredDisk { Label(title, systemImage: "checkmark") }
            else { Text(verbatim: title) }
        }
    }

    private func summary(_ disk: DiskVolume) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let fraction = disk.fractionFree, let free = disk.available {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(session.t(.diskFree)).foregroundStyle(Theme.muted)
                    Text(bytes(free)).fontWeight(.semibold).monospacedDigit().layoutPriority(1)
                }
                GeometryReader { proxy in
                    Capsule().fill(Theme.surface.opacity(0.15))
                        .overlay(alignment: .leading) {
                            Capsule().fill(session.tint).frame(width: proxy.size.width * fraction)
                        }
                }.frame(height: 3)
            } else {
                Text(session.t(.diskCapacityUnknown))
            }
        }
        .font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
    }

    @ViewBuilder private func reading(_ disk: DiskVolume) -> some View {
        if let fraction = disk.fractionFree, let available = disk.available, let total = disk.total {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(bytes(available)).font(.system(size: 24, weight: .semibold, design: .rounded))
                        .monospacedDigit().layoutPriority(1)
                    Text(session.t(.diskOf, bytes(total))).foregroundStyle(Theme.muted).font(.system(size: 12))
                    Spacer(minLength: 0)
                }
                .lineLimit(1).minimumScaleFactor(0.72)
                GeometryReader { proxy in
                    Capsule().fill(Theme.surface.opacity(0.15))
                        .overlay(alignment: .leading) {
                            Capsule().fill(session.tint).frame(width: proxy.size.width * fraction)
                        }
                }.frame(height: 5)
                Text(session.t(.diskFree)).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(session.t(.diskCapacityUnknown)).font(.system(size: 13))
                .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
        }
    }

    private func bytes(_ value: Int64) -> String {
        value.formatted(ByteCountFormatStyle(style: .file, spellsOutZero: false,
                                             locale: Locale(identifier: session.strings.language.rawValue)))
    }

    private func capacityText(_ disk: DiskVolume) -> String {
        guard disk.fractionFree != nil, let free = disk.available, let total = disk.total else {
            return session.t(.diskCapacityUnknown)
        }
        return session.t(.diskFree) + " " + bytes(free) + " " + session.t(.diskOf, bytes(total))
    }

    private func reveal(_ disk: DiskVolume) {
        working = true
        Task { @MainActor in
            defer { working = false }
            guard let volume = await Self.service.current(disk) else {
                issue = .diskUnavailable
                revision &+= 1
                return
            }
            guard session.surfacePage?.id == page.id, !session.modal else { return }
            #if WINDOW_TESTS
            let opened = WindowTests.revealDisk(volume.url)
            #else
            let opened = NSWorkspace.shared.open(volume.url)
            #endif
            if opened { session.hide() } else { issue = .diskOpenFailed }
        }
    }

    private func eject(_ disk: DiskVolume) {
        working = true
        Task { @MainActor in
            do { try await Self.service.eject(disk) }
            catch { issue = (error as? Issue)?.key ?? .diskEjectFailed }
            working = false
            revision &+= 1
        }
    }
}
