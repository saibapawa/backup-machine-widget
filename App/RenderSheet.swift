import AppKit
import SwiftUI

/// `Backup Machine Widget --render out.png` draws every state on one sheet, for design review.
@MainActor func renderSheet(to path: String) {
    func make(_ health: BackupState.Health, _ frequency: Frequency?, name: String = "Backup Drive",
              free: Int64 = 998_600_000_000, backingUp: Bool = false, last: Date? = .now - 1500) -> CardState {
        .ready(BackupState(driveName: name, health: health, freeBytes: free, totalBytes: 1_000_000_000_000,
                           isBackingUp: backingUp, lastBackup: last, frequency: frequency))
    }
    let states: [CardState] = [
        make(.healthy, .hourly, backingUp: true), make(.healthy, .daily, free: 412_300_000_000),
        make(.healthy, .weekly, free: 3_100_000_000), make(.healthy, .manual, last: nil),
        make(.failing, .hourly), make(.disconnected, .daily, last: .now - 400_000),
        make(.unreported, nil, name: "Studio Backup Drive With A Long Name"), .noDisk, .needsSetup,
    ]
    let sheet = VStack(spacing: 14) {
        ForEach(Array(states.enumerated()), id: \.offset) { _, state in
            HStack(spacing: 14) {
                ForEach([false, true], id: \.self) { compact in
                    BackupCard(state: state, compact: compact) { frequency in
                        let selected = if case .ready(let b) = state { b.frequency == frequency } else { false }
                        SegmentLabel(frequency: frequency, selected: selected, pending: false,
                                     compact: compact, tint: Palette.card(state))
                    }
                    .frame(width: compact ? 160 : 344, height: 160)
                    .background(Palette.card(state))
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
            }
        }
    }
    .padding(20)
    .background(Color(white: 0.15))
    let renderer = ImageRenderer(content: sheet)
    renderer.scale = 2
    guard let image = renderer.cgImage,
          let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
    try? data.write(to: URL(fileURLWithPath: path))
}
