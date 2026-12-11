import ActivityKit
import SwiftUI
import WidgetKit

private let aqua = Color(red: 0.24, green: 0.90, blue: 0.95)
private let navy = Color(red: 0.08, green: 0.09, blue: 0.22)
struct Entry: TimelineEntry {
  var date: Date
  var water: Int
  var goal: Int
  var done: Int
  var total: Int = 5
  var remaining: String
}
struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> Entry {
    Entry(date: .now, water: 5, goal: 8, done: 3, remaining: "Posture check, Wrist check")
  }
  func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
    completion(context.isPreview ? placeholder(in: context) : entry())
  }
  private func entry() -> Entry {
    let s = LobbyGroup.store
    let now = Date.now
    let calendar = Calendar.current
    let date =
      calendar.component(.hour, from: now) < 6
      ? calendar.date(byAdding: .day, value: -1, to: now)! : now
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    f.locale = Locale(identifier: "en_US_POSIX")
    let current = f.string(from: date) == s.string(forKey: "day")
    return Entry(
      date: now, water: current ? s.integer(forKey: "water") : 0,
      goal: max(4, s.object(forKey: "goal") as? Int ?? 8),
      done: current ? s.integer(forKey: "done") : 0,
      total: max(5, s.integer(forKey: "total")),
      remaining: current ? s.string(forKey: "remaining") ?? "" : "Ready for a new day")
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
    let e = entry()
    let reset = Calendar.current.nextDate(
      after: e.date, matching: DateComponents(hour: 6), matchingPolicy: .nextTime)!
    completion(
      Timeline(
        entries: [
          e,
          Entry(
            date: reset, water: 0, goal: e.goal, done: 0, total: e.total,
            remaining: "Ready for a new day"),
        ], policy: .after(reset)))
  }
}
struct QuestWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "AFKQuests", provider: Provider()) { e in
      VStack(alignment: .leading) {
        Text("Daily quests").bold()
        Spacer()
        ZStack {
          Circle().stroke(.white.opacity(0.14), lineWidth: 6)
          Circle().trim(from: 0, to: CGFloat(e.done) / CGFloat(e.total)).stroke(
            aqua, style: StrokeStyle(lineWidth: 6, lineCap: .round)
          ).rotationEffect(.degrees(-90))
          Text("\(e.done)/\(e.total)").bold()
        }.frame(width: 58, height: 58)
        Spacer()
        Text(e.remaining.isEmpty ? "All complete" : e.remaining).font(.caption).lineLimit(2)
      }.frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(.white).containerBackground(
        navy, for: .widget)
    }.configurationDisplayName("Daily quests").description(
      "Your progress toward today’s quests."
    ).supportedFamilies([.systemSmall])
  }
}
struct HydroWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "AFKHydro", provider: Provider()) { e in
      VStack(alignment: .leading) {
        Text("Hydro quest").bold()
        Spacer()
        LazyVGrid(
          columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4
        ) {
          ForEach(0..<e.goal, id: \.self) { i in
            RoundedRectangle(cornerRadius: 4).fill(i < e.water ? aqua : .white.opacity(0.15)).frame(
              height: 12)
          }
        }
        Spacer()
        Text("\(e.water)/\(e.goal) glasses").font(.subheadline)
      }.foregroundStyle(.white).containerBackground(navy, for: .widget)
    }.configurationDisplayName("Hydro").description("Glasses logged toward your water goal.")
      .supportedFamilies([.systemSmall])
  }
}
struct LiveTimer: Widget {
  func avatar(_ name: String) -> some View {
    Image(
      uiImage: UIImage(
        contentsOfFile: Bundle.main.path(forResource: name.lowercased() + "Face", ofType: "jpg")
          ?? "") ?? UIImage()
    ).resizable().scaledToFill().frame(width: 28, height: 28).clipShape(Circle())
  }
  func clock(_ s: LobbyActivity.ContentState) -> some View {
    Text(timerInterval: min(s.start, s.deadline)...s.deadline, countsDown: true).monospacedDigit()
      .foregroundStyle(aqua)
  }
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: LobbyActivity.self) { ctx in
      HStack {
        avatar(ctx.state.name)
        VStack(alignment: .leading) {
          Text("IB and S Afk Mode · \(ctx.state.name)").bold()
          if ctx.isStale {
            Text(
              ctx.state.name == "Nova"
                ? "Time to stretch. I’ll wait here." : "Break due. Stand up and reset.")
          } else {
            Text("Next break")
            clock(ctx.state)
          }
        }
        Spacer()
        Button(intent: TakeBreak()) { Image(systemName: "pause.fill") }
      }.padding().activityBackgroundTint(navy).foregroundStyle(.white)
    } dynamicIsland: { ctx in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Label(ctx.state.mode, systemImage: "gamecontroller")
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text(ctx.state.start, style: .timer).monospacedDigit()
        }
        DynamicIslandExpandedRegion(.center) { avatar(ctx.state.name) }
        DynamicIslandExpandedRegion(.bottom) {
          VStack {
            HStack {
              Text("Break in")
              clock(ctx.state)
            }
            ProgressView(
              timerInterval: min(ctx.state.start, ctx.state.deadline)...ctx.state.deadline,
              countsDown: false)
            HStack {
              Button("Take break", intent: TakeBreak())
              Button("+ Water", intent: DrinkWater())
            }
          }
        }
      } compactLeading: {
        avatar(ctx.state.name)
      } compactTrailing: {
        clock(ctx.state).frame(width: 54)
      } minimal: {
        avatar(ctx.state.name)
      }.keylineTint(aqua)
    }
  }
}
@main struct LobbyWidgets: WidgetBundle {
  var body: some Widget {
    QuestWidget()
    HydroWidget()
    LiveTimer()
  }
}
