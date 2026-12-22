// A request that Vitrine DJ's own reading (SGDJRequest.h) finds nothing or only part of, put into words Spotify's search
// has playlists for, by Apple Intelligence's language model (iOS 26, on the iPhones that have it). Swift only, and
// nothing leaves the phone.
import Foundation
import FoundationModels

@objc(SGDJPhrase)
public final class SGDJPhrase: NSObject {
    // "70s rock" for "songs my dad would like from the seventies"; nil when there is no model or no music in the words.
    // `done` runs on the main queue.
    @objc public static func of(_ request: String, done: @escaping (String?) -> Void) {
        guard #available(iOS 26.0, *), SystemLanguageModel.default.availability == .available else { return done(nil) }
        Task {
            let phrase = try? await ask(request)
            await MainActor.run { done(phrase == "none" ? nil : phrase) }
        }
    }

    @available(iOS 26.0, *)
    private static func ask(_ request: String) async throws -> String {
        let session = LanguageModelSession(model: SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations), instructions: """
            You turn what a listener asks a radio DJ for into one search for a playlist. The search is one to three plain \
            English words, and names a genre, a mood, an activity, an instrument or a decade that suits the listener's \
            moment. For someone who wants to feel different than now, it is the mood they want. When the request is no \
            words of any language, the search is "none".
            """)
        let root = DynamicGenerationSchema(name: "Playlist", properties: [.init(name: "search", schema: DynamicGenerationSchema(type: String.self))])
        return try await session.respond(to: "The listener asks for: \(request)", schema: try GenerationSchema(root: root, dependencies: []),
                                         options: GenerationOptions(sampling: .greedy, maximumResponseTokens: 40)).content.value(String.self, forProperty: "search").lowercased()
    }
}
