import SwiftUI
import ZeroDeckKit

/// 맥 알림 목록(맥 알림 센터와 비슷한 앱별 카드). 넓은 화면에서는 오른쪽 고정 패널, 좁은 화면에서는 시트 안에 놓입니다.
/// - 앱별로 묶기: 같은 앱 알림이 2개 이상이면 겹친 카드로 접어 두고, 누르면 펼칩니다.
/// - 삭제: 카드의 삭제 버튼이나 밀어서 삭제(하나), 펼친 묶음의 삭제 버튼(묶음 전체), 머리말의 "모두 지우기"(전체).
///   지운 알림은 맥 알림 센터에서도 지웁니다.
struct NotificationsView: View {
    @Environment(\.deckStyle) private var deck
    @Environment(AppState.self) private var state
    /// 펼친 묶음(번들 ID)
    @State private var expanded: Set<String> = NotificationsView.initialExpanded
    @State private var pending: PendingDelete?

    private enum PendingDelete: Identifiable {
        case all([MacNotification])
        case group(MacNotificationGroup)
        var id: String {
            switch self {
            case .all: "all"
            case .group(let g): "group-" + g.bundleId
            }
        }
    }

    /// 시험 화면에서 처음부터 펼쳐 둘 묶음(디버그 빌드, ZD_PREVIEW_EXPAND=번들 ID)
    private static var initialExpanded: Set<String> {
        #if DEBUG
        if let id = ProcessInfo.processInfo.environment["ZD_PREVIEW_EXPAND"] { return [id] }
        #endif
        return []
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .bottom) {
                    if let error = state.notificationError {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.ultraThinMaterial)
                            .onTapGesture { state.notificationError = nil }
                    }
                }
        }
        .onAppear {
            state.notificationError = nil
            state.markMacNotificationsSeen()
            state.ensureNotificationIcons()
        }
        .onChange(of: state.visibleMacNotifications.map(\.id)) {
            state.markMacNotificationsSeen()
            state.ensureNotificationIcons()
        }
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { action in
            Button("삭제", role: .destructive) { perform(action) }
            Button("취소", role: .cancel) {}
        } message: { _ in
            Text("맥 알림 센터에서도 삭제됩니다.")
        }
    }

    private var confirmTitle: String {
        switch pending {
        case .all(let items): "알림 \(items.count)개를 모두 삭제할까요?"
        case .group(let g): "\(g.appName) 알림 \(g.items.count)개를 삭제할까요?"
        case nil: ""
        }
    }

    private func perform(_ action: PendingDelete) {
        switch action {
        case .all(let items): state.dismissMacNotifications(items)
        case .group(let g): deleteGroupNow(g)
        }
    }

    /// 묶음 삭제. 3개 이상이면 한 번 더 묻습니다.
    private func deleteGroup(_ group: MacNotificationGroup) {
        if group.items.count >= 3 { pending = .group(group) } else { deleteGroupNow(group) }
    }

    private func deleteGroupNow(_ group: MacNotificationGroup) {
        _ = withAnimation(.easeInOut(duration: 0.2)) { expanded.remove(group.bundleId) }
        state.dismissMacNotifications(group.items)
    }

    private func toggle(_ group: MacNotificationGroup) {
        withAnimation(.spring(duration: 0.3)) {
            if expanded.contains(group.bundleId) { expanded.remove(group.bundleId) } else { expanded.insert(group.bundleId) }
        }
    }

    // MARK: 머리말

    private var header: some View {
        HStack(spacing: 4) {
            Text("맥 알림").font(.headline)
            Spacer(minLength: 8)
            Menu {
                Picker("알림 묶기", selection: Binding(get: { state.groupMacNotifications },
                                                   set: { value in withAnimation { state.groupMacNotifications = value } })) {
                    Label("앱별로 묶기", systemImage: "square.stack").tag(true)
                    Label("묶지 않기", systemImage: "list.bullet").tag(false)
                }
            } label: {
                Image(systemName: state.groupMacNotifications ? "square.stack" : "list.bullet")
                    .font(.body.weight(.semibold))
                    .frame(width: 32, height: 32)
            }
            .tint(deck.accent)
            .accessibilityLabel("알림 묶기 방식")
            if !state.visibleMacNotifications.isEmpty && state.macNotifications?.accessGranted == true {
                Button("모두 지우기") { pending = .all(state.visibleMacNotifications) }
                    .font(.subheadline.weight(.medium))
                    .tint(deck.accent)
                    .padding(.horizontal, 4)
            }
            Button { state.showNotifications = false } label: {
                Image(systemName: "xmark").font(.body.weight(.semibold))
                    .frame(width: 32, height: 32)
            }
            .tint(deck.accent)
            .accessibilityLabel("맥 알림 닫기")
        }
        .padding(.leading, 16).padding(.trailing, 8)
        .frame(height: 48)
    }

    // MARK: 목록

    @ViewBuilder private var content: some View {
        if state.macNotifications == nil {
            ProgressView("맥 알림을 불러오는 중입니다.")
        } else if state.macNotifications?.accessGranted == false {
            ContentUnavailableView {
                Label("권한이 필요합니다", systemImage: "lock.shield")
            } description: {
                Text("맥의 시스템 설정 > 개인정보 보호 및 보안 > 전체 디스크 접근 권한에서 zerodeck Agent를 허용해 주세요. 허용하면 맥 알림이 여기에 표시됩니다.")
            }
        } else if state.visibleMacNotifications.isEmpty {
            ContentUnavailableView("맥 알림이 없습니다", systemImage: "bell.slash",
                                   description: Text("맥 알림 센터에 새 알림이 오면 여기에 표시됩니다."))
        } else {
            List {
                if state.groupMacNotifications {
                    ForEach(state.macNotificationGroups) { group in
                        groupRows(group)
                    }
                } else {
                    ForEach(state.visibleMacNotifications) { item in
                        cardRow(item)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .contentMargins(.vertical, 8, for: .scrollContent)
        }
    }

    @ViewBuilder private func groupRows(_ group: MacNotificationGroup) -> some View {
        if group.items.count == 1, let item = group.items.first {
            cardRow(item)
        } else if expanded.contains(group.bundleId) {
            NotificationGroupHeader(group: group,
                                    onCollapse: { toggle(group) },
                                    onDelete: { deleteGroup(group) })
                .notificationRow(top: 10)
            ForEach(group.items) { item in
                cardRow(item)
            }
        } else {
            NotificationStack(group: group)
                .contentShape(Rectangle())
                .onTapGesture { toggle(group) }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("눌러서 \(group.appName) 알림을 펼칩니다.")
                .notificationRow()
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) { deleteGroup(group) } label: {
                        Label("모두 삭제", systemImage: "trash")
                    }
                }
        }
    }

    private func cardRow(_ item: MacNotification) -> some View {
        NotificationCard(item: item) { state.dismissMacNotification(item) }
            .notificationRow()
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button(role: .destructive) { state.dismissMacNotification(item) } label: {
                    Label("삭제", systemImage: "trash")
                }
            }
    }
}

private extension View {
    /// 목록 줄 꾸밈을 없애고 카드만 보이게 합니다.
    func notificationRow(top: CGFloat = 5) -> some View {
        listRowInsets(EdgeInsets(top: top, leading: 12, bottom: 5, trailing: 12))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

/// 맥 앱 아이콘. 아직 받지 못했으면 기본 모양을 보입니다.
private struct NotificationAppIcon: View {
    @Environment(AppState.self) private var state
    let bundleId: String
    var size: CGFloat = 20

    var body: some View {
        if let image = state.appIconImage(bundleId) {
            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            Image(systemName: "app.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }
}

/// 알림 카드 하나(앱 아이콘, 앱 이름, 시각, 제목, 부제, 본문)
private struct NotificationCard: View {
    let item: MacNotification
    var onDelete: (() -> Void)?
    /// 접힌 묶음에서 이 카드 아래에 겹친 알림 수
    var hiddenCount = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                NotificationAppIcon(bundleId: item.bundleId)
                Text(item.appName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let date = item.date {
                    Text(date, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let onDelete {
                    Button(action: onDelete) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("알림 삭제")
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                if !item.title.isEmpty {
                    Text(item.title).font(.subheadline.weight(.semibold))
                }
                if let subtitle = item.subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.subheadline)
                }
                if !item.body.isEmpty {
                    Text(item.body).font(.subheadline).foregroundStyle(.secondary).lineLimit(4)
                }
            }
            if hiddenCount > 0 {
                Text("알림 \(hiddenCount)개 더 있음")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.primary.opacity(0.06)))
    }
}

/// 접힌 묶음: 가장 최근 알림 카드 아래로 카드 가장자리가 겹쳐 보입니다(맥 알림 센터의 스택과 같은 모양).
private struct NotificationStack: View {
    let group: MacNotificationGroup

    var body: some View {
        let layers = min(group.items.count - 1, 2)
        ZStack(alignment: .bottom) {
            ForEach((1...max(layers, 1)).reversed(), id: \.self) { level in
                if level <= layers {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(.thinMaterial)
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(.primary.opacity(level == 1 ? 0.08 : 0.04)))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.primary.opacity(0.1)))
                        .frame(height: 30)
                        .padding(.horizontal, CGFloat(level) * 10)
                        .offset(y: CGFloat(level) * 9)
                        .opacity(level == 1 ? 1 : 0.7)
                }
            }
            if let first = group.items.first {
                NotificationCard(item: first, hiddenCount: group.items.count - 1)
            }
        }
        .padding(.bottom, CGFloat(layers) * 9)
    }
}

/// 펼친 묶음의 머리말(앱 이름, 간단히 보기, 묶음 삭제)
private struct NotificationGroupHeader: View {
    let group: MacNotificationGroup
    let onCollapse: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            NotificationAppIcon(bundleId: group.bundleId, size: 22)
            Text(group.appName)
                .font(.headline)
                .lineLimit(1)
            Spacer(minLength: 4)
            Button(action: onCollapse) {
                Text("간단히 보기")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.regularMaterial, in: Capsule())
            }
            .buttonStyle(.borderless)
            Button(action: onDelete) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("\(group.appName) 알림 모두 삭제")
        }
        .padding(.horizontal, 4)
    }
}
