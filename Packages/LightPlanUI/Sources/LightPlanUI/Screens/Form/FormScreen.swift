import SwiftUI
import LightPlanCore
import LightPlanDomain
import LightPlanData

/// Форма записи (`#formOverlay` веба, итерация 23): жанр, клиент / пара /
/// заказчик, время, заметки, заказ. Состав полей даёт `FormShape` по жанру и
/// режиму; всё, что про место, маршрут, деньги, сдачу и документы, — итерация 24.
/// Экран на всю высоту, поверх вкладок: веб сдвигает его снизу за 0,42 с.
struct FormScreen: View {
    @Bindable var app: AppModel
    @Environment(\.colorScheme) private var scheme
    /// Раскрыта одна из четырёх строк времени — по одной, как `ROWS` веба.
    @State private var picker: TimePicker? = Self.launchPicker
    /// Начало, с которым открылось колесо: всплывашка — только если время поменяли.
    @State private var startAtOpen: Int?
    @State private var orgSheet = false
    /// «Из Контактов» у поля телефона (К7): какому полю достанется выбранный контакт.
    @State private var pickSlot: FormPickSlot?
    /// «На связи через» раскрыта нажатием, пока в ней ещё пусто (с данными она раскрыта сама).
    @State private var viaOpen = false
    @State private var picking = false
    @State private var genreSheet = false
    @State private var paySheet = false
    @State private var kitSheet = false
    /// Веер правила повтора раскрыт.
    @State private var repMenu = false
    /// Колесо под точкой дня (24): одно на форму вместе с колёсами времени.
    @State private var stopWheel: StopWheel?
    /// Высота окна — потолок листа «Где снимаем».
    @State private var screenHeight: CGFloat = 956
    @FocusState private var focus: Bool

    enum TimePicker: String { case startDate, startTime, endDate, endTime, repeatCount, playlist }

    /// Снимок сценария: `-LPShotPicker startTime` раскрывает строку сразу (только Debug).
    private static var launchPicker: TimePicker? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "LPShotPicker").flatMap(TimePicker.init(rawValue:))
        #else
        nil
        #endif
    }

    /// Снимок сценария: `-LPShotFormScroll pay` прокручивает форму к оплате (только Debug).
    private static var launchScroll: String? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "LPShotFormScroll")
        #else
        nil
        #endif
    }

    var body: some View {
        if let f = app.form {
            let pal = Palette(scheme)
            let t = app.lexicon
            let warns = app.formWarnings(f)
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    title(f, pal, t)
                    if app.formIsDraft { draftStrip(pal, t) }
                    // Порядок (28о, Алексей): жанр, дата и время, затем имена. Плашки — под блоком, к которому
                    // относятся (30г.14): про время — под временем; про погоду — под пожеланиями, а под временем
                    // только та, с которой форма открылась (`formWarnings`).
                    genreBlock(f, pal, t).padding(.top, 24)
                    timeBlock(f, pal, t).id("time")
                    ForEach(Array(warns.top.enumerated()), id: \.offset) { i, w in
                        FormWishWarn(warning: w, node: i == 0 ? "form.wishWarn" : "form.wishWarn.2")
                    }
                    whoBlock(f, pal, t)
                    FormPlaceBlock(app: app, form: f, wheel: $stopWheel) { picker = nil; repMenu = false }.id("place")
                    notesBlock(f, pal, t)
                    if f.shows(.order) { orderBlock(f, pal, t).id("order") }
                    if f.mode != .meet {
                        FormWishBlock(app: app, form: f).id("wish")
                        if let w = warns.underWishes { FormWishWarn(warning: w, node: "form.wishWarn.wish") }
                    }
                    if f.shows(.payment) { FormPayBlock(app: app, form: f, sheet: $paySheet).id("pay") }
                    if f.shows(.delivery) { FormDeliveryBlock(app: app, form: f) }
                    if !f.isNew { deleteButton(f, pal, t) }
                    Color.clear.frame(height: 40)
                }
                .padding(.horizontal, 24)
            }
            .scrollJump(app.lexicon, node: "sj.form")
            // Призраки чужих календарей на день формы: плашка наложения читает готовый список (30.5).
            .task(id: f.day) { app.ghostsEnsure(around: f.day) }
            // Сдвиг без вопроса (шаг 30д): пожелания ниже времени, подсветку надо увидеть.
            .onChange(of: f.timeShifted) { _, lit in
                if lit { withAnimation(.easeOut(duration: 0.34)) { proxy.scrollTo("time") } }
            }
            .onChange(of: picker) { old, new in
                if new == .startTime { startAtOpen = app.form?.start }
                if old == .startTime, new != .startTime, app.form?.start != startAtOpen { app.formTimeSettled() }
            }
            .modifier(FormTimeAlert(app: app))
            .onAppear { Self.launchScroll.map { id in DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { proxy.scrollTo(id, anchor: .top) } } }
            #if DEBUG
            // Снимок сценария (29.11): `-LPShotStopWheel start|end|hall` открывает барабан у точки 0.
            .onAppear {
                guard let w = UserDefaults.standard.string(forKey: "LPShotStopWheel") else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    stopWheel = w == "hall" ? .hall(0) : w == "end" ? .end(0) : .start(0)
                }
            }
            #endif
            }
            .scrollDismissesKeyboard(.interactively)
            #if os(iOS)
            .background(KeyboardDismissOnTap())
            #endif
            .onGeometryChange(for: CGFloat.self) { $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom } action: { screenHeight = $0 }
            // Шапка закреплена (Алексей 28.10): ✕ и ✓ стоят на месте, пока форма прокручивается. Вставка, а не наложение:
            // прокрутка к полю и к якорю знает о её высоте, в покое заголовок лежит там же, где лежал под шапкой в потоке.
            .safeAreaInset(edge: .top, spacing: 0) { pinnedBar(pal, t) }
            .ignoresSafeArea(.container, edges: .top)
            .background(pal.surface.ignoresSafeArea())
            .overlayPreferenceValue(RepeatAnchorKey.self) { anchor in repFan(anchor, f, t) }
            .sheet(isPresented: $orgSheet) { OrgPickSheet(app: app) }
            .sheet(isPresented: $genreSheet) { GenreSheet(app: app) }
            .sheet(isPresented: $paySheet) { PaySheet(app: app) }
            .sheet(isPresented: $kitSheet) { KitSheet(app: app) }
            // Лист «Где снимаем» для точки дня: форма лежит поверх оболочки, её лист встал бы под форму.
            .sheet(isPresented: Binding(get: { app.placeSheetStop != nil }, set: { if !$0 { app.placeSheetStop = nil } }),
                   onDismiss: { app.placeSheetStart = .fork; app.placeSheetOpenCard = false }) {
                PlaceSheet(app: app, windowHeight: screenHeight)
            }
            // «Занять время» из строки «Время в пути» — тоже поверх формы (веб `openRoadSheet`).
            .sheet(item: Binding(get: { app.blockSheet }, set: { app.blockSheet = $0 })) { d in
                BlockSheet(app: app, draft: d, windowHeight: screenHeight)
            }
        }
    }

    // MARK: - Шапка

    /// Высота шапки: поле 46 + кнопка 40 + поле 8 — на столько содержимое сидит ниже верха экрана в покое.
    static let barHeight: CGFloat = 94
    /// Под шапкой содержимое гаснет в цвет страницы: сплошной до низа кнопок, за 14 pt — прозрачный (в покое там пусто:
    /// заголовок начинается ниже).
    static let scrimFade: CGFloat = 14

    private func pinnedBar(_ pal: Palette, _ t: Lexicon) -> some View {
        bar(pal, t)
            .padding(.horizontal, 24).padding(.top, 46).padding(.bottom, 8)
            .background(alignment: .top) {
                LinearGradient(stops: [.init(color: pal.surface, location: 0), .init(color: pal.surface, location: Self.barHeight / (Self.barHeight + Self.scrimFade)),
                                       .init(color: pal.surface.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.barHeight + Self.scrimFade)
                    .allowsHitTesting(false)
            }
    }

    private func bar(_ pal: Palette, _ t: Lexicon) -> some View {
        HStack {
            FormBarButton(node: "form.close", kind: .close, label: t.t("form.cancel")) { app.closeForm() }
            Spacer()
            FormBarButton(node: "form.save", kind: .save, label: t.t("form.save"),
                          enabled: app.form.map { app.formSaveBlock($0) == nil } ?? true) { app.saveForm() }
        }
    }

    private func title(_ f: EventForm, _ pal: Palette, _ t: Lexicon) -> some View {
        let name = f.mode == .meet ? (f.isNew ? t.t("form.newMeet") : t.t("plan.meet")) : (f.isNew ? t.t("plan.newShoot") : t.t("card.shootPoint"))
        return VStack(alignment: .leading, spacing: 0) {
            Text(name).font(webFont(30, 650)).tracking(-0.5).foregroundStyle(pal.ink).frame(maxWidth: .infinity, alignment: .leading).shotNode("form.title", text: name).padding(.top, 10)
            Text(subtitle(f, t)).font(.system(size: 14)).foregroundStyle(pal.ink4).frame(maxWidth: .infinity, alignment: .leading).shotNode("form.sub", text: subtitle(f, t)).padding(.top, 6)
            if let note = app.formNote {
                Text(note).font(.system(size: 13)).foregroundStyle(pal.ink4).padding(.top, 6)
            }
        }
    }

    /// Откуда взялось время (веб `formSub`): встреча — про разговор, свет — подсказал, окно — вот.
    private func subtitle(_ f: EventForm, _ t: Lexicon) -> String {
        if f.mode == .meet { return t.t("form.subMeet") }
        if f.dayUnset { return "" }
        guard let w = app.formLight(on: f.day, start: f.start, at: app.formAnchor(f)), !w.poor else { return t.t("form.subNoWindow") }
        let clock = clockText
        if f.timeFromLight || f.start == Int(w.start.rounded()) {
            return t.t("form.subFromLight", ["t": clock.fmt(Double(f.start))])
        }
        if f.start + f.duration == Int(w.end.rounded()) {
            return t.t("form.subLongerThanLight", ["tail": t.t("form.goldenAtEnd")])
        }
        return t.t("form.subWindow", ["range": clock.range(w.start, w.end)])
    }

    private func draftStrip(_ pal: Palette, _ t: Lexicon) -> some View {
        HStack {
            Text(app.form.map { app.draftStripText($0) } ?? t.t("form.draftRestored")).font(.system(size: 13)).foregroundStyle(pal.ink3)
            Spacer()
            Button(t.t("form.draftReset")) { app.resetDraft() }
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(pal.brassInk)
        }
        .padding(.vertical, 10).padding(.horizontal, 14)
        .background(pal.sheet3, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.top, 14)
    }

    // MARK: - Жанр

    private func genreBlock(_ f: EventForm, _ pal: Palette, _ t: Lexicon) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // `.g-label` с шестерёнкой «Мои жанры»: ряд по центру, шестерёнка (`.gear`: поле 8,
            // знак 21 линией 1,6, `--ink-4`) делает его высотой 37. Ряд встаёт на 30 ниже
            // подзаголовка (пары 24: сверху 24 от `genreBlock` и 6 здесь), а не на 30 + 24.
            HStack {
                Text(t.t("form.genre"))
                    .font(.system(size: 10, weight: .semibold)).tracking(1.2).textCase(.uppercase)
                    .foregroundStyle(pal.ink7)
                Spacer()
                // В «Просто» шестерёнки «Мои жанры» нет (30г.9, опись № 150): сетка — записанный список жанров.
                if app.settings.look.myGenres {
                    Button { genreSheet = true } label: {
                        FormGearIcon().foregroundStyle(pal.ink4).padding(8).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(t.t("form.myGenres"))
                    .shotNode("form.gear")
                }
            }
            // Без шестерёнки ряд той же высоты 37 (знак 21 + поле 8 × 2): сетка жанров и всё ниже не сдвигаются.
            .frame(minHeight: 37)
            .padding(.top, 6).padding(.horizontal, 4).padding(.bottom, 9)
            FormGroup {
                GenreGrid(app: app, form: f)
                .shotNode("form.genre")
                .padding(.top, 13).padding(.horizontal, 15).padding(.bottom, 15)
            }
        }
    }

    // MARK: - Клиент, пара, заказчик

    @ViewBuilder
    private func whoBlock(_ f: EventForm, _ pal: Palette, _ t: Lexicon) -> some View {
        if f.shows(.who) {
            let group = f.genre.group.rawValue
            VStack(alignment: .leading, spacing: 0) {
                FormGroupLabel(text: t.t("who." + group))
                FormGroup(node: "form.who") {
                    if f.shows(.contactLine) {
                        FormTextField(placeholder: t.t("whoHint." + group), text: text(\.contact), kind: .name)
                        clientPlate(f, pal, t)
                        phoneRow(t.t("form.phone"), text: phone(\.clientPhone), slot: .client, pal, t)
                    }
                    if f.shows(.breed) {
                        FormTextField(placeholder: t.t("form.breedPh"), text: text(\.breed))
                    }
                    ForEach(Array(f.genre.persons.enumerated()), id: \.offset) { i, role in
                        FormTextField(placeholder: t.t("form.namePh", ["role": t.t("person." + role.rawValue).lowercased()]),
                                      text: person(i, name: true), kind: .name)
                        phoneRow(t.t("form.phone"), text: person(i, name: false, phone: true), slot: .person(i), pal, t)
                    }
                    // У пары плашка одна на обоих — под их строками.
                    if !f.shows(.contactLine) { clientPlate(f, pal, t) }
                    if f.shows(.organization) { orgRow(f, pal, t, group: group) }
                    if f.showsVia { viaRows(f, pal, t) }
                    if f.shows(.orderContact) {
                        FormTextField(placeholder: t.t("form.person"), text: text(\.orderPerson), kind: .name)
                        phoneRow(t.t("form.phone"), text: phone(\.orderPhone), slot: .order, pal, t)
                    }
                    if f.shows(.guests) { guestsRow(f, pal, t) }
                    if f.repeatOn { repToggle(.client, f, t) }
                }
            }
            .id("who")   // `-LPShotFormScroll who`
            .contactPicker(isPresented: $picking) { takePicked($0) }
        }
    }

    /// «На связи через» (Поле-2, слова Алексея 25.10): связь идёт не с героем съёмки, а через организатора, подругу, друга или
    /// родственника. Пустая — одна свёрнутая строка; с данными (или нажатая) — отношение чипсами, имя и телефон «Из Контактов».
    @ViewBuilder
    private func viaRows(_ f: EventForm, _ pal: Palette, _ t: Lexicon) -> some View {
        let filled = !f.viaName.trimmingCharacters(in: .whitespaces).isEmpty || !f.viaPhone.trimmingCharacters(in: .whitespaces).isEmpty
        if filled || viaOpen {
            VStack(alignment: .leading, spacing: 0) {
                Text(t.t("via.title")).font(.system(size: 16)).foregroundStyle(pal.ink)
                FormChips(options: ViaRelation.allCases.map { (t.t("via." + $0.rawValue), $0.rawValue) },
                          selected: f.viaRelation.rawValue, hPad: 11) { raw in
                    edit { $0.viaRelation = ViaRelation(rawValue: raw) ?? .organizer }
                }
                .padding(.top, 10)
                .shotNode("form.via.chips")
            }
            .padding(.horizontal, 15).padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .shotNode("form.via")
            FormTextField(placeholder: t.t("via.namePh"), text: text(\.viaName), kind: .name)
                .shotNode("form.viaName")
            phoneRow(t.t("form.phone"), text: phone(\.viaPhone), slot: .via, pal, t)
        } else {
            Button { viaOpen = true } label: {
                HStack(spacing: 12) {
                    Text(t.t("via.title")).font(.system(size: 16)).foregroundStyle(pal.ink)
                    Spacer()
                    Icon("plus", size: 18, line: 2).foregroundStyle(pal.ink6)
                }
                .padding(15).frame(minHeight: 52).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .shotNode("form.via")
        }
    }

    /// Плашка клиента (К3, справка § 4.5): по номеру — съёмка уже его, плашка только сообщает; по одному имени — подсказка,
    /// привязка по «Да»; «Другой» — новый клиент, подсказка для этой съёмки больше не навязывается.
    @ViewBuilder
    private func clientPlate(_ f: EventForm, _ pal: Palette, _ t: Lexicon) -> some View {
        if let p = app.formClientPlate(f) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    Icon(p.icon, size: 17, line: 1.6).foregroundStyle(pal.brass).padding(.top, 1)
                    Text(p.text).font(.system(size: 14)).foregroundStyle(pal.ink3).lineSpacing(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .shotNode("form.clientText", text: p.text)
                }
                if p.way != .phone {
                    HStack(spacing: 8) {
                        if p.way == .name {
                            plateButton(t.t("clf.yes"), ink: pal.brassInk, back: pal.pressBrass, node: "form.clientYes") {
                                app.answerFormClient(.pick(p.clientId))
                            }
                        }
                        plateButton(t.t("clf.other"), ink: pal.ink3, back: pal.press, node: "form.clientOther") {
                            app.answerFormClient(.other)
                        }
                    }
                    .padding(.leading, 29)
                }
            }
            .padding(.horizontal, 15).padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .shotNode("form.client", text: Self.wayName(p.way))
        }
    }

    static func wayName(_ w: ClientBook.Hint.Way) -> String {
        switch w {
        case .phone: "phone"
        case .bound: "bound"
        case .name: "name"
        }
    }

    private func plateButton(_ title: String, ink: Color, back: Color, node: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(ink)
                .padding(.horizontal, 14).frame(height: 32)
                .background(back, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .shotNode(node)
    }

    /// Поле телефона и справа «Из Контактов» (К7, § 4.5): системный выбор контакта, без разрешения на книгу.
    private func phoneRow(_ placeholder: String, text: Binding<String>, slot: FormPickSlot, _ pal: Palette, _ t: Lexicon) -> some View {
        // Кнопка держится строки номера, когда под ним встаёт вопрос о стране.
        HStack(alignment: .top, spacing: 0) {
            FormTextField(placeholder: placeholder, text: text, kind: .phone(app.telBook))
            #if os(iOS)
            Button { pickSlot = slot; picking = true } label: {
                Text(t.t("clk.pick")).font(.system(size: 13, weight: .medium)).foregroundStyle(pal.brassInk)
                    .lineLimit(1).fixedSize()
                    .padding(.horizontal, 14).frame(height: 48).contentShape(Rectangle())
            }
            .buttonStyle(PressFade())
            .shotNode("form.pick." + slot.node)
            #endif
        }
    }

    /// Выбранный контакт — в поля имени и номера своего места; день рождения и мессенджеры ждут «Сохранить».
    private func takePicked(_ c: FoundContact) {
        guard let slot = pickSlot else { return }
        switch slot {
        case .client:
            app.pickForForm(c, name: { $0.contact = $1 }, phone: { $0.clientPhone = $1 })
        case .person(let i):
            app.pickForForm(c, name: { f, v in if i < f.persons.count { f.persons[i].name = v } },
                            phone: { f, v in if i < f.persons.count { f.persons[i].phone = v } })
        case .order:
            app.pickForForm(c, name: { $0.orderPerson = $1 }, phone: { $0.orderPhone = $1 })
        case .via:
            app.pickForForm(c, name: { $0.viaName = $1 }, phone: { $0.viaPhone = $1 })
        }
    }

    private func orgRow(_ f: EventForm, _ pal: Palette, _ t: Lexicon, group: String) -> some View {
        let org = f.orgId.flatMap { id in app.orgs.first { $0.id == id } }
        return Button { orgSheet = true } label: {
            HStack(spacing: 12) {
                Text(t.t("orgRole." + group)).font(.system(size: 16)).foregroundStyle(pal.ink)
                Spacer()
                Text(org?.name ?? t.t("form.pick")).font(.system(size: 16)).foregroundStyle(org == nil ? pal.ink6 : pal.ink)
                Icon("chevron", size: 16, line: 2).foregroundStyle(pal.ink6)
            }
            .padding(15).frame(minHeight: 52).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func guestsRow(_ f: EventForm, _ pal: Palette, _ t: Lexicon) -> some View {
        HStack {
            Text(t.t("form.guestsAria")).font(.system(size: 15)).foregroundStyle(pal.ink)
            Spacer()
            FormStepper(value: f.guests, onMinus: { edit { $0.fewerGuests() } }, onPlus: { edit { $0.moreGuests() } },
                        onType: { raw in edit { $0.typeGuests(raw) } }, clean: Guests.sanitize, editing: Guests.editingText)
        }
        .padding(.vertical, 13).padding(.horizontal, 15).frame(minHeight: 50)
    }

    // MARK: - Время

    private func timeBlock(_ f: EventForm, _ pal: Palette, _ t: Lexicon) -> some View {
        let dates = DateText(language: app.language)
        let clock = clockText
        let twelve = clock.is12
        return VStack(alignment: .leading, spacing: 0) {
            FormGroupLabel(text: t.t("form.time"))
            FormGroup {
                timeRow("form.start", t.t("form.start"), sub: startHint(f, t),
                        date: f.dayUnset ? t.t("form.pickDate") : dates.dMonShortYear(carrier(f.day)), time: clock.fmt(Double(f.start)),
                        openDate: picker == .startDate, openTime: picker == .startTime, lit: f.timeShifted, dateLit: f.dateShifted,
                        pickDate: { toggle(.startDate) }, pickTime: { toggle(.startTime) }, pal)
                if picker == .startDate {
                    FormDateGrid(selected: f.day, dates: dates, date: carrier, weekStart: app.weekStart) { d in
                        app.pickFormDay(d); picker = nil
                    }
                }
                if picker == .startTime {
                    FormTimeWheel(minute: f.start, step: app.settings.timeStep, twelveHour: twelve, language: app.language) { m in
                        edit { $0.setStart(minute: m) }
                    }
                    .padding(.horizontal, 10)
                }
                timeRow("form.end", t.t("form.end"), sub: durationText(f, t),
                        date: f.dayUnset ? t.t("form.pickDate") : dates.dMonShortYear(carrier(f.endDay)), time: clock.fmt(Double(f.start + f.duration)),
                        openDate: picker == .endDate, openTime: picker == .endTime,
                        pickDate: { toggle(.endDate) }, pickTime: { toggle(.endTime) }, pal)
                if picker == .endDate {
                    FormDateGrid(selected: f.endDay, range: f.day.ordinal...(f.day.ordinal + EventForm.maxDuration / 1440),
                                 dates: dates, date: carrier, weekStart: app.weekStart) { d in
                        app.setFormEnd(dayOffset: d.days(since: f.day), minuteOfDay: f.endMinuteOfDay); picker = nil
                    }
                }
                if picker == .endTime {
                    FormTimeWheel(minute: f.endMinuteOfDay, step: app.settings.timeStep, twelveHour: twelve, language: app.language) { m in
                        app.setFormEnd(dayOffset: f.endDayOffset, minuteOfDay: m)
                    }
                    .padding(.horizontal, 10)
                }
                repeatRows(f, pal, t)
            }
        }
    }

    private func timeRow(_ node: String, _ label: String, sub: String?, date: String, time: String,
                         openDate: Bool, openTime: Bool, lit: Bool = false, dateLit: Bool = false,
                         pickDate: @escaping () -> Void, pickTime: @escaping () -> Void,
                         _ pal: Palette) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 12) {
                Text(label).font(.system(size: 16)).foregroundStyle(pal.ink)
                Spacer()
                HStack(spacing: 6) {    // `.caps` веба: зазор 6
                    // Дату перенесло правило «Звёзд» за полночь (31.8, «А, с подсветкой») — подсвечена, как время при сдвиге.
                    FormCapsule(node: node + "Date", text: date, open: openDate, lit: dateLit, action: pickDate)
                    FormCapsule(node: node + "Val", text: time, open: openTime, lit: lit, action: pickTime)
                }
            }
            if let sub { Text(sub).font(.system(size: 11)).foregroundStyle(pal.ink6).multilineTextAlignment(.trailing) }
        }
        .padding(.vertical, 14).padding(.horizontal, 15).frame(minHeight: 52)
    }

    private func startHint(_ f: EventForm, _ t: Lexicon) -> String? {
        guard f.mode != .meet, !f.dayUnset else { return nil }
        guard let w = app.formLight(on: f.day, start: f.start, at: app.formAnchor(f)), !w.poor else { return t.t("day.noWindow") }
        return t.t(w.dawn ? "win.dawn" : "win.sunset") + " " + clockText.range(w.start, w.end)
    }

    /// «1,5 часа» и слово про полночь: конец числом меньше начала без пояснения не читается.
    private func durationText(_ f: EventForm, _ t: Lexicon) -> String {
        let m = f.duration, h = m / 60, mm = m % 60
        var s: String
        if h == 0 { s = t.t("dur.minutes", ["m": "\(mm)"]) }
        else if mm == 0 { s = t.t("dur.hours", ["h": "\(h)", "hourWord": t.word("unit.hour", h)]) }
        else { s = t.t("dur.hoursMins", ["h": "\(h)", "m": "\(mm)"]) }
        let off = f.endDayOffset
        if off > 0 {
            s += " · " + (off == 1 ? t.t("blk.nextDay") : t.t("when.inDays", ["n": t.count("unit.day", off)]))
        }
        return s
    }

    // MARK: - Повтор

    /// Строки повтора в группе времени (веб `#fRepRow`, `#fRepNRow`, `#fRepSum`). У карточки
    /// из группы строка остаётся, но это сведения, а не выбор — без капсулы.
    @ViewBuilder
    private func repeatRows(_ f: EventForm, _ pal: Palette, _ t: Lexicon) -> some View {
        let info = app.formRepeatInfo(f)
        if f.repeatEditable || info != nil {
            HStack(spacing: 12) {
                Text(t.t("rep.label")).font(.system(size: 16)).foregroundStyle(pal.ink)
                Spacer()
                if f.repeatEditable {
                    FormCapsule(node: "form.repVal", text: t.t("rep." + (f.repeatRule?.rawValue ?? "never")), open: repMenu) {
                        focus = false
                        withAnimation(.snappy(duration: 0.22)) { repMenu.toggle() }
                    }
                    .anchorPreference(key: RepeatAnchorKey.self, value: .bounds) { $0 }
                } else if let info {
                    Text(info).font(.system(size: 15)).foregroundStyle(pal.ink4).shotNode("form.repInfo", text: info)
                }
            }
            .padding(.vertical, 14).padding(.horizontal, 15).frame(minHeight: 52)
        }
        if f.repeatOn {
            HStack(spacing: 12) {
                Text(t.t("rep.count")).font(.system(size: 16)).foregroundStyle(pal.ink)
                Spacer()
                FormCapsule(node: "form.repN", text: t.count("unit.times", f.repeatCount), open: picker == .repeatCount) {
                    toggle(.repeatCount)
                }
            }
            .padding(.vertical, 14).padding(.horizontal, 15).frame(minHeight: 52)
            if picker == .repeatCount {
                Picker("", selection: Binding(get: { f.repeatCount }, set: { app.setFormRepeatCount($0) })) {
                    ForEach(Repeats.minCount...Repeats.maxCount, id: \.self) { Text(String($0)).tag($0) }
                }
                #if os(iOS)
                .pickerStyle(.wheel)
                #endif
                .frame(height: 140)
                .padding(.horizontal, 10)
            }
            if let sum = app.formRepeatSummary(f) {
                // `.f-hint.rep-sum`: 12 `--ink-6`, поле 11 · 15 · 13, строка 1,45.
                Text(sum).font(.system(size: 12)).foregroundStyle(pal.ink6).lineSpacing(12 * 0.45 - 2)
                    .padding(.top, 11).padding(.horizontal, 15).padding(.bottom, 13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .shotNode("form.repSum", text: sum)
            }
        }
    }

    /// Веер правила от капсулы: по её правому краю, под ней на 8; внизу экрана — над ней.
    @ViewBuilder
    private func repFan(_ anchor: Anchor<CGRect>?, _ f: EventForm, _ t: Lexicon) -> some View {
        if repMenu, let anchor {
            GeometryReader { geo in
                let r = geo[anchor]
                let h: CGFloat = 6 * 44 + 12
                let below = r.maxY + 8 + h <= geo.size.height - 12
                ZStack(alignment: .topTrailing) {
                    Color.clear.contentShape(Rectangle()).onTapGesture { repMenu = false }
                    RepeatFan(lexicon: t, current: f.repeatRule) { rule in
                        repMenu = false
                        app.setFormRepeat(rule)
                    }
                    .padding(.trailing, max(12, geo.size.width - r.maxX))
                    .padding(.top, below ? r.maxY + 8 : max(12, r.minY - 8 - h))
                    .transition(.scale(scale: 0.96, anchor: .topTrailing).combined(with: .opacity))
                }
            }
            .ignoresSafeArea()
        }
    }

    private func toggle(_ p: TimePicker) {
        focus = false
        stopWheel = nil
        withAnimation(.easeOut(duration: 0.34)) { picker = picker == p ? nil : p }
    }

    // MARK: - Заметки и заказ

    private func notesBlock(_ f: EventForm, _ pal: Palette, _ t: Lexicon) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            FormGroupLabel(text: t.t("card.notes"))
            FormGroup {
                TextField("", text: text(\.notes), prompt: Text(t.t("form.notesPh")).foregroundStyle(pal.ink8), axis: .vertical)
                    .font(.system(size: 16)).foregroundStyle(pal.ink).lineSpacing(3)
                    .lineLimit(2...12)
                    .padding(15).frame(minHeight: 92, alignment: .topLeading)
                if f.repeatOn { repToggle(.notes, f, t) }
                // Список техники ведёт сам фотограф — каталога не навязываем (веб `#fKitRow`).
                FormKitRow(app: app, form: f, sheet: $kitSheet)
                if f.repeatOn { repToggle(.kit, f, t) }
                musicRows(f, pal, t)
            }
        }
    }

    private func orderBlock(_ f: EventForm, _ pal: Palette, _ t: Lexicon) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            FormGroupLabel(text: t.t("form.order"))
            FormGroup(node: "form.order") {
                // Задание и модели — `textarea` веба, как заметки: от 92 pt (`.group textarea`).
                area(t.t("form.briefPh"), \.brief, pal)
                if f.shows(.models) { area(t.t("form.modelsPh"), \.models, pal) }
                if f.repeatOn { repToggle(.brief, f, t) }
                FormDocs(app: app, form: f)
                if f.repeatOn { repToggle(.docs, f, t) }
            }
        }
    }

    private func area(_ placeholder: String, _ key: WritableKeyPath<EventForm, String>, _ pal: Palette) -> some View {
        TextField("", text: text(key), prompt: Text(placeholder).foregroundStyle(pal.ink8), axis: .vertical)
            .font(.system(size: 16)).foregroundStyle(pal.ink).lineSpacing(3)
            .lineLimit(2...12)
            .padding(15).frame(minHeight: 92, alignment: .topLeading)
    }

    /// Строка «Плейлист» (`#fMusicRow`): тумблер включает первый плейлист библиотеки, капсула с именем
    /// открывает барабан (`#fMusicPick`). Строки нет, пока библиотека пуста: выбирать не из чего, а пустая
    /// строка — обещание работы, которой нет. Вопрос «Повторять плейлист» — тоже только при непустой библиотеке.
    @ViewBuilder
    private func musicRows(_ f: EventForm, _ pal: Palette, _ t: Lexicon) -> some View {
        let list = app.playlists
        if f.playlistRowShown(in: list) {
            let on = f.playlistOn(in: list)
            HStack(spacing: 12) {
                Text(t.t("form.playlist")).font(.system(size: 16)).foregroundStyle(pal.ink)
                Spacer(minLength: 8)
                HStack(spacing: 6) {    // `.caps` веба: зазор 6
                    if on {
                        FormCapsule(node: "form.musicVal", text: f.playlist, open: picker == .playlist, maxWidth: 190) { toggle(.playlist) }
                    }
                    Toggle("", isOn: Binding(get: { on }, set: { _ in
                        if on, picker == .playlist { withAnimation(.easeOut(duration: 0.34)) { picker = nil } }
                        app.toggleFormPlaylist()
                    }))
                    .labelsHidden().tint(pal.brass)
                    .frame(height: 31)       // `.toggle` веба — 31; переключатель iOS 26 — 28
                    .accessibilityLabel(t.t("form.playlist"))
                    .shotNode("form.musicToggle", text: on ? "on" : "off")
                }
            }
            .padding(.vertical, 14).padding(.horizontal, 15).frame(minHeight: 52)      // `.row`: 14 + тумблер 31 + 14 = 59
            .shotNode("form.music")
            .id("music")   // `-LPShotFormScroll music`
            if on, picker == .playlist {
                Picker("", selection: Binding(get: { list.firstIndex { $0.name == f.playlist } ?? 0 },
                                              set: { app.pickFormPlaylist(at: $0) })) {
                    ForEach(list.indices, id: \.self) { Text(list[$0].name).tag($0) }
                }
                #if os(iOS)
                .pickerStyle(.wheel)
                #endif
                .frame(height: 140)
                .padding(.horizontal, 10)
            }
            if f.repeatOn { repToggle(.playlist, f, t) }
        }
    }

    private func repToggle(_ b: RepeatBlock, _ f: EventForm, _ t: Lexicon) -> some View {
        FormToggleRow(node: "form.rep." + b.rawValue, label: t.t("rep." + b.rawValue), on: f.repeatBlocks.contains(b)) { v in
            app.setFormRepeat(block: b, on: v)
        }
    }

    /// «Удалить» (`.danger`): во всю ширину, отступ 26, поле 15, 15 `--terra-2`, без подложки.
    private func deleteButton(_ f: EventForm, _ pal: Palette, _ t: Lexicon) -> some View {
        Button { app.deleteFormRecord() } label: {
            Text(t.t("card.delShoot")).font(.system(size: 15)).foregroundStyle(pal.terra2)
                .frame(maxWidth: .infinity).padding(15).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 26)
        .shotNode("form.delete")
    }

    // MARK: - Связки

    private var clockText: ClockText {
        ClockText(language: app.language, preference: ClockPreference(rawValue: app.settings.clock.rawValue) ?? .auto)
    }

    /// День на местную полночь — словарю дат нужен момент.
    private func carrier(_ d: CivilDate) -> Date {
        var c = DateComponents()
        (c.year, c.month, c.day, c.hour) = (d.year, d.month, d.day, 12)
        return Calendar(identifier: .gregorian).date(from: c) ?? Date()
    }

    /// Правка формы: любое поле ведёт к черновику через 600 мс.
    private func edit(_ change: (inout EventForm) -> Void) {
        guard var f = app.form else { return }
        change(&f)
        app.form = f
        app.formChanged()
    }

    private func text(_ kp: WritableKeyPath<EventForm, String>) -> Binding<String> {
        Binding(get: { app.form?[keyPath: kp] ?? "" }, set: { v in edit { $0[keyPath: kp] = v } })
    }

    /// Телефон разбивается на разряды на ходу; записанный раньше с «8» стоит в поле тоже с кодом страны.
    private func phone(_ kp: WritableKeyPath<EventForm, String>) -> Binding<String> {
        Binding(get: { TelFormat.card(app.form?[keyPath: kp] ?? "", country: app.telCountry) }, set: { v in
            let shown = TelFormat.card(v, country: app.telCountry)
            edit { $0[keyPath: kp] = shown }
        })
    }

    private func person(_ i: Int, name: Bool, phone isPhone: Bool = false) -> Binding<String> {
        Binding(get: {
            guard let p = app.form?.persons, i < p.count else { return "" }
            return isPhone ? TelFormat.card(p[i].phone, country: app.telCountry) : p[i].name
        }, set: { v in
            edit { f in
                guard i < f.persons.count else { return }
                if isPhone {
                    f.persons[i].phone = TelFormat.card(v, country: app.telCountry)
                } else {
                    f.persons[i].name = v
                }
            }
        })
    }
}

/// Выбор организации: существующие и «новая» строкой. Организация — отдельная
/// запись с постоянным ключом (`docs/12`). Заведённая здесь остаётся в листе, чтобы
/// можно было «Открыть карточку» и дозаполнить реквизиты, не уходя из формы (слово
/// Алексея 4-3, итерация 28): быстрый ввод остаётся лёгким, а дозаполнить — рядом.
struct OrgPickSheet: View {
    @Bindable var app: AppModel
    @State private var name = ""
    @State private var cardOpen = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let pal = Palette(scheme)
        let t = app.lexicon
        ScrollView {
            VStack(spacing: 10) {
                FormGroup {
                    ForEach(app.orgs) { o in
                        Button { choose(o) } label: {
                            HStack {
                                Text(app.orgTitle(o)).font(.system(size: 16)).foregroundStyle(pal.ink)
                                Spacer()
                                if o.id == app.form?.orgId { Icon("check", size: 18, line: 2).foregroundStyle(pal.brass) }
                            }
                            .padding(15).frame(minHeight: 52).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    HStack {
                        TextField("", text: $name, prompt: Text(t.t("form.clientName")).foregroundStyle(pal.ink8))
                            .font(.system(size: 16)).foregroundStyle(pal.ink)
                            .submitLabel(.done).onSubmit(addNew)
                        if !name.trimmingCharacters(in: .whitespaces).isEmpty {
                            Button(action: addNew) { Icon("plus", size: 20, line: 2).foregroundStyle(pal.brass) }.buttonStyle(.plain)
                        }
                    }
                    .padding(15).frame(minHeight: 52)
                }
                if app.form?.orgId != nil {
                    Button { app.org.docKind = nil; cardOpen = true } label: {
                        Text(t.t("org.openCard")).font(.system(size: 15, weight: .medium)).foregroundStyle(pal.brassInk)
                            .frame(maxWidth: .infinity).frame(height: 48)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(pal.sheet))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).shotNode("pick.openCard", text: t.t("org.openCard"))
                    Button(t.t("form.change")) { app.setFormOrg(nil); dismiss() }
                        .font(.system(size: 14)).foregroundStyle(pal.ink4)
                }
            }
            .padding(24)
        }
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $cardOpen, onDismiss: { if let id = app.form?.orgId { app.settleOrg(id) } }) {
            if let id = app.form?.orgId {
                OrgCardScreen(app: app, id: id, backTitle: t.t("nav.back"), canOpenShoot: false) { cardOpen = false }
            }
        }
    }

    private func choose(_ o: Org) { app.setFormOrg(o); dismiss() }

    /// Новая организация — только имя; выбирается сразу, лист остаётся с кнопкой «Открыть карточку».
    private func addNew() {
        let v = name.trimmingCharacters(in: .whitespaces)
        guard !v.isEmpty else { return }
        app.setFormOrg(app.addOrg(name: v))
        name = ""
    }
}

/// Место формы, куда ложится контакт «Из Контактов»: клиент, человек пары/семьи, контакт заказчика.
enum FormPickSlot: Hashable {
    case client, person(Int), order, via

    var node: String {
        switch self {
        case .via: "via"
        case .client: "client"
        case .person(let i): "p\(i)"
        case .order: "order"
        }
    }
}

/// Всплывашка о времени съёмки (шаг 30д): системное окно, как у других вопросов приложения.
private struct FormTimeAlert: ViewModifier {
    @Bindable var app: AppModel

    func body(content: Content) -> some View {
        let ask = app.formTimeAsk
        let words = ask.map(app.formTimeAskWords)
        content.alert(words?.title ?? "", isPresented: Binding(get: { app.formTimeAsk != nil },
                                                               set: { if !$0 { app.formTimeAsk = nil } })) {
            if let ask, let words {
                Button(words.move) { app.answerFormTime(ask, move: true) }
                Button(words.keep, role: .cancel) { app.answerFormTime(ask, move: false) }
            }
        } message: {
            Text(words?.question ?? "")
        }
    }
}
