import SwiftUI

@main
struct AudioLabApp: App {
    @StateObject private var lab = AudioLab()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(lab)
        }
    }
}
