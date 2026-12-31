import AppKit
import SwiftUI

/// The app icon: an original drawing, because Apple's symbols can't be used in app icons.
/// A drive standing upright, beside the widget's seven-day ruler.
struct AppIcon: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.08, green: 0.44, blue: 0.40), Color(red: 0.03, green: 0.29, blue: 0.27)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 824, height: 824)
            HStack(spacing: 84) {
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 58, style: .continuous).fill(.white)
                    VStack(spacing: 30) {
                        ForEach(0..<3, id: \.self) { _ in Capsule().frame(width: 150, height: 22) }
                        Spacer()
                        Circle().frame(width: 46, height: 46)
                    }
                    .foregroundStyle(Color(red: 0.05, green: 0.36, blue: 0.33))
                    .padding(.vertical, 62)
                }
                .frame(width: 270, height: 470)
                VStack(alignment: .leading, spacing: 45) {
                    ForEach(0..<7, id: \.self) { day in
                        Capsule().fill(.white.opacity(day % 3 == 0 ? 1 : 0.55))
                            .frame(width: day % 3 == 0 ? 150 : 90, height: 24)
                    }
                }
            }
        }
        .frame(width: 1024, height: 1024)
    }
}

/// `Backup Machine Widget --render-icon <appiconset folder>` redraws every size.
@MainActor func renderIcon(to folder: URL) throws {
    for points in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let renderer = ImageRenderer(content: AppIcon())
            renderer.scale = CGFloat(points * scale) / 1024
            guard let image = renderer.cgImage,
                  let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: folder.appendingPathComponent("\(points)-\(scale)x.png"))
        }
    }
    print("Wrote the icon")
}
