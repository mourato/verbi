import Foundation
import VerbiCoreCommon

public enum PreviewRuntime {
    public static var isRunning: Bool {
        AppIdentity.isRunningPreviews
    }
}
