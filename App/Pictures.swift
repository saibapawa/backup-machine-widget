import AppKit
import SwiftUI

/// `Backup Machine Widget --render-docs <folder>` draws the README's pictures from made-up drives.
@MainActor func renderPictures(to folder: URL) throws {
    func cards(_ health: BackupState.Health, _ frequency: Frequency, backingUp: Bool = false, last: Date) -> some View {
        let state = CardState.ready(BackupState(driveName: "Backup Drive", health: health, freeBytes: 640_000_000_000,
                                                totalBytes: 2_000_000_000_000, isBackingUp: backingUp,
                                                lastBackup: last, frequency: frequency))
        return HStack(spacing: 20) {
            ForEach([true, false], id: \.self) { compact in
                BackupCard(state: state, compact: compact) { option in
                    SegmentLabel(frequency: option, selected: option == frequency, pending: false,
                                 compact: compact, tint: Palette.card(state))
                }
                .frame(width: compact ? 160 : 344, height: 160)
                .background(Palette.card(state))
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
        }
    }
    try writePicture("healthy", to: folder) { cards(.healthy, .daily, last: .now - 1500) }
    try writePicture("backing-up", to: folder) { cards(.healthy, .hourly, backingUp: true, last: .now - 3600) }
    try writePicture("disconnected", to: folder) { cards(.disconnected, .daily, last: .now - 400_000) }
}

/// Writes one README picture: the cards on a soft background, at 2x.
@MainActor private func writePicture<V: View>(_ name: String, to folder: URL, @ViewBuilder _ cards: () -> V) throws {
    let picture = cards()
        .padding(36)
        .background(LinearGradient(colors: [Color(red: 0.42, green: 0.55, blue: 0.72), Color(red: 0.85, green: 0.66, blue: 0.56)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .environment(\.colorScheme, .dark)
    let renderer = ImageRenderer(content: picture)
    renderer.scale = 2
    guard let image = renderer.cgImage,
          let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw CocoaError(.fileWriteUnknown) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try data.write(to: folder.appendingPathComponent("\(name).png"))
    print("Wrote \(name).png")
}
