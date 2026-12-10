import SwiftUI

@main
struct NutriScanApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(model)
        }
    }
}

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            LogView()
                .tabItem { Label("Log", systemImage: "book.closed") }
                .tag(AppTab.log)
            ScanView()
                .tabItem { Label("Scan", systemImage: "qrcode.viewfinder") }
                .tag(AppTab.scan)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .tint(.teal)
        .sheet(item: $model.editing) { draft in
            EntryEditor(draft: draft)
        }
        .alert(
            "Already logged",
            isPresented: Binding(get: { model.pendingDuplicate != nil },
                                 set: { if !$0 { model.pendingDuplicate = nil } }),
            presenting: model.pendingDuplicate
        ) { pending in
            Button("Log again") {
                // Let the alert finish closing before the confirm screen opens.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    model.proceed(pending.meals, hash: pending.hash)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { pending in
            Text("You already logged \u{201C}\(pending.existingName)\u{201D} from this code. Log it again?")
        }
        .overlay(alignment: .bottom) {
            if let text = model.toast {
                Text(text)
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.thinMaterial, in: Capsule())
                    .padding(.horizontal, 24)
                    .padding(.bottom, 64)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: model.toast)
        .onOpenURL { url in
            model.tab = .log
            model.handleIncoming(url.absoluteString)
        }
    }
}
