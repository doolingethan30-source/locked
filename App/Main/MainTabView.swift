import SwiftUI

struct MainTabView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case today, activity, modes, settings
        var id: String { rawValue }

        var title: String {
            switch self {
            case .today: return "Home"
            case .activity: return "Stats"
            case .modes: return "Modes"
            case .settings: return "Settings"
            }
        }

        func icon(selected: Bool) -> String {
            switch self {
            case .today: return selected ? "house.fill" : "house"
            case .activity: return selected ? "chart.bar.fill" : "chart.bar"
            case .modes: return selected ? "clock.fill" : "clock"
            case .settings: return selected ? "gearshape.fill" : "gearshape"
            }
        }
    }

    @Environment(AppModel.self) private var model

    private var tab: Tab {
        get { Tab(rawValue: model.selectedTab) ?? .today }
    }

    private var tabBinding: Binding<Tab> {
        Binding(get: { Tab(rawValue: model.selectedTab) ?? .today }, set: { model.selectedTab = $0.rawValue })
    }

    var body: some View {
        TabView(selection: tabBinding) {
            NavigationStack { TodayView(openModes: { select(.modes) }) }
                .modifier(TabEntrance(active: tab == .today)).tag(Tab.today)
            NavigationStack { ActivityView() }
                .modifier(TabEntrance(active: tab == .activity)).tag(Tab.activity)
            NavigationStack { ModesView() }
                .modifier(TabEntrance(active: tab == .modes)).tag(Tab.modes)
            NavigationStack { SettingsView() }
                .modifier(TabEntrance(active: tab == .settings)).tag(Tab.settings)
        }
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            GlowTabBar(items: Tab.allCases, selection: tab,
                       title: { $0.title }, icon: { $0.icon(selected: $1) },
                       onSelect: { select($0) })
                .padding(.horizontal, 18)
                .padding(.bottom, 4)
        }
    }

    private func select(_ item: Tab) {
        model.selectedTab = item.rawValue
    }
}

/// Fades and lifts a tab's content in each time it becomes the selected tab.
private struct TabEntrance: ViewModifier {
    let active: Bool
    @State private var shown = true

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 10)
            .onChange(of: active) { _, isActive in
                guard isActive else { return }
                shown = false
                withAnimation(.easeOut(duration: 0.28)) { shown = true }
            }
    }
}

/// Shared screen chrome: background + large expanded title.
struct ScreenScaffold<Content: View, Trailing: View>: View {
    var title: String
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            LockedBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .center) {
                        Text(title).font(LType.display(30)).foregroundStyle(Theme.textPrimary)
                        Spacer()
                        trailing()
                    }
                    .padding(.top, 8)
                    content()
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

extension ScreenScaffold where Trailing == EmptyView {
    init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, trailing: { EmptyView() }, content: content)
    }
}
