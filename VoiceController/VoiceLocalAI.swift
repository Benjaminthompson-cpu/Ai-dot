import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

enum VoiceLocalAI {
    static var ready:Bool{
        #if canImport(FoundationModels)
        if #available(iOS 26.0,*),case .available=SystemLanguageModel.default.availability{return true}
        #endif
        return false
    }
    static func understand(_ utterance:String,history:[VoiceTurn],contacts:[VoiceContact],routines:[VoiceRoutine],youtube:SearchContext?,pending:VoiceAction?) async throws->ConversationDecision{
        guard ProcessInfo.processInfo.thermalState == .nominal else{throw VoiceProblem.problem("Wait until your iPhone has cooled.")}
        let input=try VoiceConversation.input(utterance:utterance,history:history,contacts:contacts,routines:routines,youtube:youtube,pending:pending)
        #if canImport(FoundationModels)
        if #available(iOS 26.0,*),case .available=SystemLanguageModel.default.availability{
            let session=LanguageModelSession(instructions:VoiceConversation.instructions)
            let result=try await session.respond(to:input,options:GenerationOptions(maximumResponseTokens:500))
            try Task.checkCancellation()
            guard ProcessInfo.processInfo.thermalState == .nominal else{throw VoiceProblem.problem("Paused until your iPhone cools.")}
            return try VoiceConversation.decode(result.content,contacts:contacts,routines:routines,youtube:youtube)
        }
        #endif
        throw VoiceProblem.problem("Apple Intelligence isn't ready. Enable it in iPhone Settings. No paid cloud model is used.")
    }
}
