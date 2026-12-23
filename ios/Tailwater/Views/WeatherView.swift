import SwiftUI

/// Weather at the dam: nearest station's current conditions, NWS hourly and 7-day forecast, alerts and radar.
struct WeatherView: View {
    @Environment(FeedStore.self) private var store
    let damId: String
    /// The report and the river it is for.
    @State private var loaded: (damId: String, weather: DamWeather)?
    @State private var error: String?
    /// Held here (not inside the radar panel) so a layout change doesn't throw the loaded frames away.
    @StateObject private var radarModel = RadarModel()

    private var site: [Double] { RiverMap.load(damId)?.weatherSite ?? [-92, 35.5] }
    /// Where the forecast is for: "at the dam" on the tailwaters, "at Mammoth Spring" on the spring-fed Spring River.
    private var placeLabel: String { RiverMap.load(damId)?.weatherAnchor?.name.map { "at \($0)" } ?? "at the dam" }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            AlertsBanner(damId: damId, expanded: true)
            if let w = loaded, w.damId == damId { // never another river's weather
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: Spacing.m) {
                        VStack(spacing: Spacing.m) { WeatherNow(weather: w.weather, now: store.now); daily(w.weather, columns: 2) }.frame(minWidth: 480, maxWidth: .infinity)
                        radar(w.weather).frame(minWidth: 420, maxWidth: 560)
                    }
                    VStack(spacing: Spacing.m) { WeatherNow(weather: w.weather, now: store.now); radar(w.weather); daily(w.weather, columns: 1) }
                }
                hourly(w.weather)
                VStack(alignment: .leading, spacing: 2) {
                    Link("Forecasts, observations and alerts: National Weather Service (weather.gov)",
                         destination: URL(string: "https://www.weather.gov")!)
                    Text("Conditions are from the nearest reporting station, which may be some miles from the river. Mountains and valleys can differ.")
                        .foregroundStyle(Theme.muted)
                }
                .font(.caption)
            } else if let error {
                Panel("Weather", symbol: "cloud.sun") {
                    Text(error).foregroundStyle(Theme.muted)
                    Button("Try again") { Task { await load() } }
                }
            } else {
                Panel("Weather", symbol: "cloud.sun") {
                    ProgressView("Loading National Weather Service data…")
                }
            }
        }
        .task(id: "\(damId)-\(store.refreshCount)") { await load() }
        .onAppear { if let m = RiverMap.load(damId) { radarModel.start(map: m) } }
        .onChange(of: damId) { _, id in if let m = RiverMap.load(id) { radarModel.start(map: m) } }
        .onDisappear { radarModel.pause() }
    }

    private func load() async {
        error = nil
        do {
            let id = damId, w = try await WeatherClient.weather(at: site, key: id)
            if !Task.isCancelled { loaded = (id, w) }
        } catch { if !Task.isCancelled { self.error = "Couldn't reach the National Weather Service. Check your connection." } }
    }

    // MARK: sections

    private func hourly(_ w: DamWeather) -> some View {
        Panel("Next 24 hours", subtitle: "NWS hourly forecast \(placeLabel)", symbol: "clock") {
            ForecastNote(made: w.made, now: store.now)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    let hours = w.hours(now: store.now)
                    if hours.isEmpty { Text("Forecast unavailable").foregroundStyle(Theme.muted) }
                    ForEach(hours) { p in
                        VStack(spacing: 5) {
                            Text(hourLabel(p.startTime)).font(.system(size: 11, design: .rounded)).foregroundStyle(Theme.muted)
                            Image(systemName: symbol(p.shortForecast, day: p.isDaytime)).symbolRenderingMode(.multicolor)
                                .font(.title3).frame(height: 24)
                            Text("\(p.temperature)°").font(.system(.callout, design: .rounded).weight(.semibold))
                            Text(p.rain.map { "☂︎ \($0)" } ?? " ").font(.system(size: 10, design: .rounded)).foregroundStyle(RiverPalette.lakeEdge)
                            Text("\(p.windDirection) \(p.windSpeed.replacingOccurrences(of: " mph", with: ""))").font(.system(size: 10, design: .rounded))
                                .foregroundStyle(Theme.muted)
                        }
                        .frame(width: 48)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            Text("☂︎ chance of rain · wind direction and mph").font(.caption2).foregroundStyle(Theme.muted)
        }
    }

    private func radar(_ w: DamWeather) -> some View {
        let site = w.radarStation
        return Panel("Radar", subtitle: "Latest, or play the last 2 hours", symbol: "dot.radiowaves.left.and.right") {
            if let map = RiverMap.load(damId) {
                RadarMap(map: map, model: radarModel)
                    .id(damId)
                    .overlay(alignment: .topTrailing) { RadarZoomButtons(model: radarModel) }
                    .frame(height: 420)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                RadarControls(model: radarModel)
            }
            HStack {
                Link(destination: URL(string: "https://radar.weather.gov/station/\(site.lowercased())/standard")!) {
                    Label("NWS radar (\(site))", systemImage: "arrow.up.forward.square")
                }
                Spacer()
                Text(RiverMap.load(damId)?.isTailwater == false ? "Orange line: the river" : "Orange line: the tailwater").font(.caption).foregroundStyle(Theme.muted)
            }
            .font(.system(.subheadline, design: .rounded).weight(.semibold))
            HStack(spacing: 4) {
                Text("Radar data:")
                Link("NOAA MRMS", destination: URL(string: "https://www.nssl.noaa.gov/projects/mrms/")!)
                Text("· Map: Apple Maps")
            }
            .font(.caption2).foregroundStyle(Theme.muted)
        }
    }

    private func daily(_ w: DamWeather, columns: Int) -> some View {
        Panel("Next 7 days", symbol: "calendar") {
            let days = w.days(now: store.now)
            ForecastNote(made: w.made, now: store.now)
            if days.isEmpty { Text("Forecast unavailable").foregroundStyle(Theme.muted) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: columns), spacing: 12) {
                ForEach(dayPairs(days), id: \.0.number) { day, night in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: symbol(day.shortForecast, day: day.isDaytime)).symbolRenderingMode(.multicolor)
                            .font(.title2).frame(width: 34)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(day.name).font(.system(.subheadline, design: .rounded).weight(.semibold))
                                Spacer()
                                Text("\(day.temperature)°\(night.map { " / \($0.temperature)°" } ?? "")")
                                    .font(.system(.subheadline, design: .rounded).monospacedDigit())
                            }
                            Text(day.shortForecast).font(.caption)
                            Text("Wind \(day.windDirection) \(day.windSpeed)\(day.rain.map { " · rain \($0)" } ?? "")")
                                .font(.caption2).foregroundStyle(Theme.muted)
                        }
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    // MARK: helpers

    private func hourLabel(_ iso: String) -> String {
        guard let d = ISO8601DateFormatter().date(from: iso) else { return "" }
        return Dates.hourLabel(Dates.calendar.component(.hour, from: d))
    }

    /// Pair each daytime period with the night after it.
    private func dayPairs(_ ps: [NWSPeriod]) -> [(NWSPeriod, NWSPeriod?)] {
        var out: [(NWSPeriod, NWSPeriod?)] = []
        var i = 0
        while i < ps.count {
            if ps[i].isDaytime {
                out.append((ps[i], i + 1 < ps.count && !ps[i + 1].isDaytime ? ps[i + 1] : nil)); i += 2
            } else {
                out.append((ps[i], nil)); i += 1
            }
        }
        return Array(out.prefix(7))
    }

    func symbol(_ s: String, day: Bool) -> String {
        let t = s.lowercased()
        if t.contains("thunder") { return "cloud.bolt.rain.fill" }
        if t.contains("snow") || t.contains("flurr") { return "cloud.snow.fill" }
        if t.contains("sleet") || t.contains("freezing") { return "cloud.sleet.fill" }
        if t.contains("rain") || t.contains("shower") || t.contains("drizzle") { return "cloud.rain.fill" }
        if t.contains("fog") || t.contains("haze") || t.contains("mist") { return "cloud.fog.fill" }
        if t.contains("partly") || t.contains("mostly sunny") || t.contains("mostly clear") { return day ? "cloud.sun.fill" : "cloud.moon.fill" }
        if t.contains("cloud") || t.contains("overcast") { return "cloud.fill" }
        if t.contains("wind") { return "wind" }
        return day ? "sun.max.fill" : "moon.stars.fill"
    }
}

/// The last observation. It can be hours or days old (no signal, or a station that stopped reporting), so it is judged by the clock:
/// after 3 hours it says so and is no longer "Right now", and after a day it isn't shown.
struct WeatherNow: View {
    let weather: DamWeather, now: Date
    private var seenAt: Date? { weather.observedAt.flatMap { now.timeIntervalSince($0) < 86_400 ? $0 : nil } }
    private var seen: GaugeSeen? { seenAt.map { GaugeSeen($0, now: now) } }
    private var o: DamWeather? { seenAt == nil ? nil : weather }

    var body: some View {
        Panel(seen?.late == false ? "Right now" : "Last observation", subtitle: stationLine, symbol: "thermometer.medium") {
            HStack(alignment: .center, spacing: 22) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(o?.tempF.map { "\(Int($0.rounded()))°" } ?? "–")
                        .font(.system(size: 54, weight: .semibold, design: .rounded))
                    Text(o?.description ?? "").font(.system(.headline, design: .rounded))
                }
                Spacer()
                VStack(alignment: .leading, spacing: 8) {
                    stat("wind", wind)
                    stat("humidity", o?.humidity.map { "\(Int($0.rounded()))% humidity" } ?? "–")
                    stat("gauge.with.dots.needle.33percent", o?.pressureInHg.map { String(format: "%.2f inHg", $0) } ?? "–")
                }
                .font(.system(.callout, design: .rounded))
            }
            Text(seen?.text ?? "No recent observation").font(.caption).foregroundStyle(seen?.late == false ? Theme.muted : RiverPalette.warnInk)
            if let next = weather.hours(now: now).first {
                Label("Next hours: \(next.shortForecast)\(next.rain.map { ", \($0) chance of rain" } ?? "")",
                      systemImage: "clock")
                    .font(.system(.subheadline, design: .rounded))
                ForecastNote(made: weather.made, now: now)
            }
        }
    }

    private func stat(_ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol).labelStyle(.titleAndIcon)
    }

    private var stationLine: String {
        let w = weather
        guard !w.stationId.isEmpty else { return w.stationName }
        return "\(w.stationName) (\(w.stationId)), \(Int(w.stationMiles.rounded())) mi away"
    }

    private var wind: String {
        guard let w = o, let s = w.windMph else { return "Wind –" }
        if s < 1 { return "Calm" }
        let dir = w.windFrom.map { WeatherClient.compass($0) + " " } ?? ""
        let gust = w.gustMph.map { ", gusts \(Int($0.rounded()))" } ?? ""
        return "\(dir)\(Int(s.rounded())) mph\(gust)"
    }
}

/// Stands on every part of a forecast that is more than 3 hours old.
struct ForecastNote: View {
    let made: Date?, now: Date
    var body: some View {
        if let note = ForecastAge(made, now: now).note { Text(note).font(.caption).foregroundStyle(RiverPalette.warnInk) }
    }
}

extension NWSPeriod {
    /// "40%", from 10% up.
    var rain: String? {
        guard let v = probabilityOfPrecipitation?.value, v >= 10 else { return nil }
        return "\(Int(v))%"
    }
}

/// Active NWS watches and warnings for the dam site, checked again every ten minutes while the screen is open.
struct AlertsBanner: View {
    let damId: String
    var expanded = false
    @State private var loaded: (damId: String, alerts: WeatherAlerts)?

    var body: some View {
        // Never another river's warnings.
        AlertsList(alerts: loaded?.damId == damId ? loaded?.alerts : nil, expanded: expanded)
            .task(id: damId) {
                while !Task.isCancelled {
                    var a = WeatherAlerts(at: Dates.now())
                    if let c = RiverMap.load(damId)?.weatherSite { a = await WeatherClient.alerts(at: c) }
                    if Task.isCancelled { return } // a check cut short is not a failed one
                    loaded = (damId, a)
                    try? await Task.sleep(for: .seconds(600))
                }
            }
    }
}

/// What the last check found: still checking, none reported, unavailable, or the warnings themselves.
struct AlertsList: View {
    let alerts: WeatherAlerts?
    var expanded = false
    /// The warning opened or closed by hand; otherwise a single warning starts open on the Weather tab.
    @State private var chosen: String??
    private var open: String? { chosen ?? (expanded && alerts?.list.count == 1 ? alerts?.list.first?.id : nil) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let alerts {
                if alerts.current && alerts.list.isEmpty {
                    Text("No active warnings reported. National Weather Service, \(Dates.clock(alerts.at))").font(.caption).foregroundStyle(Theme.muted)
                } else if !alerts.current {
                    Link(destination: URL(string: "https://www.weather.gov/lzk/")!) {
                        WarnCard("Weather alerts unavailable. \(alerts.list.isEmpty ? "There may be warnings this page can't show." : "The saved warnings below may be out of date.") Check weather.gov.")
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text("Checking for weather alerts…").font(.caption).foregroundStyle(Theme.muted)
            }
            ForEach(alerts?.list ?? []) { a in
                VStack(alignment: .leading, spacing: 6) {
                    Button { withAnimation(.snappy) { chosen = .some(open == a.id ? nil : a.id) } } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.properties.event).font(.system(.headline, design: .rounded))
                                if let alerts, !alerts.current {
                                    Text("Saved \(Dates.clock(alerts.at)) · not currently verified").font(.caption.weight(.semibold))
                                }
                                if let h = a.properties.headline { Text(h).font(.caption).lineLimit(open == a.id ? nil : 2) }
                            }
                            Spacer()
                            Image(systemName: open == a.id ? "chevron.up" : "chevron.down").foregroundStyle(.white.opacity(0.7))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if open == a.id {
                        if let d = a.properties.description { Text(d).font(.caption) }
                        if let i = a.properties.instruction { Text(i).font(.caption.weight(.semibold)) }
                        Text("From the National Weather Service").font(.caption2).foregroundStyle(.white.opacity(0.7))
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(colors: [Color(red: 0.62, green: 0.13, blue: 0.16), Color(red: 0.45, green: 0.09, blue: 0.12)],
                                           startPoint: .leading, endPoint: .trailing),
                            in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }
}
