import SwiftUI

struct PermissionAskView: View {
    @ObservedObject var model: PermissionAskViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Keeper needs permission")
                .font(.title2.weight(.semibold))

            Text("Keeper watches file changes on this Mac so it can answer with your own files and dates. It needs your choice before it starts watching.")
                .foregroundStyle(.secondary)

            GroupBox("What Full Disk Access gives") {
                Text(model.grantExplanation)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            }

            GroupBox("What Keeper cannot see") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(model.cannotSeeExplanation)
                    Text("Closed by macOS include System Integrity Protection paths such as /System, /usr, /bin, and /sbin.")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            }

            GroupBox("If you do not grant access") {
                Text(model.smallScopeExplanation)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            }

            Text("You can take back Full Disk Access at any time in System Settings.")
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button("Open System Settings") {
                    model.openSystemSettings()
                }
                Button("I granted access") {
                    model.confirmFullDiskAccess()
                }
                .keyboardShortcut(.defaultAction)
                Button("Use picked folders only") {
                    model.choosePickedFolders()
                }
                .accessibilityHint("Keeper watches only folders you pick")
            }

            Text(model.statusLine)
                .font(.callout)
                .foregroundStyle(.secondary)

            if !model.pickedFolders.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Picked folders (small scope):")
                        .font(.callout.weight(.medium))
                    ForEach(model.pickedFolders, id: \.self) { path in
                        Text(path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(path)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(width: 680, height: 560)
        .tint(KeeperTheme.accent)
    }
}
