import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            AboutTab()
                .tabItem { Label("About", systemImage: "info.circle") }
            GeneralTab()
                .tabItem { Label("General", systemImage: "gearshape") }
            PricingTab()
                .tabItem { Label("Pricing", systemImage: "dollarsign.circle") }
        }
        .tabViewStyle(.automatic)
        .frame(width: 640, height: 420)
        .frame(minWidth: 540, minHeight: 360)
    }
}
