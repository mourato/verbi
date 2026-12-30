import Foundation
import VerbiCoreInfrastructure

public final class PreviewKeychainProvider: KeychainProvider, @unchecked Sendable {
    private var values: [String: String] = [:]

    public init() {}

    public func store(_ value: String, for key: KeychainManager.Key) throws {
        values[key.rawValue] = value
    }

    public func retrieve(for key: KeychainManager.Key) throws -> String? {
        values[key.rawValue]
    }

    public func delete(for key: KeychainManager.Key) throws {
        values.removeValue(forKey: key.rawValue)
    }

    public func exists(for key: KeychainManager.Key) -> Bool {
        values[key.rawValue] != nil
    }

    public func retrieveAPIKey(for provider: LLMProvider) throws -> String? {
        values[apiKeyStorageKey(for: provider)]
    }

    public func retrieveAPIKeys(for providers: [LLMProvider]) throws -> [LLMProvider: String] {
        var result: [LLMProvider: String] = [:]
        for provider in providers {
            if let value = try retrieveAPIKey(for: provider) {
                result[provider] = value
            }
        }
        return result
    }

    public func existsAPIKey(for provider: LLMProvider) -> Bool {
        values[apiKeyStorageKey(for: provider)] != nil
    }

    public func storeAPIKey(_ value: String, for registrationID: UUID) throws {
        values[registrationStorageKey(for: registrationID)] = value
    }

    public func retrieveAPIKey(for registrationID: UUID) throws -> String? {
        values[registrationStorageKey(for: registrationID)]
    }

    public func retrieveAPIKeys(for registrationIDs: [UUID]) throws -> [UUID: String] {
        var result: [UUID: String] = [:]
        for registrationID in registrationIDs {
            if let value = try retrieveAPIKey(for: registrationID) {
                result[registrationID] = value
            }
        }
        return result
    }

    public func existsAPIKey(for registrationID: UUID) -> Bool {
        values[registrationStorageKey(for: registrationID)] != nil
    }

    public func deleteAPIKey(for registrationID: UUID) throws {
        values.removeValue(forKey: registrationStorageKey(for: registrationID))
    }

    public func storeTranscriptionAPIKey(_ value: String, for provider: TranscriptionProvider) throws {
        values[transcriptionStorageKey(for: provider)] = value
    }

    public func retrieveTranscriptionAPIKey(for provider: TranscriptionProvider) throws -> String? {
        values[transcriptionStorageKey(for: provider)]
    }

    public func existsTranscriptionAPIKey(for provider: TranscriptionProvider) -> Bool {
        values[transcriptionStorageKey(for: provider)] != nil
    }

    public func deleteTranscriptionAPIKey(for provider: TranscriptionProvider) throws {
        values.removeValue(forKey: transcriptionStorageKey(for: provider))
    }

    private func apiKeyStorageKey(for provider: LLMProvider) -> String {
        "preview.apiKey.\(provider.rawValue)"
    }

    private func registrationStorageKey(for registrationID: UUID) -> String {
        "preview.registration.\(registrationID.uuidString)"
    }

    private func transcriptionStorageKey(for provider: TranscriptionProvider) -> String {
        "preview.transcriptionAPIKey.\(provider.rawValue)"
    }
}
