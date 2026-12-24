import SwiftUI
import LightPlanCore
import LightPlanDomain

/// Неделя (веб `renderWeek`): семь строк занятости, а не световых лент.
/// Слева число, день недели и погода; справа съёмки дня (сначала с маршрутом,
/// потом по времени) или «свободно», строка света (закат у занятого дня,
/// золотой час у свободного) и что сдать в этот день. Тап по голове строки
/// выбирает день и раскрывает подробности; открыта всегда одна.
struct PlannerWeekBody: View {
    @Bindable var app: AppModel
    let f: PlannerFacts
    /// Высоты недель, как они легли: у месяца высота известна по числу рядов, у недели нет — листание сбоку
    /// плавно ведёт высоту стойки по этим числам.
    @State private var heights: [Int: CGFloat] = [:]

    var body: some View {
        // Листание недели едет сбоку (29.2в): две недели рядом, пока позиция между ними.
        FlipStage(pos: Double(app.weekStart.index(of: app.planner.selected)), height: { heights[$0] }) { idx, lead in
            page(app.weekStart.start(index: idx), lead: lead)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[idx] = $0 }
        }
        .shotNode("week")
        .padding(.bottom, 20)
    }

    private func page(_ start: CivilDate, lead: Bool) -> some View {
        VStack(spacing: 4) {
            ForEach(Array(app.weekStart.week(of: start).enumerated()), id: \.element) { i, d in
                WeekRow(app: app, f: f, day: d).shotNode(lead ? "wk.\(i)" : "wk.out.\(i)")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
    }

    /// Строка погоды раскрытого дня (`.wk-wxs`): те же подстановки, что у веба, — облачность и ветер.
    nonisolated static func wxLine(_ t: Lexicon, cloud: Int, wind: Int) -> String {
        t.t("week.wx", ["cloud": "\(cloud)", "wind": "\(wind)"])
    }
}

private struct WeekRow: View {
    @Bindable var app: AppModel
    let f: PlannerFacts
    let day: CivilDate
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let pal = Palette(scheme)
        let st = app.planner
        let today = f.today
        let isToday = day == today, sel = day == st.selected, open = st.weekOpen == day
        let weekend = WeekStart.isWeekend(day)
        HStack(alignment: .top, spacing: 10) {
            Button {
                PlanMotion.tapWeekRow(app, day)
            } label: {
                VStack(spacing: 1) {
                    Text("\(day.day)").font(webFont(19, isToday ? 650 : 400)).monospacedDigit()
                        .foregroundStyle(isToday ? pal.brassInk : weekend ? pal.weekend : pal.ink)
                        .frame(height: 22)
                    Text(f.dates.wdShort(f.date(day))).font(webFont(10)).tracking(0.6)
                        .foregroundStyle(isToday ? pal.brassInk : weekend ? pal.weekend : pal.ink7)
                        .frame(height: 12)
                    // Знак и градусы — из прогноза; без него колонка пуста (надпись — в раскрытом дне).
                    if let wx = f.weather(day), let deg = f.temp(day) {
                        VStack(spacing: 1) {
                            Icon(wx.look(f.dayEvent).weekSignName(wx.precip(f.dayEvent)), size: 17).foregroundStyle(pal.ink4)
                            Text("\(deg)°").font(webFont(11)).monospacedDigit().foregroundStyle(pal.ink4)
                                .frame(height: 13)
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(.top, 4)
                .frame(width: 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            list(pal, open: open, sel: sel)
        }
        .padding(8)
        .opacity(day < today ? 0.5 : 1)
    }

    private func list(_ pal: Palette, open: Bool, sel: Bool) -> some View {
        let shoots = f.shown(on: day).enumerated().sorted {
            let aw = Self.hasRoute($0.element.genre) ? 0 : 1
            let bw = Self.hasRoute($1.element.genre) ? 0 : 1
            return (aw, $0.element.start, $0.offset) < (bw, $1.element.start, $1.offset)
        }.map(\.element)
        let due = app.sessions.filter { s in
            !s.delivered && Delivery.deadline(for: s, setting: app.delivery, prefs: app.genrePrefs) == day
        }
        let sky = f.sky(day)
        // В этот день что-то удалили — метка ведёт в общую корзину (`.wk-bin`,
        // 22); живёт в строке света, слева.
        let binned = app.trashed.filter { $0.record.day == day }.count
        return VStack(alignment: .leading, spacing: 0) {
            // «Свободно» — только у дня, где нет ни съёмок, ни событий чужих календарей (30.5в); призраки при этом
            // занятостью нигде не считаются.
            if GhostWeekRows.isFree(shoots: shoots.count, f, day) {
                Text(f.t.t(open ? "week.freeOpen" : "week.free"))
                    .font(webFont(13.5)).foregroundStyle(pal.ink7)
                    .padding(.horizontal, 12).padding(.vertical, 9)
            } else {
                ForEach(shoots, id: \.id) { s in card(s, pal) }
            }
            // Чужие календари: строки призраков под съёмками дня — время, пунктирная чёрточка, название (30.5в).
            GhostWeekRows(app: app, f: f, day: day)
            if sky.set != nil || sky.goldenB != nil || binned > 0 {
                HStack(spacing: 6) {
                    if binned > 0 {
                        Button { app.binOpen = true } label: {
                            HStack(spacing: 6) {
                                Icon("trash", size: 14, line: 1.6)
                                Text(f.t.t("week.trashN", ["n": "\(binned)"]))
                            }
                            .foregroundStyle(pal.ink6)
                        }
                        .buttonStyle(.plain)
                        .shotNode("wk.bin")
                    }
                    Spacer(minLength: 0)
                    // 31.7: рассвет наравне с закатом — у свободного дня оба золотых часа («золотой час 08:40 · 15:57»), у занятого
                    // восход и закат значками («↑ 09:07 · ↓ 17:04»); до 31.7 — только вечерние.
                    if sky.set == nil && sky.goldenB == nil {
                        EmptyView()
                    } else if shoots.isEmpty {
                        Icon("golden", size: 14)
                        Text(PlannerWeekBody.freeGolden(sky, t: f.t, fmt: f.fmt))
                    } else {
                        if sky.rise != nil {
                            Icon("sunrise", size: 14)
                            Text(f.fmt(sky.rise))
                            Text("·")
                        }
                        Icon("sunset", size: 14)
                        Text(f.fmt(sky.set))
                    }
                }
                .font(webFont(12)).monospacedDigit()
                .foregroundStyle(pal.brassDeep)
                .frame(height: 17)
                .padding(EdgeInsets(top: 6, leading: 12, bottom: 8, trailing: 12))
            }
            if !due.isEmpty {
                let list = due.map { s in
                    let n = f.words.clientName(s)
                    return n.isEmpty ? f.words.typeName(s) : n
                }.joined(separator: ", ")
                HStack(spacing: 7) {
                    Icon("clock", size: 14)
                    Text(f.t.t("week.dueList", ["list": list])).lineLimit(1)
                }
                .font(webFont(12)).foregroundStyle(pal.terra)
                .frame(height: 15)
                .padding(.horizontal, 12).padding(.vertical, 6)
            }
            if open { details(pal, sky: sky) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(pal.sheet)
                .overlay {
                    if sel { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(pal.brassDark, lineWidth: 1) }
                }
        }
    }

    /// Маршрут у жанра всегда (веб `hasRoute`): свой признак жанра сильнее группы.
    static func hasRoute(_ g: Genre?) -> Bool {
        guard let g else { return false }
        return g.spec.explicitRoute ?? (g.group.spec.route == .always)
    }

    private func card(_ s: Session, _ pal: Palette) -> some View {
        let meet = s.kind == .meet, soft = !s.kind.isWork
        let who = f.words.clientName(s)
        let title = meet ? f.t.t("week.meetWith", ["genre": f.words.shortType(s).lowercased()])
            : soft ? f.t.t("plan.event") + (who.isEmpty ? "" : " · " + who)
            : f.words.typeName(s) + (who.isEmpty ? "" : " · " + who)
        return HStack(spacing: 9) {
            Group {
                if soft { Icon(meet ? "guests" : "view_month", size: 17) }
                else if let n = f.words.iconName(s) { Icon(n, size: 17) }
                else { Icon(genre: s.genre?.rawValue ?? "", size: 17) }
            }
            .foregroundStyle(meet ? pal.ink5 : pal.brass)
            Text(title).font(webFont(14)).foregroundStyle(soft ? pal.ink3 : pal.ink).lineLimit(1)
            Spacer(minLength: 8)
            Text(f.range(Double(s.start), Double(s.endMinute))).font(webFont(12.5)).monospacedDigit()
                .foregroundStyle(pal.ink4)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .contentShape(Rectangle())
        .onTapGesture {
            if app.rowSwipe.takesTap("w." + s.id) { return }
            PlanMotion.openFromCalendar(app, id: s.id)
        }
        // Свайп влево «Удалить» (29.3г); строка без своей подложки — кнопка скруглена как плашка дня.
        .rowSwipe(app, key: "w." + s.id, id: s.id, corner: 10, word: f.t.t("swipe.del"))
    }

    /// Раскрытый день (`.wk-more`): рассвет, закат, золотой час и погода.
    private func details(_ pal: Palette, sky: SolarDay) -> some View {
        let wx = f.weather(day)
        return VStack(alignment: .leading, spacing: 4) {
            det(pal, "sunrise", f.t.t("tele.sunrise"), f.fmt(sky.rise), gold: false)
            if sky.set != nil { det(pal, "sunset", f.t.t("tele.sunset"), f.fmt(sky.set), gold: false) }
            // 31.7: оба золотых часа — «Золотой час утром 08:40–10:14», «Золотой час вечером 15:57–17:31» (до 31.7 — один вечерний).
            if sky.blueA != nil { det(pal, "clock", f.t.t("pro.goldenAM"), f.range(sky.blueA, sky.goldenA), gold: true) }
            if sky.goldenB != nil { det(pal, "clock", f.t.t(sky.blueA != nil ? "pro.goldenPM" : "tele.golden"), f.range(sky.goldenB, sky.blueB), gold: true) }
            Text(wx.map { PlannerWeekBody.wxLine(f.t, cloud: $0.cloud, wind: $0.wind) } ?? f.forecastNote)
                .font(webFont(12)).foregroundStyle(pal.ink4)
        }
        .padding(EdgeInsets(top: 2, leading: 12, bottom: 10, trailing: 12))
    }

    private func det(_ pal: Palette, _ ic: String, _ k: String, _ v: String, gold: Bool) -> some View {
        HStack(spacing: 6) {
            Icon(ic, size: 14).foregroundStyle(pal.brass)
            Text(k).foregroundStyle(pal.ink4)
            Spacer(minLength: 8)
            Text(v).monospacedDigit().foregroundStyle(gold ? pal.brassInk : pal.ink2)
        }
        .font(webFont(12.5))
    }
}

extension PlannerWeekBody {
    /// Строка свободного дня недели: начала обоих золотых часов («золотой час 08:40 · 15:57», `week.goldenAt`); нет утреннего — один вечерний
    /// (или закат), как до 31.7.
    nonisolated static func freeGolden(_ sky: SolarDay, t: Lexicon, fmt: (Double?) -> String) -> String {
        let evening = sky.goldenB ?? sky.set
        let times = [sky.blueA, evening].compactMap { $0 }.map(fmt)
        return t.t("week.goldenAt", ["t": times.joined(separator: " · ")])
    }
}
