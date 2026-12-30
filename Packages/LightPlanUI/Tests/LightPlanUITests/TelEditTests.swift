import Foundation
import SwiftUI
import Testing
import LightPlanDomain
@testable import LightPlanUI

/// Правка номера по клавише: цифры не теряются, стереть можно всё, курсор стоит у своей цифры.
@Suite struct TelEditTests {
    private let tidy = { (s: String) in TelFormat.card(s, country: TelCountry.of("RU")!) }

    private func type(_ keys: String, into start: (text: String, caret: Int) = ("", 0)) -> (text: String, caret: Int) {
        keys.reduce(start) { TelEdit.apply($0.text, NSRange(location: $0.caret, length: 0), String($1), tidy: tidy) }
    }

    @Test func everyKeyLandsAndTheCaretStaysAtTheEnd() {
        for keys in ["89005550123", "79005550123", "9005550123", "+79005550123"] {
            let r = type(keys)
            #expect(r.text == "+7 900 555-01-23" && r.caret == 16, "\(keys) → \(r)")
        }
    }

    @Test func backspaceErasesOneDigitAtATimeToEmpty() {
        var t = "+7 900 555-01-23", steps = 0
        while !t.isEmpty, steps < 30 {
            let n = t.filter(\.isNumber).count
            t = TelEdit.apply(t, NSRange(location: (t as NSString).length - 1, length: 1), "", tidy: tidy).text
            steps += 1
            #expect(t.isEmpty || t == "+" || t.filter(\.isNumber).count == n - 1, "\(t)")
        }
        #expect(t.isEmpty && steps == 12)
    }

    @Test func editingInTheMiddleKeepsTheCaretByItsDigit() {
        // «+7 900 |555-01-23»: стираем пробел — уходит ноль перед ним.
        let cut = TelEdit.apply("+7 900 555-01-23", NSRange(location: 6, length: 1), "", tidy: tidy)
        #expect(cut.text == "+7 905 550-12-3" && cut.caret == 5)
        let back = TelEdit.apply(cut.text, NSRange(location: cut.caret, length: 0), "0", tidy: tidy)
        #expect(back.text == "+7 900 555-01-23")
        // Вставка целого номера поверх выделенного.
        #expect(TelEdit.apply("+7 900 555-01-23", NSRange(location: 0, length: 16), "8 (901) 000-00-00", tidy: tidy).text == "+7 901 000-00-00")
    }
}

#if os(iOS)
/// Настоящее поле в окне. Клавиши идут подряд, без хода экрана между ними: на этом системное поле теряло цифры (30.12).
@MainActor @Suite struct TelFieldLiveTests {
    @Observable final class Box { var phone = "" }

    private struct Host: View {
        @Bindable var box: Box
        var body: some View {
            FormTextField(placeholder: "Телефон", text: Binding(
                get: { TelFormat.card(box.phone, country: .fallback) },
                set: { box.phone = TelFormat.card($0, country: .fallback) }), kind: .phone)
        }
    }

    private func field(in v: UIView) -> UITextField? {
        (v as? UITextField) ?? v.subviews.lazy.compactMap { self.field(in: $0) }.first
    }

    @Test func fastTypingKeepsEveryDigit() async throws {
        let box = Box()
        let w = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 200))
        w.rootViewController = UIHostingController(rootView: Host(box: box))
        w.isHidden = false
        w.layoutIfNeeded()
        defer { w.isHidden = true }
        let f = try #require(field(in: w))
        for keys in ["89005550123", "79005550123", "9005550123"] {
            f.text = ""; box.phone = ""
            for k in keys {
                let end = NSRange(location: ((f.text ?? "") as NSString).length, length: 0)
                if f.delegate?.textField?(f, shouldChangeCharactersIn: end, replacementString: String(k)) ?? true {
                    f.insertText(String(k))
                }
            }
            #expect(f.text == "+7 900 555-01-23" && box.phone == f.text, "\(keys) → \(f.text ?? "")")
            // Экран догнал — номер тот же.
            try await Task.sleep(for: .milliseconds(100))
            #expect(f.text == "+7 900 555-01-23" && box.phone == f.text, "после перерисовки: \(f.text ?? "")")
        }
    }
}
#endif
