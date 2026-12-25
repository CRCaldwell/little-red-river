import SwiftUI
import MapKit
import QuartzCore

// Precipitation radar over Apple Maps, centred on the river.
//
// Radar frames come from NOAA's MRMS base reflectivity mosaic (the National Weather Service's own radar composite,
// ~1 km detail, a new frame every ~2 minutes), served free by NOAA/NCEP as a time-enabled WMS. Same source and
// frame steps as the web and Android apps. (Until build 22 this was RainViewer's zoom-7 tiles.)
// The old version gave MapKit one tile overlay per frame and flipped their opacity on a timer: MapKit fetched
// tiles lazily for whichever frame was visible (each deeper tile re-fetching its zoom-7 parent), so a few
// screens of panning blew through the rate limit, most frames came back empty and the radar only "flashed".
//
// Now: one WMS image covering a fixed 3×3 block of zoom-7 tiles around the river is fetched once per frame
// (1 request) and cached. The map shows that image on a layer that follows the map, so it never has to reload.
// By default the newest frame stays on screen; Play loops the last two hours (10-minute steps) with crossfades.

// MARK: - Model

/// The frame list, oldest first. `path` is the frame's ISO time as the WMS lists it.
struct RainViewerFrames {
    struct Frame { let time: Int; let path: String }
    struct Radar { let past: [Frame] }
    let host: String
    let radar: Radar
}

enum NOAARadar {
    static let wms = "https://opengeo.ncep.noaa.gov/geoserver/conus/conus_bref_qcd/ows"
    static let layer = "conus_bref_qcd"
    static let stepMinutes = 10
    static let frames = 13

    /// One frame every `stepMinutes`, counting back from the newest time the WMS publishes.
    static func parse(capabilities xml: String) -> RainViewerFrames {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        var times: [(String, Date)] = []
        if let r = xml.range(of: #"<(?:Dimension|Extent)\b[^>]*name="time"[^>]*>\s*(\d[^<]+)<"#, options: .regularExpression) {
            let tag = String(xml[r])
            let list = tag[tag.index(after: tag.firstIndex(of: ">")!)...].dropLast()
            times = list.split(separator: ",").compactMap { t in
                let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
                return (iso.date(from: s) ?? plain.date(from: s)).map { (s, $0) }
            }.sorted { $0.1 < $1.1 }
        }
        guard let newest = times.last?.1 else { return RainViewerFrames(host: wms, radar: .init(past: [])) }
        var picked: [(String, Date)] = []
        for k in stride(from: frames - 1, through: 0, by: -1) {
            let want = newest.addingTimeInterval(-Double(k * stepMinutes * 60))
            if let best = times.min(by: { abs($0.1.timeIntervalSince(want)) < abs($1.1.timeIntervalSince(want)) }),
               !picked.contains(where: { $0.0 == best.0 }) { picked.append(best) }
        }
        return RainViewerFrames(host: wms, radar: .init(past: picked.map { .init(time: Int($0.1.timeIntervalSince1970), path: $0.0) }))
    }
}

/// A square block of RainViewer zoom-7 tiles centred on the river.
struct RadarGrid: Equatable {
    static let z = 7
    static let n = 3
    let x0: Int
    let y0: Int

    init(center: CLLocationCoordinate2D) {
        let scale = Double(1 << Self.z)
        let x = Int((center.longitude + 180) / 360 * scale)
        let lat = center.latitude * .pi / 180
        let y = Int((1 - log(tan(lat) + 1 / cos(lat)) / .pi) / 2 * scale)
        x0 = x - Self.n / 2
        y0 = y - Self.n / 2
    }

    /// MapKit map points use the same Web Mercator grid as the tiles: the world is 2^28 points wide.
    var mapRect: MKMapRect {
        let side = MKMapSize.world.width / Double(1 << Self.z)
        return MKMapRect(x: Double(x0) * side, y: Double(y0) * side, width: side * Double(Self.n), height: side * Double(Self.n))
    }

    var key: String { "\(x0)-\(y0)" }
}

struct RadarFrame: Identifiable {
    let time: Date
    let image: CGImage
    var id: Date { time }
}

/// Keeps every request inside RainViewer's per-IP limit and caches stitched frames for the whole app,
/// so switching tabs or rivers doesn't download anything twice.
actor RadarFetcher {
    static let shared = RadarFetcher()

    private var sent: [Date] = []
    private var images: [String: CGImage] = [:]
    private var index: (fetched: Date, value: RainViewerFrames)?
    private let maxPerMinute = 80

    func frames() async throws -> RainViewerFrames {
        if let index, Date().timeIntervalSince(index.fetched) < 120 { return index.value }
        let data = try await get(URL(string: "\(NOAARadar.wms)?service=WMS&version=1.1.1&request=GetCapabilities")!)
        let value = NOAARadar.parse(capabilities: String(decoding: data, as: UTF8.self))
        index = (Date(), value)
        return value
    }

    func image(host: String, path: String, grid: RadarGrid) async -> CGImage? {
        let key = "\(path)|\(grid.key)"
        if let cached = images[key] { return cached }
        // The grid's square in Web Mercator metres (EPSG:3857), one image for all of it.
        let r = grid.mapRect, world = MKMapSize.world.width, half = 20037508.342789244
        let minX = r.minX / world * 2 * half - half, maxX = r.maxX / world * 2 * half - half
        let maxY = half - r.minY / world * 2 * half, minY = half - r.maxY / world * 2 * half
        let side = 1024
        var c = URLComponents(string: host)!
        c.queryItems = [
            .init(name: "service", value: "WMS"), .init(name: "version", value: "1.1.1"), .init(name: "request", value: "GetMap"),
            .init(name: "layers", value: NOAARadar.layer), .init(name: "styles", value: ""), .init(name: "srs", value: "EPSG:3857"),
            .init(name: "bbox", value: String(format: "%.0f,%.0f,%.0f,%.0f", minX, minY, maxX, maxY)),
            .init(name: "width", value: "\(side)"), .init(name: "height", value: "\(side)"),
            .init(name: "format", value: "image/png"), .init(name: "transparent", value: "true"), .init(name: "time", value: path),
        ]
        guard let url = c.url, let data = try? await get(url),
              let src = CGImageSourceCreateWithData(data as CFData, nil),
              let out = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        images[key] = out
        if images.count > 40 { images = [key: out] }
        return out
    }

    /// One HTTP GET, waiting first if the last minute already used the request budget. Retries once after a 429.
    private func get(_ url: URL, retry: Bool = true) async throws -> Data {
        while true {
            let now = Date()
            sent.removeAll { now.timeIntervalSince($0) > 60 }
            if sent.count < maxPerMinute { break }
            let wait = 60 - now.timeIntervalSince(sent[0]) + 0.2
            try await Task.sleep(nanoseconds: UInt64(max(wait, 0.2) * 1_000_000_000))
        }
        sent.append(Date())
        let (data, response) = try await URLSession.shared.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        if status == 429, retry {
            try await Task.sleep(nanoseconds: 20_000_000_000)
            return try await get(url, retry: false)
        }
        guard (200..<300).contains(status) else { throw URLError(.badServerResponse) }
        return data
    }
}

@MainActor
final class RadarModel: ObservableObject {
    /// Oldest first; the last frame is the newest.
    @Published private(set) var frames: [RadarFrame] = []
    @Published private(set) var index = 0
    @Published private(set) var playing = false
    @Published private(set) var status: String? = "Loading radar…"
    /// The newest picture NOAA has did not load, so the one on screen is an older one.
    @Published private(set) var missedNewest = false

    static let didNotLoad = "This radar picture did not load. That does not mean no rain."

    /// "Latest", or how old the newest picture is once it no longer shows the present. Same rule as the Android app.
    static func age(_ time: Date, newest: Bool, now: Date) -> String {
        let min = Int(now.timeIntervalSince(time) / 60)
        if newest && min <= 30 { return "Latest" }
        return (min < 120 ? "\(min) min" : "\(min / 60) h") + (newest ? " old" : " ago")
    }

    /// Two hours of past radar in 10-minute steps (13 frames, one request each); NOAARadar already picks them.
    static let loopFrames = 13
    static let step = 1

    private(set) var grid: RadarGrid?
    /// A zoom the map views apply on their next update (< 1 in, > 1 out). A request, not a closure: SwiftUI's
    /// ViewThatFits can build more than one map, and a closure would end up pointing at the hidden one.
    @Published private(set) var zoomRequest: (id: Int, factor: Double) = (0, 1)
    func zoom(_ factor: Double) { zoomRequest = (zoomRequest.id + 1, factor) }
    private var refreshTask: Task<Void, Never>?
    private var playTask: Task<Void, Never>?

    var current: RadarFrame? { frames.indices.contains(index) ? frames[index] : nil }
    var isLatest: Bool { index == frames.count - 1 }

    func start(map: RiverMap) {
        let b = map.bbox
        let g = RadarGrid(center: .init(latitude: (b[1] + b[3]) / 2, longitude: (b[0] + b[2]) / 2))
        guard g != grid || refreshTask == nil else { return }
        if g != grid { frames = []; index = 0; stop() }
        grid = g
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                let whole = await self?.refresh() ?? true
                try? await Task.sleep(nanoseconds: (whole ? 300 : 30) * 1_000_000_000) // what failed is asked for again soon
            }
        }
    }

    func pause() { refreshTask?.cancel(); refreshTask = nil; stop() }

    /// False when anything did not load.
    private func refresh() async -> Bool {
        guard let grid else { return true }
        do {
            let f = try await RadarFetcher.shared.frames()
            let past = Array(f.radar.past)
            guard let newest = past.last else {
                if frames.isEmpty { status = "No radar available right now. That does not mean no rain." }
                return false
            }
            // Every second frame counting back from the newest.
            let wanted: [RainViewerFrames.Frame] = Array(stride(from: past.count - 1, through: 0, by: -Self.step)
                .prefix(Self.loopFrames).map { past[$0] }.reversed())
            // The newest frame first, so something useful is on screen within a second or two.
            var loaded: [Date: CGImage] = Dictionary(uniqueKeysWithValues: frames.map { ($0.time, $0.image) })
            var whole = true
            for frame in [newest] + wanted.dropLast() {
                let t = Date(timeIntervalSince1970: TimeInterval(frame.time))
                if loaded[t] != nil { continue }
                guard let img = await RadarFetcher.shared.image(host: f.host, path: frame.path, grid: grid) else { whole = false; continue }
                if Task.isCancelled || grid != self.grid { return true }
                loaded[t] = img
                apply(wanted.compactMap { w in
                    let t = Date(timeIntervalSince1970: TimeInterval(w.time))
                    return loaded[t].map { RadarFrame(time: t, image: $0) }
                })
            }
            if Task.isCancelled || grid != self.grid { return true } // the screen was left: that is not a failure
            status = frames.isEmpty ? Self.didNotLoad : nil
            missedNewest = !frames.isEmpty && loaded[Date(timeIntervalSince1970: TimeInterval(newest.time))] == nil
            return whole
        } catch {
            if Task.isCancelled || grid != self.grid { return true }
            if frames.isEmpty { status = Self.didNotLoad }
            return false
        }
    }

    /// Swap in a new frame list while keeping the view on the same frame (or on the newest if it was there).
    private func apply(_ new: [RadarFrame]) {
        let wasLatest = frames.isEmpty || isLatest
        let shownTime = current?.time
        frames = new
        if wasLatest || shownTime == nil {
            index = max(new.count - 1, 0)
        } else {
            index = new.firstIndex { $0.time == shownTime } ?? max(new.count - 1, 0)
        }
    }

    func togglePlay() { playing ? stop() : play() }

    func show(_ i: Int) {
        stop()
        index = min(max(i, 0), max(frames.count - 1, 0))
    }

    private func play() {
        guard frames.count > 1 else { return }
        playing = true
        if isLatest { index = 0 }
        playTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                // Linger on the newest frame so the loop reads as "this is where it is now".
                try? await Task.sleep(nanoseconds: self.isLatest ? 1_800_000_000 : 850_000_000)
                if Task.isCancelled { return }
                self.index = (self.index + 1) % max(self.frames.count, 1)
            }
        }
    }

    private func stop() {
        playTask?.cancel(); playTask = nil
        playing = false
    }
}

// MARK: - Map view

/// Container: the map plus a non-interactive radar layer on top that tracks the map's visible region.
#if os(macOS)
final class RadarMapContainer: NSView {
    let map = MKMapView()
    let radar = CALayer()
    let host = PassThroughView(frame: .zero)
    var onLayout: () -> Void = {}
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        map.frame = bounds
        map.autoresizingMask = [.width, .height]
        addSubview(map)
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        host.wantsLayer = true
        host.layer?.addSublayer(radar)
        addSubview(host)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() { super.layout(); onLayout() }
    final class PassThroughView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
#else
final class RadarMapContainer: UIView {
    let map = MKMapView()
    let radar = CALayer()
    let host = UIView(frame: .zero)
    var onLayout: () -> Void = {}
    override init(frame: CGRect) {
        super.init(frame: frame)
        map.frame = bounds
        map.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(map)
        host.frame = bounds
        host.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.isUserInteractionEnabled = false
        host.layer.addSublayer(radar)
        addSubview(host)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() { super.layoutSubviews(); onLayout() }
}
#endif

final class RadarCoordinator: NSObject, MKMapViewDelegate {
    weak var container: RadarMapContainer?
    var grid: RadarGrid?
    private var shown: CGImage?
    var appliedZoom = 0

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        if let line = overlay as? MKPolyline {
            let r = MKPolylineRenderer(polyline: line)
            r.strokeColor = .init(red: 0.98, green: 0.62, blue: 0.2, alpha: 1)
            r.lineWidth = 3
            return r
        }
        return MKOverlayRenderer(overlay: overlay)
    }

    /// Zoom about the centre, staying inside the map's allowed range. Used by the + and − buttons, since a Mac
    /// with a mouse (no trackpad) has no easy gesture to zoom out.
    func zoom(by factor: Double) {
        guard let map = container?.map else { return }
        var region = map.region
        region.span.latitudeDelta = min(max(region.span.latitudeDelta * factor, 0.15), 14)
        region.span.longitudeDelta = min(max(region.span.longitudeDelta * factor, 0.15), 18)
        map.setRegion(region, animated: true)
    }

    func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) { position() }
    func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) { position() }

    /// Pin the radar image to its tiles' place on the map. No implicit animation, so it moves with the map.
    func position() {
        guard let c = container, let grid else { return }
        let rect = grid.mapRect
        // Convert straight into the radar host's own coordinates (AppKit's bottom-up or UIKit's top-down).
        let a = c.map.convert(MKMapPoint(x: rect.minX, y: rect.minY).coordinate, toPointTo: c.host)
        let b = c.map.convert(MKMapPoint(x: rect.maxX, y: rect.maxY).coordinate, toPointTo: c.host)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        c.radar.frame = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
        CATransaction.commit()
    }

    /// Show a frame, crossfading from the one before so the loop looks like motion rather than flicker.
    func show(_ image: CGImage?, fade: Bool) {
        guard let layer = container?.radar, image !== shown else { return }
        shown = image
        if fade, layer.contents != nil {
            let t = CATransition()
            t.type = .fade
            t.duration = 0.5
            t.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(t, forKey: "frame")
        }
        CATransaction.begin()
        CATransaction.setDisableActions(!fade)
        layer.contents = image
        CATransaction.commit()
    }
}

#if os(macOS)
typealias PlatformRepresentable = NSViewRepresentable
#else
typealias PlatformRepresentable = UIViewRepresentable
#endif

struct RadarMap: PlatformRepresentable {
    let map: RiverMap
    @ObservedObject var model: RadarModel

    func makeCoordinator() -> RadarCoordinator { RadarCoordinator() }

    private func make(_ c: RadarCoordinator) -> RadarMapContainer {
        let container = RadarMapContainer(frame: CGRect(x: 0, y: 0, width: 400, height: 420))
        let v = container.map
        c.container = container
        container.onLayout = { [weak c] in c?.position() }
        v.delegate = c
        v.isRotateEnabled = false
        v.isPitchEnabled = false
        let b = map.bbox
        let center = CLLocationCoordinate2D(latitude: (b[1] + b[3]) / 2, longitude: (b[0] + b[2]) / 2)
        v.setRegion(MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: 2.6, longitudeDelta: 3.2)), animated: false)
        // Zoomed all the way out the radar block (about 840 km across) roughly fills the map.
        v.setCameraZoomRange(MKMapView.CameraZoomRange(minCenterCoordinateDistance: 25_000, maxCenterCoordinateDistance: 1_400_000), animated: false)
        let grid = RadarGrid(center: center)
        c.grid = grid
        // Keep the centre over the radar block. The boundary is the whole block: a smaller one made MapKit refuse
        // to zoom out, since it keeps the visible area inside it.
        v.setCameraBoundary(MKMapView.CameraBoundary(mapRect: grid.mapRect), animated: false)
        v.pointOfInterestFilter = .excludingAll
        let coords = map.riverLine.map { CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) }
        v.addOverlay(MKPolyline(coordinates: coords, count: coords.count), level: .aboveLabels)
        container.radar.opacity = 0.72
        container.radar.contentsGravity = .resize
        container.radar.magnificationFilter = .linear
        c.show(model.current?.image, fade: false)
        c.appliedZoom = model.zoomRequest.id
        return container
    }

    private func update(_ c: RadarCoordinator) {
        if model.zoomRequest.id != c.appliedZoom {
            c.appliedZoom = model.zoomRequest.id
            c.zoom(by: model.zoomRequest.factor)
        }
        c.show(model.current?.image, fade: true)
        c.position()
    }

    #if os(macOS)
    func makeNSView(context: Context) -> RadarMapContainer {
        let v = make(context.coordinator)
        v.map.appearance = NSAppearance(named: .darkAqua)
        return v
    }
    func updateNSView(_ v: RadarMapContainer, context: Context) { update(context.coordinator) }
    #else
    func makeUIView(context: Context) -> RadarMapContainer {
        let v = make(context.coordinator)
        v.map.overrideUserInterfaceStyle = .dark
        return v
    }
    func updateUIView(_ v: RadarMapContainer, context: Context) { update(context.coordinator) }
    #endif
}

// MARK: - Controls

/// Play/pause plus a frame strip: the newest frame by default, tap a tick to look at an earlier one.
struct RadarControls: View {
    @ObservedObject var model: RadarModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            strip
            if model.missedNewest { Text("The newest radar picture did not load. That does not mean no rain.").font(.caption).foregroundStyle(FreshnessLabel.amber) }
        }
    }

    private var strip: some View {
        HStack(spacing: 10) {
            Button { model.togglePlay() } label: {
                Image(systemName: model.playing ? "pause.fill" : "play.fill")
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.white.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .disabled(model.frames.count < 2)
            .accessibilityLabel(model.playing ? "Pause radar loop" : "Play last two hours")

            HStack(spacing: 3) {
                ForEach(Array(model.frames.enumerated()), id: \.element.id) { i, _ in
                    Capsule()
                        .fill(i == model.index ? Color.white : Color.white.opacity(0.25))
                        .frame(height: i == model.index ? 6 : 4)
                        .frame(maxWidth: .infinity, minHeight: 22)
                        .contentShape(Rectangle())
                        .onTapGesture { model.show(i) }
                }
            }
            .frame(maxWidth: 220)

            Spacer(minLength: 4)
            if let f = model.current {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(Dates.clock(f.time)).monospacedDigit()
                    // Without a signal no new picture comes, so the age goes on by itself.
                    TimelineView(.periodic(from: .now, by: 60)) { ctx in
                        Text(RadarModel.age(f.time, newest: model.isLatest, now: ctx.date)).font(.caption2).foregroundStyle(Theme.muted)
                    }
                }
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
            } else if let s = model.status {
                Text(s).font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }
}

/// + and − buttons for the upper-right corner of the radar map.
struct RadarZoomButtons: View {
    let model: RadarModel

    var body: some View {
        VStack(spacing: 0) {
            button("plus", label: "Zoom in") { model.zoom(0.5) }
            Divider().frame(width: 34).overlay(Color.white.opacity(0.2))
            button("minus", label: "Zoom out") { model.zoom(2) }
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 9))
        .environment(\.colorScheme, .dark)
        .padding(10)
    }

    private func button(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 38, height: 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .accessibilityLabel(label)
    }
}
