import SwiftUI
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

/// Поле телефона. Своё, а не `TextField`: тот переписывает текст с опозданием, и при быстром наборе (и автозаполнении,
/// которое отдаёт номер по цифре) поздняя разбивка стирала уже набранные цифры — из «89005550123» оставалось «8 900 5»
/// (симулятор, 30.12). Здесь каждая клавиша раскладывается до того, как придёт следующая.
struct TelField: View {
    let placeholder: String
    /// Отдаёт номер уже разложенным: `set` кладёт набранное, `get` сразу возвращает, что вышло.
    let text: Binding<String>
    let pal: Palette
    /// Цифры одной ширины (профиль).
    var mono = false
    /// Фокус в обе стороны: `@FocusState` поле UIKit не водит.
    var focus: Binding<Bool>?

    var body: some View {
        #if os(iOS)
        TelFieldHost(placeholder: placeholder, text: text, ink: UIColor(pal.ink), hint: UIColor(pal.ink8), mono: mono, focus: focus)
        #else
        TextField("", text: text, prompt: Text(placeholder).foregroundStyle(pal.ink8))
        #endif
    }
}

#if os(iOS)
private struct TelFieldHost: UIViewRepresentable {
    let placeholder: String
    let text: Binding<String>
    let ink: UIColor
    let hint: UIColor
    let mono: Bool
    let focus: Binding<Bool>?

    func makeCoordinator() -> Coordinator { Coordinator(text, focus) }

    func makeUIView(context: Context) -> UITextField {
        let f = UITextField()
        f.font = mono ? .monospacedDigitSystemFont(ofSize: 16, weight: .regular) : .systemFont(ofSize: 16)
        f.borderStyle = .none
        f.keyboardType = .phonePad
        f.textContentType = .telephoneNumber
        f.autocorrectionType = .no
        f.delegate = context.coordinator
        f.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return f
    }

    func updateUIView(_ f: UITextField, context: Context) {
        context.coordinator.text = text
        context.coordinator.focus = focus
        f.textColor = ink
        f.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: hint])
        if f.text != text.wrappedValue { f.text = text.wrappedValue }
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
        var text: Binding<String>
        var focus: Binding<Bool>?
        init(_ text: Binding<String>, _ focus: Binding<Bool>?) { self.text = text; self.focus = focus }

        func textFieldDidBeginEditing(_ f: UITextField) { focus?.wrappedValue = true }
        func textFieldDidEndEditing(_ f: UITextField) { focus?.wrappedValue = false }

        func textField(_ f: UITextField, shouldChangeCharactersIn range: NSRange, replacementString s: String) -> Bool {
            let edit = TelEdit.apply(f.text ?? "", range, s) { text.wrappedValue = $0; return text.wrappedValue }
            f.text = edit.text
            if let p = f.position(from: f.beginningOfDocument, offset: edit.caret) { f.selectedTextRange = f.textRange(from: p, to: p) }
            return false
        }

        /// Система вписала текст сама, минуя вопрос выше.
        @objc func changed(_ f: UITextField) {
            guard let now = f.text, now != text.wrappedValue else { return }
            text.wrappedValue = now
            f.text = text.wrappedValue
            // Подсказка iOS может дописать своё ещё раз после этого вызова (30и.12).
            DispatchQueue.main.async { [text] in if f.text != text.wrappedValue { f.text = text.wrappedValue } }
        }
    }
}
#endif
