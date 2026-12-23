import SwiftUI

@main
struct UpdateQApp: App {
    @StateObject private var model = AppViewModel()
    @AppStorage("checkOnLaunch") private var checkOnLaunch = true
    @AppStorage("notifyOnUpdate") private var notifyOnUpdate = true

    var body: some Scene {
        WindowGroup("UpdateQ") {
            ContentView()
                .environmentObject(model)
                .task {
                    if checkOnLaunch && model.items.isEmpty {
                        await model.checkAll(notify: notifyOnUpdate)
                    }
                }
        }
        Settings {
            SettingsView()
        }
    }
}
