import SwiftUI
import ZeroDeckKit

/// 맥 알림 목록(최신순). 넓은 화면에서는 오른쪽 고정 패널, 좁은 화면에서는 시트 안에 놓입니다.
/// 밀어서 삭제하거나 삭제 버튼을 누르면 맥 알림 센터에서도 지웁니다.
struct NotificationsView: View {
    @Environment(\.deckStyle) private var deck
    @Environment(AppState.self) private var state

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
        }
        .onChange(of: state.visibleMacNotifications.map(\.id)) { state.markMacNotificationsSeen() }
    }

    private var header: some View {
        HStack {
            Text("맥 알림").font(.headline)
            Spacer()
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
                ForEach(state.visibleMacNotifications) { item in
                    NotificationRow(item: item) { state.dismissMacNotification(item) }
                        .listRowBackground(Color.clear)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) { state.dismissMacNotification(item) } label: {
                                Label("삭제", systemImage: "trash")
                            }
                        }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }
}

private struct NotificationRow: View {
    let item: MacNotification
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(item.appName).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    if let date = item.date {
                        Text(date, format: .relative(presentation: .named))
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                }
                if !item.title.isEmpty {
                    Text(item.title).font(.headline)
                }
                if let subtitle = item.subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.subheadline)
                }
                if !item.body.isEmpty {
                    Text(item.body).font(.body).foregroundStyle(.secondary).lineLimit(4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onDelete) {
                Image(systemName: "trash").font(.body)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("알림 삭제")
        }
        .padding(.vertical, 4)
    }
}
