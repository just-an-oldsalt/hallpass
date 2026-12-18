import SwiftUI

@main
struct HallpassAgentApp: App {
    @State private var model = AgentModel()

    var body: some Scene {
        MenuBarExtra("Hallpass", systemImage: model.menuSymbol) {
            AgentMenu(model: model)
        }
        .menuBarExtraStyle(.menu)
    }
}
