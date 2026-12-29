import Foundation

enum UsageAnalyticsReporter {
    static let eventName = "app became active"
    static let enabledDefaultsKey = "MarkdownPreview.shareAnonymousUsageAnalytics"
    static let installationIDDefaultsKey = "MarkdownPreview.analyticsInstallationID"
    static let lastCaptureDayDefaultsKey = "MarkdownPreview.analyticsLastCaptureDay"

    private static let captureURL = URL(string: "https://us.i.posthog.com/i/v0/e/")!

    static var currentArchitecture: String {
#if arch(arm64)
        "arm64"
#elseif arch(x86_64)
        "x86_64"
#else
        "unknown"
#endif
    }

    /// The first language in System Settings, without its region: "de",
    /// "zh-Hans". Not the language the reader chose for this app.
    static var systemLanguage: String {
        languageWithoutRegion(AppLanguageSetting.systemLanguagePreferences().first
                              ?? Locale.preferredLanguages.first)
    }

    /// The version as About This Mac shows it: "27.2", or "27.2.1" for a patch.
    static func versionString(_ version: OperatingSystemVersion) -> String {
        let base = "\(version.majorVersion).\(version.minorVersion)"
        return version.patchVersion == 0 ? base : "\(base).\(version.patchVersion)"
    }

    /// Keeps the language and a script the identifier names ("zh-Hans-CN" →
    /// "zh-Hans") and drops the region, which `locale_region` already covers.
    static func languageWithoutRegion(_ identifier: String?) -> String {
        guard let identifier else { return "unknown" }
        let components = Locale.Language.Components(identifier: identifier)
        guard let language = components.languageCode?.identifier, !language.isEmpty else {
            return "unknown"
        }
        return [language, components.script?.identifier].compactMap { $0 }.joined(separator: "-")
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 10
        return URLSession(configuration: configuration)
    }()

    static var isEnabled: Bool {
        get { isEnabled(defaults: .standard) }
        set {
            setEnabled(newValue, defaults: .standard)
            if newValue {
                recordAppBecameActive()
            }
        }
    }

    static func isEnabled(defaults: UserDefaults) -> Bool {
        guard let stored = defaults.object(forKey: enabledDefaultsKey) as? NSNumber else {
            return true
        }
        return stored.boolValue
    }

    static func setEnabled(_ enabled: Bool, defaults: UserDefaults) {
        defaults.set(enabled, forKey: enabledDefaultsKey)
    }

    static func installationID(defaults: UserDefaults) -> String {
        if let stored = defaults.string(forKey: installationIDDefaultsKey),
           UUID(uuidString: stored) != nil {
            return stored
        }

        let generated = UUID().uuidString.lowercased()
        defaults.set(generated, forKey: installationIDDefaultsKey)
        return generated
    }

    static func shouldCapture(on date: Date, defaults: UserDefaults) -> Bool {
        defaults.object(forKey: lastCaptureDayDefaultsKey) as? Int != utcDay(for: date)
    }

    static func markCaptureAttempt(on date: Date, defaults: UserDefaults) {
        defaults.set(utcDay(for: date), forKey: lastCaptureDayDefaultsKey)
    }

    private static func utcDay(for date: Date) -> Int {
        Int(floor(date.timeIntervalSince1970 / 86_400))
    }

    static func makeRequest(
        projectToken: String,
        installationID: String,
        appVersion: String,
        macOSMajorVersion: Int,
        macOSVersion: String,
        architecture: String,
        localeRegion: String,
        systemLanguage: String,
        renderer: String
    ) -> URLRequest? {
        let token = projectToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.hasPrefix("phc_"), UUID(uuidString: installationID) != nil else {
            return nil
        }

        let payload: [String: Any] = [
            "api_key": token,
            "event": eventName,
            "distinct_id": installationID,
            "properties": [
                "$geoip_disable": true,
                "$process_person_profile": false,
                "app_version": appVersion,
                "macos_major_version": macOSMajorVersion,
                "macos_version": macOSVersion,
                "architecture": architecture,
                "locale_region": localeRegion,
                "system_language": systemLanguage,
                // "web" or "native": the share of active installations on
                // the native renderer decides when it can replace the web view.
                "renderer": renderer
            ]
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            return nil
        }

        var request = URLRequest(url: captureURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return request
    }

    static func recordAppBecameActive(
        bundle: Bundle = .main,
        defaults: UserDefaults = .standard,
        now: Date = Date()
    ) {
#if DEBUG
        return
#else
        guard isEnabled(defaults: defaults),
              shouldCapture(on: now, defaults: defaults),
              let token = bundle.object(forInfoDictionaryKey: "PostHogProjectToken") as? String,
              let request = makeRequest(
                  projectToken: token,
                  installationID: installationID(defaults: defaults),
                  appVersion: bundle.object(
                      forInfoDictionaryKey: "CFBundleShortVersionString"
                  ) as? String ?? "unknown",
                  macOSMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
                  macOSVersion: versionString(ProcessInfo.processInfo.operatingSystemVersion),
                  architecture: currentArchitecture,
                  localeRegion: Locale.current.region?.identifier ?? "unknown",
                  systemLanguage: systemLanguage,
                  renderer: RendererSetting.current.rawValue
              ) else {
            return
        }

        // One attempt per UTC day is sufficient for DAU and MAU, and avoids
        // sending another request every time the app is reactivated.
        markCaptureAttempt(on: now, defaults: defaults)
        session.dataTask(with: request).resume()
#endif
    }
}
