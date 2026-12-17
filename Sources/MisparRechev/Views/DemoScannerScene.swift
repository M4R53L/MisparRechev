#if DEBUG
import SwiftUI
import UIKit

/// Screenshot-only stand-in for the camera, whose feed is black on the
/// simulator: a photo of a car with plate 11-111-11 in the viewfinder, plus
/// the "זה המספר?" card. Launch with `-demoScanner YES -demoScannerImage <path>`
/// (ScreenshotTests does). Debug builds only: it never ships in a release build.
enum DemoScanner {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "demoScanner") }
    static var imagePath: String? { UserDefaults.standard.string(forKey: "demoScannerImage") }
    static let candidate = PlateRecognizer.Candidate(digits: "1111111", groups: [2, 3, 2])
    /// The plate in `docs/AppStoreAssets/scanner-car.jpg`: its centre and
    /// width, as fractions of the image.
    static let plateCenter = CGPoint(x: 0.4929, y: 0.5561)
    static let plateWidth: CGFloat = 0.1983
    /// Plate width on screen, as a fraction of the screen width.
    static let plateOnScreen: CGFloat = 0.32
}

/// The photo, placed so its plate sits in the middle of the viewfinder.
struct DemoCarScene: View {
    var body: some View {
        GeometryReader { geo in
            if let path = DemoScanner.imagePath, let image = UIImage(contentsOfFile: path) {
                let cutout = PlateViewfinder.cutout(in: geo.size)
                let width = geo.size.width * DemoScanner.plateOnScreen / DemoScanner.plateWidth
                let height = width * image.size.height / image.size.width
                Image(uiImage: image)
                    .resizable()
                    .frame(width: width, height: height)
                    .position(x: cutout.midX + (0.5 - DemoScanner.plateCenter.x) * width,
                              y: cutout.midY + (0.5 - DemoScanner.plateCenter.y) * height)
            }
        }
        .background(Color.black)
        .clipped()
    }
}

/// The App Store caption for screenshot 02, in the sky above the car. Sits
/// above the viewfinder's dimming, so it stays bright.
struct DemoScannerCaption: View {
    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 10) {
                Text(verbatim: "סורקים מספר רכב, מקבלים תשובה")
                    .font(.system(size: 34, weight: .heavy))
                Text(verbatim: "מכוונים את המצלמה, והפרטים מופיעים מיד")
                    .font(.system(size: 19, weight: .semibold))
                    .opacity(0.9)
            }
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .shadow(color: .black.opacity(0.5), radius: 8, y: 2)
            .padding(.horizontal, 28)
            .frame(width: geo.size.width)
            .padding(.top, geo.size.height * 0.13)
        }
        .allowsHitTesting(false)
    }
}
#endif
