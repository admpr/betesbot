import Foundation

extension AppModel {
    func askAssistant(_ prompt: String) async {
        guard !Task.isCancelled else { return }
        let session = demoAI.session
        let route = DiaryLanguage.classifyLocally(prompt)
        if route == .safetyBoundary {
            conversation.append(Exchange(prompt: prompt, response: diary.answer(for: route), usedModel: false))
            return
        }
        if let reply = diary.mealTimeAnswer(to: prompt, following: conversation.last?.response) {
            conversation.append(Exchange(prompt: prompt, response: reply, usedModel: false))
            return
        }

        var fallback = false
        if isDemo, demoAI.chatEnabled, let client = demoAI.client, let snapshot = DemoAISnapshot(diary: diary) {
            let run = diary.watch?.id
            let history = conversation.filter { $0.cloudSession == session }.suffix(3).flatMap {
                [DemoAITurn(role: "user", content: $0.prompt), DemoAITurn(role: "assistant", content: $0.response.text)]
            }
            do {
                let response = try await client.chat(message: prompt, history: history, snapshot: snapshot)
                guard !Task.isCancelled, isDemo, session == demoAI.session, run == diary.watch?.id,
                      snapshot == DemoAISnapshot(diary: diary) else { return }
                guard response.provider == demoAI.provider else { throw DemoAIClientError.invalidResponse }
                let answer = try response.answer(in: diary)
                conversation.append(Exchange(prompt: prompt, response: answer, usedModel: false,
                                             cloudSession: session, providerName: demoAI.chatName))
                return
            } catch {
                guard !Task.isCancelled, session == demoAI.session, run == diary.watch?.id else { return }
                fallback = true
            }
        }

        if presentingMonth, prompt == DiarySuggestion.month.question,
           let month = DemoAISnapshot.Month(diary: diary) {
            conversation.append(Exchange(prompt: prompt, response: DiaryAnswer(month.summary),
                                         usedModel: false, localFallback: fallback))
            return
        }
        let result = await DiaryLanguage.classify(prompt)
        guard !Task.isCancelled, session == demoAI.session else { return }
        conversation.append(Exchange(prompt: prompt, response: diary.answer(for: result.intent),
                                     usedModel: result.usedModel, localFallback: fallback))
    }
}
