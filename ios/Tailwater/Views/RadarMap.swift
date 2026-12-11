import SwiftUI
import MapKit

// Animated precipitation radar over Apple Maps, centred on the river.
// Radar frames: RainViewer (free API, attribution required), past ~2 hours in 10-minute steps.

struct RainViewerFrames: Decodable {
    struct Frame: Decodable { let time: Int; let path: String }
    struct Radar: Decodable { let past: [Frame] }
    let host: String
    let radar: Radar
}

/// RainViewer serves zoom 0–7; deeper tiles are cut from their zoom-7 parent.
final class RadarTileOverlay: MKTileOverlay {
    static let maxZ = 7
    private let base: String

    init(host: String, path: String) {
        base = "\(host)\(path)/256"
        super.init(urlTemplate: nil)
        canReplaceMapContent = false
        tileSize = CGSize(width: 256, height: 256)
    }

    override func url(forTilePath p: MKTileOverlayPath) -> URL {
        URL(string: "\(base)/\(p.z)/\(p.x)/\(p.y)/2/1_1.png")!
    }

    override func loadTile(at p: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        guard p.z > Self.maxZ else { return super.loadTile(at: p, result: result) }
        let d = p.z - Self.maxZ, f = 1 << d
        var parent = p
        parent.z = Self.maxZ; parent.x = p.x >> d; parent.y = p.y >> d
        URLSession.shared.dataTask(with: url(forTilePath: parent)) { data, _, err in
            guard let data, let src = CGImageSourceCreateWithData(data as CFData, nil),
                  let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return result(nil, err) }
            let side = img.width / f
            let rect = CGRect(x: (p.x % f) * side, y: (p.y % f) * side, width: side, height: side)
            guard let part = img.cropping(to: rect),
                  let ctx = CGContext(data: nil, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return result(nil, err) }
            ctx.interpolationQuality = .medium
            ctx.draw(part, in: CGRect(x: 0, y: 0, width: 256, height: 256))
            guard let out = ctx.makeImage() else { return result(nil, nil) }
            let buf = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(buf, "public.png" as CFString, 1, nil) else { return result(nil, nil) }
            CGImageDestinationAddImage(dest, out, nil)
            CGImageDestinationFinalize(dest)
            result(buf as Data, nil)
        }.resume()
    }
}

final class RadarCoordinator: NSObject, MKMapViewDelegate {
    var overlays: [RadarTileOverlay] = []
    var times: [Date] = []
    var index = 0
    var timer: Timer?
    var onFrame: (Date) -> Void = { _ in }

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        if let t = overlay as? MKTileOverlay {
            let r = MKTileOverlayRenderer(tileOverlay: t)
            r.alpha = 0.75
            return r
        }
        if let line = overlay as? MKPolyline {
            let r = MKPolylineRenderer(polyline: line)
            r.strokeColor = .init(red: 0.98, green: 0.62, blue: 0.2, alpha: 1)
            r.lineWidth = 3
            return r
        }
        return MKOverlayRenderer(overlay: overlay)
    }

    func load(into map: MKMapView) {
        Task { @MainActor in
            guard let url = URL(string: "https://api.rainviewer.com/public/weather-maps.json"),
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  let f = try? JSONDecoder().decode(RainViewerFrames.self, from: data) else { return }
            let frames = f.radar.past.suffix(10)
            overlays = frames.map { RadarTileOverlay(host: f.host, path: $0.path) }
            times = frames.map { Date(timeIntervalSince1970: TimeInterval($0.time)) }
            // Add every frame once so tiles preload; show only one at a time.
            for o in overlays { map.addOverlay(o, level: .aboveRoads) }
            index = overlays.count - 1
            show(on: map)
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self, weak map] _ in
                guard let self, let map, !self.overlays.isEmpty else { return }
                // Pause a moment on the newest frame each loop.
                self.index = (self.index + 1) % (self.overlays.count + 2)
                self.show(on: map)
            }
        }
    }

    private func show(on map: MKMapView) {
        let i = min(index, overlays.count - 1)
        for (k, o) in overlays.enumerated() {
            (map.renderer(for: o) as? MKTileOverlayRenderer)?.alpha = k == i ? 0.75 : 0
        }
        if i >= 0, i < times.count { onFrame(times[i]) }
    }
}

#if os(macOS)
typealias PlatformRepresentable = NSViewRepresentable
#else
typealias PlatformRepresentable = UIViewRepresentable
#endif

struct RadarMap: PlatformRepresentable {
    let map: RiverMap
    var onFrame: (Date) -> Void = { _ in }

    func makeCoordinator() -> RadarCoordinator { RadarCoordinator() }

    private func make(_ c: RadarCoordinator) -> MKMapView {
        let v = MKMapView()
        v.delegate = c
        c.onFrame = onFrame
        let b = map.bbox
        let center = CLLocationCoordinate2D(latitude: (b[1] + b[3]) / 2, longitude: (b[0] + b[2]) / 2)
        v.setRegion(MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: 2.6, longitudeDelta: 3.2)), animated: false)
        v.setCameraZoomRange(MKMapView.CameraZoomRange(minCenterCoordinateDistance: 40_000, maxCenterCoordinateDistance: 1_500_000), animated: false)
        v.pointOfInterestFilter = .excludingAll
        let coords = map.riverLine.map { CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) }
        v.addOverlay(MKPolyline(coordinates: coords, count: coords.count), level: .aboveLabels)
        c.load(into: v)
        return v
    }

    #if os(macOS)
    func makeNSView(context: Context) -> MKMapView {
        let v = make(context.coordinator)
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }
    func updateNSView(_ v: MKMapView, context: Context) {}
    static func dismantleNSView(_ v: MKMapView, coordinator: RadarCoordinator) { coordinator.timer?.invalidate() }
    #else
    func makeUIView(context: Context) -> MKMapView {
        let v = make(context.coordinator)
        v.overrideUserInterfaceStyle = .dark
        return v
    }
    func updateUIView(_ v: MKMapView, context: Context) {}
    static func dismantleUIView(_ v: MKMapView, coordinator: RadarCoordinator) { coordinator.timer?.invalidate() }
    #endif
}
