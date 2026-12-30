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

/// Клавиши поля доходят до правила `TelEntry`: дописать, стереть, править в середине, вставить поверх.
@MainActor @Suite struct TelBoxTests {
    private func box(_ stored: String = "") -> TelBox { TelBox(stored: stored, home: TelCountry.of("RU")!) }
    private func end(_ b: TelBox) -> NSRange { NSRange(location: (b.entry.shown as NSString).length, length: 0) }
    private func type(_ s: String, _ b: TelBox) { for k in s { _ = b.key(end(b), String(k)) } }

    @Test func countryStandsApartAndDigitsStay() {
        for (keys, iso, shown, stored) in [("89000000001", "RU", "900 000-00-01", "+7 900 000-00-01"), ("79000000001", "RU", "900 000-00-01", "+7 900 000-00-01"),
                                           ("9000000001", "RU", "900 000-00-01", "+7 900 000-00-01"), ("+34612345678", "ES", "612 345 678", "+34 612 345 678"),
                                           ("0034612345678", "ES", "612 345 678", "+34 612 345 678"), ("34612345678", "RU", "346 123-45-678", "346 123-45-678")] {
            for how in ["по цифре", "целиком", "мимо вопроса"] {
                let b = box()
                switch how {
                case "по цифре": type(keys, b)
                case "целиком": _ = b.key(end(b), keys)
                default: b.wrote(keys)
                }
                #expect(b.entry.country.iso == iso && b.entry.shown == shown && b.entry.stored == stored, "\(keys) \(how): \(b.entry)")
            }
        }
    }

    @Test func eraseReplaceAndFixInTheMiddle() {
        let b = box("+7 900 000-00-01")
        #expect(b.entry.shown == "900 000-00-01")
        // Стёрли дефис: уходит цифра перед ним, курсор у своей цифры.
        #expect(b.key(NSRange(location: 7, length: 1), "") == 6 && b.entry.shown == "900 000-00-1")
        #expect(b.key(NSRange(location: 6, length: 0), "0") == 8 && b.entry.stored == "+7 900 000-00-01")
        // Автозаполнение поверх прежнего номера.
        _ = b.key(NSRange(location: 0, length: 13), "+375 29 123-45-67")
        #expect(b.entry.country.iso == "BY" && b.entry.stored == "+375 29 123-45-67")
        var n = 0
        while !b.entry.shown.isEmpty, n < 20 { _ = b.key(NSRange(location: end(b).location - 1, length: 1), ""); n += 1 }
        #expect(n == 9 && b.entry.stored.isEmpty)
    }

    /// Номер сменили снаружи — поле показывает новый; своя запись обратно набранное не сбрасывает.
    @Test func followsOnlyForeignChanges() {
        let b = box(), ru = TelCountry.of("RU")!
        var kept = ""
        b.write = { kept = $0.stored; return kept }
        type("+3", b)
        b.sync(kept, home: ru)
        #expect(b.entry.shown == "+3")
        b.sync("+7 901 000-00-00", home: ru)
        #expect(b.entry.shown == "901 000-00-00")
        b.sync("", home: TelCountry.of("ES")!)
        #expect(b.entry.shown.isEmpty && b.entry.country.iso == "ES")
    }

    @Test func wheelHasEveryCountryOnceHomeFirst() {
        let rows = TelCountry.wheel(first: TelCountry.of("KZ")!, language: "ru")
        #expect(rows.count == TelCountry.all.count && Set(rows.map(\.country.iso)).count == rows.count)
        #expect(rows.prefix(3).map(\.country.iso) == ["KZ", "RU", "BY"])
        #expect(TelCountry.of("RU")!.flag == "🇷🇺" && TelCountry.all.allSatisfy { $0.flag.count == 1 })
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
                set: { box.phone = TelFormat.card($0, country: .fallback) }), kind: .phone(TelBook(country: .fallback, lexicon: Lexicon("ru"))))
        }
    }

    private func find<V: UIView>(_ type: V.Type, in v: UIView) -> V? {
        (v as? V) ?? v.subviews.lazy.compactMap { self.find(type, in: $0) }.first
    }

    @Test func fastTypingKeepsEveryDigit() async throws {
        let box = Box()
        let w = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 200))
        w.rootViewController = UIHostingController(rootView: Host(box: box))
        w.isHidden = false
        w.layoutIfNeeded()
        defer { w.isHidden = true }
        let f = try #require(find(UITextField.self, in: w))
        for (keys, want, stored) in [("89005550123", "900 555-01-23", "+7 900 555-01-23"), ("79005550123", "900 555-01-23", "+7 900 555-01-23"),
                                     ("9005550123", "900 555-01-23", "+7 900 555-01-23"), ("+34612345678", "612 345 678", "+34 612 345 678"),
                                     ("34612345678", "346 123-45-678", "346 123-45-678")] {
            box.phone = ""
            try await Task.sleep(for: .milliseconds(100))
            #expect(f.text == "", "очистили снаружи")
            for k in keys {
                let end = NSRange(location: ((f.text ?? "") as NSString).length, length: 0)
                if f.delegate?.textField?(f, shouldChangeCharactersIn: end, replacementString: String(k)) ?? true {
                    f.insertText(String(k))
                }
            }
            #expect(f.text == want && box.phone == stored, "\(keys) → \(f.text ?? "") / \(box.phone)")
            // Экран догнал — номер тот же.
            try await Task.sleep(for: .milliseconds(100))
            #expect(f.text == want && box.phone == stored, "после перерисовки: \(f.text ?? "")")
        }
    }

    /// Барабан стран: крутим — код меняется, набранное остаётся.
    @Test func wheelChangesTheCountry() async throws {
        let box = Box()
        box.phone = "+7 900 555-01-23"
        let w = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 400))
        w.rootViewController = UIHostingController(rootView: Host(box: box))
        w.makeKeyAndVisible()
        w.layoutIfNeeded()
        defer { w.isHidden = true }
        try await Task.sleep(for: .milliseconds(100))
        let host = try #require(find(TelWheelView.self, in: w)), f = try #require(find(UITextField.self, in: w))
        #expect(host.becomeFirstResponder())
        let p = try #require(host.inputView as? UIPickerView)
        #expect(host.rows[p.selectedRow(inComponent: 0)].country.iso == "RU")
        host.pickerView(p, didSelectRow: try #require(host.rows.firstIndex { $0.country.iso == "US" }), inComponent: 0)
        #expect(box.phone == "+1 900 555-0123")
        try await Task.sleep(for: .milliseconds(100))
        #expect(f.text == "900 555-0123", "\(f.text ?? "")")
        host.pickerView(p, didSelectRow: 0, inComponent: 0)
        #expect(box.phone == "+7 900 555-01-23")
        #expect(host.resignFirstResponder())
    }
}
#endif
