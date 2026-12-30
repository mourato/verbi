import Foundation
import VerbiCoreCommon
import VerbiCoreDomain

extension AppSettingsStore {
    struct AudioAndLanguageSettingsValues {
        let selectedLanguage: AppLanguage
        let audioDevicePriority: [String]
        let useSystemDefaultInput: Bool
        let microphoneWhenChargingUID: String?
        let microphoneOnBatteryUID: String?
        let recordingMediaHandlingMode: RecordingMediaHandlingMode
        let audioDuckingLevelPercent: Int
        let autoIncreaseMicrophoneVolume: Bool
        let removeSilenceBeforeProcessing: Bool
    }

    static func loadAudioAndLanguageSettings(defaults: UserDefaults = .standard) -> AudioAndLanguageSettingsValues {
        let hasRecordingMediaHandlingMode = defaults.object(forKey: Keys.recordingMediaHandlingMode) != nil
        let hasDuckingEnabled = defaults.object(forKey: Keys.audioDuckingEnabled) != nil
        let hasDuckingLevel = defaults.object(forKey: Keys.audioDuckingLevelPercent) != nil

        let recordingMediaHandlingMode: RecordingMediaHandlingMode
        let audioDuckingLevelPercent: Int

        if hasRecordingMediaHandlingMode {
            recordingMediaHandlingMode = loadEnum(
                forKey: Keys.recordingMediaHandlingMode,
                defaultValue: .none,
                defaults: defaults
            )
            audioDuckingLevelPercent = AppSettingsStore.clampedAudioDuckingLevelPercent(
                loadInt(
                    forKey: Keys.audioDuckingLevelPercent,
                    defaultValue: defaultAudioDuckingLevelPercent,
                    defaults: defaults
                )
            )
            defaults.set(recordingMediaHandlingMode.usesDucking, forKey: Keys.audioDuckingEnabled)
        } else if !hasDuckingEnabled,
                  !hasDuckingLevel,
                  defaults.bool(forKey: Keys.muteOutputDuringRecording)
        {
            recordingMediaHandlingMode = .duckAudio
            audioDuckingLevelPercent = 0
            defaults.set(recordingMediaHandlingMode.rawValue, forKey: Keys.recordingMediaHandlingMode)
            defaults.set(recordingMediaHandlingMode.usesDucking, forKey: Keys.audioDuckingEnabled)
            defaults.set(audioDuckingLevelPercent, forKey: Keys.audioDuckingLevelPercent)
        } else {
            recordingMediaHandlingMode = loadBoolDefaultIfUnset(
                forKey: Keys.audioDuckingEnabled,
                defaultValue: false,
                defaults: defaults
            ) ? .duckAudio : .none
            audioDuckingLevelPercent = AppSettingsStore.clampedAudioDuckingLevelPercent(
                loadInt(
                    forKey: Keys.audioDuckingLevelPercent,
                    defaultValue: defaultAudioDuckingLevelPercent,
                    defaults: defaults
                )
            )
            defaults.set(recordingMediaHandlingMode.rawValue, forKey: Keys.recordingMediaHandlingMode)
        }

        return AudioAndLanguageSettingsValues(
            selectedLanguage: loadEnum(forKey: Keys.selectedLanguage, defaultValue: .system, defaults: defaults),
            audioDevicePriority: defaults.stringArray(forKey: Keys.audioDevicePriority) ?? [],
            useSystemDefaultInput: loadBoolDefaultIfUnset(forKey: Keys.useSystemDefaultInput, defaultValue: true, defaults: defaults),
            microphoneWhenChargingUID: defaults.string(forKey: Keys.microphoneWhenChargingUID),
            microphoneOnBatteryUID: defaults.string(forKey: Keys.microphoneOnBatteryUID),
            recordingMediaHandlingMode: recordingMediaHandlingMode,
            audioDuckingLevelPercent: audioDuckingLevelPercent,
            autoIncreaseMicrophoneVolume: defaults.bool(forKey: Keys.autoIncreaseMicrophoneVolume),
            removeSilenceBeforeProcessing: loadBoolDefaultIfUnset(
                forKey: Keys.removeSilenceBeforeProcessing,
                defaultValue: false,
                defaults: defaults
            )
        )
    }
}
