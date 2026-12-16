import Foundation

/// Public links for the store listing. Empty until they exist: an empty one is simply not shown (nothing invented).
/// Fill them before sending a build to the App Store (see docs/APPSTORE.md).
enum AppInfo {
    /// Web page with the privacy policy (the text of `docs/legal/privacidad.md`).
    static let privacyPolicyURL = ""
    /// Support contact: a web page or a `mailto:` address.
    static let supportURL = ""

    static var privacyPolicy: URL? { privacyPolicyURL.isEmpty ? nil : URL(string: privacyPolicyURL) }
    static var support: URL? { supportURL.isEmpty ? nil : URL(string: supportURL) }
}
