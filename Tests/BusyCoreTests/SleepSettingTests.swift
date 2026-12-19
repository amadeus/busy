import XCTest
@testable import BusyCore

final class SleepSettingTests: XCTestCase {
    func testHeaderAloneCannotConfirmRestoration() throws {
        let header = "System-wide power settings:\n"
        let settings = "Currently in use:\n sleep 0 (sleep prevented by Busy)\n"
        XCTAssertThrowsError(try SleepSetting.isDisabled(in: header))
        XCTAssertThrowsError(try SleepSetting.isDisabled(in: settings))
        XCTAssertThrowsError(try SleepSetting.isDisabled(in: header + "Currently in use:\n"))
        XCTAssertThrowsError(try SleepSetting.isDisabled(in: header + " SleepDisabled ?\n" + settings))
        XCTAssertTrue(try SleepSetting.isDisabled(in: header + " SleepDisabled 1\n" + settings))
        XCTAssertFalse(try SleepSetting.isDisabled(in: header + " SleepDisabled 0\n" + settings))
        XCTAssertFalse(try SleepSetting.isDisabled(in: header + settings))
    }
}
