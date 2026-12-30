import Foundation
import LightPlanCore

/// Обмен с Отбором (31.16, договор `platform_hub:CONTRACTS/otbor_exchange.md`, утверждён Алексеем 30.12).
///
/// Два файла в общей папке: план пишет только Light Plan, сдачу — только Отбор. Данные идут, лишь когда в обоих
/// приложениях один ID («данные безопасно мигрируют только в рамках одного аккаунта»): каждый файл несёт в шапке ID
/// своего приложения, и пока шапки не совпали, записей съёмок никто не пишет и не читает.
public enum OtborExchange {
    public static let schema = 1
    /// Отдельная от папки виджета (`WidgetFeed.groupID`): та у каждой сборки своя, эта — одна на Light Plan и Отбор.
    public static let group = "group.Novopashin.exchange"
    public static let planFile = "plan.json"
    public static let deliveryFile = "delivery.json"
    /// Срок назад — как в `otbor_calendar.md`; вперёд — все съёмки.
    public static let daysBack = 365
    /// Проба 30.12 шла из тестовой копии (снята в 19:45 по Томску), основное приложение с обменом встало 31.12 в 01:48. Всё,
    /// что записано раньше этой минуты (UTC, как `updatedAt`), — выдуманные съёмки. Позже граница никого не касается.
    static let trialEnd = "2026-12-30T18:00:00Z"
    static let maxStages = 500
    static let maxMinute = 10_080

    // MARK: - План (пишет Light Plan)

    public struct Stage: Codable, Sendable, Hashable {
        public var name: String
        public var place: String
        public var start: Int?
        public var end: Int?
        public var hoursAuto: Bool
        public var placeId: String?
        public var studioId: String?
        public var hallId: String?
    }

    public struct Contact: Codable, Sendable, Hashable {
        public enum Role: String, Codable, Sendable {
            /// Клиент, контактное лицо, герой съёмки (пара), «на связи».
            case client, contact, pair, via
        }
        public var role: Role
        public var name: String
        public var phone: String
    }

    /// Содержимое плана без служебных полей: по нему видно, изменилось ли что-то для Отбора.
    public struct Body: Codable, Sendable, Hashable {
        public var title: String?
        public var genre: String?
        public var subGenre: String?
        public var day: String?
        public var zone: String?
        public var cancelled = false
        public var start: Int?
        public var end: Int?
        public var endKnown: Bool?
        public var stages: [Stage] = []
        public var clientName: String?
        public var people: [Contact] = []
        public var deadline: String?
        public var delivered: Bool?

        /// Съёмку удалили: признак и ничего больше.
        static var gone: Body { var b = Body(); b.cancelled = true; return b }
    }

    public struct Plan: Codable, Sendable, Hashable {
        public var schema: Int
        public var revision: Int
        public var updatedAt: String
        public var shootId: String
        public var ownerId: String
        public var body: Body

        public init(revision: Int, updatedAt: String, shootId: String, ownerId: String, body: Body) {
            schema = OtborExchange.schema
            self.revision = revision
            self.updatedAt = updatedAt
            self.shootId = shootId
            self.ownerId = ownerId
            self.body = body
        }

        enum CodingKeys: String, CodingKey { case schema, revision, updatedAt, shootId, ownerId }

        /// В файле поля плана лежат рядом со служебными, без вложенности.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schema = try c.decode(Int.self, forKey: .schema)
            revision = try c.decode(Int.self, forKey: .revision)
            updatedAt = try c.decode(String.self, forKey: .updatedAt)
            shootId = try c.decode(String.self, forKey: .shootId)
            ownerId = try c.decode(String.self, forKey: .ownerId)
            body = try Body(from: decoder)
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(schema, forKey: .schema)
            try c.encode(revision, forKey: .revision)
            try c.encode(updatedAt, forKey: .updatedAt)
            try c.encode(shootId, forKey: .shootId)
            try c.encode(ownerId, forKey: .ownerId)
            try body.encode(to: encoder)
        }
    }

    public struct PlanFile: Codable, Sendable, Hashable {
        public var schema: Int
        /// ID, с которым сейчас открыт Light Plan.
        public var ownerId: String
        public var plans: [Plan]

        public init(ownerId: String, plans: [Plan] = []) {
            schema = OtborExchange.schema
            self.ownerId = ownerId
            self.plans = plans
        }
    }

    // MARK: - Сдача (пишет Отбор)

    public struct Delivery: Codable, Sendable, Hashable {
        public var schema: Int
        public var revision: Int
        public var updatedAt: String
        public var shootId: String
        public var ownerId: String
        /// `open`, `culled`, `ready`; незнакомое слово чтение не ломает.
        public var state: String?
        public var link: String?
        public var linkSource: String?
        public var count: Int?

        public init(revision: Int, updatedAt: String, shootId: String, ownerId: String, state: String?,
                    link: String? = nil, linkSource: String? = nil, count: Int? = nil) {
            schema = OtborExchange.schema
            self.revision = revision
            self.updatedAt = updatedAt
            self.shootId = shootId
            self.ownerId = ownerId
            self.state = state
            self.link = link
            self.linkSource = linkSource
            self.count = count
        }

        /// Ссылка для карточки: только у готовой к сдаче и только `https`.
        public var readyLink: String? {
            guard state == "ready", let link, let u = HandoverLink.parse(link), u.lowercased().hasPrefix("https://") else { return nil }
            return u
        }
    }

    public struct DeliveryFile: Codable, Sendable, Hashable {
        public var schema: Int
        /// ID, с которым сейчас открыт Отбор.
        public var ownerId: String
        public var deliveries: [Delivery]

        public init(ownerId: String, deliveries: [Delivery] = []) {
            schema = OtborExchange.schema
            self.ownerId = ownerId
            self.deliveries = deliveries
        }

        enum CodingKeys: String, CodingKey { case schema, ownerId, deliveries }

        /// Одна испорченная запись не прячет остальные.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schema = try c.decode(Int.self, forKey: .schema)
            ownerId = try c.decode(String.self, forKey: .ownerId)
            deliveries = try c.decodeIfPresent([Lossy<Delivery>].self, forKey: .deliveries)?.compactMap(\.value) ?? []
        }
    }

    struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    // MARK: - Один владелец

    /// Приложения открыты одним человеком: ID есть и совпал. ID — адрес, а не доказательство (его знает любой, кто знает
    /// номер), поэтому вторая половина защиты — сама папка: личный iCloud, а на пробе один телефон.
    public static func sameOwner(_ mine: String, _ theirs: String?) -> Bool { !mine.isEmpty && mine == theirs }

    // MARK: - Запись плана

    /// Слова и правила, которых запись о себе не знает.
    public struct Context {
        public var title: (Session) -> String
        /// Имя для папки (`PlannerWords.clientName`).
        public var clientName: (Session) -> String
        /// Пояс места IANA, только настоящий: оценка по долготе и пояс телефона — `nil`.
        public var zone: (Session) -> String?
        public var deadline: (Session) -> CivilDate?

        public init(title: @escaping (Session) -> String, clientName: @escaping (Session) -> String,
                    zone: @escaping (Session) -> String?, deadline: @escaping (Session) -> CivilDate?) {
            self.title = title
            self.clientName = clientName
            self.zone = zone
            self.deadline = deadline
        }
    }

    public static func body(of s: Session, _ ctx: Context) -> Body {
        var b = Body()
        b.title = filled(ctx.title(s))
        b.genre = s.genre?.rawValue
        b.subGenre = s.subGenre?.rawValue
        b.day = s.day.snapshotString
        b.zone = ctx.zone(s)
        b.start = minute(s.start)
        b.end = minute(s.endMinute)
        b.endKnown = s.end != nil || (s.duration ?? 0) != 0
        b.stages = s.route.prefix(maxStages).map {
            Stage(name: $0.name, place: $0.placeText, start: minute($0.start), end: minute($0.end), hoursAuto: $0.hoursAuto,
                  placeId: $0.spotId, studioId: $0.studioId, hallId: $0.hallId)
        }
        b.clientName = s.isCalendarDraft ? nil : folderName(ctx.clientName(s))
        b.people = people(of: s)
        b.deadline = ctx.deadline(s)?.snapshotString
        b.delivered = s.delivered
        return b
    }

    /// Имя папки без телефона: в строку клиента номер иногда вписывают руками, и не всегда тот, что в своём поле.
    static func folderName(_ raw: String) -> String? {
        let bare = raw.replacingOccurrences(of: #"\+?\d[\d\s()\-–.]{5,}\d"#, with: " ", options: .regularExpression)
        let edge = CharacterSet(charactersIn: "·,;|—–-()").union(.whitespacesAndNewlines)
        let name = bare.split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: edge)
        return name.contains(where: \.isLetter) ? name : nil
    }

    static func people(of s: Session) -> [Contact] {
        var out: [Contact] = []
        func add(_ role: Contact.Role, _ name: String, _ phone: String) {
            let n = name.trimmingCharacters(in: .whitespacesAndNewlines), p = phone.trimmingCharacters(in: .whitespacesAndNewlines)
            if !n.isEmpty || !p.isEmpty { out.append(Contact(role: role, name: n, phone: p)) }
        }
        add(.client, s.contact, s.clientPhone)
        add(.contact, s.orderPerson, s.orderPhone)
        for p in s.persons { add(.pair, p.name, p.phone) }
        if let v = s.via { add(.via, v.name, v.phone) }
        return out
    }

    private static func filled(_ s: String) -> String? { s.isEmpty ? nil : s }
    private static func minute(_ m: Int?) -> Int? { m.flatMap { (0...maxMinute).contains($0) ? $0 : nil } }

    /// Съёмка, готовая к записи: содержимое собрано там, где известны слова и пояса.
    public struct Shoot: Sendable, Hashable {
        public var id: String
        public var day: CivilDate
        public var body: Body

        public init(id: String, day: CivilDate, body: Body) {
            self.id = id
            self.day = day
            self.body = body
        }
    }

    /// Новый файл плана из прежнего и нынешних съёмок.
    ///
    /// - ID не совпал с шапкой Отбора (или Отбор ещё не отозвался): меняется только шапка, записи не трогаем и не добавляем —
    ///   иначе данные легли бы туда, где их может открыть другой человек, а после смены номера шапки не сошлись бы никогда.
    /// - `myIds` — нынешний и прежние ID: по ним узнаётся своя запись после смены номера. Чужие записи остаются как есть.
    /// - «Отменена» — только та, что лежит в корзине (`deleted`). Съёмки просто нет (приложение переставили, данные ещё не
    ///   восстановлены) — запись остаётся: пропажа не доказывает удаления. Старше срока — запись уходит молча, это не отмена.
    /// - Исключение — съёмки пробы (`trialEnd`): их писала тестовая копия, в основном приложении их не было и не будет.
    /// - Содержимое то же — запись не меняется: `revision` растёт только с настоящей правкой.
    public static func merged(previous: PlanFile?, theirs: String?, myId: String, myIds: Set<String>, shoots: [Shoot],
                              deleted: Set<String>, today: CivilDate, now: String) -> PlanFile? {
        // Номера нет: своего файла не заводим, а в прежнем убираем шапку, чтобы Отбор не считал нас открытыми под старым ID.
        guard !myId.isEmpty else { return previous.map { PlanFile(ownerId: "", plans: $0.plans) } }
        let old = previous?.plans ?? []
        guard sameOwner(myId, theirs) else { return PlanFile(ownerId: myId, plans: old) }

        let mine = myIds.union([myId])
        let oldest = today.adding(days: -daysBack)
        let known = Set(shoots.map(\.id))
        let before = Dictionary(old.map { ($0.shootId, $0) }, uniquingKeysWith: { $0.revision >= $1.revision ? $0 : $1 })

        func next(_ id: String, _ body: Body) -> Plan {
            let was = before[id]
            if let was, was.body == body, was.ownerId == myId { return was }
            return Plan(revision: (was?.revision ?? 0) + 1, updatedAt: now, shootId: id, ownerId: myId, body: body)
        }

        var plans: [Plan] = []
        for s in shoots {
            if let was = before[s.id], !mine.contains(was.ownerId) { plans.append(was); continue }
            if s.day >= oldest { plans.append(next(s.id, s.body)) }
        }
        for p in before.values where !known.contains(p.shootId) {
            let trial = p.updatedAt < trialEnd && !shoots.isEmpty
            plans.append(mine.contains(p.ownerId) && (trial || deleted.contains(p.shootId)) ? next(p.shootId, .gone) : p)
        }
        return PlanFile(ownerId: myId, plans: plans.sorted { $0.shootId < $1.shootId })
    }

    // MARK: - Чтение сдачи

    /// Что Отбор сказал нового: записи этого владельца со съёмкой, которая у нас есть, и правкой новее виденной.
    public static func news(_ file: DeliveryFile?, myId: String, seen: [String: Int], known: Set<String>) -> [Delivery] {
        guard let file, sameOwner(myId, file.ownerId) else { return [] }
        return file.deliveries.filter {
            $0.ownerId == myId && known.contains($0.shootId) && $0.revision > (seen[$0.shootId] ?? 0)
        }
    }

    public static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return e
    }
}
