import Foundation
import VerbiCoreCommon
import VerbiCoreDomain

extension AppSettingsStore {
    struct InitializationContext {
        var loadedAIConfiguration: AIConfiguration
        var loadedEnhancementsSelection: EnhancementsAISelection
        var loadedDictationSelection: EnhancementsAISelection
        var loadedAssistantShortcutDefinition: ShortcutDefinition?
        var loadedDictationShortcutDefinition: ShortcutDefinition?
        var loadedMeetingShortcutDefinition: ShortcutDefinition?
        var loadedIntegrations: [AssistantIntegrationConfig]?
        var loadedContextAwarenessEnabled: Bool
        var hasPersistedLegacyPerTargetBrowsers: Bool
        var hasGlobalBrowserSetting: Bool
    }

    struct InitializationValues {
        let context: InitializationContext
        let ai: AIConfigurationValues
        let postProcessing: PostProcessingSettingsValues
        let capabilities: CapabilitySettingsValues
        let audio: AudioAndLanguageSettingsValues
        let shortcuts: ShortcutActivationSettingsValues
        let gestures: (
            dictation: ModifierShortcutGesture?,
            assistant: ModifierShortcutGesture?,
            meeting: ModifierShortcutGesture?
        )
        let assistant: AssistantSettingsValues
        let meeting: MeetingSummarySettingsValues
        let contextAwareness: ContextAwarenessSettingsValues
        let dictation: DictationRulesAndWebTargetsValues
        let ui: UIAndIndicatorSettingsValues
        let smartSpacingAndCapitalizationEnabled: Bool
        let smartParagraphsEnabled: Bool
        let hasCompletedOnboarding: Bool
    }

    static func loadInitializationValues(defaults: UserDefaults = .standard) -> InitializationValues {
        let context = createInitializationContext(defaults: defaults)
        let ai = loadAIConfigurationValues(from: context, defaults: defaults)
        let postProcessing = loadPostProcessingSettings(defaults: defaults)
        let capabilities = loadCapabilitySettings(defaults: defaults)
        let audio = loadAudioAndLanguageSettings(defaults: defaults)
        let smartSpacingAndCapitalizationEnabled = loadBoolDefaultIfUnset(
            forKey: Keys.smartSpacingAndCapitalizationEnabled, defaultValue: true, defaults: defaults
        )
        let smartParagraphsEnabled = loadBoolDefaultIfUnset(
            forKey: Keys.smartParagraphsEnabled, defaultValue: true, defaults: defaults
        )
        let shortcuts = loadShortcutActivationSettings(defaults: defaults)
        let gestures = loadModifierShortcutGestures(defaults: defaults)
        let assistant = loadAssistantSettings(from: context, defaults: defaults)
        let meeting = loadMeetingSummarySettings(defaults: defaults)
        let contextAwareness = loadContextAwarenessSettings(from: context, defaults: defaults)
        let dictation = loadDictationRulesAndWebTargets(
            contextAwareness: contextAwareness,
            dictationSelection: ai.enhancementsDictationAISelection,
            transcriptionSelection: ai.transcriptionDictationSelection,
            inputLanguageCode: postProcessing.transcriptionInputLanguageHint.languageCode,
            textHandlingPolicy: DictationTextHandlingPolicy(
                autoCopyToClipboard: defaults.object(forKey: "autoCopyTranscriptionToClipboard") == nil
                    ? true : defaults.bool(forKey: "autoCopyTranscriptionToClipboard"),
                autoPasteToActiveApp: defaults.bool(forKey: "autoPasteTranscriptionToActiveApp"),
                smartSpacingAndCapitalization: smartSpacingAndCapitalizationEnabled,
                smartParagraphs: smartParagraphsEnabled
            ),
            defaults: defaults
        )
        let ui = loadUIAndIndicatorSettings(defaults: defaults)
        return InitializationValues(
            context: context,
            ai: ai,
            postProcessing: postProcessing,
            capabilities: capabilities,
            audio: audio,
            shortcuts: shortcuts,
            gestures: gestures,
            assistant: assistant,
            meeting: meeting,
            contextAwareness: contextAwareness,
            dictation: dictation,
            ui: ui,
            smartSpacingAndCapitalizationEnabled: smartSpacingAndCapitalizationEnabled,
            smartParagraphsEnabled: smartParagraphsEnabled,
            hasCompletedOnboarding: defaults.bool(forKey: Keys.hasCompletedOnboarding)
        )
    }

    static func createInitializationContext(defaults: UserDefaults = .standard) -> InitializationContext {
        migrateLegacyUserDefaultsDomainIfNeeded(defaults: defaults)

        let loadedAIConfiguration = loadAIConfiguration(defaults: defaults)
        let loadedEnhancementsSelection = loadEnhancementsAISelection(defaultingTo: loadedAIConfiguration, defaults: defaults)
        let loadedDictationSelection = loadEnhancementsDictationAISelection(defaultingTo: loadedEnhancementsSelection, defaults: defaults)
        let loadedAssistantShortcutDefinition = loadDecoded(
            ShortcutDefinition.self,
            forKey: Keys.assistantShortcutDefinition,
            defaults: defaults
        )
        let loadedDictationShortcutDefinition = loadDecoded(
            ShortcutDefinition.self,
            forKey: Keys.dictationShortcutDefinition,
            defaults: defaults
        )
        let loadedMeetingShortcutDefinition = loadDecoded(
            ShortcutDefinition.self,
            forKey: Keys.meetingShortcutDefinition,
            defaults: defaults
        )

        let loadedIntegrations = loadDecoded([AssistantIntegrationConfig].self, forKey: Keys.assistantIntegrations, defaults: defaults)
        let loadedContextAwarenessEnabled = defaults.bool(forKey: Keys.contextAwarenessEnabled)

        let hasPersistedMarkdownWebTargets = defaults.object(forKey: Keys.markdownWebTargets) != nil
        let hasPersistedWebMeetingTargets = defaults.object(forKey: Keys.webMeetingTargets) != nil
        let hasPersistedLegacyPerTargetBrowsers = hasPersistedMarkdownWebTargets || hasPersistedWebMeetingTargets
        let hasGlobalBrowserSetting = defaults.object(forKey: Keys.webTargetBrowserBundleIdentifiers) != nil

        return InitializationContext(
            loadedAIConfiguration: loadedAIConfiguration,
            loadedEnhancementsSelection: loadedEnhancementsSelection,
            loadedDictationSelection: loadedDictationSelection,
            loadedAssistantShortcutDefinition: loadedAssistantShortcutDefinition,
            loadedDictationShortcutDefinition: loadedDictationShortcutDefinition,
            loadedMeetingShortcutDefinition: loadedMeetingShortcutDefinition,
            loadedIntegrations: loadedIntegrations,
            loadedContextAwarenessEnabled: loadedContextAwarenessEnabled,
            hasPersistedLegacyPerTargetBrowsers: hasPersistedLegacyPerTargetBrowsers,
            hasGlobalBrowserSetting: hasGlobalBrowserSetting
        )
    }

    private static func migrateLegacyUserDefaultsDomainIfNeeded(defaults: UserDefaults = .standard) {
        guard defaults === UserDefaults.standard else { return }
        guard !defaults.bool(forKey: AppIdentity.userDefaultsDomainMigrationFlag) else {
            return
        }

        let currentDomainName = Bundle.main.bundleIdentifier ?? AppIdentity.bundleIdentifier
        var currentDomain = defaults.persistentDomain(forName: currentDomainName) ?? [:]

        if mergeLegacyDomains(into: &currentDomain, defaults: defaults) {
            defaults.setPersistentDomain(currentDomain, forName: currentDomainName)
        }
        defaults.set(true, forKey: AppIdentity.userDefaultsDomainMigrationFlag)
    }

    private static func mergeLegacyDomains(into currentDomain: inout [String: Any], defaults: UserDefaults) -> Bool {
        var didMerge = false
        for legacyDomainName in AppIdentity.legacyUserDefaultsDomains
            where mergeLegacyDomain(legacyDomainName, into: &currentDomain, defaults: defaults)
        {
            didMerge = true
        }
        return didMerge
    }

    private static func mergeLegacyDomain(
        _ legacyDomainName: String,
        into currentDomain: inout [String: Any],
        defaults: UserDefaults
    ) -> Bool {
        guard let legacyDomain = defaults.persistentDomain(forName: legacyDomainName) else {
            return false
        }
        guard !legacyDomain.isEmpty else {
            return false
        }

        var didMerge = false
        for (key, value) in legacyDomain where currentDomain[key] == nil {
            currentDomain[key] = value
            didMerge = true
        }
        return didMerge
    }

    struct CapabilitySettingsValues {
        let isMeetingTranscriptionEnabled: Bool
        let isAssistantEnabled: Bool
        let isAssistantIntegrationsEnabled: Bool
    }

    static func loadCapabilitySettings(defaults: UserDefaults = .standard) -> CapabilitySettingsValues {
        CapabilitySettingsValues(
            isMeetingTranscriptionEnabled: loadCapabilityToggle(
                forKey: Keys.isMeetingTranscriptionEnabled,
                defaultForNewInstall: false,
                defaultForExistingInstall: true,
                defaults: defaults
            ),
            isAssistantEnabled: loadCapabilityToggle(
                forKey: Keys.isAssistantEnabled,
                defaultForNewInstall: false,
                defaultForExistingInstall: true,
                defaults: defaults
            ),
            isAssistantIntegrationsEnabled: loadCapabilityToggle(
                forKey: Keys.isAssistantIntegrationsEnabled,
                defaultForNewInstall: false,
                defaultForExistingInstall: true,
                defaults: defaults
            )
        )
    }

    struct AssistantSettingsValues {
        let assistantShortcutActivationMode: ShortcutActivationMode
        let assistantUseEscapeToCancelRecording: Bool
        let assistantUseEnterToStopRecording: Bool
        let assistantSelectedPresetKey: PresetShortcutKey
        let assistantIntegrations: [AssistantIntegrationConfig]
        let assistantSelectedIntegrationId: UUID?
        let assistantRaycastEnabled: Bool
        let assistantRaycastDeepLink: String
    }

    static func loadAssistantSettings(from context: InitializationContext, defaults: UserDefaults = .standard) -> AssistantSettingsValues {
        let rawAssistantActivation = defaults.string(forKey: Keys.assistantShortcutActivationMode)
        let activationMode = rawAssistantActivation
            .flatMap { ShortcutActivationMode(rawValue: $0) } ?? .holdOrToggle

        let rawAssistantPresetKey = defaults.string(forKey: Keys.assistantSelectedPresetKey)
        let presetKey = rawAssistantPresetKey.flatMap { PresetShortcutKey(rawValue: $0) } ?? .custom

        let rawSelectedIntegrationId = defaults.string(forKey: Keys.assistantSelectedIntegrationId)

        return AssistantSettingsValues(
            assistantShortcutActivationMode: activationMode,
            assistantUseEscapeToCancelRecording: defaults.bool(forKey: Keys.assistantUseEscapeToCancelRecording),
            assistantUseEnterToStopRecording: false,
            assistantSelectedPresetKey: presetKey,
            assistantIntegrations: context.loadedIntegrations ?? [AssistantIntegrationConfig.defaultRaycast],
            assistantSelectedIntegrationId: rawSelectedIntegrationId.flatMap(UUID.init(uuidString:)),
            assistantRaycastEnabled: defaults.bool(forKey: Keys.assistantRaycastEnabled),
            assistantRaycastDeepLink: defaults.string(forKey: Keys.assistantRaycastDeepLink) ?? AssistantIntegrationConfig.defaultRaycastDeepLink
        )
    }

    struct MeetingSummarySettingsValues {
        let meetingTypeAutoDetectEnabled: Bool
        let meetingSummaryOutputLanguage: DictationOutputLanguage
        let meetingPrompts: [PostProcessingPrompt]
        let summaryExportFolder: URL?
        let summaryTemplate: String
        let summaryTemplateEnabled: Bool
        let autoExportSummaries: Bool
        let summaryExportSafetyPolicyLevel: SummaryExportSafetyPolicyLevel
        let meetingNotesHotkeyEnabled: Bool
        let meetingNotesShortcutDefinition: ShortcutDefinition?
        let meetingNotesTranslucentPanel: Bool
        let meetingNotesShowOnAllSpaces: Bool
        let meetingNotesHideFromScreenCapture: Bool
        let meetingNotesAutoSizeHeight: Bool
        let meetingNotesEditorTheme: String
        let meetingNotesTextSize: Int
        let meetingNotesLastEditedCalendarEventIdentifier: String?
        let meetingQnAEnabled: Bool
        let meetingDetectionMode: MeetingDetectionMode
        let meetingRemindersEnabled: Bool
        let meetingReminderLeadMinutes: Int
        let meetingReminderOverlayLeadSeconds: Int
        let meetingReminderOverlayEnabled: Bool
        let meetingReminderAlertSoundEnabled: Bool
        let meetingReminderMirrorAllScreens: Bool
    }

    struct ContextAwarenessSettingsValues {
        let contextAwarenessEnabled: Bool
        let contextAwarenessIncludeClipboard: Bool
        let contextAwarenessIncludeWindowOCR: Bool
        let contextAwarenessIncludeAccessibilityText: Bool
        let contextAwarenessRedactSensitiveData: Bool
        let contextAwarenessExcludedBundleIDs: [String]
    }

    static func loadContextAwarenessSettings(from context: InitializationContext, defaults: UserDefaults = .standard) -> ContextAwarenessSettingsValues {
        ContextAwarenessSettingsValues(
            contextAwarenessEnabled: context.loadedContextAwarenessEnabled,
            contextAwarenessIncludeClipboard: defaults.bool(forKey: Keys.contextAwarenessIncludeClipboard),
            contextAwarenessIncludeWindowOCR: defaults.bool(forKey: Keys.contextAwarenessIncludeWindowOCR),
            contextAwarenessIncludeAccessibilityText: loadBoolDefaultIfUnset(forKey: Keys.contextAwarenessIncludeAccessibilityText, defaultValue: true, defaults: defaults),
            contextAwarenessRedactSensitiveData: loadBoolDefaultIfUnset(forKey: Keys.contextAwarenessRedactSensitiveData, defaultValue: true, defaults: defaults),
            contextAwarenessExcludedBundleIDs: loadDecoded([String].self, forKey: Keys.contextAwarenessExcludedBundleIDs, defaults: defaults) ?? []
        )
    }

    struct DictationRulesAndWebTargetsValues {
        let markdownTargetBundleIdentifiers: [String]
        let dictationAppRules: [DictationApplicationRule]
        let dictationStyles: [DictationStyle]
        let vocabularyReplacementRules: [VocabularyReplacementRule]
        let vocabularyTerms: [VocabularyTerm]
        let markdownWebTargets: [DictationWebContext]
        let webTargetBrowserBundleIdentifiers: [String]
        let monitoredMeetingBundleIdentifiers: [String]
        let webMeetingTargets: [WebMeetingTarget]
    }

    struct UIAndIndicatorSettingsValues {
        let assistantBorderColor: AssistantBorderColor
        let assistantBorderStyle: AssistantBorderStyle
        let assistantBorderWidth: Double
        let assistantGlowSize: Double
        let recordingIndicatorEnabled: Bool
        let recordingIndicatorPosition: RecordingIndicatorPosition
        let recordingIndicatorAnimationSpeed: RecordingIndicatorAnimationSpeed
        let automaticRecordingConfirmationDelay: AutomaticMeetingRecordingConfirmationDelay
        let autoDeleteTranscriptions: Bool
        let autoDeletePeriodDays: Int
        let appAccentColor: AppThemeColor
        let appearanceMode: AppearanceMode
        let soundFeedbackEnabled: Bool
        let soundFeedbackCue: SoundFeedbackCue
        let soundFeedbackVolume: Float
        let recordingStartSound: SoundFeedbackSound
        let recordingStopSound: SoundFeedbackSound
        let showInMenuBar: Bool
        let showInDock: Bool
    }

    static func loadUIAndIndicatorSettings(defaults: UserDefaults = .standard) -> UIAndIndicatorSettingsValues {
        migrateLegacyAutomaticMeetingRecordingConfirmationDelayIfNeeded(defaults: defaults)
        let rawBorderColor = defaults.string(forKey: Keys.assistantBorderColor)
        let rawBorderStyle = defaults.string(forKey: Keys.assistantBorderStyle)
        let storedBorderWidth = defaults.object(forKey: Keys.assistantBorderWidth) as? NSNumber
        let storedGlowSize = defaults.object(forKey: Keys.assistantGlowSize) as? NSNumber
        if defaults.string(forKey: "recordingIndicatorStyle") == "none" {
            defaults.set(false, forKey: Keys.recordingIndicatorEnabled)
        }
        defaults.removeObject(forKey: "recordingIndicatorStyle")
        let rawIndicatorPosition = defaults.string(forKey: Keys.recordingIndicatorPosition)
        let rawIndicatorAnimationSpeed = defaults.string(forKey: Keys.recordingIndicatorAnimationSpeed)
        let rawConfirmationDelay = defaults.object(
            forKey: Keys.automaticRecordingConfirmationDelay
        ) as? Int

        let rawDays = defaults.object(forKey: Keys.autoDeletePeriodDays) as? Int
        let rawAccentColor = defaults.string(forKey: Keys.appAccentColor)
        let rawAppearanceMode = defaults.string(forKey: Keys.appearanceMode)

        let soundFeedback = SoundFeedbackCue.resolveMigratedSettings(
            keys: .init(
                enabled: Keys.soundFeedbackEnabled, cue: Keys.soundFeedbackCue,
                legacyStart: Keys.recordingStartSound, legacyStop: Keys.recordingStopSound
            ),
            defaults: defaults
        )
        let storedSoundVolume = (defaults.object(forKey: Keys.soundFeedbackVolume) as? NSNumber)?.floatValue
        let rawStartSound = defaults.string(forKey: Keys.recordingStartSound)
        let rawStopSound = defaults.string(forKey: Keys.recordingStopSound)

        return UIAndIndicatorSettingsValues(
            assistantBorderColor: rawBorderColor.flatMap { AssistantBorderColor(rawValue: $0) } ?? .green,
            assistantBorderStyle: rawBorderStyle.flatMap { AssistantBorderStyle(rawValue: $0) } ?? .stroke,
            assistantBorderWidth: max(1, storedBorderWidth?.doubleValue ?? 8),
            assistantGlowSize: max(0, storedGlowSize?.doubleValue ?? 20),
            recordingIndicatorEnabled: loadBoolDefaultIfUnset(forKey: Keys.recordingIndicatorEnabled, defaultValue: true, defaults: defaults),
            recordingIndicatorPosition: rawIndicatorPosition.flatMap { RecordingIndicatorPosition(rawValue: $0) } ?? .bottom,
            recordingIndicatorAnimationSpeed: rawIndicatorAnimationSpeed.flatMap { RecordingIndicatorAnimationSpeed(rawValue: $0) } ?? .normal,
            automaticRecordingConfirmationDelay: rawConfirmationDelay
                .flatMap { AutomaticMeetingRecordingConfirmationDelay(rawValue: $0) } ?? .seconds3,
            autoDeleteTranscriptions: defaults.bool(forKey: Keys.autoDeleteTranscriptions),
            autoDeletePeriodDays: rawDays ?? 30,
            appAccentColor: rawAccentColor.flatMap { AppThemeColor(rawValue: $0) } ?? .system,
            appearanceMode: rawAppearanceMode.flatMap { AppearanceMode(rawValue: $0) } ?? .system,
            soundFeedbackEnabled: soundFeedback.enabled,
            soundFeedbackCue: soundFeedback.cue,
            soundFeedbackVolume: SoundFeedbackCue.clampedVolume(storedSoundVolume ?? SoundFeedbackCue.defaultVolume),
            recordingStartSound: rawStartSound.flatMap { SoundFeedbackSound(rawValue: $0) } ?? .pop,
            recordingStopSound: rawStopSound.flatMap { SoundFeedbackSound(rawValue: $0) } ?? .glass,
            showInMenuBar: loadBoolDefaultIfUnset(forKey: Keys.showInMenuBar, defaultValue: true, defaults: defaults),
            showInDock: defaults.bool(forKey: Keys.showInDock)
        )
    }

    static func migrateLegacyAutomaticMeetingRecordingConfirmationDelayIfNeeded(defaults: UserDefaults = .standard) {
        let canonicalKey = Keys.automaticRecordingConfirmationDelay
        let legacyKey = Keys.legacyAutomaticConfirmationDelay
        let canonicalValue = defaults.object(forKey: canonicalKey)
        let legacyValue = defaults.object(forKey: legacyKey)

        if let legacyValue {
            defaults.set(legacyValue, forKey: canonicalKey)
        } else if let canonicalValue {
            defaults.set(canonicalValue, forKey: legacyKey)
        }
    }

    func finalizeInitialization(context: InitializationContext) {
        let shortcutConfig = ShortcutResolutionConfig(
            dictationModifierGesture: dictationModifierShortcutGesture,
            assistantModifierGesture: assistantModifierShortcutGesture,
            meetingModifierGesture: meetingModifierShortcutGesture,
            dictationPresetKey: dictationSelectedPresetKey,
            assistantPresetKey: assistantSelectedPresetKey,
            meetingPresetKey: meetingSelectedPresetKey,
            dictationActivationMode: dictationShortcutActivationMode,
            assistantActivationMode: assistantShortcutActivationMode,
            shortcutActivationMode: shortcutActivationMode
        )
        let defs = Self.resolveShortcutDefinitionsValues(
            from: context,
            config: shortcutConfig
        )
        dictationShortcutDefinition = defs.dictation
        assistantShortcutDefinition = defs.assistant
        meetingShortcutDefinition = defs.meeting
        dictationModifierShortcutGesture = defs.dictation?.asModifierShortcutGesture
        assistantModifierShortcutGesture = defs.assistant?.asModifierShortcutGesture
        meetingModifierShortcutGesture = defs.meeting?.asModifierShortcutGesture

        if defs.dictation != nil {
            dictationSelectedPresetKey = .custom
            selectedPresetKey = .custom
        }
        if defs.assistant != nil {
            assistantSelectedPresetKey = .custom
        }
        if defs.meeting != nil {
            meetingSelectedPresetKey = .custom
        }

        if contextAwarenessEnabled {
            contextAwarenessIncludeAccessibilityText = true
        }

        let shouldMigrateLegacyAssistantIntegration = context.loadedIntegrations == nil
        if shouldMigrateLegacyAssistantIntegration {
            var migratedRaycast = AssistantIntegrationConfig.defaultRaycast
            migratedRaycast.isEnabled = assistantRaycastEnabled
            migratedRaycast.deepLink = AssistantIntegrationConfig.defaultRaycastDeepLink
            assistantIntegrations = [migratedRaycast]
            assistantSelectedIntegrationId = migratedRaycast.id
        }

        if assistantSelectedIntegrationId == nil {
            assistantSelectedIntegrationId = assistantIntegrations.first?.id
        }

        synchronizeAssistantIntegrationsState()
        save(assistantIntegrations, forKey: Keys.assistantIntegrations)

        if context.loadedDictationShortcutDefinition == nil {
            save(dictationShortcutDefinition, forKey: Keys.dictationShortcutDefinition)
        }
        if context.loadedAssistantShortcutDefinition == nil {
            save(assistantShortcutDefinition, forKey: Keys.assistantShortcutDefinition)
        }
        if context.loadedMeetingShortcutDefinition == nil {
            save(meetingShortcutDefinition, forKey: Keys.meetingShortcutDefinition)
        }

        if let selectedID = assistantSelectedIntegrationId {
            userDefaults.set(selectedID.uuidString, forKey: Keys.assistantSelectedIntegrationId)
        } else {
            userDefaults.removeObject(forKey: Keys.assistantSelectedIntegrationId)
        }

        userDefaults.set(assistantRaycastEnabled, forKey: Keys.assistantRaycastEnabled)
        userDefaults.set(assistantRaycastDeepLink, forKey: Keys.assistantRaycastDeepLink)
        userDefaults.removeObject(forKey: Keys.assistantUseEnterToStopRecording)

        if context.hasPersistedLegacyPerTargetBrowsers, !context.hasGlobalBrowserSetting {
            migrateWebTargetBrowsersToGlobalSettingIfNeeded()
        }

        migrateLegacyAudioDevicePriorityToPowerSelectionIfNeeded()
        migrateLegacyMarkdownTargetsToDictationAppRulesIfNeeded()
        migrateLegacyWebTargetBrowsersToDictationAppRulesIfNeeded()
        removeRetiredDictionaryQuickAddShortcutIfNeeded()
        backfillEnhancementsSelectionModelsIfNeeded()
        migrateEnhancementsProviderRegistrationAPIKeysIfNeeded()
        applyLanguage(selectedLanguage)
    }

    public func removeRetiredDictionaryQuickAddShortcutIfNeeded() {
        userDefaults.removeObject(forKey: Keys.retiredDictionaryQuickAddShortcutDefinition)
    }

    public func migrateLegacyAudioDevicePriorityToPowerSelectionIfNeeded() {
        let defaults = userDefaults
        let hasChargingSelection = defaults.object(forKey: Keys.microphoneWhenChargingUID) != nil
        let hasBatterySelection = defaults.object(forKey: Keys.microphoneOnBatteryUID) != nil

        guard !hasChargingSelection, !hasBatterySelection, let firstLegacyUID = audioDevicePriority.first?.trimmingCharacters(in: .whitespacesAndNewlines),
              !firstLegacyUID.isEmpty
        else {
            return
        }

        microphoneWhenChargingUID = firstLegacyUID
        microphoneOnBatteryUID = firstLegacyUID
    }
}
