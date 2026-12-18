import Foundation

/// When this install stops opening. Apps signed with a free Apple ID get a profile
/// that lasts 7 days; after that iOS won't launch the app until it's installed again.
enum SigningInfo {
    struct Validity {
        let created: Date
        let expires: Date

        /// 1 when just installed, 0 when it has run out.
        func remaining(at now: Date) -> Double {
            let total = expires.timeIntervalSince(created)
            guard total > 0 else { return 0 }
            return min(max(expires.timeIntervalSince(now) / total, 0), 1)
        }
    }

    /// Read once from the provisioning profile Xcode put in the app. Nil in the Simulator
    /// and in App Store or TestFlight builds, which carry no profile.
    static let validity: Validity? = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-fakeSigningExpiry") {
            let now = Date.now
            return Validity(created: now.addingTimeInterval(-2.3 * 86_400), expires: now.addingTimeInterval(4.7 * 86_400))
        }
        #endif
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        // The profile is a signed envelope around a plain XML property list: cut that out and read it.
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else { return nil }
        let xml = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: xml, format: nil) as? [String: Any],
              let expires = plist["ExpirationDate"] as? Date else { return nil }
        let created = plist["CreationDate"] as? Date ?? expires.addingTimeInterval(-7 * 86_400)
        return Validity(created: created, expires: expires)
    }()
}
