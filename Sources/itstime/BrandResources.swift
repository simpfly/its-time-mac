import Foundation

enum BrandResources {
    static let bundle: Bundle? = {
        // SwiftPM's generated accessor looks beside the executable or in the
        // build checkout. Distributed apps keep resources in Contents/Resources.
        if Bundle.main.bundleURL.pathExtension == "app" {
            return Bundle.main.resourceURL
                .flatMap { Bundle(url: $0.appendingPathComponent("itstime_itstime.bundle")) }
        }
        return Bundle.module
    }()
}
