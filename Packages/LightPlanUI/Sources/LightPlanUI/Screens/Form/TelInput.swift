import SwiftUI
import LightPlanDomain
#if os(iOS)
import UIKit
#endif

extension TelCountry {
    /// Флажок страны: две буквы её кода ISO знаками флага.
    var flag: String {
        String(String.UnicodeScalarView(iso.unicodeScalars.compactMap { Unicode.Scalar(0x1F1E6 + $0.value - 65) }))
    }

    /// Порядок барабана: сперва своя, за ней частые, дальше по алфавиту языка приложения.
    static func wheel(first: TelCountry, language: String) -> [(country: TelCountry, name: String)] {
        let loc = Locale(identifier: language)
        let named = { (c: TelCountry) in (country: c, name: loc.localizedString(forRegionCode: c.iso) ?? c.iso) }
        let often = [first] + web.filter { $0 != first }
        let rest = all.filter { !often.contains($0) }.map(named).sorted { $0.name.compare($1.name, locale: loc) == .orderedAscending }
        return often.map(named) + rest
    }
}

/// Телефон в формах: сначала страна, потом номер (Алексей 30.12: «форму классическую… первая цифра кода с флажком
/// прокручивается»). Под строкой — вопрос о стране, если номер выбранной не подходит.
struct TelInput: View {
    let placeholder: String
    @Binding var text: String
    let book: TelBook
    @State private var box: TelBox
    @State private var typing = false

    init(placeholder: String, text: Binding<String>, book: TelBook) {
        self.placeholder = placeholder
        _text = text
        self.book = book
        _box = State(initialValue: TelBox(stored: text.wrappedValue, home: book.country))
    }

    var body: some View {
        let e = box.entry
        VStack(alignment: .leading, spacing: 0) {
            TelLine(placeholder: placeholder, box: box, book: book, focus: $typing)
                .padding(.leading, 9).padding(.trailing, 15)
                .frame(height: 48)
            // Пока набирают, короткий номер — ещё не ошибка.
            if e.unfit || (!typing && !box.wheel && !e.complete && !e.fitting.isEmpty) {
                TelAsk(entry: e, book: book) { c in box.change { $0.pick(c) } }
                    .padding(.horizontal, 15).padding(.bottom, 12)
            }
        }
        .onChange(of: text, initial: true) { _, _ in follow() }
        .onChange(of: book.country) { _, _ in follow() }
        #if os(iOS)
        .onChange(of: e.unfit) { _, on in if on { box.numberField?.revealInScroll(below: 96, after: 0.1) } }
        #endif
    }

    private func follow() {
        box.write = { [$text] e in $text.wrappedValue = e.stored; return $text.wrappedValue }
        box.sync(text, home: book.country)
    }
}

/// Строка «флажок, код — номер». Нажатие на код открывает барабан стран на месте клавиатуры.
struct TelLine: View {
    let placeholder: String
    let box: TelBox
    let book: TelBook
    var focus: Binding<Bool>?
    @State private var finding = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let pal = Palette(scheme), c = box.entry.country
        HStack(spacing: 10) {
            Button { tap() } label: {
                HStack(spacing: 5) {
                    Text(c.flag).font(.system(size: 17))
                    Text("+" + c.cc).font(.system(size: 16).monospacedDigit())
                    Icon("chevron", size: 12, line: 2.2).rotationEffect(.degrees(box.wheel ? -90 : 90))
                }
                .foregroundStyle(box.wheel ? pal.brassInk : pal.ink)
                .fixedSize()
                .padding(.horizontal, 10).frame(height: 34)
                .background(box.wheel ? Color(hex: 0xE2A44C, alpha: 0.16) : pal.field, in: Capsule())
                .frame(height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(book.lexicon.t("tel.ccT"))
            .accessibilityValue("+" + c.cc + " " + (Locale(identifier: book.lexicon.code).localizedString(forRegionCode: c.iso) ?? c.iso))
            .shotNode("tel.code", text: "+" + c.cc)
            #if os(iOS)
            .background { TelWheelHost(box: box, book: book, dark: scheme == .dark) { finding = true } }
            #endif
            TelField(placeholder: placeholder, box: box, pal: pal, focus: focus)
        }
        .sheet(isPresented: $finding) {
            CountrySheet(book: book, current: c) { c in box.change { $0.pick(c) } }
        }
    }

    private func tap() {
        #if os(iOS)
        box.openWheel()
        #else
        finding = true
        #endif
    }
}

/// «Номер не похож на местный. Чей он?» и страны, которым он подошёл бы.
struct TelAsk: View {
    let entry: TelEntry
    let book: TelBook
    /// Слова над странами: `tel.ccAsk` или «нужен мобильный».
    var says = "tel.ccAsk"
    let pick: (TelCountry) -> Void
    @State private var finding = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let pal = Palette(scheme), t = book.lexicon, loc = Locale(identifier: book.lexicon.code)
        VStack(alignment: .leading, spacing: 8) {
            Text(t.t(says)).font(.system(size: 13)).foregroundStyle(pal.ink4)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(entry.fitting.prefix(3), id: \.iso) { c in
                        chip(c.flag + " " + (loc.localizedString(forRegionCode: c.iso) ?? c.iso) + " +" + c.cc, pal) { pick(c) }
                    }
                    chip(t.t("tel.ccT") + "…", pal) { finding = true }
                }
            }
        }
        .shotNode("tel.ask", text: t.t(says))
        .sheet(isPresented: $finding) { CountrySheet(book: book, current: entry.country, choose: pick) }
    }

    private func chip(_ s: String, _ pal: Palette, _ act: @escaping () -> Void) -> some View {
        Button(s, action: act)
            .font(.system(size: 13)).foregroundStyle(pal.ink3).lineLimit(1)
            .padding(.vertical, 10).padding(.horizontal, 15)
            .background(pal.press, in: Capsule())
            .buttonStyle(.plain)
    }
}

#if os(iOS)
extension UIView {
    /// Показать строку и `below` точек под ней: за своими полями ввода система прокручивает сама, за барабаном
    /// и вопросом о стране — нет.
    func revealInScroll(below: CGFloat, after: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + after) { [weak self] in
            guard let self, self.isFirstResponder else { return }
            var v = self.superview
            while let s = v, !(s is UIScrollView) { v = s.superview }
            guard let scroll = v as? UIScrollView else { return }
            var r = self.convert(self.bounds, to: scroll)
            r.size.height += below
            scroll.scrollRectToVisible(r, animated: true)
        }
    }
}

/// Невидимый хозяин барабана: пока он в фокусе, вместо клавиатуры стоит барабан стран. Клавиатура и барабан вместе не открыты.
private struct TelWheelHost: UIViewRepresentable {
    let box: TelBox
    let book: TelBook
    let dark: Bool
    let find: () -> Void

    func makeUIView(context: Context) -> TelWheelView {
        let v = TelWheelView()
        v.isUserInteractionEnabled = false
        return v
    }

    func updateUIView(_ v: TelWheelView, context: Context) {
        v.box = box
        v.book = book
        v.find = find
        v.style = dark ? .dark : .light
        box.wheelHost = v
    }
}

final class TelWheelView: UIView, UIPickerViewDataSource, UIPickerViewDelegate {
    var box: TelBox?
    var book: TelBook?
    var find: () -> Void = {}
    var style = UIUserInterfaceStyle.unspecified
    private(set) var rows: [(country: TelCountry, name: String)] = []
    private lazy var picker: UIPickerView = {
        let p = UIPickerView()
        p.dataSource = self
        p.delegate = self
        return p
    }()
    private lazy var bar: UIToolbar = {
        let b = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        let search = UIBarButtonItem(image: UIImage(systemName: "magnifyingglass"), primaryAction: nil)
        search.target = self
        search.action = #selector(search(_:))
        search.accessibilityLabel = book?.lexicon.t("tel.ccFind")
        let done = UIBarButtonItem(title: book?.lexicon.t("pick.done"), style: .plain, target: self, action: #selector(close(_:)))
        b.items = [search, .flexibleSpace(), done]
        b.sizeToFit()
        return b
    }()

    override var canBecomeFirstResponder: Bool { book != nil }
    override var inputView: UIView? { picker }
    override var inputAccessoryView: UIView? { bar }

    override func becomeFirstResponder() -> Bool {
        guard let book, let box else { return false }
        // Порядок строк держится, пока барабан открыт: иначе ряды сдвигались бы под пальцем.
        rows = TelCountry.wheel(first: book.country, language: book.lexicon.code)
        picker.overrideUserInterfaceStyle = style
        bar.overrideUserInterfaceStyle = style
        picker.reloadAllComponents()
        picker.selectRow(rows.firstIndex { $0.country == box.entry.country } ?? 0, inComponent: 0, animated: false)
        let ok = super.becomeFirstResponder()
        box.wheel = ok
        if ok { revealInScroll(below: 16, after: 0.35) }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { box?.wheel = false }
        return ok
    }

    @objc private func search(_ sender: Any) {
        _ = resignFirstResponder()
        find()
    }

    @objc private func close(_ sender: Any) { box?.closeWheel() }

    func numberOfComponents(in pickerView: UIPickerView) -> Int { 1 }
    func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int { rows.count }
    func pickerView(_ pickerView: UIPickerView, rowHeightForComponent component: Int) -> CGFloat { 36 }

    func pickerView(_ pickerView: UIPickerView, viewForRow row: Int, forComponent component: Int, reusing view: UIView?) -> UIView {
        let v = (view as? TelWheelRow) ?? TelWheelRow()
        v.show(rows[row].country, rows[row].name)
        return v
    }

    func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
        let c = rows[row].country
        guard c != box?.entry.country else { return }
        box?.change { $0.pick(c) }
    }
}

/// Строка барабана: флажок, код, название.
private final class TelWheelRow: UIView {
    private let flag = UILabel(), code = UILabel(), name = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        flag.font = .systemFont(ofSize: 24)
        code.font = .monospacedDigitSystemFont(ofSize: 20, weight: .medium)
        name.font = .systemFont(ofSize: 18)
        name.lineBreakMode = .byTruncatingTail
        for l in [code, name] { l.textColor = .label }
        for l in [flag, code, name] { addSubview(l) }
        isAccessibilityElement = true
    }
    required init?(coder: NSCoder) { nil }

    func show(_ c: TelCountry, _ n: String) {
        flag.text = c.flag
        code.text = "+" + c.cc
        name.text = n
        accessibilityLabel = n + " +" + c.cc
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = bounds.height, x = max(16, (bounds.width - 320) / 2)
        flag.frame = CGRect(x: x, y: 0, width: 36, height: h)
        code.frame = CGRect(x: x + 46, y: 0, width: 66, height: h)
        name.frame = CGRect(x: x + 118, y: 0, width: max(0, bounds.width - x - 118 - 12), height: h)
    }
}
#endif
