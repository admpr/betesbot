import SwiftUI

struct AssistantScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var pending: String?
    @State private var request: Task<Void, Never>?
    private var followUps: [DiarySuggestion] {
        if case .timing = model.conversation.last?.response.page { return [] }
        let asked = Set(model.conversation.map(\.prompt))
        let available = model.diary.suggestions()
        return [.evidence, .exception, .visit, .yesterday, .compare, .today]
            .filter { available.contains($0) && !asked.contains($0.question) }
    }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(title: "Assistant").padding(.horizontal, 20)
            ScrollViewReader { reader in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 22) {
                        if model.conversation.isEmpty && pending == nil {
                            welcome
                        } else {
                            HStack {
                                Label("On this iPhone", systemImage: "lock")
                                    .font(.rounded(.footnote)).foregroundStyle(Paint.dim)
                                Spacer()
                                Button("Clear chat") {
                                    request?.cancel()
                                    pending = nil
                                    model.conversation.removeAll()
                                }.font(.rounded(.footnote)).foregroundStyle(Paint.tint)
                            }.padding(.top, 8)
                            ForEach(model.conversation) { exchange in
                                question(exchange.prompt)
                                response(exchange)
                            }
                            if let pending {
                                question(pending)
                                HStack(spacing: 10) {
                                    BotMark(size: 40, animated: true)
                                    ProgressView()
                                    Text("Checking your diary…").font(.subheadline).foregroundStyle(Paint.dim)
                                }
                            } else if !followUps.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    GlassGroup(spacing: 4) {
                                        HStack(spacing: 8) {
                                            ForEach(followUps.prefix(2)) { quickPrompt($0) }
                                        }
                                        .padding(.vertical, 2)
                                    }
                                }
                                .scrollClipDisabled()
                            }
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 5)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: model.conversation.count) { _, _ in
                    withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.25)) { reader.scrollTo("end", anchor: .bottom) }
                }
                .onChange(of: pending) { _, newValue in
                    if newValue != nil { reader.scrollTo("end", anchor: .bottom) }
                }
                // The chat field is in the bottom bar (`GlassTabBar`).
                .onChange(of: model.composing) { _, value in
                    if value && !model.conversation.isEmpty { reader.scrollTo("end", anchor: .bottom) }
                }
                .onChange(of: model.chatOutbox) { _, text in
                    guard let text else { return }
                    model.chatOutbox = nil
                    send(text)
                }
                .onChange(of: pending) { _, value in model.chatBusy = value != nil }
                .onAppear {
                    if !model.conversation.isEmpty { reader.scrollTo("end", anchor: .bottom) }
                }
                .onDisappear {
                    request?.cancel()
                    pending = nil
                    model.composing = false
                }
            }
        }
    }

    private var welcome: some View {
        let prompts = model.diary.suggestions().prefix(2)
        return VStack(spacing: 28) {
            VStack(spacing: 14) {
                ZStack {
                    Circle().fill(.radialGradient(colors: [Paint.sky, Paint.canvas.opacity(0)],
                                                   center: .center, startRadius: 12, endRadius: 83))
                        .frame(width: 170, height: 170)
                    Glint().fill(Paint.blue.opacity(0.65)).frame(width: 13, height: 16).offset(x: -57, y: -16)
                    Glint().fill(Paint.blue.opacity(0.45)).frame(width: 9, height: 12).offset(x: 54, y: 25)
                    BotMark(size: 94, animated: true)
                }
                .frame(height: 108)
                Text("Ask about your day").font(.rounded(.title, .bold)).tracking(-0.7)
            }.frame(maxWidth: .infinity).padding(.top, 48)
            if prompts.isEmpty {
                if let recent = [model.diary.entries.map(\.time).max(), model.diary.glucose.latest?.time].compactMap({ $0 }).max() {
                    RowLink(icon: "book.pages", title: "Open \(recent.longDay)", detail: "Most recent records") {
                        model.day = recent
                        model.show(.diary)
                    }.surface(padding: 15)
                } else if !model.isDemo {
                    RowLink(icon: "square.and.arrow.down", title: "Add records to get started",
                            detail: "FreeStyle Libre and Apple Health") {
                        model.open(.sources)
                    }.surface(padding: 15)
                }
            } else {
                starterList(prompts)
            }
        }
    }

    private func starterList(_ prompts: ArraySlice<DiarySuggestion>) -> some View {
        GlassGroup(spacing: 6) {
            VStack(spacing: 10) {
                ForEach(prompts) { prompt in
                    Button { send(prompt.question) } label: {
                        HStack(spacing: 13) {
                            Text(prompt.question).font(.rounded(.body, .semibold))
                                .foregroundStyle(Paint.ink)
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.right").font(.caption.weight(.bold)).foregroundStyle(Paint.dim)
                        }
                        .padding(.horizontal, 18).padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                        .contentShape(.rect)
                        .glassChrome(in: RoundedRectangle(cornerRadius: 22, style: .continuous), interactive: true)
                    }
                    .buttonStyle(TouchStyle()).accessibilityIdentifier("ask.\(prompt.id)")
                }
            }
        }
    }

    /// The main control of the tab: a large glass field and a round send button.
    private func question(_ text: String) -> some View {
        HStack {
            Spacer(minLength: 48)
            Text(text).font(.body).foregroundStyle(Paint.ink)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .personBubble()
        }
    }

    /// A BetesBot answer: a white bubble from the bot avatar, then any cards and actions under it.
    private func response(_ exchange: Exchange) -> some View {
        let reply = exchange.response
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: 8) {
                BotMark(size: 40)
                Text(reply.text).font(.body).lineSpacing(3).foregroundStyle(BotBubbleInk.text)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .botBubble()
                Spacer(minLength: 24)
            }
            VStack(alignment: .leading, spacing: 10) {
                if exchange.usedModel {
                    Text("On-device model").font(.rounded(.caption)).foregroundStyle(Paint.dim)
                }
                if let first = reply.pair.first, let last = reply.pair.last {
                    ReadingPair(start: first, finish: last).surface()
                }
                if let report = reply.report { ComparisonCard(report: report) }
                if case .timing(let request, _) = reply.page, !model.diary.canAnswer(request) {
                    Label("Check-in closed", systemImage: "checkmark.circle")
                        .font(.rounded(.subheadline)).foregroundStyle(Paint.dim)
                } else if let link = reply.link {
                    GlassChip(title: link, symbol: "arrow.right") {
                        if let day = reply.showDay { model.day = day; model.show(.diary) }
                        else if let page = reply.page { model.open(page) }
                    }
                    .accessibilityIdentifier("answerAction")
                }
            }
            .padding(.leading, 48)
        }
    }

    private func quickPrompt(_ prompt: DiarySuggestion) -> some View {
        GlassChip(title: prompt.shortLabel) { send(prompt.question) }
    }

    private func send(_ text: String) {
        let prompt = text.trimmed
        guard !prompt.isEmpty, pending == nil else { return }
        let mode = model.mode
        pending = prompt
        request = Task {
            if let reply = model.diary.mealTimeAnswer(to: prompt, following: model.conversation.last?.response) {
                model.conversation.append(Exchange(prompt: prompt, response: reply, usedModel: false))
                pending = nil
                return
            }
            let result = await DiaryLanguage.classify(prompt)
            guard !Task.isCancelled, mode == model.mode else { return }
            let answer = model.diary.answer(for: result.intent)
            model.conversation.append(Exchange(prompt: prompt, response: answer, usedModel: result.usedModel))
            pending = nil
        }
    }
}
