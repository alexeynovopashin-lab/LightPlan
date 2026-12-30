import SwiftUI
import LightPlanDomain
#if os(iOS)
import UIKit
#endif

/// «Мой телефон», «ID приложения» и «Прежние ID» в главе «Профиль» (веб `#setOvProfile`,
/// итерация 23). Номер хранится целиком, международной записью; в поле стоит
/// только национальная часть, код страны — блоком слева. ID — от мобильного номера.
struct ProfilePhoneSection: View {
    @Bindable var app: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @State private var focused = false
    @State private var copied = false

    var body: some View {
        let pal = Palette(scheme)
        let t = app.lexicon
        SecLabel(text: t.t("set.myPhone"))
        MyPhoneField(app: app, focused: $focused)
        .padding(.vertical, 8).padding(.horizontal, 10)
        .background(Palette(scheme).sheet, in: Capsule())
        .padding(.horizontal, 24).padding(.vertical, 8)
        .onChange(of: focused) { _, on in if !on { app.commitMyPhone(leaving: false) } }
        .onChange(of: phase) { _, _ in app.commitMyPhone(leaving: false) }
        .onDisappear { app.commitMyPhone() }

        MyPhoneCountryAsk(app: app, sheet: false)
            .padding(.horizontal, 24)

        SecLabel(text: t.t("set.appId"))
        Button(action: copy) {
            SetItemRow(icon: nil, title: copied ? t.t("set.appIdCopied") : idTitle(t), value: "", chevron: false)
        }
        .buttonStyle(.plain)
        SetNote(text: t.t("set.appIdNote"))

        let was = app.myPreviousIds
        if !was.isEmpty {
            SecLabel(text: t.t("set.appIdWas"))
            ForEach(was, id: \.self) { e in
                SetItemRow(icon: nil, title: e.was, value: date(e.at), chevron: false)
            }
            SetNote(text: t.t("set.appIdWasNote"))
        }
    }

    private func idTitle(_ t: Lexicon) -> String {
        app.myAppId.isEmpty ? t.t("set.appIdNone") : app.myAppId
    }

    private func copy() {
        guard !app.myAppId.isEmpty else { focused = true; return }
        #if os(iOS)
        UIPasteboard.general.string = app.myAppId
        #endif
        copied = true
        Task { try? await Task.sleep(for: .seconds(1.6)); copied = false }
    }

    private func date(_ iso: String) -> String {
        guard let d = ISO8601DateFormatter().date(from: iso) else { return "" }
        return DateText(language: app.language).dMonShortYear(d)
    }
}

/// Поле своего номера: слева флажок и код, справа номер. Одно на «Профиль» и лист «Ваш номер».
struct MyPhoneField: View {
    @Bindable var app: AppModel
    var focused: Binding<Bool>
    @State private var box: TelBox

    init(app: AppModel, focused: Binding<Bool>) {
        self.app = app
        self.focused = focused
        _box = State(initialValue: TelBox(stored: app.myPhone, home: app.telCountry))
    }

    var body: some View {
        let c = box.entry.country
        TelLine(placeholder: TelFormat.nationalFormatted(c.example, country: c), box: box, book: app.telBook, focus: focused)
            .onChange(of: app.myPhone, initial: true) { _, _ in follow() }
            .onChange(of: app.telCountry) { _, _ in follow() }
            #if os(iOS)
            // Подсказка под полем не должна остаться за клавиатурой.
            .onChange(of: MyPhoneCountryAsk.speaks(app)) { _, on in if on { box.numberField?.revealInScroll(below: 110, after: 0.1) } }
            #endif
    }

    private func follow() {
        box.write = { [app] e in app.takeMyNumber(e); return app.myPhone }
        box.sync(app.myPhone, home: app.telCountry)
    }
}

/// Номер не подходит выбранной стране: молчать нельзя — спрашиваем. Набран целиком, но не мобильный — говорим:
/// своим номером он не станет. `sheet` — лист «Ваш номер», иначе «Профиль».
struct MyPhoneCountryAsk: View {
    @Bindable var app: AppModel
    let sheet: Bool
    @Environment(\.colorScheme) private var scheme

    private static func entry(_ app: AppModel) -> TelEntry { TelEntry(stored: app.myPhone, home: app.telCountry) }
    private static func whole(_ app: AppModel) -> Bool { TelFormat.isComplete(app.myPhone, country: app.telCountry) }

    /// Под полем есть что сказать.
    static func speaks(_ app: AppModel) -> Bool {
        guard !app.myPhone.isEmpty, !app.hasPlannerPhone else { return false }
        let e = entry(app)
        return e.unfit || whole(app) || !e.fitting.isEmpty
    }

    var body: some View {
        let t = app.lexicon
        let e = Self.entry(app), whole = Self.whole(app)
        if e.unfit || (Self.speaks(app) && !e.fitting.isEmpty) {
            // Городской своей страны — не «чужой номер»: сначала говорим, что нужен мобильный.
            TelAsk(entry: e, book: app.telBook, says: whole ? "set.appIdNotMobile" : "tel.ccAsk") { c in
                app.pickTelCountry(c)
                // Лист фиксирует номер сам, на «Готово»: крестик не должен оставить смену в цепочке прежних ID.
                if !sheet { app.commitMyPhone(leaving: false) }
            }
        } else if Self.speaks(app) {
            Text(t.t("set.appIdNotMobile")).font(.system(size: 13)).foregroundStyle(Palette(scheme).ink4)
                .shotNode("phone.notMobile", text: t.t("set.appIdNotMobile"))
        }
    }
}

/// «Код страны»: все страны мира (30ж.2), названия на языке приложения по алфавиту этого языка, выбранная — первой.
/// Поиск по названию (без регистра и точек над «ё»), по английскому названию, по +коду и ISO;
/// выбор оставляет набранные цифры и переразбивает их.
struct CountrySheet: View {
    let book: TelBook
    let current: TelCountry
    let choose: (TelCountry) -> Void
    @State private var query = ""
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let pal = Palette(scheme)
        let t = book.lexicon
        let rows = Self.rows(query: query, language: t.code, current: current)
        ScrollView {
            LazyVStack(spacing: 0) {
                Text(t.t("tel.ccT")).font(webFont(19, 650)).foregroundStyle(pal.ink).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 12)
                TextField("", text: $query, prompt: Text(t.t("tel.ccFind")).foregroundStyle(pal.ink8))
                    .font(.system(size: 16)).foregroundStyle(pal.ink)
                    .autocorrectionDisabled()   // подсказка автокоррекции ложилась на первую строку списка (кадр 30ж.2)
                    .padding(.vertical, 12).padding(.horizontal, 18).background(pal.field, in: Capsule())
                ForEach(rows, id: \.0.iso) { c, name in
                    Button { choose(c); dismiss() } label: {
                        HStack {
                            Text(c.flag)
                            Text(name).font(.system(size: 16)).foregroundStyle(pal.ink)
                            Spacer()
                            Text("+" + c.cc).font(.system(size: 15).monospacedDigit()).foregroundStyle(pal.ink4)
                            if c == current { Icon("check", size: 18, line: 2).foregroundStyle(pal.brassInk) }
                        }
                        .padding(.vertical, 12).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(24)
        }
        .presentationDetents([.large])
    }

    /// Строки листа: (страна, название). Пустой поиск — выбранная страна первой, остальные по алфавиту языка.
    static func rows(query: String, language: String, current: TelCountry) -> [(TelCountry, String)] {
        let loc = Locale(identifier: language), en = Locale(identifier: "en")
        let q = query.trimmingCharacters(in: .whitespaces)
        let code = q.hasPrefix("+") ? String(q.dropFirst()) : q
        let fold: (String) -> String = { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: loc) }
        let fq = fold(q)
        let all = TelCountry.all.map { ($0, loc.localizedString(forRegionCode: $0.iso) ?? $0.iso) }
        let hit = q.isEmpty ? all : all.filter { c, name in
            fold(name).contains(fq) || fold(en.localizedString(forRegionCode: c.iso) ?? "").contains(fq)
                || (!code.isEmpty && TelFormat.digits(code) == code && c.cc.hasPrefix(code)) || c.iso.lowercased() == q.lowercased()
        }
        let sorted = hit.sorted { $0.1.compare($1.1, locale: loc) == .orderedAscending }
        guard q.isEmpty, let i = sorted.firstIndex(where: { $0.0 == current }) else { return sorted }
        return [sorted[i]] + sorted.prefix(i) + sorted.dropFirst(i + 1)
    }
}
