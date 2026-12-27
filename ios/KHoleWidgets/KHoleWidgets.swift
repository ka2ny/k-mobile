import WidgetKit
import SwiftUI

/// Home Screen and Lock Screen widgets from Home's last readings (the app keeps them when the phone app's Home reads
/// /app/widgets): nothing here asks the computer, so a widget costs the computer nothing. A tap opens that part.
struct ReadingsEntry: TimelineEntry {
    let date: Date
    let readings: Readings?
}

struct ReadingsProvider: TimelineProvider {
    func placeholder(in context: Context) -> ReadingsEntry {
        ReadingsEntry(date: .now, readings: Readings(at: .now, needs: 1, working: 2, first: "fix the build", assistant: "free",
                                                     battery: .init(level: 82, charging: false), storageFree: 412e9, memoryPercent: 38))
    }
    func getSnapshot(in context: Context, completion: @escaping (ReadingsEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : ReadingsEntry(date: .now, readings: Readings.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ReadingsEntry>) -> Void) {
        // the app reloads the timelines when a reading changes; this only refreshes the "how long ago", and a second
        // entry turns the reading old once it is (the app may not be opened again for hours)
        let r = Readings.load()
        var entries = [ReadingsEntry(date: .now, readings: r)]
        if let r {
            let turnsOld = r.at.addingTimeInterval(Readings.staleAfter + 1)
            if turnsOld > .now { entries.append(ReadingsEntry(date: turnsOld, readings: r)) }
        }
        completion(Timeline(entries: entries, policy: .after(.now.addingTimeInterval(30 * 60))))
    }
}

private let ground = LinearGradient(colors: [Color(hue: 0.555, saturation: 0.12, brightness: 0.15), Color(hue: 0.555, saturation: 0.12, brightness: 0.10)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing)

/// Agents: what needs your yes, the first one's name, what is working. With no reading it says so (never a "nothing
/// needs you" it doesn't know); an old reading is dimmed and shows its age.
struct AgentsWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: ReadingsEntry
    var body: some View {
        if let r = entry.readings { reading(r, old: r.isStale(at: entry.date)) } else { none }
    }

    @ViewBuilder private var none: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: 0, in: 0...9) { Image(systemName: "terminal") } currentValueLabel: { Text("–") }
                .gaugeStyle(.accessoryCircularCapacity)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("agents").font(.caption2).foregroundStyle(.secondary)
                Text(Shared.grouped ? "open k-hole once" : "signed without its app group").font(.headline)
            }
        default:
            VStack(alignment: .leading, spacing: 4) {
                Label("agents", systemImage: "terminal").font(.system(size: 12)).foregroundStyle(Ink.muted)
                Spacer()
                Text(Shared.grouped ? "open k-hole once" : "signed without its app group").font(.system(size: 14)).foregroundStyle(Ink.muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    /// The computer may not say (agents aren't set up there, or this phone may not see them): never "nothing" then.
    private func needsYou(_ needs: Int?) -> Text {
        guard let needs else { return Text("not known") }
        return Text(needs == 0 ? "nothing needs you" : needs == 1 ? "1 needs you" : "\(needs) need you")
    }

    @ViewBuilder private func reading(_ r: Readings, old: Bool) -> some View {
        switch family {
        case .accessoryCircular:
            // an old count isn't drawn as if it were now: a dash
            Gauge(value: old ? 0 : Double(min(r.needs ?? 0, 9)), in: 0...9) { Image(systemName: "terminal") } currentValueLabel: { Text(old ? "–" : r.needs.map(String.init) ?? "–") }
                .gaugeStyle(.accessoryCircularCapacity)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("agents").font(.caption2).foregroundStyle(.secondary)
                needsYou(r.needs).font(.headline)
                    .foregroundStyle(old ? HierarchicalShapeStyle.secondary : HierarchicalShapeStyle.primary)
                if old { Text(r.at, style: .relative).font(.caption).lineLimit(1) }
                else if !r.first.isEmpty { Text(r.first).font(.caption).lineLimit(1) }
            }
        default:
            VStack(alignment: .leading, spacing: 4) {
                Label("agents", systemImage: "terminal").font(.system(size: 12)).foregroundStyle(Ink.muted)
                Spacer()
                Text(r.needs.map(String.init) ?? "–").font(.system(size: 34, weight: .regular)).foregroundStyle(old ? Ink.muted : (r.needs ?? 0) > 0 ? Ink.warn : Ink.text)
                Text(r.needs == nil ? "not known" : r.needs == 1 ? "needs you" : r.needs == 0 ? "nothing needs you" : "need you").font(.system(size: 13)).foregroundStyle(old ? Ink.muted : Ink.text)
                if family != .systemSmall, !r.first.isEmpty { Text(r.first).font(.system(size: 13)).foregroundStyle(Ink.muted).lineLimit(1) }
                Text(r.at, style: .relative).font(.system(size: 11)).foregroundStyle(old ? Ink.warn : Ink.muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

/// The computer: its battery, else what is free on it.
struct ComputerWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: ReadingsEntry
    var body: some View {
        let r = entry.readings
        switch family {
        case .accessoryCircular:
            if let b = r?.battery {
                Gauge(value: Double(b.level), in: 0...100) { Image(systemName: b.charging ? "bolt.fill" : "laptopcomputer") } currentValueLabel: { Text("\(b.level)") }
                    .gaugeStyle(.accessoryCircular)
            } else { Image(systemName: "desktopcomputer") }
        default:
            VStack(alignment: .leading, spacing: 4) {
                Label("this computer", systemImage: "laptopcomputer").font(.system(size: 12)).foregroundStyle(Ink.muted)
                Spacer()
                if let b = r?.battery {
                    Text("\(b.level)%").font(.system(size: 34)).foregroundStyle(Ink.text)
                    Text(b.charging ? "charging" : "on battery").font(.system(size: 13)).foregroundStyle(Ink.text)
                } else if let free = r?.storageFree {
                    Text(free >= 1e12 ? String(format: "%.1f tb", free / 1e12) : "\(Int(free / 1e9)) gb").font(.system(size: 30)).foregroundStyle(Ink.text)
                    Text("free").font(.system(size: 13)).foregroundStyle(Ink.text)
                } else {
                    Text(Shared.grouped ? "open k-hole once" : "signed without its app group").font(.system(size: 14)).foregroundStyle(Ink.muted)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

struct AgentsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "agents", provider: ReadingsProvider()) { entry in
            AgentsWidgetView(entry: entry)
                .containerBackground(for: .widget) { ground }
                .widgetURL(URL(string: "khole://open?path=/agents/"))
        }
        .configurationDisplayName("agents")
        .description("what needs your yes on the computer")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

struct ComputerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "computer", provider: ReadingsProvider()) { entry in
            ComputerWidgetView(entry: entry)
                .containerBackground(for: .widget) { ground }
                .widgetURL(URL(string: "khole://open?path=/"))
        }
        .configurationDisplayName("this computer")
        .description("its battery, or what is free on it")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

@main
struct KHoleWidgetBundle: WidgetBundle {
    var body: some Widget {
        AgentsWidget()
        ComputerWidget()
    }
}
