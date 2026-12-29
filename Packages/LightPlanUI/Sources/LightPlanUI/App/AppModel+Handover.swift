import Foundation
import LightPlanCore
import LightPlanDomain
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Кнопка отправки готовой съёмки (31.15): кому, чем и что в сообщении.
struct CardHandover: Equatable {
    /// «Отправить: Ольга»; имени нет — «Отправить заказчику».
    let title: String
    /// Готовое сообщение со ссылкой.
    let text: String
    /// Чаты того, кому пишет шапка карточки, без звонка; писать некуда — `nil`, тогда системный лист «Поделиться».
    let plan: ReachPlan?
    /// Подсказка под кнопкой: этот чат готового текста не берёт, текст скопируется.
    let note: String?
}

extension AppModel {

    // MARK: - Ссылка

    /// Ссылка вставлена или заменена; пустая строка убирает её. Ссылки внутри нет — `false`, запись не тронута.
    @discardableResult
    func setDeliveryLink(_ raw: String, for id: String) -> Bool {
        guard let i = snapshot.sessions.firstIndex(where: { $0.id == id }) else { return false }
        let blank = raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let link = HandoverLink.parse(raw)
        guard blank || link != nil else { return false }
        guard snapshot.sessions[i].deliveryLink != link else { return true }
        snapshot.sessions[i].deliveryLink = link
        snapshot.sessions[i].modifiedAt = nowMs
        if handoverAsk == id { handoverAsk = nil }
        persist()
        return true
    }

    /// Строка ссылки: до съёмки вставлять нечего, поэтому она появляется после; вставленная видна всегда.
    func handoverShown(_ s: Session) -> Bool {
        if s.deliveryLink != nil { return true }
        if case .ahead = deliveryStatus(s) { return false }
        return true
    }

    // MARK: - Отправка

    func cardHandover(_ s: Session) -> CardHandover? {
        guard let link = s.deliveryLink else { return nil }
        let name = handoverName(s)
        let text = lexicon.t("hand.message", ["url": link])
        let plan = shootReach(s).flatMap(Self.writing)
        var note: String?
        if let p = plan?.primary, HandoverLink.chat(p.url, text: text) == nil { note = lexicon.t("hand.copy", ["way": p.title]) }
        return CardHandover(title: name.isEmpty ? lexicon.t("hand.send") : lexicon.t("hand.sendTo", ["name": name]),
                            text: text, plan: plan, note: note)
    }

    /// Те же люди и способы, что у кнопки «написать» в шапке, но без звонка.
    private static func writing(_ plan: ReachPlan) -> ReachPlan? {
        func isCall(_ i: ReachItem) -> Bool { i.id == "call" || i.id.hasSuffix(".call") }
        let sections = plan.sections.compactMap { sec -> ReachSection? in
            let items = sec.items.filter { !isCall($0) }
            return items.isEmpty ? nil : ReachSection(id: sec.id, title: sec.title, items: items)
        }
        return isCall(plan.primary) || sections.isEmpty ? nil : ReachPlan(primary: plan.primary, sections: sections)
    }

    /// Имя того, кому откроется чат: тот же выбор, что в `shootReach`. Вместо имени записан номер — пусто.
    private func handoverName(_ s: Session) -> String {
        func first(_ n: String) -> String {
            let f = PhoneBook.firstName(n)
            return f.contains(where: \.isLetter) ? f : ""
        }
        if let v = shootVia(s), personReach(v) != nil { return first(v.name) }
        if let c = shootClient(s), let w = ClientReach.writer(of: c, country: telCountry) { return first(c.people[w].name) }
        if let p = s.persons.first(where: { !$0.phone.isEmpty }) { return first(p.name) }
        if !s.orderPhone.isEmpty { return first(s.orderPerson) }
        let name = PlannerWords(lexicon: lexicon, orgs: orgs).clientName(s)
        return name.contains(where: \.isLetter) ? name : ""
    }

    /// Нажали «отправить»: адрес чата с текстом; чат текста не берёт — текст в буфер, адрес как есть. Отправляет человек,
    /// ушло ли — приложение не знает, поэтому чат открылся — блок спрашивает про «сдано» (`handoverSent`).
    func handoverURL(_ item: ReachItem, text: String) -> URL {
        if let u = HandoverLink.chat(item.url, text: text) { return u }
        copyHandover(text)
        return item.url
    }

    /// Ссылку отдали: уже сданную съёмку не переспрашиваем.
    func handoverSent(_ id: String) {
        guard let s = snapshot.sessions.first(where: { $0.id == id }), !s.delivered else { return }
        handoverAsk = id
    }

    private func copyHandover(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    /// Ответ на «Отправили?»: «Сдана» ставит отметку с датой, «Ещё нет» убирает вопрос.
    func answerHandover(_ id: String, delivered: Bool) {
        handoverAsk = nil
        guard delivered, let s = snapshot.sessions.first(where: { $0.id == id }), !s.delivered else { return }
        toggleDelivered(id: id)
    }
}
