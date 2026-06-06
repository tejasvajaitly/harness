import SwiftUI

struct BootstrapView: View {
    var body: some View {
        VStack(spacing: 16) {
            Text("Harness")
                .font(HarnessTheme.displayFont(28))
                .foregroundStyle(HarnessTheme.textPrimary)

            ProgressView()
                .tint(HarnessTheme.accent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(HarnessTheme.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}
