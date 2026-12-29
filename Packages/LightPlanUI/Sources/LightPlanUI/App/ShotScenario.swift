import Foundation
import SwiftUI
import LightPlanCore
import LightPlanData
import LightPlanDomain
import LightPlanMapCanvas

/// Половина пары «веб / натив» (итерация 19б, § 5.4 плана): приложение
/// открывается в той же минуте, в том же месте, с той же погодой и теми же
/// настройками, что снимок `tools/shot.js`, и пишет рамки ключевых узлов под
/// теми же именами. Сверяет пару `native/Tools/shots/pair.js`.
///
/// Только Debug: аргументы запуска читаются в `RootView` под `#if DEBUG`,
/// в выпуске сценарий не собирается ни из чего.
///
/// Аргументы (`xcrun simctl launch … -LPShotNow … -LPShotSeed …`):
/// `LPShotNow` — момент ISO 8601 со смещением; `LPShotZone` — пояс IANA;
/// `LPShotSeed` — снимок данных в формате веба (тот же файл засевает
/// `localStorage` веба); `LPShotForecast`, `LPShotAir` — ответы Open-Meteo;
/// `LPShotName` — `{ "city", "sub" }` вместо геокодера; `LPShotScreen` —
/// `light` | `map` | `planner` | `settings`; `LPShotChapter` — глава настроек;
/// `LPShotScope` — вид «Съёмок» (`month` | `week` | `day`); `LPShotReport` —
/// куда записать рамки; `LPShotLiveMap` — холст карты с сетью (глазами, не
/// для пары: у веба в паре сети нет); `LPShotTapSpot`, `LPShotTapReport` —
/// приложение само тапает булавку и пишет, стоит ли полоса имени (20е,
/// `MapScreenView.shotTapSpot`, `Tools/tap_spot.js`). Подставной компас (21а,
/// `Tools/rotor.js`): `LPShotHeading` — углы через запятую, `LPShotHeadingHold`
/// — секунд на угол (3); `LPShotChapter compass` включает компас при запуске,
/// `LPShotVoid` — цвет пустоты под ротором (`#00FF00`), `LPShotHeadingReport` —
/// куда писать, на каком угле ротор встал (`MapScreenView.shotHeading`).
/// Лист места (21в): `LPShotSheet loc` открывает «Где снимаем» над экраном,
/// `LPShotWay` — путь (`addr` | `geo`), без него — развилка. «Съёмки» (22):
/// `LPShotSheet year | year12 | stats | search` — слой, `bin` — корзина, `card` — карточка,
/// `blk` — «Занять время» на выбранный день; `grip` — запись `LPShotWay` поднята на ленте дня (29а).
public struct ShotScenario: Sendable {
    public enum Screen: String, Sendable { case light, map, planner, settings }

    public let now: Date
    public let zone: TimeZone
    public let seed: URL
    public let forecast: URL
    public let air: URL?
    public let name: URL?
    public let screen: Screen
    /// Глава настроек (`view`, `locale`…) — открыта поверх корня.
    public let chapter: String?
    /// Вид «Съёмок» при запуске (итерация 21).
    public let scope: CalScope?
    /// Дата закреплённой недели дня, 0 — понедельник (`LPShotPick`).
    public let pick: Int?
    public let report: URL?
    /// Углы подставного компаса (`LPShotHeading`), секунд на угол.
    public let heading: [Double]?
    public let headingHold: Double
    /// Лист поверх экрана (`loc`) и его путь.
    public let sheet: String?
    public let way: String?

    public static func fromLaunch(_ defaults: UserDefaults = .standard) -> ShotScenario? {
        guard let nowText = defaults.string(forKey: "LPShotNow"),
              let now = ISO8601DateFormatter().date(from: nowText),
              let seed = defaults.string(forKey: "LPShotSeed"),
              let forecast = defaults.string(forKey: "LPShotForecast") else { return nil }
        let url = { (key: String) in defaults.string(forKey: key).map { URL(fileURLWithPath: $0) } }
        return ShotScenario(
            now: now,
            zone: defaults.string(forKey: "LPShotZone").flatMap(TimeZone.init(identifier:)) ?? .current,
            seed: URL(fileURLWithPath: seed), forecast: URL(fileURLWithPath: forecast),
            air: url("LPShotAir"), name: url("LPShotName"),
            screen: defaults.string(forKey: "LPShotScreen").flatMap(Screen.init(rawValue:)) ?? .light,
            chapter: defaults.string(forKey: "LPShotChapter"),
            scope: defaults.string(forKey: "LPShotScope").flatMap(CalScope.init(rawValue:)),
            pick: defaults.object(forKey: "LPShotPick") == nil ? nil : defaults.integer(forKey: "LPShotPick"),
            report: url("LPShotReport"),
            heading: ScriptedHeading.angles(defaults.string(forKey: "LPShotHeading") ?? ""),
            headingHold: defaults.object(forKey: "LPShotHeadingHold") == nil ? 3 : defaults.double(forKey: "LPShotHeadingHold"),
            sheet: defaults.string(forKey: "LPShotSheet"), way: defaults.string(forKey: "LPShotWay"))
    }
}

extension AppModel {
    /// Приложение сценария: снимок из файла и только в памяти (на диск не
    /// пишет), часы с прибитого момента идут дальше своим ходом — как
    /// `page.clock.install` у веба.
    static func shot(_ s: ShotScenario) -> AppModel {
        var snapshot = (try? Data(contentsOf: s.seed)).flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
            ?? Snapshot()
        // Экраны мудборда (28): первый запуск заводит пустую папку каждому жанру, как на телефоне и в вебе (`mbSeeded`).
        if ["mbgallery", "mbshelf", "mbfolder", "mbbin"].contains(s.sheet ?? "") {
            _ = RefLibrary.seedGenreFolders(in: &snapshot.extra, genres: Moodboard.enabledGenres(snapshot.genres).map(\.rawValue),
                                            newId: { UUID().uuidString.lowercased() })
        }
        let start = Date(), fixed = s.now
        // Клиенты из съёмок засева — как на телефоне при первом запуске (шаг К1); пустой экран — `LPShotWay empty`.
        AppModel.assembleClients(into: &snapshot, language: AppLanguage.current, now: fixed)
        let name = (try? Data(contentsOf: s.name ?? URL(fileURLWithPath: "/dev/null")))
            .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
        // Слежение за местом (29.8в.12): `-LPShotFollow on` — доступ дан, телефон в месте засева; `hand` — место
        // выбрано руками, слежение выключилось само; без аргумента — доступа нет, как у снимков пар.
        let follow = UserDefaults.standard.string(forKey: "LPShotFollow")
        var memory = PlaceMemoryRecord()
        if follow == "hand" { memory.following = false; memory.offByChoice = true }
        let phone = follow == "on" ? AppSettings(snapshot: snapshot).home.coordinate : nil
        let app = AppModel(snapshot: snapshot, store: nil, language: AppLanguage.current, zone: s.zone,
                           locator: ShotLocator(phone: phone),
                           geocoder: ShotGeocoder(city: name?["city"], sub: name?["sub"], zone: s.zone.identifier),
                           cityLookup: ShotCityLookup(), placeSearch: ShotPlaceSearch(),
                           weatherSource: FileWeatherSource(forecast: s.forecast, air: s.air),
                           headingSource: s.heading.map { ScriptedHeading(angles: $0, hold: .seconds(s.headingHold)) },
                           placeMemory: InMemoryPlaceMemory(memory),
                           // Слои AR — из аргументов запуска, но в памяти запуска: включённый переключатель их не пишет в телефон.
                           arBodies: MemoryBodiesSettings(copying: DeviceBodiesSettings()),
                           now: { fixed.addingTimeInterval(Date().timeIntervalSince(start)) })
        app.tab = switch s.screen {
        case .settings: .settings
        case .map: .map
        case .planner: .planner
        case .light: .light
        }
        if let scope = s.scope { app.planner.setScope(scope) }
        if let k = s.pick, (0..<7).contains(k) {
            app.planner.pickInStrip(app.planner.week(app.weekStart)[k])
            _ = app.planner.consumeDayShift()
        }
        #if DEBUG
        // Чужие календари призраками (30.5): `-LPShotGhosts few|many|six` — подставной календарь с событиями на выбранный день.
        if let kind = UserDefaults.standard.string(forKey: "LPShotGhosts") { app.debugShotGhosts(kind: kind) }
        #endif
        // Клиенты в Контактах (К7): `-LPShotContacts past|on|no|limited|denied|test` — подставная книга; без аргумента части «Контакты» нет.
        if let kind = UserDefaults.standard.string(forKey: "LPShotContacts") { app.shotContacts(kind) }
        // Облако (31.1): `-LPShotCloud off|on|pushing|error|ask` — блок «Облако» в «Данных и облаке» без сети и без входа.
        if let kind = UserDefaults.standard.string(forKey: "LPShotCloud") { app.shotCloud(kind) }
        app.mapOffline = !UserDefaults.standard.bool(forKey: "LPShotLiveMap")
        // Купол на луне (30г.6): `-LPShotDomeMoon 1` — как будто нажата «Солнце или луна»; без «Луны» купол всё равно на солнце.
        if UserDefaults.standard.bool(forKey: "LPShotDomeMoon") { app.light.moonMode = true }
        if let mode = UserDefaults.standard.string(forKey: "LPShotRoads") { app.roads.useShotRoads(RoadBook.shotRouter(mode)) }
        // 28л.6: состояние детектора без сети — для снимков раздела «Сеть» (`reachable` | `unreachable` | `unknown`).
        if let raw = UserDefaults.standard.string(forKey: "LPShotNet"), let state = ForeignReach(rawValue: raw) {
            app.useShotNetwork(state)
        }
        #if DEBUG
        // 30г.7а: `-LPShotAstroOn <переключатель>` — переключатель «Астро» выключен и включён, как пальцем в настройках
        // (кадры «было / стало» ответа 4: включённый переключатель показывает свой слой).
        if let raw = UserDefaults.standard.string(forKey: "LPShotAstroOn"), let sw = AstroSwitch(rawValue: raw) {
            app.update { $0.astro[sw] = false }
            app.update { $0.astro[sw] = true }
        }
        // 30з.4: `-LPShotKnob <минута>` — ползунок «Света» стоит на этой минуте выбранного дня (−60…1500), как после пальца: проверка полей
        // шкалы (−40 = 23:20 предыдущего дня, 1480 = 00:40 следующего), которых «сейчас» приложения не достаёт.
        if let raw = UserDefaults.standard.string(forKey: "LPShotKnob"), let minute = Double(raw.trimmingCharacters(in: .whitespaces)) {   // минус перед числом — с пробелом: `-LPShotKnob " -40"`
            app.light.timebar.show(day: app.light.timebar.machine.selectedDate, minute: minute)
        }
        // `-LPShotEnterAstro 1` — нажат «Астро» (сид в «Просто» или «Про»): первый вход включает слои неба.
        if UserDefaults.standard.bool(forKey: "LPShotEnterAstro") { app.update { $0.mode = .astro } }
        #endif
        app.startChapter = s.chapter
        app.showsBuildLine = false
        #if DEBUG
        // 31.13: `-LPShotAvatar cat|dog|person` — заглушка; `photo` — нарисованное фото; `crop` — экран обрезки;
        // `forget` — окно «Удалить мои данные?» (с фото). Память — только этого запуска.
        if let raw = UserDefaults.standard.string(forKey: "LPShotAvatar") { app.shotAvatar(raw) }
        #endif
        // Лист «Когда смотрим» (19в) открыт сразу, как после тапа по показаниям.
        if s.screen == .light, s.chapter == "pick" { app.light.pickerOpen = true }
        // Карточка (25): `LPShotSheet card`, запись — `LPShotWay <id>` (без него — первая съёмка дня).
        if s.sheet == "card" {
            let id = s.way ?? app.sessions.first { $0.day == app.planner.selected && $0.kind == .shoot }?.id
            if let id { app.openCard(id: id) }
            // Ссылка на съёмку (31.15): `LPShotHand link` — вставлена, `ask` — вернулись из чата, `done` — сдана.
            if let id, let hand = UserDefaults.standard.string(forKey: "LPShotHand") {
                app.setDeliveryLink("https://wfolio.pro/olga", for: id)
                if hand == "ask" { app.handoverSent(id) }
                if hand == "done" { app.toggleDelivered(id: id) }
            }
            // Лист перестановки (26): `LPShotTune 1` — как после тапа по «ползункам».
            if id != nil, UserDefaults.standard.bool(forKey: "LPShotTune") { app.toggleCardTuning() }
            // Блок в руке (27а.3): `LPShotDrag place:24` — строка «place» на 24 pt ниже своего места.
            if id != nil, let raw = UserDefaults.standard.string(forKey: "LPShotDrag") {
                let part = raw.split(separator: ":")
                if part.count == 2, let b = CardBlock(rawValue: String(part[0])), let dy = Double(part[1]) {
                    app.cardShotDrag = (b, CGFloat(dy))
                }
            }
            // Свёртка маршрута (27): `LPShotFold route` — как после тапа по строке «Маршрут дня».
            if id != nil, UserDefaults.standard.string(forKey: "LPShotFold") == "route" { app.toggleCardFold(.route) }
            // Референсы (27): `LPShotRefs full` — полный экран, `view` — ещё и первый кадр в просмотрщике.
            if let id, let mode = UserDefaults.standard.string(forKey: "LPShotRefs"),
               let sess = app.sessions.first(where: { $0.id == id }) {
                app.openRefsFull(sess)
                if mode == "view", let f = app.refSections(sess).viewable.first { _ = app.openRefFrame(f.id, in: sess) }
            }
        }
        // Форма записи (23): `LPShotSheet form`, жанр — `LPShotWay` (без него — последний). Черновик
        // только в памяти: прогон не должен писать на диск симулятора.
        if s.sheet == "form" {
            app.draftStore = MemoryDraftStore()
            // Форма читает качество неба дня: ждём, пока погода из файла придёт (у веба она уже на месте).
            Task { @MainActor in
                await app.light.weather.settled()
                // Шаг 30д: `LPShotFormBusy 720-780` — запись на день формы, `LPShotFormWish sunset` — нажатое пожелание
                // (через секунду, уже на открытой форме), `LPShotFormSettle 1` — закрытое колесо начала.
                if let b = UserDefaults.standard.string(forKey: "LPShotFormBusy")?.split(separator: "-").compactMap({ Int($0) }), b.count == 2,
                   let d = UserDefaults.standard.string(forKey: "LPShotFormDay")?.split(separator: "-").compactMap({ Int($0) }), d.count == 3 {
                    app.snapshot.sessions.append(Session(id: "shot_busy", kind: .shoot, day: CivilDate(year: d[0], month: d[1], day: d[2]),
                                                         start: b[0], end: b[1], duration: b[1] - b[0], genre: .portrait))
                }
                defer {
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1))
                        if let w = UserDefaults.standard.string(forKey: "LPShotFormWish").flatMap(Wish.init(rawValue:)) { app.toggleFormWish(w) }
                        if UserDefaults.standard.string(forKey: "LPShotFormSettle") != nil { app.formTimeSettled() }
                        // 30г.14: `LPShotFormBusy form` — другая съёмка ровно на время открытой формы (наложение, сохранить
                        // можно) — после пожелания: оно может сдвинуть время.
                        if UserDefaults.standard.string(forKey: "LPShotFormBusy") == "form", let f = app.form {
                            app.snapshot.sessions.append(Session(id: "shot_busy", kind: .shoot, day: f.day, start: f.start,
                                                                 end: f.start + f.duration, duration: f.duration, genre: .portrait))
                        }
                        // 30г.14: `LPShotFormReopen 1` — «Сохранить» и открыть ту же съёмку снова (повторное открытие).
                        // 31.8: `LPShotFormReopen card` — «Сохранить» и открыть карточку этой съёмки (карточка судит ту же ночь, что форма).
                        if let mode = UserDefaults.standard.string(forKey: "LPShotFormReopen"), let id = app.form?.id, app.saveForm() != nil {
                            if mode == "card" { app.openCard(id: id) } else { app.openForm(editing: id) }
                        }
                    }
                }
                // Черновик другого дня (28о): `LPShotDraft ask|continue|new` — на диске черновик от 27 сентября
                // с набранным текстом, просят 29 октября (как у Алексея): окно вопроса / ответ «продолжить» /
                // ответ «новая». `LPShotFormDay yyyy-mm-dd` — форма на этот день без черновика (порядок блоков, предупреждение).
                if let mode = UserDefaults.standard.string(forKey: "LPShotDraft") {
                    app.openForm(day: CivilDate(year: 2026, month: 9, day: 27))
                    app.form?.notes = "рано утром"
                    app.closeForm()
                    app.openForm(day: CivilDate(year: 2026, month: 10, day: 29))
                    if mode == "continue" { app.continueDraft() } else if mode == "new" { app.startNewOverDraft() }
                } else if let d = UserDefaults.standard.string(forKey: "LPShotFormDay")?.split(separator: "-").compactMap({ Int($0) }), d.count == 3 {
                    let start = UserDefaults.standard.string(forKey: "LPShotFormStart").flatMap { Int($0) }   // минуты суток
                    app.openForm(day: CivilDate(year: d[0], month: d[1], day: d[2]), start: start, fromLight: start == nil)
                } else {
                    app.openForm(day: app.planner.selected)
                }
                if let g = s.way.flatMap(Genre.init(rawValue:)) { app.pickFormGenre(g) }
                // Гости (поле-1): `LPShotGuests 7` — число гостей уже в форме (праздник, свадьба).
                if let n = UserDefaults.standard.string(forKey: "LPShotGuests").flatMap(Int.init) { app.editForm { $0.guests = n } }
                // Город формы (шаг 4б): `defaults write … LPShotFormCity Москва` — строки выезда и дороги.
                if let c = UserDefaults.standard.string(forKey: "LPShotFormCity") {
                    app.setFormCity(c)
                    app.editForm { $0.setTrip(true) }   // родного города в засеве нет — выезд руками
                }
                // Студия в точке (29.11): `LPShotFormStop tomson|bare|hall` — съёмка 13:00–14:00, точка со студией
                // из засева (`tomson`), со студией без залов (`bare`) или с выбранным залом (`hall`).
                if let mode = UserDefaults.standard.string(forKey: "LPShotFormStop") {
                    app.editForm { $0.setStart(minute: 780); $0.duration = 60 }
                    if app.form?.route.isEmpty == true { app.addFormStop() }
                    if mode == "bare" {
                        let bare = Studio(id: "shot_bare", name: "Лофт без залов", latitude: 56.47, longitude: 84.97)
                        app.snapshot.studios.insert(bare, at: 0)
                        app.setFormStopStudio(0, studio: bare)
                    } else if let st = app.studios.first(where: { $0.id == "sd_st_tomson" }) {
                        app.setFormStopStudio(0, studio: st)
                        if mode == "hall" { app.setFormStopHall(0, hall: st.halls.first) }
                    }
                }
                // Путь «Фотостудия» точки (шаг 4б): `defaults write … LPShotFormStudio 1`.
                if UserDefaults.standard.bool(forKey: "LPShotFormStudio") {
                    if app.form?.route.isEmpty == true { app.addFormStop() }
                    app.openStopPlace(0, way: .studio)
                }
            }
        }
        // Слои «Съёмок» и листы (22): слои открывает сам экран при появлении
        // (у него они в своём состоянии), листы — здесь. Корзину засевает файл.
        if ["year", "year12", "stats", "search"].contains(s.sheet ?? "") { app.startChapter = s.sheet }
        // Время рукой (29а): `LPShotSheet grip -LPShotWay <id>` — запись поднята на ленте дня и сдвинута на час,
        // палец ещё держит: ручки, тень, капсула минуты (пара с `shot.js --sheet grip`).
        if s.sheet == "grip", let id = s.way { app.startChapter = "grip:" + id }
        if s.sheet == "bin" { app.binOpen = true }
        // Лист «Ваш номер» (30ж.1): как после тапа по «Съёмкам»; `LPShotWay` — что в поле (номера вымышленные).
        if s.sheet == "phoneask" {
            app.plannerNeedsPhone = true
            app.openTab(.planner)
            if s.way == "mobile" { app.setMyPhone("+7 900 000-00-00") }
            if s.way == "landline" { app.setMyPhone("+7 495 000-00-00") }
            if s.way == "part" { app.setMyPhone("+7 900 000") }
        }
        if s.sheet == "blk" { app.openBlockSheet(day: app.planner.selected) }
        // Итерация 28: мудборды, организации, «Контакты», опросник, встреча. `LPShotWay` — жанр полки,
        // код подборки, код организации или записи; без него — первая из засева.
        switch s.sheet {
        case "mbgallery":
            app.openMbGallery(backKey: "nav.settings")   // дверь веба: строка «Мудборды» в «Настройках»
            // `LPShotWay tag:couple` — выбран тег: вместо плиток подборок плоский список найденных кадров, он длинный.
            if let w = s.way, w.hasPrefix("tag:") { app.mb.tag = String(w.dropFirst(4)) }
        case "mbshelf": app.openMbShelf(s.way ?? "wedding")
        case "mbfolder": if let id = s.way { app.openMbFolder(boardId: id) }
        // Корзина мудборда съёмки (29б): папка подборки и лист корзины поверх неё.
        case "mbbin": if let id = s.way { app.openMbFolder(boardId: id); app.openMbBin(id) }
        case "orgs": app.openOrgs()
        // Стопка долгов (К5, как в Wallet): `LPShotSheet debts` — карточка самого нового долга с клиентом, открытая как
        // нажатием в календаре, остальные долги стопкой внизу. `LPShotWay` через «+»: `many` — долгов двадцать (копии
        // несданных засева на 1–3 недели раньше), `few` — сданы все, кроме двух старых и открытого,
        // `msg` — людям клиента вписаны мессенджеры (`seedMessengers`), `done` — открытая отмечена «сдана»,
        // `list` — вид 2: все долги полосами.
        case "debts":
            let parts = Set((s.way ?? "").split(separator: "+").map(String.init))
            if parts.contains("many") {
                let base = app.debts()
                var i = 0
                while app.debts().count < 20, !base.isEmpty {
                    var c = base[i % base.count]
                    c.id += "_k5_\(i)"
                    c.day = c.day.adding(days: -7 * (i / base.count + 1))
                    app.snapshot.sessions.append(c)
                    i += 1
                }
            }
            let all = app.debts()
            guard let target = all.last(where: { $0.clientId != nil }) ?? all.last else { break }
            if parts.contains("few") {
                let keep = Set(all.prefix(2).map(\.id) + [target.id])
                for d in all where !keep.contains(d.id) { app.toggleDelivered(id: d.id) }
            }
            if parts.contains("msg"), let c = target.clientId { Self.seedMessengers(app, c) }
            app.openCardFromCalendar(id: target.id)
            if parts.contains("done") { app.toggleDelivered(id: target.id) }
            if parts.contains("list") { app.openDebtsList() }
        // «Клиенты» (К1): вкладка «Частные»; `LPShotWay` — фильтр `all|couples|families|persons`, `empty` — клиентов нет.
        case "clients":
            if s.way == "empty" { app.snapshot.clients = [] }
            if let f = s.way.flatMap(ClientBook.Filter.init(rawValue:)) { app.org.clientsFilter = f }
            app.openClients()
        // Карточка клиента (К2) поверх «Частных»: `LPShotWay` — `couple|family|person` (тот из вида, у кого больше всего
        // съёмок), `twin` — персона, у которой вписаны имя и номер человека пары (подсказка «объединить?»), `pick` — лист
        // «С кем объединить», `new` — черновик «+ Клиент»; `…+greet` (К6) — дни рождения и «Поздравлять».
        case "clientcard":
            app.openClients()
            // Поле-1, п. 6: `…+edited` — в карточке уже что-то записали, вверху галочка (`org.clientEdited`).
            // `…+sign` — и знак «Сохранено» после галочки (держится `-LPSavedSignHold`).
            let edited = (s.way ?? "").contains("+edited")
            let signed = (s.way ?? "").contains("+sign")
            let way = (s.way ?? "couple").replacingOccurrences(of: "+edited", with: "").replacingOccurrences(of: "+sign", with: "")
            if way == "new" { app.newClient(); break }
            let kind: ClientKind = way.hasPrefix("family") ? .family : way.hasPrefix("person") || way == "twin" ? .person : .couple
            let most = app.clients.filter { $0.kind == kind }
                .max { app.clientShootCount($0.id) < app.clientShootCount($1.id) }
            guard var c = most else { break }
            if way.hasSuffix("+msg") || way.hasSuffix("+msg1") {
                Self.seedMessengers(app, c.id, single: way.hasSuffix("+msg1"))
                c = app.clientRecord(c.id) ?? c
            }
            // К6 `…+greet`: дни рождения людей (у первого с годом — видно возраст, у второго без года), «Поздравлять» включён;
            // годовщина пары — из свадьбы засева.
            if way.hasSuffix("+greet"), let i = app.snapshot.clients.firstIndex(where: { $0.id == c.id }) {
                let days = ["1994-04-05", "11-02", "2019-07-21"]
                for k in app.snapshot.clients[i].people.indices { app.snapshot.clients[i].people[k].birthday = days[k % days.count] }
                app.snapshot.clients[i].greet = true
                c = app.snapshot.clients[i]
            }
            if way == "twin", let pair = app.clients.first(where: { $0.kind == .couple && $0.people.count > 1 }),
               let i = app.snapshot.clients.firstIndex(where: { $0.id == c.id }) {
                c.people.append(ClientPerson(name: pair.people[1].name, phone: pair.people[1].phone))   // К3б: номер и имя
                app.snapshot.clients[i] = c
            }
            app.openClientCard(id: c.id)
            if edited { app.org.clientEdited = true }
            if signed { app.org.savedSign = true }
            if way == "pick" { app.org.clientPick = true }
        // Входы из съёмки (К3). `clienthead`: карточка последней съёмки клиента, имя в шапке со знаком «›»;
        // `LPShotWay couple|person`, `…+open` — карточка клиента уже открыта из шапки («Назад» ведёт в съёмку),
        // `…+msg` (К4) — людям клиента вписаны мессенджеры (`seedMessengers`): кнопка у звонка — основной мессенджер;
        // без `+msg` — кнопка «SMS». У карточки клиента (`clientcard`) `couple+msg` — то же в карточке.
        case "clienthead":
            let parts = (s.way ?? "couple").split(separator: "+").map(String.init)
            let kind: ClientKind = parts[0] == "person" ? .person : .couple
            guard let c = app.clients.filter({ $0.kind == kind })
                    .max(by: { app.clientShootCount($0.id) < app.clientShootCount($1.id) }),
                  let last = ClientBook.shoots(of: c.id, in: app.sessions).first else { break }
            if parts.contains("msg") { Self.seedMessengers(app, c.id) }
            app.openCard(id: last.id)
            if parts.contains("open"), let sess = app.card { app.openShootClient(sess) }
        // Плашка клиента в новой форме (К3): `LPShotWay phone` — портрет с номером персоны из засева («По номеру — …»),
        // `name` — только её имя (вопрос «Это …?» с «Да» / «Другой»), `yes` — то же после «Да», `couple` — свадьба,
        // жених с номером жениха пары (плашка под людьми пары).
        case "clientform":
            app.draftStore = MemoryDraftStore()
            let way = s.way ?? "name"
            Task { @MainActor in
                await app.light.weather.settled()
                let kind: ClientKind = way == "couple" ? .couple : .person
                let real = { (p: ClientPerson) in TelFormat.isReal(p.phone, country: app.telCountry) && !p.name.isEmpty }
                guard let c = app.clients.filter({ $0.kind == kind && $0.people.contains(where: real) })
                        .max(by: { app.clientShootCount($0.id) < app.clientShootCount($1.id) }),
                      let who = c.people.last(where: real) else { return }
                app.openForm(day: app.planner.selected)
                if way == "couple" {
                    app.pickFormGenre(.wedding)
                    app.editForm { f in
                        if f.persons.count > 1 { f.persons[1] = Person(name: PhoneBook.firstName(who.name), phone: who.phone) }
                    }
                } else {
                    app.pickFormGenre(.portrait)
                    app.editForm { f in
                        f.contact = who.name
                        if way == "phone" { f.clientPhone = who.phone }
                    }
                    if way == "yes" { app.answerFormClient(.pick(c.id)) }
                }
            }
        // Поле-2: Ольга (день рождения, без номера) через подругу Алёну. `LPShotWay`: `form` — форма «Праздник» с заполненным
        // «На связи через · подруга», `form-empty` — та же, строка свёрнута, `dossier` — досье клиента после «Сохранить»,
        // `head` — шапка карточки этой съёмки (звонок и «написать» — Алёне; у неё в досье вписан Telegram).
        case "poletwo":
            app.draftStore = MemoryDraftStore()
            let way = s.way ?? "form"
            app.openForm(day: app.planner.selected)
            app.pickFormGenre(.party)
            app.editForm { f in
                f.persons[0] = Person(name: "Ольга", phone: "")
                guard way != "form-empty" else { return }
                f.viaRelation = .girlfriend; f.viaName = "Алёна"; f.viaPhone = "+7 913 555-66-77"
            }
            guard way == "dossier" || way == "head" else { break }
            app.saveForm()
            guard let saved = app.sessions.last(where: { $0.persons.first?.name == "Ольга" }), let id = saved.clientId else { break }
            if way == "head", let i = app.snapshot.clients.firstIndex(where: { $0.id == id }),
               let k = app.snapshot.clients[i].people.firstIndex(where: { $0.relation != nil }) {
                ClientReach.addMessenger(.telegram, to: &app.snapshot.clients[i].people[k])
                ClientReach.setMessenger(.telegram, "t.me/alyona_s", in: &app.snapshot.clients[i].people[k])
                app.openCard(id: saved.id)
            } else {
                app.openClients()
                app.openClientCard(id: id)
            }
        case "docs":
            // Экран «Документы» (28д, шаг 3а): `LPShotWay` — раздел (`attention|recent|bySession|byOrg|byKind|byMonth|mine|bin`),
            // после плюса — вид (`list|table|months`), `q=слово` — запрос поиска (шаг 3б), `paper` — открыть
            // первую бумагу раздела или результата, `deal` — первую бумагу съёмки с блоком сделки, `trash`, `add`, `edit` — см. ниже; без `LPShotWay` — список разделов.
            app.docsPrefsStore = MemoryDraftStore()
            app.openDocs()
            let parts = (s.way ?? "").split(separator: "+").map(String.init)
            if let sec = parts.first.flatMap(DocSection.init(rawValue:)) { app.openDocSection(sec) }
            for p in parts {
                if let l = DocsLayout(rawValue: p) { app.editDocsPrefs { $0.layout = l } }
                if p.hasPrefix("q=") { app.docsNav.query = String(p.dropFirst(2)) }
            }
            // Шаг 4: `trash` — две первые бумаги в корзину (кадр корзины), `add` — лист «+», `edit` — правка первой бумаги.
            if parts.contains("trash") { for d in app.docArea(.recent).prefix(2) { app.trashDoc(d.doc.id) }; app.undo = nil }
            if parts.contains("add") { app.openDocAdd() }
            if parts.contains("edit"), let d = app.docArea(app.docsNav.section ?? .recent).first { app.openDocEdit(d.doc.id) }
            // `deal` — бумага съёмки, у которой блок сделки показывается (звено цепочки, «Закрывает звено…»).
            if parts.contains("deal"), let d = app.docArea(.recent).first(where: { x in
                x.sessionId.flatMap { id in app.docLibrary.sessions.first { $0.id == id } }
                    .map { DealChain.isShown(genre: $0.genre, practice: app.dealPractice) } ?? false
            }) { app.openDocPaper(d) }
            if parts.contains("paper"), let d = app.docSearching ? app.docSearchResults().first : app.docArea(app.docsNav.section ?? .recent).first {
                app.openDocPaper(d)
            }
        case "orgcard": if let id = s.way ?? app.orgs.first?.id { app.openOrgCard(id: id) }
        case "contacts": app.openContacts()
        case "quest":
            if let sess = app.sessions.first(where: { $0.id == s.way }) ?? app.sessions.first(where: { $0.kind == .shoot }) {
                app.openQuest(for: sess)
            }
        case "meet":
            app.draftStore = MemoryDraftStore()
            Task { @MainActor in
                await app.light.weather.settled()
                app.openForm(day: app.planner.selected, start: 14 * 60, fromLight: false, mode: .meet)
            }
        default: break
        }
        // Общий список студий (30е.1): `-LPShotCatalog demo` — выдуманный список (`demoCatalog`), настоящий файл в кадры не идёт.
        if UserDefaults.standard.string(forKey: "LPShotCatalog") == "demo" { app.usePlaceCatalog(Self.demoCatalog) }
        if s.sheet == "loc" {
            app.placeSheetStart = s.way.flatMap(PlaceSheetForm.Way.init(rawValue:)) ?? .fork
            app.placeSheetOpen = true
        }
        return app
    }

    /// Список для кадров 30е.1: Томсон, как в общем списке, и выдуманные места — непроверенное, возможный дубль,
    /// закрытое (в выдаче его быть не должно) и место другого города со словом «Томск» в названии.
    static let demoCatalog = PlaceCatalog(etag: 1, asOf: "2026-11-05", places: [
        CatalogPlace(id: "pl100001", name: "Томсон", address: "Томск, ул. Красноармейская, 101а, 3 этаж, офисы 304, 305, 311",
                     city: "Томск", timezone: "Asia/Tomsk",
                     halls: [.init(number: 1, name: "Эдисон"), .init(number: 2, name: "Сфера")], check: .verified),
        CatalogPlace(id: "pl900001", name: "Ромашка", address: "Томск, ул. Примерная, 1", city: "Томск"),
        CatalogPlace(id: "pl900002", name: "Белый свет", address: "Томск, пр. Выдуманный, 22", city: "Томск",
                     halls: [.init(number: 1, name: "Циклорама"), .init(number: 2, name: "Лофт")], check: .disputed),
        CatalogPlace(id: "pl900003", name: "Закрытая студия", address: "Томск, ул. Старая, 5", city: "Томск", closed: true),
        CatalogPlace(id: "pl900004", name: "Томский лофт", address: "ул. Придуманная, 7", city: "Новосибирск"),
    ])

    /// Мессенджеры для снимков К4 — вписаны так, как их вставил бы фотограф (ссылкой профиля): у первого человека
    /// Telegram (основной) и VK, у второго — WhatsApp по номеру и Instagram.
    /// `single` (поле-1) — по одному мессенджеру у человека: Telegram у первого, Instagram у второго; звёздочек нет.
    static func seedMessengers(_ app: AppModel, _ id: String, single: Bool = false) {
        app.addClientMessenger(id, at: 0, .telegram)
        app.setClientMessenger(id, at: 0, .telegram, "https://t.me/anna_photo")
        if !single {
            app.addClientMessenger(id, at: 0, .vk)
            app.setClientMessenger(id, at: 0, .vk, "https://vk.com/id123456")
        }
        guard (app.clientRecord(id)?.people.count ?? 0) > 1 else { return }
        if !single { app.addClientMessenger(id, at: 1, .whatsapp) }
        app.addClientMessenger(id, at: 1, .instagram)
        app.setClientMessenger(id, at: 1, .instagram, "instagram.com/ivan.p/")
    }
}

private struct ShotLocator: DeviceLocating {
    /// Где стоит телефон; `nil` — доступа нет.
    let phone: GeoCoordinate?
    func currentFix() async -> DeviceFix { phone.map { .fix($0) } ?? .denied }
    var isAlreadyAuthorized: Bool { phone != nil }
}

private struct ShotGeocoder: ReverseGeocoding {
    let city: String?, sub: String?, zone: String
    func answer(for coordinate: GeoCoordinate) async throws -> GeocodeAnswer {
        GeocodeAnswer(locality: city, region: sub, country: nil, zoneIdentifier: zone)
    }
}

private struct ShotCityLookup: CityLookup {
    func cities(matching query: String) async throws -> [CityHit] { [] }
}

private struct ShotPlaceSearch: PlaceSearch {
    func places(matching query: String) async throws -> [PlaceHit] { [] }
}

// MARK: - Рамки узлов

/// Рамки узлов экрана в точках окна — та же система, что `getBoundingClientRect`
/// веба на странице во весь экран. Пишется в файл один раз, когда экран
/// улёгся; снимок симулятора делается после появления файла.
@MainActor
public final class ShotProbe {
    public static let shared = ShotProbe()

    struct Node: Encodable { var x, y, w, h: Double; var text: String? }

    private(set) var enabled = false
    private var nodes: [String: Node] = [:]
    private var texts: [String: String] = [:]
    private var safe = EdgeInsets()
    private var size = CGSize.zero

    func start(report: URL?, screen: ShotScenario.Screen) {
        // Стенд жеста «назад» (`-LPEdgeBackBench`, Debug) идёт как обычное приложение на телефоне: без записи рамок.
        enabled = !UserDefaults.standard.bool(forKey: "LPEdgeBackBench")
        guard let report else { return }
        Task { @MainActor in
            // Экран, погода из файла и имя места от заглушки приходят за доли
            // секунды; три секунды — с запасом на анимацию вкладки. Молчащие
            // серверы маршрутов (`LPShotRoads none`) отвечают отказом через
            // 3 + 3 + 4 с и очередь в секунду — `LPShotReportDelay` ждёт дольше.
            let delay = UserDefaults.standard.object(forKey: "LPShotReportDelay") == nil
                ? 3 : UserDefaults.standard.double(forKey: "LPShotReportDelay")
            try? await Task.sleep(for: .seconds(delay))
            self.write(to: report, screen: screen)
        }
    }

    /// Кто записал узел: у «Света» и «Карты» общие имена (`header.name`,
    /// `timebar`…), и спрятанная вкладка не должна стирать рамку видимой
    /// (найдено в 20а: шапка и таймбар карты пропадали из отчёта).
    private var owners: [String: UUID] = [:]

    func record(_ name: String, _ rect: CGRect, owner: UUID) {
        guard enabled, !name.isEmpty else { return }
        owners[name] = owner
        let r = { (v: CGFloat) in (Double(v) * 2).rounded() / 2 }
        nodes[name] = Node(x: r(rect.minX), y: r(rect.minY), w: r(rect.width), h: r(rect.height))
    }

    func record(_ name: String, text: String?) { if enabled { texts[name] = text } }

    func forget(_ name: String, owner: UUID) {
        guard enabled, owners[name] == owner else { return }
        nodes[name] = nil
        owners[name] = nil
    }

    func window(_ w: ShotWindow) {
        guard enabled else { return }
        safe = w.safe
        size = w.size
    }

    private func write(to url: URL, screen: ShotScenario.Screen) {
        struct Report: Encodable {
            let screen: String
            let size: [Double]
            let safe: [Double]
            let nodes: [String: Node]
        }
        var all = nodes
        for (k, t) in texts where all[k] != nil { all[k]?.text = t }
        let report = Report(screen: screen.rawValue, size: [size.width, size.height],
                            safe: [safe.top, safe.bottom], nodes: all)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? enc.encode(report).write(to: url, options: .atomic)
    }
}

/// Окно приложения: отступы выреза и полосы «домой» — их же `tools/shot.js`
/// вписывает в CSS беты вместо `env(safe-area-inset-*)`.
struct ShotWindow: Equatable {
    var safe: EdgeInsets
    var size: CGSize
}

extension View {
    /// Узел пары «веб / натив» — имя из `tools/shot.js` (`NODES`). В выпуске
    /// ничего не делает; в Debug пишет рамку, только когда запущен сценарий.
    func shotNode(_ name: String, text: String? = nil) -> some View {
        #if DEBUG
        modifier(ShotNodeModifier(name: name, text: text))
        #else
        self
        #endif
    }
}

extension EnvironmentValues {
    /// Экран спрятан под видимым (панель вкладок веба держит оба живыми):
    /// его узлы в отчёт пары не пишутся — раньше соседнюю вкладку уводила
    /// за край системная панель, и `pair.js` отбрасывал её по краю экрана.
    @Entry var shotSilent = false
}

#if DEBUG
private struct ShotNodeModifier: ViewModifier {
    let name: String
    let text: String?
    @Environment(\.shotSilent) private var silent
    @State private var id = UUID()

    private struct Seen: Equatable { var rect: CGRect; var silent: Bool }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Seen.self) { Seen(rect: $0.frame(in: .global), silent: silent) } action: { seen in
                if seen.silent { ShotProbe.shared.forget(name, owner: id) } else { ShotProbe.shared.record(name, seen.rect, owner: id) }
            }
            .onChange(of: text, initial: true) { _, t in if !silent { ShotProbe.shared.record(name, text: t) } }
            .onDisappear { ShotProbe.shared.forget(name, owner: id) }
    }
}
#endif

extension RoadBook {
    /// Снимки маршрута (`LPShotRoads`): настоящий клиент с настоящей цепочкой
    /// серверов и сроками, но вместо сети — `ok` отвечает дорогой с изгибом
    /// в формате OSRM, `none` молчит до отмены (как сервер без отклика).
    static func shotRouter(_ mode: String) -> Router {
        let client = RoadClient { req in
            guard mode == "ok" else {
                try await Task.sleep(for: .seconds(3600))
                throw URLError(.timedOut)
            }
            // «…/driving/lon,lat;lon,lat?…» — точки из пути запроса.
            let path = req.url?.path ?? ""
            let pts: [(Double, Double)] = (path.split(separator: "/").last.map(String.init) ?? "")
                .split(separator: ";").compactMap { p in
                    let c = p.split(separator: ",").compactMap { Double($0) }
                    return c.count == 2 ? (c[0], c[1]) : nil
                }
            var line: [[Double]] = []
            var meters = 0.0
            for i in 0 ..< max(0, pts.count - 1) {
                let (a, b) = (pts[i], pts[i + 1])
                let mid = [(a.0 + b.0) / 2 + (b.1 - a.1) * 0.12, (a.1 + b.1) / 2 - (b.0 - a.0) * 0.12]
                line += [[a.0, a.1], mid]
                meters += 1.3 * 111_000 * ((b.0 - a.0) * (b.0 - a.0) * 0.36 + (b.1 - a.1) * (b.1 - a.1)).squareRoot()
            }
            if let l = pts.last { line.append([l.0, l.1]) }
            let body: [String: Any] = ["routes": [["geometry": ["coordinates": line],
                                                   "distance": meters, "duration": meters / 1.2]]]
            return (try JSONSerialization.data(withJSONObject: body), 200)
        }
        return { _, run in await client.ask(mode: run.mode, points: run.points) }
    }
}
