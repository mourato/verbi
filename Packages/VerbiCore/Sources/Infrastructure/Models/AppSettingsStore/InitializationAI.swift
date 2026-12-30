import Foundation
import VerbiCoreCommon
import VerbiCoreDomain

extension AppSettingsStore {
    struct AIConfigurationValues {
        let aiConfiguration: AIConfiguration
        let enhancementsAISelection: EnhancementsAISelection
        let enhancementsDictationAISelection: EnhancementsAISelection
        let enhancementsProviderSelectedModels: [String: String]
        let enhancementsProviderRegistrations: [EnhancementsProviderRegistration]
        let enhancementsProviderSelectedModelsByRegistration: [String: String]
        let transcriptionDictationSelection: TranscriptionProviderSelection
        let transcriptionProviderSelectedModels: [String: String]
        let meetingTranscriptionLocalModel: LocalTranscriptionModel
    }

    static func loadAIConfigurationValues(from context: InitializationContext, defaults: UserDefaults = .standard) -> AIConfigurationValues {
        let legacyEnhancementsProviderSelectedModels = loadEnhancementsProviderSelectedModels(
            defaultMeetingSelection: context.loadedEnhancementsSelection,
            defaultDictationSelection: context.loadedDictationSelection,
            defaults: defaults
        )

        let enhancementsProviderRegistrations = loadEnhancementsProviderRegistrations(
            aiConfiguration: context.loadedAIConfiguration,
            meetingSelection: context.loadedEnhancementsSelection,
            dictationSelection: context.loadedDictationSelection,
            legacyProviderSelectedModels: legacyEnhancementsProviderSelectedModels,
            defaults: defaults
        )

        let normalizedMeetingSelection = normalizedEnhancementsSelection(
            context.loadedEnhancementsSelection,
            registrations: enhancementsProviderRegistrations
        )
        let normalizedDictationSelection = normalizedEnhancementsSelection(
            context.loadedDictationSelection,
            registrations: enhancementsProviderRegistrations
        )

        let enhancementsProviderSelectedModelsByRegistration = loadEnhancementsProviderSelectedModelsByRegistration(
            registrations: enhancementsProviderRegistrations,
            legacyProviderSelectedModels: legacyEnhancementsProviderSelectedModels,
            meetingSelection: normalizedMeetingSelection,
            dictationSelection: normalizedDictationSelection,
            defaults: defaults
        )

        let transcriptionDictationSelection = loadTranscriptionDictationSelection(defaults: defaults)
        let transcriptionProviderSelectedModels = loadTranscriptionProviderSelectedModels(
            defaultDictationSelection: transcriptionDictationSelection,
            defaults: defaults
        )
        let meetingTranscriptionLocalModel = loadMeetingTranscriptionLocalModel(
            transcriptionProviderSelectedModels: transcriptionProviderSelectedModels,
            defaults: defaults
        )

        return AIConfigurationValues(
            aiConfiguration: context.loadedAIConfiguration,
            enhancementsAISelection: normalizedMeetingSelection,
            enhancementsDictationAISelection: normalizedDictationSelection,
            enhancementsProviderSelectedModels: legacyEnhancementsProviderSelectedModels,
            enhancementsProviderRegistrations: enhancementsProviderRegistrations,
            enhancementsProviderSelectedModelsByRegistration: enhancementsProviderSelectedModelsByRegistration,
            transcriptionDictationSelection: transcriptionDictationSelection,
            transcriptionProviderSelectedModels: transcriptionProviderSelectedModels,
            meetingTranscriptionLocalModel: meetingTranscriptionLocalModel
        )
    }
}
