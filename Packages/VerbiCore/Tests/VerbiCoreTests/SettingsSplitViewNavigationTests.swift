import SwiftUI
@testable import VerbiCore
@testable import VerbiCoreUI
import XCTest

final class SettingsSplitViewNavigationTests: XCTestCase {
    func testAllPrimaryAndSystemSectionsHaveValidDestinations() {
        let allSidebarSections = SettingsSection.visibleSections
        for section in allSidebarSections {
            let destination = section.destination
            XCTAssertEqual(destination.section, section)
            XCTAssertFalse(section.title.isEmpty)
            XCTAssertFalse(section.icon.isEmpty)
            XCTAssertFalse(section.selectedSidebarIcon.isEmpty)
        }
    }
}
