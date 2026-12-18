import SwiftUI

struct AssistantScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var draft = ""
    @State private var pending: String?
    @State private var request: Task<Void, Never>?
    @FocusState private var focused: Bool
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
                                    BotMark(size: 34, animated: true)
                                    ProgressView()
                                    Text("Checking your diary…").font(.subheadline).foregroundStyle(Paint.dim)
                                }
                            } else if !followUps.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack {
                                        ForEach(followUps.prefix(2)) { quickPrompt($0) }
                                    }
                                }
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
                .onChange(of: focused) { _, value in
                    model.composing = value
                    if value && !model.conversation.isEmpty { reader.scrollTo("end", anchor: .bottom) }
                }
                .onAppear {
                    if !model.conversation.isEmpty { reader.scrollTo("end", anchor: .bottom) }
                }
                .onDisappear {
                    request?.cancel()
                    pending = nil
                    model.composing = false
                }
            }
            composer
                .padding(.horizontal, 20).padding(.top, 10)
                .padding(.bottom, focused ? 10 : 86)
                .background(Paint.canvas)
        }
    }

    private var welcome: some View {
        let prompts = model.diary.suggestions().prefix(3)
        return VStack(spacing: 16) {
            VStack(spacing: 8) {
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
                Label("Answers stay on this iPhone", systemImage: "lock")
                    .font(.rounded(.footnote, .medium)).foregroundStyle(Paint.dim)
            }.frame(maxWidth: .infinity).padding(.vertical, 5)
            if let pending = model.diary.pendingMorning {
                PromptCard(eyebrow: "Breakfast · \(pending.time.shortDay)", title: "When did you eat?",
                           subject: model.diary.entry(pending.id)) {
                    model.openTiming(pending.id)
                }.accessibilityIdentifier("assistantCheck")
            }
            if prompts.isEmpty {
                if let recent = [model.diary.entries.map(\.time).max(), model.diary.glucose.latest?.time].compactMap({ $0 }).max() {
                    RowLink(icon: "book.pages", title: "Open \(recent.longDay)", detail: "Most recent records") {
                        model.day = recent
                        model.show(.diary)
                    }.surface(padding: 15)
                } else if !model.isDemo {
                    RowLink(icon: "square.and.arrow.down", title: "Add records to get started",
                            detail: "LibreView and Apple Health") {
                        model.open(.sources)
                    }.surface(padding: 15)
                }
            } else {
                starterList(prompts)
            }
        }
    }

    private func starterList(_ prompts: ArraySlice<DiarySuggestion>) -> some View {
        VStack(spacing: 0) {
            ForEach(prompts) { prompt in
                if prompt != prompts.first { Hairline().padding(.leading, 35) }
                Button { send(prompt.question) } label: {
                    HStack(spacing: 13) {
                        Image(systemName: prompt.symbol).font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Paint.tint).frame(width: 24)
                        Text(prompt.question).font(.rounded(.subheadline, .semibold))
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.left").font(.caption.weight(.bold)).foregroundStyle(Paint.faint)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .padding(.vertical, 4)
                    .contentShape(.rect)
                }.buttonStyle(TouchStyle()).accessibilityIdentifier("ask.\(prompt.id)")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 4)
        .background(Paint.paper, in: RoundedRectangle(cornerRadius: 25, style: .continuous))
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Ask BetesBot", text: $draft, axis: .vertical)
                .lineLimit(1...4).padding(.leading, 10).padding(.vertical, 9)
                .focused($focused)
                .accessibilityLabel("Ask BetesBot").accessibilityIdentifier("assistantQuery")
            Button { send(draft) } label: {
                Image(systemName: "arrow.up").font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white).frame(width: 40, height: 40)
                    .background(draft.trimmed.isEmpty ? Paint.faint.opacity(0.6) : Paint.action, in: Circle())
            }.disabled(draft.trimmed.isEmpty || pending != nil)
                .accessibilityLabel("Send question").accessibilityIdentifier("sendQuestion")
                .buttonStyle(TouchStyle())
        }
        .padding(8)
        .background(Paint.paper, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(focused ? Paint.blue : Paint.line, lineWidth: 1))
    }

    private func question(_ text: String) -> some View {
        HStack {
            Spacer(minLength: 42)
            Text(text).font(.body).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 12)
                .background(Paint.action, in: UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 22,
                                                                    bottomTrailingRadius: 6, topTrailingRadius: 22))
        }
    }

    private func response(_ exchange: Exchange) -> some View {
        let reply = exchange.response
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                BotMark(size: 32)
                Text("BetesBot").font(.rounded(.headline, .bold))
                Spacer()
                if exchange.usedModel {
                    Text("On-device model").font(.rounded(.caption)).foregroundStyle(Paint.dim)
                }
            }
            Text(reply.text).font(.body).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            if let first = reply.pair.first, let last = reply.pair.last {
                ReadingPair(start: first, finish: last).surface()
            }
            if let report = reply.report { ComparisonCard(report: report) }
            if case .timing(let request, _) = reply.page, !model.diary.canAnswer(request) {
                Label("Check-in closed", systemImage: "checkmark.circle")
                    .font(.rounded(.subheadline)).foregroundStyle(Paint.dim)
            } else if let link = reply.link {
                Button {
                    if let day = reply.showDay { model.day = day; model.show(.diary) }
                    else if let page = reply.page { model.open(page) }
                } label: {
                    HStack { Text(link); Image(systemName: "arrow.right") }
                        .font(.rounded(.subheadline, .bold)).foregroundStyle(Paint.tint)
                        .padding(.horizontal, 16).frame(minHeight: 44).background(Paint.sky, in: Capsule())
                }.buttonStyle(TouchStyle()).accessibilityIdentifier("answerAction")
            }
        }
    }

    private func quickPrompt(_ prompt: DiarySuggestion) -> some View {
        Button(prompt.shortLabel) { send(prompt.question) }
            .font(.rounded(.subheadline)).foregroundStyle(Paint.tint)
            .padding(.horizontal, 13).frame(minHeight: 44).background(Paint.paper, in: Capsule())
            .buttonStyle(TouchStyle())
    }

    private func send(_ text: String) {
        let prompt = text.trimmed
        guard !prompt.isEmpty, pending == nil else { return }
        let mode = model.mode
        focused = false
        draft = ""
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
