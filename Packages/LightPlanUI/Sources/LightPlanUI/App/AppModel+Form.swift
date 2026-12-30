import Foundation
import LightPlanCore
import LightPlanDomain
import LightPlanData

/// Где лежит черновик формы между запусками. Веб держит его в `localStorage`
/// (`lightplan.beta.draft`), вне снимка: черновик не уходит в выгрузку и в облако.
/// Здесь — `UserDefaults`, тем же местом; тестам подставляется своё.
public protocol DraftStoring: Sendable {
    func load() -> Data?
    func save(_ data: Data?)
}

public struct DefaultsDraftStore: DraftStoring, @unchecked Sendable {
    let defaults: UserDefaults
    let key: String
    public init(defaults: UserDefaults = .standard, key: String = "lightplan.native.draft") {
        self.defaults = defaults
        self.key = key
    }
    public func load() -> Data? { defaults.data(forKey: key) }
    public func save(_ data: Data?) {
        if let data { defaults.set(data, forKey: key) } else { defaults.removeObject(forKey: key) }
    }
}

/// Черновик в памяти — для сценариев снимков: на диск они не пишут.
final class MemoryDraftStore: DraftStoring, @unchecked Sendable {
    private var data: Data?
    func load() -> Data? { data }
    func save(_ data: Data?) { self.data = data }
}

/// Вопрос «продолжить черновик или начать новую» (28о): с чем просили открыть форму.
public struct DraftAsk: Equatable, Sendable {
    public let draftDay: CivilDate
    public let askedDay: CivilDate
    let start: Int?
    let fromLight: Bool
    let mode: FormMode
}

/// Форма записи (итерация 23): открыть, править, сохранить, черновик. Правила —
/// в `EventForm` (Domain); здесь — то, что связано с приложением: часы, место,
/// снимок, диск.
extension AppModel {

    // MARK: - Открытие

    /// Окно света дня в месте съёмки (31.6в: солнце и погода места `p`; места нет — город приложения) — подсказка времени (веб `dayWindow`): вечернее — золотой час вечера (`goldenB…blueB`),
    /// утреннее — золотой час утра (`blueA…goldenA`). 31.6 (Алексей 18.11: «закаты и рассветы равнозначны»): каждое окно судится своим
    /// небом — вечернее небом заката (`quality`), утреннее небом рассвета (`dawnQuality`); дождь или туман в окне — окно не годится.
    /// Какое предлагать: вечернее, как было, а если время съёмки утреннее (`start` до конца утреннего золотого часа — то же правило
    /// `SkyEvent.at`, что у карточки, `shootsAtDawn`) — утреннее; не годится первое — второе; оба — «окна нет» (`poor`). До 31.6
    /// туман у заката давал утреннее окно, не глядя на небо рассвета, а дождь у заката — «окна нет» и при ясном рассвете.
    /// Прогноза нет — по одной астрономии. Окна нет у суток вовсе (полярные ночь и день) — `nil`.
    /// `at` (31.6в) — место съёмки: солнце и погода его (погода — путём формы `formDay(at:)`); `nil` — место приложения, как было.
    func formLight(on day: CivilDate, start: Int? = nil, at p: GeoPoint? = nil) -> FormLightWindow? {
        let sun = SolarDay(date: day, place: cardPlace(p))
        let wx = formDay(at: p, day)
        func fits(_ e: SkyEvent) -> Bool {
            guard let q = wx?.quality(e) else { return true }
            return q != .poor && q != .fog
        }
        func window(_ e: SkyEvent) -> FormLightWindow? {
            switch e {
            case .dawn:
                guard let a = sun.blueA, let b = sun.goldenA, b > a else { return nil }
                return FormLightWindow(start: a, end: b, dawn: true)
            case .sunset:
                guard let a = sun.goldenB, let b = sun.blueB, b > a else { return nil }
                return FormLightWindow(start: a, end: b)
            }
        }
        let morning = start.map { SkyEvent.at(Double($0), sun: sun) == .dawn } ?? false
        let order: [SkyEvent] = morning ? [.dawn, .sunset] : [.sunset, .dawn]
        let good = order.filter(fits)
        guard !good.isEmpty else { return FormLightWindow(start: 0, end: 0, poor: true) }
        return good.lazy.compactMap(window).first
    }

    /// Новая съёмка или встреча. Черновик с набранным текстом на **тот же день** поднимается
    /// как раньше (веб L30532–30543); на другой — форма не открывается, а задаётся вопрос
    /// `draftAsk` (28о, П5): раньше день из календаря молча подменялся днём черновика.
    public func openForm(day: CivilDate? = nil, start: Int? = nil, fromLight: Bool = true, mode: FormMode = .shoot) {
        guard passPhoneGate(then: { [weak self] in self?.openForm(day: day, start: start, fromLight: fromLight, mode: mode) }) else { return }
        let d = day ?? planner.selected
        formOverDraft = false
        formPicked = []
        if let data = draftStore.load(), let draft = EventForm.fromDraft(data), draft.hasTypedContent {
            // Черновик встречи без даты называть датой нечем — он поднимается без вопроса.
            // Дата черновика — выбранная человеком (31.8: правило «Звёзд» могло перенести форму за полночь).
            if !draft.dayUnset, draft.lightDay != d {
                draftAsk = DraftAsk(draftDay: draft.lightDay, askedDay: d, start: start, fromLight: fromLight, mode: mode)
                return
            }
            formIsDraft = true
            form = draft
            form?.refreshPlaylist(in: snapshot.playlists)
            return
        }
        openCleanForm(day: d, start: start, fromLight: fromLight, mode: mode)
    }

    /// Действие меню часа на ленте дня (веб `.slot-menu`): съёмка и встреча — форма на
    /// это время, «занять» — два часа с него. `at` — минута дня, с 1440 — уже завтра.
    /// Съёмка и встреча до этой правки только закрывали меню (багфикс 10.10).
    public func openFromSlot(_ act: SlotAct, day: CivilDate, at: Int) {
        let d = at >= 1440 ? day.adding(days: 1) : day, m = at % 1440
        switch act {
        case .shoot: openForm(day: d, start: m, fromLight: false)
        case .meet: openForm(day: d, start: m, fromLight: false, mode: .meet)
        case .busy: openBlockSheet(day: d, at: m)
        }
    }

    private func openCleanForm(day d: CivilDate, start: Int?, fromLight: Bool, mode: FormMode) {
        formIsDraft = false
        let genre = lastFormGenre
        formTimeAsk = nil
        let proposed = formDefaultStart(d)
        form = EventForm.new(id: Self.newRecordId(now()), day: d, start: start, fromLight: fromLight,
                             proposed: proposed, mode: mode, genre: genre, prefs: genrePrefs[genre],
                             light: formLight(on: d, start: start ?? proposed), step: settings.timeStep,
                             home: repeatHome, genreRate: genreRate(genre), currency: settings.currency)
    }

    /// Ответ «Продолжить черновик»: открывается черновик с его днём и временем.
    public func continueDraft() {
        draftAsk = nil
        guard let data = draftStore.load(), let draft = EventForm.fromDraft(data) else { return }
        formOverDraft = false
        formIsDraft = true
        form = draft
        form?.refreshPlaylist(in: snapshot.playlists)
    }

    /// Ответ «Новая на выбранный день»: чистая форма на день из календаря. Черновик на диске
    /// остаётся: его стирает только «Начать заново» или сохранение записи (пустая новая форма,
    /// закрытая крестиком, его тоже не трогает; набранное в новой формой заменит его — слот один, как в вебе).
    public func startNewOverDraft() {
        guard let ask = draftAsk else { return }
        draftAsk = nil
        openCleanForm(day: ask.askedDay, start: ask.start, fromLight: ask.fromLight, mode: ask.mode)
        formOverDraft = true
    }

    /// Вопрос целиком: «Продолжить черновик от 27 сентября или начать новую на 29 октября?»
    public func draftAskTitle(_ ask: DraftAsk) -> String {
        lexicon.t("form.draftAsk", ["draft": draftDayText(ask.draftDay), "new": draftDayText(ask.askedDay)])
    }

    /// Подпись второй кнопки вопроса: «Новая съёмка на 29 октября» (у встречи — «встреча»).
    public func draftAskNewTitle(_ ask: DraftAsk) -> String {
        lexicon.t(ask.mode == .meet ? "form.draftAskNewMeet" : "form.draftAskNew", ["d": draftDayText(ask.askedDay)])
    }

    /// Плашка над поднятым черновиком: «Черновик восстановлен · 27 сентября».
    public func draftStripText(_ f: EventForm) -> String {
        // Дата неразрывно: плашка узкая и переносит строку целиком перед датой, а не посреди неё.
        f.dayUnset ? lexicon.t("form.draftRestored")
                   : lexicon.t("form.draftRestoredOn", ["d": draftDayText(f.day).replacingOccurrences(of: " ", with: "\u{00A0}")])
    }

    /// День словами: год называется, только если он не нынешний.
    func draftDayText(_ d: CivilDate) -> String {
        let dt = DateText(language: language)
        return d.year == today.year ? dt.dMon(carrier(d)) : dt.dMonYear(carrier(d))
    }

    /// Правка существующей записи: черновика у правки нет.
    public func openForm(editing id: String) {
        guard let s = snapshot.sessions.first(where: { $0.id == id }) else { return }
        guard passPhoneGate(then: { [weak self] in self?.openForm(editing: id) }) else { return }
        formIsDraft = false
        formOverDraft = false
        formPicked = []
        form = EventForm.editing(s, home: settings.currency)
        form?.refreshPlaylist(in: snapshot.playlists)
        reapplyQuestDraft(for: id)
    }

    /// Жанры, включённые в «Моих жанрах». Пустой список снимка — включены все (веб: «изначально включены все»).
    public var enabledGenres: [Genre] {
        let on = snapshot.genres
        return on.isEmpty ? Genre.allCases : Genre.allCases.filter(on.contains)
    }

    /// Выбор жанра в форме: пресет пересобирается, последний жанр запоминается.
    public func pickFormGenre(_ g: Genre, sub: SubGenre? = nil) {
        guard var f = form else { return }
        let duration = f.duration
        f.pick(g, sub: sub, prefs: genrePrefs[g], light: formLight(on: f.day, start: f.start, at: formAnchor(f)), genreRate: genreRate(g))
        // Длительность жанра меняет и начало под заказанный свет, и то, что съёмка накрывает (ревью к b49866e).
        if f.duration != duration { formTimeAsk = f.settleTime(formTimeFacts(f)) }
        lastFormGenre = g
        form = f
        formChanged()
    }

    /// Конец правят руками: длительность жанра запоминается сразу, до сохранения
    /// (веб `setEndFrom` → `rememberGenre("dur")`).
    public func setFormEnd(dayOffset: Int, minuteOfDay: Int) {
        guard var f = form else { return }
        f.setEnd(dayOffset: dayOffset, minuteOfDay: minuteOfDay)
        var prefs = snapshot.genrePrefs[f.genre] ?? GenrePrefs()
        prefs.duration = .some(f.duration)
        snapshot.genrePrefs[f.genre] = prefs
        form = f
        formChanged()
    }

    // MARK: - Черновик

    /// Форма правлена: черновик пишется, но не чаще, чем раз в 600 мс (веб `scheduleDraftSave`).
    public func formChanged() {
        draftTask?.cancel()
        draftTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.writeDraft()
        }
    }

    /// Черновик на диск сразу (веб `draftSaveNow`, крестик и уход в фон): пока
    /// руками ничего не набрано, черновика нет, а старый стирается.
    public func writeDraft() {
        draftTask?.cancel()
        guard let f = form, f.isNew, f.growFrom == nil else { return }
        // Новая форма поверх живого черновика, пока в ней пусто, чужой черновик не стирает.
        if f.hasTypedContent {
            draftStore.save(f.draftData())
            formOverDraft = false           // слот теперь занят этой формой
        } else if !formOverDraft {
            draftStore.save(nil)
        }
    }

    /// «Начать заново»: черновик стирается, форма открывается чистой на том же дне.
    public func resetDraft() {
        draftTask?.cancel()
        let day = form?.day
        draftStore.save(nil)
        formIsDraft = false
        form = nil
        openForm(day: day)
        formNote = lexicon.t("form.draftGone")
    }

    // MARK: - Закрытие и сохранение

    /// Крестик: правка не сохраняется, у новой записи набранное остаётся черновиком.
    public func closeForm() {
        writeDraft()
        form = nil
        formTimeAsk = nil
        formIsDraft = false
        formOverDraft = false
        formNote = nil
    }

    /// Дату выбрали в форме. Предложенное время идёт за выбранным днём, длительность не трогаем: её могли поправить
    /// до выбора даты (ревью GPT к 8ce02b5). Названное руками время остаётся, а всплывашка смотрит на свет нового дня.
    public func pickFormDay(_ d: CivilDate) {
        guard var f = form else { return }
        f.setStart(day: d)
        formTimeAsk = f.settleTime(formTimeFacts(f))
        form = f
        formChanged()
    }

    // MARK: - Время съёмки (шаг 30д)

    /// Время записи, которой минуту не назвали: полдень или сразу после последней записи дня.
    func formDefaultStart(_ day: CivilDate) -> Int {
        ShootTime.defaultStart(day: day, sessions: snapshot.sessions, blocks: snapshot.blocks,
                               eventsLayer: eventsLayer, step: settings.timeStep)
    }

    /// Свет дня — у места приложения, как подсказка под «Начало» (`formLight`) и пожелания (`wishSky`).
    func formTimeFacts(_ f: EventForm) -> EventForm.TimeFacts {
        // Солнце места съёмки (31.6в): время под свет пожеланий — по свету того места, где снимают.
        // 31.8: свет — ночи даты, что выбрал человек (`lightDay`), даже если правило «Звёзд» перенесло форму за полночь; окна —
        // на шкалу дня формы. Темнота ночи — для «Звёзд», что темнеют только после полуночи.
        let pl = cardPlace(formAnchor(f))
        let sun = SolarDay(date: f.lightDay, place: pl)
        let night = starDark(f.lightDay, pl), lag = f.day.ordinal - f.lightDay.ordinal
        let probe = f.session(orgName: nil, and: "", studios: snapshot.studios, spots: snapshot.spots,
                              homeCity: homeCityName, now: now())
        let skip = snapshot.sessions.firstIndex { $0.id == f.id }
        let point = GeoPoint(f.sessionPlace.latitude, f.sessionPlace.longitude)
        // Свет только видимых пожеланий: без «Звёзд» (30г.7, опись № 200) всплывашки «Звёзды» днём нет и время само
        // не сдвигается, хотя пожелание в форме остаётся.
        return EventForm.TimeFacts(goals: shownWishes(f.wishes).compactMap { LightGoal.of($0, sun: sun, night: night)?.shifted(days: lag) },
                                   defaultStart: formDefaultStart(f.lightDay), step: settings.timeStep) { [self] day, start, duration in
            ShootTime.busyUntil(ClashCandidate(day: day, start: start, end: start + duration, placeKey: probe.placeKey,
                                               skipIndex: skip, wishes: f.wishes, point: point, trip: false, tripOff: false),
                                sessions: snapshot.sessions, blocks: snapshot.blocks, context: clashContext)
        }
    }

    /// Закрылось колесо начала, и время поменялось. Уже открытую всплывашку не перебиваем:
    /// нажатие на пожелание тоже закрывает колесо.
    public func formTimeSettled() {
        guard formTimeAsk == nil, var f = form else { return }
        formTimeAsk = f.settleTime(formTimeFacts(f))
        form = f
        formChanged()
    }

    /// Ответ на всплывашку. Следующая (свет → наложение) поднимается через такт: система ещё закрывает эту.
    public func answerFormTime(_ ask: TimeAsk, move: Bool) {
        guard var f = form else { return }
        formTimeAsk = nil
        let next = f.answer(ask, move: move) { self.formTimeFacts($0) }
        form = f
        formChanged()
        guard let next else { return }
        let id = f.id
        Task { @MainActor [weak self] in
            // За этот такт форму могли закрыть: вопрос о старой записи не встаёт поверх новой (ревью к b49866e).
            if self?.form?.id == id { self?.formTimeAsk = next }
        }
    }

    /// Заголовок, вопрос и кнопка «сдвинуть» всплывашки.
    public func formTimeAskWords(_ a: TimeAsk) -> (title: String, question: String, move: String, keep: String) {
        let c = ClockText(language: language, preference: Self.clock(settings.clock))
        let at = c.fmt(Double(a.at)), to = c.fmt(Double(a.to)), keep = lexicon.t("time.keep", ["t": c.fmt(Double(a.keep))])
        switch a.kind {
        case .busy:
            return (lexicon.t("time.busyT", ["t": at]), lexicon.t("time.busyQ", ["t": to]), lexicon.t("time.busyGo"), keep)
        case .light(let w):
            // 31.8: начало уходит за полночь («Звёзды» в день, когда темно только после полуночи) — вопрос называет и дату.
            let shift = a.to >= 1440 ? 1 : a.to < 0 ? -1 : 0
            let question = shift == 0 || form == nil ? lexicon.t("time.moveQ", ["t": to])
                : lexicon.t("time.moveQDay", ["d": DateText(language: language).dMon(carrier(form!.day.adding(days: shift))), "t": to])
            return (lexicon.t("time." + w.rawValue + "T", ["t": at]), question, lexicon.t("time.move"), keep)
        }
    }

    /// Почему форму сохранить нельзя (`nil` — можно): кнопка тогда не нажимается, причина стоит на экране.
    public func formSaveBlock(_ f: EventForm) -> SaveGuard.Verdict? {
        let v = SaveGuard.verdict(f, blocks: snapshot.blocks, context: clashContext,
                                  point: GeoPoint(f.sessionPlace.latitude, f.sessionPlace.longitude))
        return v == .ok ? nil : v
    }

    /// Галочка (веб `#fSave`): формы без обязательных полей — пустая тоже сохраняется.
    @discardableResult
    public func saveForm() -> Session? {
        guard let f = form, formSaveBlock(f) == nil else { return nil }
        let org = f.orgId.flatMap { id in snapshot.orgs.first { $0.id == id } }
        let money = formMoney(f)
        var s = f.session(orgName: org?.name, and: lexicon.t("card.and"), studios: snapshot.studios,
                          spots: snapshot.spots, warning: formWishWarning(f), money: money,
                          homeCity: homeCityName, now: now())
        // Номер, пропавший из записи при этой правке, уходит в её архив (веб `telRetire`).
        let gone = retireSessionTels(s)
        if !gone.isEmpty { s.telLog = gone }
        // Клиент записи: ответ плашке формы (К3), затем склейка по номеру (К1); копии повтора берут его вместе с записью.
        ClientBook.applying(f.clientChoice, to: &s)
        let linkedBefore = snapshot.sessions.first { $0.id == s.id }?.clientId
        bindClient(&s)
        greetNewWedding(s, linkedBefore: linkedBefore)
        takeFormPicked(s)      // «Из Контактов»: день рождения и мессенджеры — клиенту записи (К7)
        // Повтор: копии заводятся один раз, здесь, и дальше живут сами (веб `repMake`).
        var copies: [Session] = []
        if f.repeatOn, let rule = f.repeatRule {
            let clock = now()
            copies = Repeats.make(&s, rule: rule, count: f.repeatCount, blocks: f.repeatBlocks, home: repeatHome,
                                  group: Self.newRecordId(clock), monthly: f.repeatMonthly) { Self.newRecordId(clock) }
        }
        if let i = snapshot.sessions.firstIndex(where: { $0.id == s.id }) {
            snapshot.sessions[i] = s
        } else {
            snapshot.sessions.append(s)
        }
        snapshot.sessions.append(contentsOf: copies)
        finishGrow(from: f, shoot: s)
        if let e = f.monthSumEdit(money), s.pay == .monthly, let g = f.monthGroup?.group {
            addMonthSum(MonthSum(month: e.month, sum: e.sum, at: Int64((now().timeIntervalSince1970 * 1000).rounded(.down))), group: g)
        }
        draftTask?.cancel()
        // Съёмка из встречи — новая запись, но чужого черновика (другой новой формы, ответа без записи) не трогает.
        let fresh = f.isNew && f.growFrom == nil
        if fresh { draftStore.save(nil) }
        releaseQuestDraft(recordId: s.id, wasNew: fresh)
        persist()
        form = nil
        formIsDraft = false
        formNote = nil
        offerStudioAlerts(after: s)
        return s
    }

    /// «Удалить» внизу формы — только у сохранённой записи (веб `#fDelete`): через
    /// корзину, как из ленты, с полосой «Вернуть»; форма закрывается.
    public func deleteFormRecord() {
        guard let f = form, !f.isNew else { return }
        draftTask?.cancel()
        form = nil
        formIsDraft = false
        formNote = nil
        // Корзина (29.7): форма уходит сразу, под ней запись (или открытая карточка) стягивается в круг.
        let id = f.id
        var keys: Set<String> = [id]
        if cardId == id { keys.insert("card." + id) }
        flyToBin(keys) { [self] in
            if cardId == id { closeCard() }
            trashSession(id: id)
        }
    }

    // MARK: - Повтор

    /// Место приложения для копий без «Повторять место и маршрут» (веб `myCity()`, `LAT`, `LON`).
    var repeatHome: RepeatHome {
        let c = place.coordinate
        return RepeatHome(town: place.name?.city ?? "", latitude: c.latitude, longitude: c.longitude)
    }

    public func setFormRepeat(_ rule: RepeatRule?) {
        editForm { f in f.repeatRule = rule; f.fitPay(genreRate: genreRate(f.genre)) }
    }
    public func setFormRepeatCount(_ n: Int) {
        editForm { $0.repeatCount = min(max(n, Repeats.minCount), Repeats.maxCount) }
    }
    public func setFormRepeat(block b: RepeatBlock, on: Bool) { editForm { $0.setRepeat(block: b, on: on) } }

    func editForm(_ change: (inout EventForm) -> Void) {
        guard var f = form else { return }
        change(&f)
        form = f
        formChanged()
    }

    /// Строка карточки из группы (веб `repInfo`): «Каждую неделю · 3 из 7» по
    /// живым карточкам, по порядку дат. `nil` — запись не в группе.
    public func formRepeatInfo(_ f: EventForm) -> String? {
        guard f.mode == .shoot, let rep = f.base?.repeatInfo else { return nil }
        let rule = lexicon.t("rep." + rep.rule.rawValue)
        guard let at = Repeats.place(of: f.id, group: rep.group, in: snapshot.sessions) else { return rule }
        return lexicon.t("rep.info", ["rule": rule, "i": String(at.index), "n": String(at.count)])
    }

    /// Итог до сохранения (веб `renderRepSum`): сколько карточек, до какой даты и
    /// какие копии ложатся на занятое. Копии на занятые даты всё равно создаются —
    /// решает фотограф. Наложения — у будущих копий: место берётся таким, каким
    /// его выставит копия по переключателю «Повторять место и маршрут».
    public func formRepeatSummary(_ f: EventForm) -> String? {
        let dates = f.repeatDates
        guard dates.count > 0 else { return nil }
        let dt = DateText(language: language)
        let year = today.year
        func dm(_ d: CivilDate) -> String {
            var c = DateComponents()
            (c.year, c.month, c.day, c.hour) = (d.year, d.month, d.day, 12)
            let at = Calendar(identifier: .gregorian).date(from: c) ?? Date()
            return d.year == year ? dt.dMon(at) : dt.dMonYear(at)
        }
        var text = lexicon.t("rep.sum", ["n": lexicon.count("unit.shoot", dates.count), "k": String(dates.count),
                                         "last": dm(dates[dates.count - 1])])
        let own = f.repeatBlocks.contains(.route)
        let home = repeatHome
        let probe = f.session(orgName: nil, and: "", now: now())
        let point = own ? GeoPoint(probe.latitude, probe.longitude) : GeoPoint(home.latitude, home.longitude)
        var homeProbe = probe
        (homeProbe.place, homeProbe.placeTown) = ("", home.town)
        let placeKey = own ? probe.placeKey : homeProbe.placeKey
        let wishes = f.repeatBlocks.contains(.wish) ? probe.wishes : []
        let skip = snapshot.sessions.firstIndex { $0.id == f.id }
        let busy = Set(snapshot.sessions.map(\.day))
        let words = PlannerWords(lexicon: lexicon, orgs: orgs)
        var hits: [String] = []
        for d in dates.dropFirst() where busy.contains(d) || snapshot.blocks.contains(where: { $0.covers(d) }) {
            let c = ClashCandidate(day: d, start: f.start, end: f.start + f.duration, placeKey: placeKey, skipIndex: skip,
                                   wishes: wishes, point: point, trip: own && probe.trip, tripOff: own && probe.tripManual && !probe.trip)
            guard let first = Overlaps.clashes(for: c, sessions: snapshot.sessions, blocks: snapshot.blocks,
                                               context: clashContext).first else { continue }
            let name: String
            switch first.subject {
            case .block(let i):
                let b = snapshot.blocks[i]
                name = b.note.isEmpty ? lexicon.t("blkKind." + b.kind.rawValue) : b.note
            case .session(let i):
                let o = snapshot.sessions[i]
                name = o.contact.isEmpty ? words.typeName(o) : o.contact
            }
            hits.append(dm(d) + " — " + name)
        }
        if !hits.isEmpty {
            var list = hits.prefix(3).joined(separator: "; ")
            if hits.count > 3 { list += " " + lexicon.t("rep.more", ["n": String(hits.count - 3)]) }
            text += " " + lexicon.t("rep.clash", ["n": String(hits.count), "list": list])
        }
        return text
    }

    /// Что проверка наложений берёт снаружи. Дорогу приложение пока не спрашивает —
    /// «не знаем», и работает порог фотографа, как у веба до ответа сети.
    var clashContext: ClashContext {
        let offset = Double(TimeZone(identifier: place.zone.identifier)?.secondsFromGMT(for: now()) ?? 0) / 3600
        return ClashContext(zones: place.zones, appOffsetHours: offset, travel: { _, _ in .unavailable },
                            travelThreshold: settings.travelMin, eventsLayer: eventsLayer)
    }

    // MARK: - Мои жанры

    /// Тап по плитке листа включает и выключает жанр; последний не выключается
    /// (веб `renderGenreList`). Пустой список снимка значит «включены все».
    /// Возвращает `false`, когда выключить нельзя: жанр последний (30и.11 — шторка говорит об этом словами).
    @discardableResult
    public func toggleGenre(_ g: Genre) -> Bool {
        var on = enabledGenres
        if let i = on.firstIndex(of: g) {
            guard on.count > 1 else { return false }
            on.remove(at: i)
        } else {
            on.append(g)
        }
        snapshot.genres = Genre.allCases.filter(on.contains)
        persist()
        // Жанр формы выключили — форма перестраивается под первый включённый;
        // сохранённой записи время не переписываем (веб `renderGenres`, `swapped`).
        if var f = form, !enabledGenres.contains(f.genre), let first = enabledGenres.first {
            let duration = f.duration
            f.pick(first, prefs: genrePrefs[first], light: formLight(on: f.day, start: f.start, at: formAnchor(f)), genreRate: genreRate(first))
            if f.duration != duration { formTimeAsk = f.settleTime(formTimeFacts(f)) }
            form = f
            formChanged()
        }
        return true
    }

    /// Длительность, которую жанр подставляет новой съёмке; `nil` — «по свету» (веб `rememberGenre("dur")`).
    public func setGenreDuration(_ g: Genre, _ minutes: Int?) {
        var p = snapshot.genrePrefs[g] ?? GenrePrefs()
        p.duration = .some(minutes)
        snapshot.genrePrefs[g] = p
        persist()
    }

    /// Свой срок сдачи жанра в днях (веб `rememberGenre("delvDays")`).
    public func setGenreDeliveryDays(_ g: Genre, _ days: Int) {
        var p = snapshot.genrePrefs[g] ?? GenrePrefs()
        p.deliveryDays = days
        snapshot.genrePrefs[g] = p
        persist()
    }

    /// Длительность жанра сейчас (веб `genreDur`): своя, иначе заводская; `nil` — по свету.
    public func genreDuration(_ g: Genre) -> Int? {
        if let own = snapshot.genrePrefs[g]?.duration { return own }
        return GenreProfile(g).spec.duration
    }

    /// Срок сдачи жанра сейчас (веб `genreDeadline`).
    public func genreDeliveryDays(_ g: Genre) -> Int {
        snapshot.genrePrefs[g]?.deliveryDays ?? g.deliveryDays
    }

    // MARK: - Клиент, организация, телефон

    /// Страна номера фотографа (веб `telCountry`): записанная, иначе по поясу телефона и языку.
    public var telCountry: TelCountry { Self.telCountry(of: snapshot, language: language) }

    /// То же до того, как модель собрана (разовый проход по клиентам на старте).
    static func telCountry(of snapshot: Snapshot, language: String) -> TelCountry {
        if case .string(let iso)? = snapshot.extra["telCountry"], let c = TelCountry.of(iso) { return c }
        let region = Locale(identifier: language).region?.identifier
        return telCountry(of: snapshot, guess: TelCountry.guess(zoneId: TimeZone.current.identifier, region: region))
    }

    /// Страна не записана: её называет свой номер, а пояс телефона — только пока номера нет. Иначе в поездке клиент
    /// «8 900…» получал чужой ключ, а звонок уходил на «+8900…» (30.12).
    static func telCountry(of snapshot: Snapshot, guess: TelCountry) -> TelCountry {
        guard case .object(let me)? = snapshot.extra["me"], case .string(let mine)? = me["phone"], mine.hasPrefix("+") else { return guess }
        let fit = TelFormat.countriesFitting(mine)
        return fit.contains(guess) ? guess : fit.first ?? guess
    }

    public func setFormOrg(_ org: Org?) {
        guard var f = form else { return }
        f.choose(org)
        form = f
        formChanged()
    }

    /// Новая организация из формы — только имя; карточка организации — итерация 28.
    public func addOrg(name: String) -> Org {
        let o = Org(id: Self.newRecordId(now()), name: name)
        snapshot.orgs.append(o)
        persist()
        return o
    }

    static func newRecordId(_ now: Date) -> String {
        let chars = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        return String((0..<10).map { _ in chars.randomElement()! })
    }
}

/// Три действия меню часа на ленте дня.
public enum SlotAct: Sendable, CaseIterable { case shoot, meet, busy }
