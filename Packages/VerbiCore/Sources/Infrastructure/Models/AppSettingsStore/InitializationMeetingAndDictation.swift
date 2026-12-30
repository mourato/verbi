import Foundation
import VerbiCoreCommon
import VerbiCoreDomain

extension AppSettingsStore {
    static func loadMeetingSummarySettings(defaults: UserDefaults = .standard) -> MeetingSummarySettingsValues {
        var prompts: [PostProcessingPrompt] = []
        if let data = defaults.data(forKey: Keys.meetingPrompts),
           let decoded = try? JSONDecoder().decode([PostProcessingPrompt].self, from: data)
        {
            prompts = decoded
        }

        let detectionMode = migrateMeetingDetectionModeIfNeeded(defaults: defaults)

        return MeetingSummarySettingsValues(
            meetingTypeAutoDetectEnabled: defaults.bool(forKey: Keys.meetingTypeAutoDetectEnabled),
            meetingSummaryOutputLanguage: loadEnum(forKey: Keys.meetingSummaryOutputLanguage, defaultValue: .original, defaults: defaults),
            meetingPrompts: prompts,
            summaryExportFolder: loadURLBookmark(forKey: Keys.summaryExportFolder, defaults: defaults),
            summaryTemplate: defaults.string(forKey: Keys.summaryTemplate) ?? defaultSummaryTemplate,
            summaryTemplateEnabled: loadBoolDefaultIfUnset(forKey: Keys.summaryTemplateEnabled, defaultValue: true, defaults: defaults),
            autoExportSummaries: defaults.bool(forKey: Keys.autoExportSummaries),
            summaryExportSafetyPolicyLevel: SummaryExportSafetyPolicyLevel(rawValue: defaults.string(forKey: Keys.summaryExportSafetyPolicyLevel) ?? "") ?? .standard,
            meetingNotesHotkeyEnabled: loadBoolDefaultIfUnset(forKey: Keys.meetingNotesHotkeyEnabled, defaultValue: true, defaults: defaults),
            meetingNotesShortcutDefinition: {
                guard defaults.object(forKey: Keys.meetingNotesShortcutDefinition) != nil else {
                    return defaultMeetingNotesShortcutDefinition
                }
                return loadDecoded(ShortcutDefinition.self, forKey: Keys.meetingNotesShortcutDefinition, defaults: defaults)
            }(),
            meetingNotesTranslucentPanel: loadBoolDefaultIfUnset(forKey: Keys.meetingNotesTranslucentPanel, defaultValue: true, defaults: defaults),
            meetingNotesShowOnAllSpaces: loadBoolDefaultIfUnset(forKey: Keys.meetingNotesShowOnAllSpaces, defaultValue: true, defaults: defaults),
            meetingNotesHideFromScreenCapture: defaults.bool(forKey: Keys.meetingNotesHideFromScreenCapture),
            meetingNotesAutoSizeHeight: loadBoolDefaultIfUnset(forKey: Keys.meetingNotesAutoSizeHeight, defaultValue: true, defaults: defaults),
            meetingNotesEditorTheme: defaults.string(forKey: Keys.meetingNotesEditorTheme) ?? "",
            meetingNotesTextSize: AppSettingsStore.normalizedMeetingNotesTextSize(
                defaults.object(forKey: Keys.meetingNotesTextSize) as? Int ?? AppSettingsStore.defaultMeetingNotesTextSize
            ),
            meetingNotesLastEditedCalendarEventIdentifier: defaults
                .string(forKey: Keys.meetingNotesLastEditedCalendarEventIdentifier),
            meetingQnAEnabled: loadBoolDefaultIfUnset(forKey: Keys.meetingQnAEnabled, defaultValue: true, defaults: defaults),
            meetingDetectionMode: detectionMode,
            meetingRemindersEnabled: detectionMode != .off,
            meetingReminderLeadMinutes: defaults.object(forKey: Keys.meetingReminderLeadMinutes) as? Int ?? 15,
            meetingReminderOverlayLeadSeconds: defaults.object(forKey: Keys.meetingReminderOverlayLeadSeconds) as? Int ?? 0,
            meetingReminderOverlayEnabled: loadBoolDefaultIfUnset(forKey: Keys.meetingReminderOverlayEnabled, defaultValue: true, defaults: defaults),
            meetingReminderAlertSoundEnabled: defaults.bool(forKey: Keys.meetingReminderAlertSoundEnabled),
            meetingReminderMirrorAllScreens: defaults.bool(forKey: Keys.meetingReminderMirrorAllScreens)
        )
    }

    static func loadDictationRulesAndWebTargets(
        contextAwareness: ContextAwarenessSettingsValues,
        dictationSelection: EnhancementsAISelection,
        transcriptionSelection: TranscriptionProviderSelection = .default,
        inputLanguageCode: String? = nil,
        textHandlingPolicy: DictationTextHandlingPolicy = .init(),
        defaults: UserDefaults = .standard
    ) -> DictationRulesAndWebTargetsValues {
        let defaultDictationStyle = defaultDictationStyle(
            contextAwarenessEnabled: contextAwareness.contextAwarenessEnabled,
            includeClipboard: contextAwareness.contextAwarenessIncludeClipboard,
            includeWindowOCR: contextAwareness.contextAwarenessIncludeWindowOCR,
            includeAccessibilityText: contextAwareness.contextAwarenessIncludeAccessibilityText,
            redactSensitiveData: contextAwareness.contextAwarenessRedactSensitiveData,
            dictationSelection: dictationSelection,
            textHandlingPolicy: textHandlingPolicy,
            transcriptionConfiguration: DictationTranscriptionConfiguration(
                selection: transcriptionSelection,
                inputLanguageCode: inputLanguageCode
            )
        )

        let loadedStyles = loadDecoded([DictationStyle].self, forKey: Keys.dictationStyles, defaults: defaults) ?? [defaultDictationStyle]
        let migratedStyles = migrateLegacyDictationStyles(
            loadedStyles,
            dictationSelection: dictationSelection,
            transcriptionSelection: transcriptionSelection,
            inputLanguageCode: inputLanguageCode,
            textHandlingPolicy: textHandlingPolicy
        )
        if migratedStyles != loadedStyles {
            if let data = try? JSONEncoder().encode(migratedStyles) {
                defaults.set(data, forKey: Keys.dictationStyles)
            }
        }

        return DictationRulesAndWebTargetsValues(
            markdownTargetBundleIdentifiers: loadDecoded([String].self, forKey: Keys.markdownTargetBundleIdentifiers, defaults: defaults) ?? defaultMarkdownTargetBundleIdentifiers,
            dictationAppRules: normalizedDictationAppRules(loadDecoded([DictationApplicationRule].self, forKey: Keys.dictationAppRules, defaults: defaults) ?? defaultDictationAppRules),
            dictationStyles: normalizedDictationStyles(
                migratedStyles,
                defaultStyle: defaultDictationStyle
            ),
            vocabularyReplacementRules: normalizedVocabularyReplacementRules(loadDecoded([VocabularyReplacementRule].self, forKey: Keys.vocabularyReplacementRules, defaults: defaults) ?? []),
            vocabularyTerms: normalizedVocabularyTerms(loadDecoded([VocabularyTerm].self, forKey: Keys.vocabularyTerms, defaults: defaults) ?? []),
            markdownWebTargets: loadDecoded([DictationWebContext].self, forKey: Keys.markdownWebTargets, defaults: defaults) ?? defaultMarkdownWebTargets,
            webTargetBrowserBundleIdentifiers: loadDecoded([String].self, forKey: Keys.webTargetBrowserBundleIdentifiers, defaults: defaults) ?? defaultWebTargetBrowserBundleIdentifiers,
            monitoredMeetingBundleIdentifiers: loadDecoded([String].self, forKey: Keys.monitoredMeetingBundleIdentifiers, defaults: defaults) ?? defaultMonitoredMeetingBundleIdentifiers,
            webMeetingTargets: loadDecoded([WebMeetingTarget].self, forKey: Keys.webMeetingTargets, defaults: defaults) ?? defaultWebMeetingTargets
        )
    }
}
