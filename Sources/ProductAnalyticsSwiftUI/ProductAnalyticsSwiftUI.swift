import CoreGraphics
import ProductAnalyticsCore
import SwiftUI

public enum AnalyticsVisibility {
    public static func visibleRatio(frame: CGRect, viewport: CGRect) -> Double {
        guard !frame.isNull,
              !frame.isInfinite,
              frame.width > 0,
              frame.height > 0,
              !viewport.isNull,
              !viewport.isInfinite else {
            return 0
        }
        let intersection = frame.intersection(viewport)
        guard !intersection.isNull, intersection.width > 0, intersection.height > 0 else {
            return 0
        }
        return min(1, max(0, Double(
            (intersection.width * intersection.height) / (frame.width * frame.height)
        )))
    }
}

public enum AnalyticsHeatmap {
    public static func cell(
        location: CGPoint,
        viewport: CGRect,
        configuration: AnalyticsHeatmapConfiguration
    ) -> AnalyticsHeatmapCell? {
        guard configuration.isEnabled,
              configuration.sampleRate > 0,
              !viewport.isNull,
              !viewport.isInfinite,
              viewport.width > 0,
              viewport.height > 0 else {
            return nil
        }

        let normalizedX = (location.x - viewport.minX) / viewport.width
        let normalizedY = (location.y - viewport.minY) / viewport.height
        guard (0...1).contains(normalizedX), (0...1).contains(normalizedY) else {
            return nil
        }

        let xIndex = min(
            configuration.columns - 1,
            max(0, Int(normalizedX * CGFloat(configuration.columns)))
        )
        let yIndex = min(
            configuration.rows - 1,
            max(0, Int(normalizedY * CGFloat(configuration.rows)))
        )
        return AnalyticsHeatmapCell(
            xIndex: xIndex,
            yIndex: yIndex,
            columns: configuration.columns,
            rows: configuration.rows,
            orientation: viewport.width > viewport.height ? "landscape" : "portrait"
        )
    }
}

@MainActor
public protocol ProductAnalyticsUITracking: AnyObject {
    func beginScreen(_ screenID: String, properties: [String: AnalyticsValue]) -> String?
    func endScreen(_ screenViewID: String)
    func trackTap(
        elementID: String,
        elementType: String,
        properties: [String: AnalyticsValue]
    )
    func trackHeatmapTap(cell: AnalyticsHeatmapCell, sampleRate: Double)
}

public extension ProductAnalyticsUITracking {
    func trackHeatmapTap(cell: AnalyticsHeatmapCell, sampleRate: Double) {}
}

private struct ProductAnalyticsTrackerKey: EnvironmentKey {
    static let defaultValue: (any ProductAnalyticsUITracking)? = nil
}

public extension EnvironmentValues {
    var productAnalyticsTracker: (any ProductAnalyticsUITracking)? {
        get { self[ProductAnalyticsTrackerKey.self] }
        set { self[ProductAnalyticsTrackerKey.self] = newValue }
    }
}

private struct ProductAnalyticsScreenModifier: ViewModifier {
    @Environment(\.productAnalyticsTracker) private var tracker
    let screenID: String
    let properties: [String: AnalyticsValue]
    let heatmapConfiguration: AnalyticsHeatmapConfiguration
    @State private var screenViewID: String?
    @State private var viewport = CGRect.null

    func body(content: Content) -> some View {
        content
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { viewport = proxy.frame(in: .global) }
                        .onChange(of: proxy.frame(in: .global)) { frame in
                            viewport = frame
                        }
                }
            }
            .simultaneousGesture(
                SpatialTapGesture(coordinateSpace: .global).onEnded { value in
                    guard heatmapConfiguration.shouldRecord(
                        randomUnitInterval: Double.random(in: 0..<1)
                    ),
                    let cell = AnalyticsHeatmap.cell(
                        location: value.location,
                        viewport: viewport,
                        configuration: heatmapConfiguration
                    ) else {
                        return
                    }
                    tracker?.trackHeatmapTap(
                        cell: cell,
                        sampleRate: heatmapConfiguration.sampleRate
                    )
                }
            )
            .onAppear {
                guard screenViewID == nil else { return }
                screenViewID = tracker?.beginScreen(screenID, properties: properties)
            }
            .onDisappear {
                guard let screenViewID else { return }
                tracker?.endScreen(screenViewID)
                self.screenViewID = nil
            }
    }
}

private struct ProductAnalyticsTapModifier: ViewModifier {
    @Environment(\.productAnalyticsTracker) private var tracker
    let elementID: String
    let elementType: String
    let properties: [String: AnalyticsValue]

    func body(content: Content) -> some View {
        content.simultaneousGesture(
            TapGesture().onEnded {
                tracker?.trackTap(
                    elementID: elementID,
                    elementType: elementType,
                    properties: properties
                )
            }
        )
    }
}

public extension View {
    func productAnalyticsTracker(_ tracker: any ProductAnalyticsUITracking) -> some View {
        environment(\.productAnalyticsTracker, tracker)
    }

    func analyticsScreen(
        _ screenID: String,
        properties: [String: AnalyticsValue] = [:],
        heatmapConfiguration: AnalyticsHeatmapConfiguration = .disabled
    ) -> some View {
        modifier(ProductAnalyticsScreenModifier(
            screenID: screenID,
            properties: properties,
            heatmapConfiguration: heatmapConfiguration
        ))
    }

    func analyticsTap(
        _ elementID: String,
        elementType: String = "button",
        properties: [String: AnalyticsValue] = [:]
    ) -> some View {
        modifier(ProductAnalyticsTapModifier(
            elementID: elementID,
            elementType: elementType,
            properties: properties
        ))
    }
}
