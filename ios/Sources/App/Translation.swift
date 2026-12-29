import Foundation

extension String {
    /// This text in the iPhone's language. Only for names that come from a list, since Xcode finds the others itself.
    nonisolated var translated: String { Bundle.main.localizedString(forKey: self, value: self, table: nil) }
}
