import SwiftUI
import LightPlanDomain
#if os(iOS)
import UIKit
#endif

/// Правка номера: что вышло после клавиши и где курсор. Отдельно от поля — проверяется без экрана.
enum TelEdit {
    /// `range` — в единицах UTF-16, как отдаёт система. `tidy` раскладывает набранное по образцу страны.
    static func apply(_ text: String, _ range: NSRange, _ insert: String, tidy: (String) -> String) -> (text: String, caret: Int) {
        let was = text as NSString
        var range = range
        // Стирают пробел или дефис, который поставило поле, — уходит цифра перед ним, иначе знак вернулся бы сразу.
        if insert.isEmpty, range.length == 1, !isDigit(was.substring(with: range)) {
            var i = range.location - 1
            while i >= 0, !isDigit(was.substring(with: NSRange(location: i, length: 1))) { i -= 1 }
            if i >= 0 { range = NSRange(location: i, length: NSMaxRange(range) - i) }
        }
        let tail = was.substring(from: NSMaxRange(range)).filter(isDigit).count
        let now = tidy(was.replacingCharacters(in: range, with: insert))
        // Курсор держится за цифры справа от него: код страны и разделители прибавляются слева.
        var left = tail, caret = (now as NSString).length
        while left > 0, caret > 0 {
            caret -= 1
            if isDigit((now as NSString).substring(with: NSRange(location: caret, length: 1))) { left -= 1 }
        }
        return (now, caret)
    }

    private static func isDigit(_ s: String) -> Bool { s.count == 1 && s.allSatisfy(isDigit) }
    private static func isDigit(_ c: Character) -> Bool { c.isASCII && c.isNumber }
}

/// Своя страна фотографа и слова для полей телефона.
struct TelBook {
    let country: TelCountry
    let lexicon: Lexicon
}

/// Номер в поле: набранное (`TelEntry`), куда его записать и кто сейчас открыт — цифры или барабан стран.
@MainActor @Observable final class TelBox {
    private(set) var entry: TelEntry
    /// Барабан стран на экране вместо клавиатуры.
    var wheel = false
    @ObservationIgnored private var seen: String
    @ObservationIgnored var write: (TelEntry) -> String = { $0.stored }
    #if os(iOS)
    @ObservationIgnored weak var numberField: UITextField?
    @ObservationIgnored weak var wheelHost: UIView?
    #endif

    init(stored: String, home: TelCountry) {
        entry = TelEntry(stored: stored, home: home)
        seen = stored
    }

    /// Номер сменили не здесь («Из Контактов», крестик) или у пустого поля сменилась своя страна.
    func sync(_ stored: String, home: TelCountry) {
        guard stored != seen || (stored.isEmpty && !entry.pending && home != entry.home) else { return }
        entry = TelEntry(stored: stored, home: home)
        seen = stored
    }

    func change(_ body: (inout TelEntry) -> Void) {
        var e = entry
        body(&e)
        entry = e
        seen = write(e)
    }

    /// Клавиша или вставка; `range` — в единицах UTF-16, как отдаёт система. Возвращает место курсора.
    func key(_ range: NSRange, _ insert: String) -> Int {
        let was = entry.shown as NSString, end = NSMaxRange(range) == was.length
        if range.location == 0, end, range.length > 0 || was.length == 0, !insert.isEmpty {
            // Пустое поле дописываем: в нём уже могла исчезнуть лишняя «8».
            change { if was.length == 0 { $0.append(insert) } else { $0.type(insert) } }
        } else if end, range.length == 0 {
            change { $0.append(insert) }
        } else if end, range.length == 1, insert.isEmpty {
            change { $0.backspace() }
        } else {
            return TelEdit.apply(entry.shown, range, insert) { now in
                change { $0.put(now) }
                return entry.shown
            }.caret
        }
        return (entry.shown as NSString).length
    }

    /// Система вписала текст сама.
    func wrote(_ now: String) {
        let was = entry.shown
        guard now != was else { return }
        change { if now.hasPrefix(was) { $0.append(String(now.dropFirst(was.count))) } else { $0.type(now) } }
    }

    func openWheel() {
        #if os(iOS)
        if wheel { wheelHost?.resignFirstResponder() } else { wheelHost?.becomeFirstResponder() }
        #endif
    }

    func closeWheel() {
        #if os(iOS)
        // Номера ещё нет — сразу к цифрам.
        if entry.shown.isEmpty, let f = numberField { f.becomeFirstResponder() } else { wheelHost?.resignFirstResponder() }
        #endif
    }
}

/// Цифры номера. Своё поле, а не `TextField`: тот переписывает текст с опозданием, и при быстром наборе (и автозаполнении,
/// которое отдаёт номер по цифре) поздняя разбивка стирала уже набранные цифры — из «89005550123» оставалось «8 900 5»
/// (симулятор, 30.12). Здесь каждая клавиша раскладывается до того, как придёт следующая.
struct TelField: View {
    let placeholder: String
    let box: TelBox
    let pal: Palette
    /// Фокус в обе стороны: `@FocusState` поле UIKit не водит.
    var focus: Binding<Bool>?

    var body: some View {
        #if os(iOS)
        TelFieldHost(placeholder: placeholder, shown: box.entry.shown, box: box, ink: UIColor(pal.ink), hint: UIColor(pal.ink8), focus: focus)
        #else
        TextField("", text: Binding(get: { box.entry.shown }, set: { box.wrote($0) }), prompt: Text(placeholder).foregroundStyle(pal.ink8))
        #endif
    }
}

#if os(iOS)
private struct TelFieldHost: UIViewRepresentable {
    let placeholder: String
    let shown: String
    let box: TelBox
    let ink: UIColor
    let hint: UIColor
    let focus: Binding<Bool>?

    func makeCoordinator() -> Coordinator { Coordinator(box, focus) }

    func makeUIView(context: Context) -> UITextField {
        let f = UITextField()
        f.font = .monospacedDigitSystemFont(ofSize: 16, weight: .regular)
        f.borderStyle = .none
        f.keyboardType = .phonePad
        f.textContentType = .telephoneNumber
        f.autocorrectionType = .no
        f.delegate = context.coordinator
        f.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        box.numberField = f
        return f
    }

    func updateUIView(_ f: UITextField, context: Context) {
        context.coordinator.box = box
        context.coordinator.focus = focus
        box.numberField = f
        f.textColor = ink
        f.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: hint])
        if f.text != box.entry.shown { f.text = box.entry.shown }
        // Следующим тактом: лист может ещё не встать в окно, а смена фокуса пишет в состояние.
        if let focus, focus.wrappedValue != f.isFirstResponder {
            DispatchQueue.main.async {
                if focus.wrappedValue, !f.isFirstResponder { f.becomeFirstResponder() }
                if !focus.wrappedValue, f.isFirstResponder { f.resignFirstResponder() }
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView f: UITextField, context: Context) -> CGSize? {
        let own = f.intrinsicContentSize
        guard let w = proposal.width, w.isFinite else { return own }
        return CGSize(width: w, height: own.height)
    }

    @MainActor final class Coordinator: NSObject, UITextFieldDelegate {
        var box: TelBox
        var focus: Binding<Bool>?
        init(_ box: TelBox, _ focus: Binding<Bool>?) { self.box = box; self.focus = focus }

        func textFieldDidBeginEditing(_ f: UITextField) {
            focus?.wrappedValue = true
            // Клавиатура не должна срезать низ строки.
            f.revealInScroll(below: 24, after: 0.35)
        }
        func textFieldDidEndEditing(_ f: UITextField) { focus?.wrappedValue = false }

        func textField(_ f: UITextField, shouldChangeCharactersIn range: NSRange, replacementString s: String) -> Bool {
            if f.text != box.entry.shown { f.text = box.entry.shown }
            let n = (box.entry.shown as NSString).length
            guard NSMaxRange(range) <= n else { return false }
            let caret = box.key(range, s)
            f.text = box.entry.shown
            if let p = f.position(from: f.beginningOfDocument, offset: caret) { f.selectedTextRange = f.textRange(from: p, to: p) }
            return false
        }

        /// Система вписала текст сама, минуя вопрос выше.
        @objc func changed(_ f: UITextField) {
            guard let now = f.text, now != box.entry.shown else { return }
            box.wrote(now)
            f.text = box.entry.shown
            // Подсказка iOS может дописать своё ещё раз после этого вызова (30и.12).
            DispatchQueue.main.async { [box] in if f.text != box.entry.shown { f.text = box.entry.shown } }
        }
    }
}
#endif
