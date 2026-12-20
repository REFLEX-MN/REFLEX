import XCTest
@testable import REFLEXCore

final class UserRolePermissionsTests: XCTestCase {
    func testStaffCanUseAdminAppWithoutFullAdminAccess() {
        let staff = User(id: "staff", role: .staff, createdAt: Date())

        XCTAssertTrue(staff.hasAdminAppAccess)
        XCTAssertFalse(staff.isAdmin)
        XCTAssertFalse(staff.role.hasFullAdminAccess)
        XCTAssertFalse(staff.role.canManagePayments)
        XCTAssertTrue(staff.role.canManageCatalog)
    }

    func testAdminKeepsFullAdminAccess() {
        let admin = User(id: "admin", role: .admin, createdAt: Date())

        XCTAssertTrue(admin.hasAdminAppAccess)
        XCTAssertTrue(admin.isAdmin)
        XCTAssertTrue(admin.role.hasFullAdminAccess)
        XCTAssertTrue(admin.role.canManagePayments)
        XCTAssertTrue(admin.role.canManageCatalog)
    }

    func testCustomerHasNoAdminAppAccess() {
        let customer = User(id: "customer", role: .customer, createdAt: Date())

        XCTAssertFalse(customer.hasAdminAppAccess)
        XCTAssertFalse(customer.isAdmin)
        XCTAssertFalse(customer.role.canManageCatalog)
    }
}
