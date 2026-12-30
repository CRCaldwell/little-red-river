import SwiftUI
import CoreLocation

/// The user's position, only while they've turned "Show me" on in the map. Never stored or sent anywhere.
@Observable
final class LocationModel: NSObject, CLLocationManagerDelegate {
    static let shared = LocationModel()
    private let manager = CLLocationManager()
    var coord: [Double]?          // lon, lat
    var accuracyM: Double?
    var denied = false
    var active = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func start() {
        active = true
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: denied = true
        default: manager.startUpdatingLocation()
        }
    }

    func stop() {
        active = false
        manager.stopUpdatingLocation()
        coord = nil
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        switch m.authorizationStatus {
        case .denied, .restricted: denied = true
        case .notDetermined: break
        default:
            denied = false
            if active { m.startUpdatingLocation() }
        }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        guard let l = locs.last else { return }
        coord = [l.coordinate.longitude, l.coordinate.latitude]
        accuracyM = l.horizontalAccuracy
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {}
}

/// A spot the user saved on a river map. Kept on this device, and in its owner's backup.
struct FishingPin: Codable, Identifiable, Hashable {
    var id = UUID()
    var river: String
    var coord: [Double]           // lon, lat
    var name: String
    var notes: String
    var created: Date
    var mile: Double?
    var releaseCfs: Double?
    var units: Double?
    var lakeFt: Double?

    var conditionsLine: String {
        var parts = [created.formatted(date: .abbreviated, time: .shortened)]
        if let r = releaseCfs { parts.append("\(Int(r).formatted()) cfs") }
        if let u = units { parts.append(String(format: "%.1f units", u)) }
        if let l = lakeFt { parts.append(String(format: "lake %.1f ft", l)) }
        return parts.joined(separator: " · ")
    }
}

@Observable
final class PinStore {
    static let shared = PinStore()
    private(set) var pins: [FishingPin] = []

    private var url: URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Tailwater", isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("my-spots.json")
    }

    /// The saved file is there but can't be read, as while the phone is locked: saving over it would lose every spot in it.
    private var unread = false

    init() { read() }

    /// Again when the app comes back to the front, if it couldn't be read before.
    func readAgain() { if unread { read() } }

    private func read() {
        guard let url, FileManager.default.fileExists(atPath: url.path) else { unread = false; return }
        guard let data = try? Data(contentsOf: url), let p = try? JSONDecoder().decode([FishingPin].self, from: data) else { unread = true; return }
        pins = p + pins.filter { new in !p.contains { $0.id == new.id } }
        unread = false
    }

    func pins(for river: String) -> [FishingPin] { pins.filter { $0.river == river }.sorted { ($0.mile ?? 0) < ($1.mile ?? 0) } }

    func save(_ pin: FishingPin) {
        if let i = pins.firstIndex(where: { $0.id == pin.id }) { pins[i] = pin } else { pins.append(pin) }
        persist()
    }

    func delete(_ pin: FishingPin) {
        pins.removeAll { $0.id == pin.id }
        persist()
    }

    private func persist() {
        if unread { read() }
        guard let url, let data = try? JSONEncoder().encode(pins) else { return }
        if unread {   // damaged: it is kept beside the new one
            try? FileManager.default.moveItem(at: url, to: url.deletingPathExtension().appendingPathExtension("damaged-\(Int(Date().timeIntervalSince1970)).json"))
            unread = false
        }
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
    }
}

extension RiverMap {
    /// Nearest spot on the mapped river to a lon/lat: river mile below the dam and distance off the line in meters.
    func locate(_ c: [Double]) -> (mile: Double, meters: Double)? {
        guard riverLine.count > 1 else { return nil }
        let k = cos(c[1] * .pi / 180)
        let mPerDeg = 111_320.0
        func xy(_ p: [Double]) -> (Double, Double) { ((p[0] - c[0]) * k * mPerDeg, (p[1] - c[1]) * mPerDeg) }
        var best = (mile: 0.0, meters: Double.infinity)
        var along = 0.0
        for i in 0..<(riverLine.count - 1) {
            let a = xy(riverLine[i]), b = xy(riverLine[i + 1])
            let dx = b.0 - a.0, dy = b.1 - a.1
            let len2 = dx * dx + dy * dy
            let t = len2 > 0 ? max(0, min(1, -(a.0 * dx + a.1 * dy) / len2)) : 0
            let px = a.0 + t * dx, py = a.1 + t * dy
            let d = (px * px + py * py).squareRoot()
            let seg = len2.squareRoot()
            if d < best.meters { best = ((along + t * seg) / 1609.34, d) }
            along += seg
        }
        return best
    }

    /// The named place closest to a river mile, if within half a mile.
    func nearestPlace(toMile m: Double) -> MapPoint? {
        points.min { abs($0.mile - m) < abs($1.mile - m) }.flatMap { abs($0.mile - m) <= 0.5 ? $0 : nil }
    }
}

/// Add or edit a saved spot.
struct PinEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var pin: FishingPin
    var isNew: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // At the top, where the keyboard can't cover them.
            HStack(spacing: 14) {
                Text(isNew ? "Save this spot" : "Edit spot").font(.system(.title2, design: .serif).weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    if pin.name.trimmingCharacters(in: .whitespaces).isEmpty { pin.name = "My spot" }
                    PinStore.shared.save(pin); dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
            #if os(macOS)
            details
            #else
            ScrollView { details }.scrollBounceBehavior(.basedOnSize)   // a phone on its side has little room above the keyboard
            #endif
        }
        .padding(22)
        #if os(macOS)
        .frame(minWidth: 380)
        #endif
        .background(Theme.bg)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("Name (e.g. Riffle below the island)", text: $pin.name)
                .textFieldStyle(.roundedBorder)
            Text("Notes").font(.caption).foregroundStyle(Theme.muted)
            TextEditor(text: $pin.notes)
                .frame(minHeight: 110)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                Label(pin.mile.map { String(format: "About mile %.1f below %@", $0, RiverMap.load(pin.river)?.damTitle ?? "the dam") } ?? "Off the mapped river", systemImage: "mappin.and.ellipse")
                Label("When saved: \(pin.conditionsLine)", systemImage: "water.waves")
            }
            .font(.caption).foregroundStyle(Theme.muted)
            Label("Saved on this device and never sent to us. Your own backup may include it.", systemImage: "lock.fill")
                .font(.caption2).foregroundStyle(Theme.muted)
            if !isNew { Button("Delete", role: .destructive) { PinStore.shared.delete(pin); dismiss() } }
        }
    }
}
