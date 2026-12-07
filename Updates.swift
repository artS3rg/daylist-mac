import Sparkle
import SwiftUI

struct CheckForUpdates: View {
    let updater: SPUUpdater
    @State private var canCheck = false

    var body: some View {
        Button("Проверить обновления…") { updater.checkForUpdates() }
            .disabled(!canCheck)
            .onReceive(updater.publisher(for: \.canCheckForUpdates)) { canCheck = $0 }
    }
}
