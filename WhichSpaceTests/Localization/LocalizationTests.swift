import Foundation
import Testing

struct LocalizationTests {
    /// All supported languages in Localizable.xcstrings
    private static let expectedLanguages: Set<String> = [
        "ar", "bg", "ca", "cs", "da", "de", "el", "en", "en-GB", "es",
        "fa", "fi", "fr", "he", "hi", "hu", "id", "it", "ja", "ko",
        "mk", "ms", "nb", "nl", "nn", "pa-Aran", "pl", "ps", "pt", "pt-BR",
        "ro", "ru", "sk", "sr", "sv", "th", "tr", "uk", "ur", "vi",
        "zh-Hans", "zh-Hant", "zh-HK",
    ]

    private static let catalogURL: URL = .init(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // Remove LocalizationTests.swift
        .deletingLastPathComponent() // Remove Localization
        .deletingLastPathComponent() // Remove WhichSpaceTests
        .appendingPathComponent("WhichSpace")
        .appendingPathComponent("Localization")
        .appendingPathComponent("Localizable.xcstrings")

    // MARK: - Tests

    /// The build copies Serbian for readers who chose Latin script, and English
    /// for readers of Punjabi in Gurmukhi. Each falls back to German here.
    @Test("each reader gets a script they can read", arguments: [
        ("sr-RS", "sr"), ("sr-Cyrl-RS", "sr"), ("sr-Latn-RS", "sr-Latn"), ("sr-Latn-ME", "sr-Latn"),
        ("pa-IN", "pa"), ("pa-Guru-IN", "pa"), ("pa-Aran", "pa-Aran"), ("pa-Aran-PK", "pa-Aran"),
    ])
    func matchesScript(preferred: String, expected: String) {
        #expect(Bundle.preferredLocalizations(
            from: Bundle.main.localizations, forPreferences: [preferred, "de"]
        ).first == expected)
    }

    @Test("copied languages hold everything the original does", arguments: [("sr", "sr-Latn"), ("en", "pa")])
    func copiesWholeLanguage(original: String, copy: String) throws {
        let files = { (language: String) in
            let url = try #require(Bundle.main.url(forResource: language, withExtension: "lproj"))
            return try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
                .reduce(into: [String: Data]()) { $0[$1.lastPathComponent] = try Data(contentsOf: $1) }
        }
        #expect(try files(original) == files(copy))
    }

    @Test("all expected languages exist")
    func allExpectedLanguagesExist() throws {
        let catalog = try loadCatalog()
        let actualLanguages = allLanguages(in: catalog)

        let missingLanguages = Self.expectedLanguages.subtracting(actualLanguages)
        let unexpectedLanguages = actualLanguages.subtracting(Self.expectedLanguages)

        #expect(
            missingLanguages.isEmpty,
            "Missing language entries: \(missingLanguages.sorted().joined(separator: ", "))"
        )
        #expect(
            unexpectedLanguages.isEmpty,
            "Unexpected language entries: \(unexpectedLanguages.sorted().joined(separator: ", "))"
        )
    }

    @Test("no missing translations")
    func noMissingTranslations() throws {
        let catalog = try loadCatalog()
        let keys = catalog.strings.keys.sorted()
        var failures: [String] = []

        for language in Self.expectedLanguages.sorted() {
            var missingKeys: [String] = []
            for key in keys {
                guard let localization = catalog.strings[key]?.localizations[language],
                      hasTranslation(localization)
                else {
                    missingKeys.append(key)
                    continue
                }
            }

            if !missingKeys.isEmpty {
                failures.append(
                    "\(language): missing \(missingKeys.count) key(s): " +
                        "\(missingKeys.joined(separator: ", "))"
                )
            }
        }

        #expect(
            failures.isEmpty,
            "Languages with missing translations:\n\(failures.joined(separator: "\n"))"
        )
    }

    @Test("no extra translations")
    func noExtraTranslations() throws {
        let catalog = try loadCatalog()
        var failures: [String] = []

        for (key, entry) in catalog.strings {
            let languages = Set(entry.localizations.keys)
            let unexpectedLanguages = languages.subtracting(Self.expectedLanguages)

            if !unexpectedLanguages.isEmpty {
                failures.append(
                    "\(key): unexpected language entries: " +
                        "\(unexpectedLanguages.sorted().joined(separator: ", "))"
                )
            }
        }

        #expect(
            failures.isEmpty,
            "Strings with unexpected language entries:\n\(failures.sorted().joined(separator: "\n"))"
        )
    }

    /// A value the code already knows belongs in the string, spelled out in
    /// every locale, goes stale the moment the code changes it.
    @Test("no hardcoded app name in translations")
    func noHardcodedAppName() throws {
        let catalog = try loadCatalog()
        var failures: [String] = []

        for (key, entry) in catalog.strings {
            let languages = entry.localizations
                .filter { $0.value.stringUnit?.value?.contains("WhichSpace") == true }
                .keys
            if !languages.isEmpty {
                failures.append("\(key): \(languages.sorted().joined(separator: ", "))")
            }
        }

        #expect(
            failures.isEmpty,
            "Use a %@ specifier fed by AppInfo.appName instead:\n\(failures.sorted().joined(separator: "\n"))"
        )
    }

    /// A translation that drops a specifier renders the wrong text, so every
    /// locale has to carry the same set the source language does.
    @Test("format specifiers match the source language")
    func formatSpecifiersMatchSourceLanguage() throws {
        let catalog = try loadCatalog()
        var failures: [String] = []

        for (key, entry) in catalog.strings {
            guard let source = entry.localizations[catalog.sourceLanguage]?.stringUnit?.value else {
                continue
            }
            let expected = Self.formatSpecifiers(in: source)
            for (language, localization) in entry.localizations {
                guard let value = localization.stringUnit?.value else {
                    continue
                }
                let actual = Self.formatSpecifiers(in: value)
                if actual != expected {
                    failures.append(
                        "\(key) (\(language)): expected \(expected.joined(separator: " ")), " +
                            "found \(actual.joined(separator: " "))"
                    )
                }
            }
        }

        #expect(
            failures.isEmpty,
            "Translations with mismatched format specifiers:\n\(failures.sorted().joined(separator: "\n"))"
        )
    }

    // MARK: - Helpers

    private static func formatSpecifiers(in value: String) -> [String] {
        let pattern = /%(?:\d+\$)?(?:ll|l|hh|h|z|t|q)?[@diouxXeEfFgGaAcsp%]/
        return value.matches(of: pattern).map { String($0.output) }.sorted()
    }

    private func loadCatalog() throws -> StringCatalog {
        let data = try Data(contentsOf: Self.catalogURL)
        return try JSONDecoder().decode(StringCatalog.self, from: data)
    }

    private func allLanguages(in catalog: StringCatalog) -> Set<String> {
        var languages: Set<String> = [catalog.sourceLanguage]
        for entry in catalog.strings.values {
            languages.formUnion(entry.localizations.keys)
        }
        return languages
    }

    private func hasTranslation(_ localization: Localization) -> Bool {
        if let value = localization.stringUnit?.value, !value.isEmpty {
            return true
        }
        if let plural = localization.variations?.plural,
           plural.values.contains(where: { ($0.stringUnit?.value?.isEmpty == false) })
        {
            return true
        }
        if let device = localization.variations?.device,
           device.values.contains(where: { ($0.stringUnit?.value?.isEmpty == false) })
        {
            return true
        }
        return false
    }
}

private struct StringCatalog: Decodable {
    let sourceLanguage: String
    let strings: [String: StringEntry]
    let version: String?
}

private struct StringEntry: Decodable {
    let localizations: [String: Localization]

    private enum CodingKeys: String, CodingKey {
        case localizations
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        localizations = try container.decodeIfPresent([String: Localization].self, forKey: .localizations) ?? [:]
    }
}

private struct Localization: Decodable {
    let stringUnit: StringUnit?
    let variations: Variations?
}

private struct StringUnit: Decodable {
    let value: String?
}

private struct Variations: Decodable {
    let plural: [String: Variation]
    let device: [String: Variation]

    private enum CodingKeys: String, CodingKey {
        case plural
        case device
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        plural = try container.decodeIfPresent([String: Variation].self, forKey: .plural) ?? [:]
        device = try container.decodeIfPresent([String: Variation].self, forKey: .device) ?? [:]
    }
}

private struct Variation: Decodable {
    let stringUnit: StringUnit?
}
