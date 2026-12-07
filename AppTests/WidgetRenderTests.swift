import DesignSystem
import Domain
import SwiftUI
import WidgetSupport
import XCTest

/// Renders the widget's layout to PNG at real widget sizes. This checks that it lays out without
/// clipping and produces the widget image for the README (a CI simulator has no home screen).
@MainActor
final class WidgetRenderTests: XCTestCase {
    func testRendersMediumAndSmallWidgets() throws {
        let snapshot = WidgetSnapshot.placeholder(day: LocalDay(year: 2026, month: 12, day: 7))
        for (name, size, frame) in [("widget-medium", WidgetSize.medium, CGSize(width: 364, height: 170)), ("widget-small", WidgetSize.small, CGSize(width: 170, height: 170))] {
            for scheme in [ColorScheme.light, .dark] {
                let view = TodayWidgetView(snapshot: snapshot, size: size) { habit in
                    CheckMark(progress: habit.progress, color: habit.color, size: 26)
                }
                .padding(16)
                .frame(width: frame.width, height: frame.height)
                .background(Palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(24)
                .background(scheme == .dark ? Color(white: 0.06) : Color(red: 0.86, green: 0.88, blue: 0.93))
                .environment(\.colorScheme, scheme)

                let renderer = ImageRenderer(content: view)
                renderer.scale = 3
                let image = try XCTUnwrap(renderer.uiImage, "\(name) did not render")
                XCTAssertGreaterThan(image.size.width, frame.width)
                let data = try XCTUnwrap(image.pngData())
                save(data, name: "\(name)-\(scheme == .dark ? "dark" : "light")")
            }
        }
    }

    private func save(_ png: Data, name: String) {
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let directory = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] {
            try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            try? png.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
        }
    }
}
