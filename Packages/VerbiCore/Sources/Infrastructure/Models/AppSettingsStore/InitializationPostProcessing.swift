import Foundation
import VerbiCoreCommon
import VerbiCoreDomain

extension AppSettingsStore {
    struct PostProcessingSettingsValues {
        let systemPrompt: String
        let userPrompts: [PostProcessingPrompt]
        let dictationPrompts: [PostProcessingPrompt]
        let deletedPromptIds: Set<UUID>
        let postProcessingEnabled: Bool
        let dictationStructuredPostProcessingEnabled: Bool
        let isDiarizationEnabled: Bool
        let modelResidencyTimeout: ModelResidencyTimeoutOption
        let transcriptionInputLanguageHint: TranscriptionInputLanguageHint
        let minSpeakers: Int?
        let maxSpeakers: Int?
        let numSpeakers: Int?
        let audioFormat: AudioFormat
        let selectedPromptId: UUID?
        let dictationSelectedPromptId: UUID?
        let shouldMergeAudioFiles: Bool
    }

    static func loadPostProcessingSettings(defaults: UserDefaults = .standard) -> PostProcessingSettingsValues {
        PostProcessingSettingsValues(
            systemPrompt: defaults.string(forKey: Keys.systemPrompt) ?? AIPromptTemplates.defaultSystemPrompt,
            userPrompts: loadDecoded([PostProcessingPrompt].self, forKey: Keys.userPrompts, defaults: defaults) ?? [],
            dictationPrompts: loadDecoded([PostProcessingPrompt].self, forKey: Keys.dictationPrompts, defaults: defaults) ?? [],
            deletedPromptIds: loadDecoded(Set<UUID>.self, forKey: Keys.deletedPromptIds, defaults: defaults) ?? [],
            postProcessingEnabled: defaults.bool(forKey: Keys.postProcessingEnabled),
            dictationStructuredPostProcessingEnabled: loadBoolDefaultIfUnset(forKey: Keys.dictationStructuredPostProcessingEnabled, defaultValue: false, defaults: defaults),
            isDiarizationEnabled: defaults.bool(forKey: Keys.isDiarizationEnabled),
            modelResidencyTimeout: loadEnum(forKey: Keys.modelResidencyTimeout, defaultValue: .minutes30, defaults: defaults),
            transcriptionInputLanguageHint: loadEnum(
                forKey: Keys.transcriptionInputLanguageHint,
                defaultValue: .automatic,
                defaults: defaults
            ),
            minSpeakers: loadOptionalInt(forKey: Keys.minSpeakers, defaults: defaults),
            maxSpeakers: loadOptionalInt(forKey: Keys.maxSpeakers, defaults: defaults),
            numSpeakers: loadOptionalInt(forKey: Keys.numSpeakers, defaults: defaults),
            audioFormat: loadEnum(forKey: PostProcessingKeys.audioFormat, defaultValue: .m4a, defaults: defaults),
            selectedPromptId: loadUUID(forKey: Keys.selectedPromptId, defaults: defaults),
            dictationSelectedPromptId: loadUUID(forKey: Keys.dictationSelectedPromptId, defaults: defaults),
            shouldMergeAudioFiles: loadBoolDefaultIfUnset(forKey: PostProcessingKeys.shouldMergeAudioFiles, defaultValue: true, defaults: defaults)
        )
    }
}
