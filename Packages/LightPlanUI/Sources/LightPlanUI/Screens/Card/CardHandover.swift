import SwiftUI
import LightPlanDomain

/// Нижняя часть блока «Сдача» (31.15, схема 30.12): строка ссылки, кнопка «Отправить: Ольга», вопрос после возврата из чата.
struct CardHandoverRows: View {
    let app: AppModel
    let s: Session
    let pal: Palette
    @Environment(\.openURL) private var openURL
    @State private var editing = false
    @State private var bad = false
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if app.handoverShown(s) {
                Rectangle().fill(pal.surface).frame(height: 1).padding(.top, 12)
                if let link = s.deliveryLink { linkRow(link) } else { addRow }
            }
            if let h = app.cardHandover(s) {
                if app.handoverAsk == s.id, !s.delivered { question } else { send(h) }
            }
        }
        .alert(app.lexicon.t("hand.title"), isPresented: $editing) {
            TextField("https://", text: $draft)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                #endif
            Button(app.lexicon.t("form.save")) { save() }
            if s.deliveryLink != nil {
                Button(app.lexicon.t("card.movedX"), role: .destructive) { app.setDeliveryLink("", for: s.id) }
            }
            Button(app.lexicon.t("ask.cancel"), role: .cancel) {}
        } message: {
            Text(app.lexicon.t(bad ? "hand.bad" : "hand.text"))
        }
    }

    // MARK: Ссылка

    private var addRow: some View {
        Button { ask(s.deliveryLink ?? "") } label: {
            HStack(spacing: 12) {
                Icon("album", size: 18, line: 1.5).foregroundStyle(pal.brass).frame(width: 38)
                Text(app.lexicon.t("hand.add")).font(webFont(15)).foregroundStyle(pal.brassInk)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressFade()).padding(.top, 4).padding(.bottom, -8)
        .shotNode("card.hand.add", text: app.lexicon.t("hand.add"))
    }

    /// Нажатие на адрес открывает его — проверить, что уйдёт заказчику; знак справа меняет ссылку.
    private func linkRow(_ link: String) -> some View {
        HStack(spacing: 0) {
            Button { if let u = URL(string: link) { openURL(u) } } label: {
                HStack(spacing: 12) {
                    Icon("album", size: 18, line: 1.5).foregroundStyle(pal.brass).frame(width: 38)
                    Text(HandoverLink.shown(link)).font(webFont(15)).foregroundStyle(pal.ink2).lineLimit(1).truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressFade())
            .shotNode("card.hand.link", text: HandoverLink.shown(link))
            Button { ask(link) } label: {
                Icon("note_edit", size: 18, line: 1.5).foregroundStyle(pal.ink4).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(PressFade())
            .accessibilityLabel(app.lexicon.t("av.change"))
            .shotNode("card.hand.edit")
        }
        .padding(.top, 4)
    }

    private func ask(_ text: String) {
        draft = text
        bad = false
        editing = true
    }

    /// Не ссылка — окно открывается снова с тем же текстом и словами, что не так.
    private func save() {
        guard !app.setDeliveryLink(draft, for: s.id) else { return }
        bad = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            editing = true
        }
    }

    // MARK: Отправка

    @ViewBuilder private func send(_ h: CardHandover) -> some View {
        if let plan = h.plan {
            Menu {
                ForEach(plan.sections) { sec in
                    Section(sec.title) {
                        ForEach(sec.items) { it in
                            Button { open(it, h) } label: {
                                Text(it.title)
                                if !it.detail.isEmpty { Text(it.detail) }
                            }
                        }
                    }
                }
            } label: {
                face(h.title, main: !s.delivered)
            } primaryAction: {
                Haptics.play(.segment)
                open(plan.primary, h)
            }
            .menuIndicator(.hidden).menuOrder(.fixed)
            .padding(.top, 6)
            .shotNode("card.hand.send", text: h.title)
        } else {
            ShareLink(item: h.text) { face(h.title, main: !s.delivered) }
                .buttonStyle(PressFade())
                .simultaneousGesture(TapGesture().onEnded { app.handoverSent(s.id) })
                .padding(.top, 6)
                .shotNode("card.hand.send", text: h.title)
        }
        if let note = h.note {
            Text(note).font(webFont(12)).foregroundStyle(pal.ink4).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8).shotNode("card.hand.note", text: note)
        }
    }

    private func open(_ item: ReachItem, _ h: CardHandover) {
        let id = s.id
        openURL(app.handoverURL(item, text: h.text)) { opened in if opened { app.handoverSent(id) } }
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(app.lexicon.t("hand.ask")).font(webFont(15)).foregroundStyle(pal.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .shotNode("card.hand.ask", text: app.lexicon.t("hand.ask"))
            HStack(spacing: 8) {
                Button { app.answerHandover(s.id, delivered: false) } label: { face(app.lexicon.t("hand.no"), main: false) }
                    .shotNode("card.hand.no")
                Button { app.answerHandover(s.id, delivered: true) } label: { face(app.lexicon.t("hand.yes"), main: true) }
                    .shotNode("card.hand.yes")
            }
            .buttonStyle(PressFade())
        }
        .padding(.top, 8)
    }

    /// Вид кнопки: главная — латунь, как «Отправить ссылку» опросника; тихая — подложка знака.
    private func face(_ title: String, main: Bool) -> some View {
        Text(title).font(webFont(15, 600)).foregroundStyle(main ? pal.onBrass : pal.ink2).lineLimit(1)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(main ? pal.brass : pal.badgeBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
    }
}
