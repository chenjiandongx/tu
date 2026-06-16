import SwiftUI

struct QuotaTabView: View {
    @Environment(WallViewModel.self) private var vm

    var body: some View {
        if vm.isLoadingQuota && vm.quotaByAgent.isEmpty {
            Text("Loading quota…")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
        } else {
            Text("\(vm.quotaByAgent.count) agents")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
