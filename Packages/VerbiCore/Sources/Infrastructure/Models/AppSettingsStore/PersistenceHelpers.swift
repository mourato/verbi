import Foundation
import VerbiCoreDomain

extension AppSettingsStore {
    static let calendarKeyRetentionInterval: TimeInterval = 7 * 24 * 60 * 60

    static func isValidHTTPURLString(_ value: String) -> Bool {
        guard let url = URL(string: value),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme)
        else {
            return false
        }

        return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func save(_ value: some Encodable, forKey key: String) {
        if let data = try? JSONEncoder().encode(value) {
            userDefaults.set(data, forKey: key)
        }
    }

    func applyLanguage(_ language: AppLanguage) {
        switch language {
        case .system:
            userDefaults.removeObject(forKey: "AppleLanguages")
        case .english:
            userDefaults.set(["en"], forKey: "AppleLanguages")
        case .portuguese:
            userDefaults.set(["pt"], forKey: "AppleLanguages")
        }
    }
}

extension AppSettingsStore: DictionaryPersistenceStore {
    public func persistDictionary(terms: [VocabularyTerm], rules: [VocabularyReplacementRule]) throws {
        let normalizedTerms = Self.normalizedVocabularyTerms(terms)
        let encoder = JSONEncoder()
        let termsData = try encoder.encode(normalizedTerms)
        let rulesData = try encoder.encode(rules)

        userDefaults.set(termsData, forKey: Keys.vocabularyTerms)
        userDefaults.set(rulesData, forKey: Keys.vocabularyReplacementRules)

        guard let savedTerms = userDefaults.data(forKey: Keys.vocabularyTerms),
              savedTerms == termsData,
              let savedRules = userDefaults.data(forKey: Keys.vocabularyReplacementRules),
              savedRules == rulesData
        else {
            throw DictionaryPersistenceError.saveVerificationFailed
        }

        vocabularyTerms = normalizedTerms
        vocabularyReplacementRules = rules
    }
}
