import Foundation

/// Ссылка на готовую съёмку в блоке «Сдача» (31.15; Алексей 30.12: «Я заканчиваю обработку создаю ссылку и передаю ее в LP,
/// а LP передает заказчику»). Сейчас её вставляет фотограф, позже пришлёт Отбор (`platform_hub:CONTRACTS/otbor_exchange.md`).
public enum HandoverLink {

    /// Адрес из вставленного: сама ссылка, ссылка без `https://` или сообщение, внутри которого она есть. Берётся первая
    /// ссылка на сайт; почта, номер и слова без адреса — `nil`.
    public static func parse(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains(where: \.isWhitespace) { return site(text) }
        if let finder = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            for m in finder.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let r = Range(m.range, in: text), let u = site(String(text[r])) { return u }
            }
        }
        // Система узнаёт без `https://` не все сайты (`wfolio.pro` — нет): берём слово с путём после точки.
        for w in text.split(whereSeparator: \.isWhitespace) {
            let word = w.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?()«»\"'"))
            if word.contains("/"), let u = site(word) { return u }
        }
        return nil
    }

    /// Одно слово как адрес сайта: `http(s)`, у хоста есть точка, `@` вне пути — почта, а не сайт.
    private static func site(_ word: String) -> String? {
        let scheme = word.range(of: "://").map { word[..<$0.lowerBound].lowercased() }
        if let scheme, scheme != "https", scheme != "http" { return nil }
        guard let full = Attachment.normalizedURL(word), let u = URLComponents(string: full), u.user == nil,
              let host = u.host, URL(string: full) != nil else { return nil }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count > 1, parts.allSatisfy({ !$0.isEmpty }), let top = parts.last, top.contains(where: { $0.isLetter }) else { return nil }
        return full
    }

    /// Ссылка для строки карточки: сайт и путь, без `https://` и `www.`.
    public static func shown(_ url: String) -> String {
        let host = DocLabel.host(url), tail = DocLabel.tail(url)
        return tail.isEmpty || tail == URLComponents(string: url)?.host ? host : host + "/" + tail
    }

    /// Адрес чата с готовым текстом. Telegram (`t.me/…?text=`) и WhatsApp (`wa.me/…?text=`) берут его по своей документации;
    /// SMS — `&body=`: Apple обещает только номер, текст принимают Сообщения. Остальные чаты текста не берут — `nil`.
    public static func chat(_ url: URL, text: String) -> URL? {
        // Только буквы и цифры как есть: `&`, `?`, `+` и `#` внутри ссылки иначе оборвут или исказят текст.
        guard let t = text.addingPercentEncoding(withAllowedCharacters: .alphanumerics.intersection(.init(charactersIn: "\u{0}"..."\u{7f}")))
        else { return nil }
        if url.scheme?.lowercased() == "sms" { return URL(string: url.absoluteString + "&body=" + t) }
        guard let host = url.host?.lowercased(), host == "t.me" || host == "wa.me", url.query == nil else { return nil }
        return URL(string: url.absoluteString + "?text=" + t)
    }
}
