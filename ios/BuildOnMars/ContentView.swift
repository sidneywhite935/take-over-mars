import SwiftUI

/// Full-screen shell: a Mars-dusk background behind the web view so
/// there is never a white flash while the game loads.
struct ContentView: View {
    var body: some View {
        ZStack {
            Color(red: 0x1A / 255, green: 0x0B / 255, blue: 0x06 / 255)
                .ignoresSafeArea()
            WebView()
                .ignoresSafeArea(.container, edges: .bottom)
        }
        .preferredColorScheme(.dark)
    }
}

#Preview {
    ContentView()
}
