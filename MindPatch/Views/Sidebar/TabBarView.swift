import SwiftUI

// アプリ内タブ（YouTube風に6つ常時表示）
enum AppTab: Hashable {
    case timeline
    case shuffle
    case boards
    case create   // 画面遷移ではなくアクション想定（今回はダミー）
    case mindmap
    case settings
}

struct TabBarView: View {
    @Binding var selectedTab: AppTab
    var onCreate: () -> Void = {}

    var body: some View {
        HStack(spacing: 0) {
            tabButton(systemName: "list.bullet.rectangle", label: "タイムライン", tab: .timeline)
            tabButton(systemName: "shuffle", label: "シャッフル", tab: .shuffle)

            // 中央の作成ボタン（選択状態を持たず、タップでアクションのみ）
            Button(action: { onCreate() }) {
                VStack(spacing: 4) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 22, weight: .semibold))
                    Text("新規")
                        .font(.caption2)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .accessibilityLabel("新規ポスト作成")
            }

            tabButton(systemName: "square.grid.2x2", label: "ボード", tab: .boards)
            tabButton(systemName: "point.3.connected.trianglepath.dotted", label: "マップ", tab: .mindmap)
            tabButton(systemName: "gearshape", label: "設定", tab: .settings)
        }
        .padding(.horizontal, 6)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background(Color(UIColor.systemBackground))
    }

    @ViewBuilder
    private func tabButton(systemName: String, label: String, tab: AppTab) -> some View {
        Button(action: { selectedTab = tab }) {
            let isSelected = (selectedTab == tab)
            VStack(spacing: 4) {
                Image(systemName: systemName)
                    .font(.system(size: 20, weight: isSelected ? .semibold : .regular))
                Text(label)
                    .font(.caption2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            .accessibilityLabel(label)
        }
    }
}
