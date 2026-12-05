import SwiftUI

@main
struct PulseApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if app.isLoggedIn {
            HomeView()
        } else {
            LoginView()
        }
    }
}
