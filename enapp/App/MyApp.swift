import SwiftUI
import SwiftData

@main struct MyApp: App {
    @State private var settings = AppSettings()
    var body: some Scene {
        WindowGroup { ContentView().environment(settings) }
            .modelContainer(for: AppSchema.models)
    }
}
