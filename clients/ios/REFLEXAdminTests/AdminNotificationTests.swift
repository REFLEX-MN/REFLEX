import XCTest
import REFLEXCore
@testable import REFLEXAdmin

final class AdminNotificationTests: XCTestCase {
    func testNotificationDraftBuildsSystemPayload() {
        var draft = AdminNotificationDraft()
        draft.userId = "user-1"
        draft.type = .system
        draft.title = "  System Update "
        draft.body = "  Hello there "

        let input = draft.makeInput()

        XCTAssertNotNil(input)
        XCTAssertEqual(input?.userId, "user-1")
        XCTAssertEqual(input?.type, .system)
        XCTAssertEqual(input?.title, "System Update")
        XCTAssertEqual(input?.body, "Hello there")
        XCTAssertEqual(input?.payload["type"], "system")
        XCTAssertEqual(input?.payload["notification_type"], "system")
    }

    func testNotificationDraftAddsDeepLinkPayloadForOrderAndProductTypes() {
        var orderDraft = AdminNotificationDraft()
        orderDraft.userId = "user-1"
        orderDraft.type = .orderUpdate
        orderDraft.title = "Order moved"
        orderDraft.body = "Your order is now processing."
        orderDraft.orderId = " order-123 "

        let orderInput = orderDraft.makeInput()

        XCTAssertEqual(orderInput?.payload["orderId"], "order-123")
        XCTAssertEqual(orderInput?.payload["order_id"], "order-123")

        var productDraft = AdminNotificationDraft()
        productDraft.userId = "user-1"
        productDraft.type = .newArrival
        productDraft.title = "New arrival"
        productDraft.body = "Fresh stock."
        productDraft.productId = " product-99 "

        let productInput = productDraft.makeInput()

        XCTAssertEqual(productInput?.payload["productId"], "product-99")
        XCTAssertEqual(productInput?.payload["product_id"], "product-99")
    }

    func testNotificationDraftCanSendToAllWithoutUserId() {
        var draft = AdminNotificationDraft()
        draft.sendToAll = true
        draft.type = .system
        draft.title = "Broadcast"
        draft.body = "To everyone"

        let input = draft.makeInput()

        XCTAssertNotNil(input)
        XCTAssertEqual(input?.sendToAll, true)
        XCTAssertNil(input?.userId)
    }

    func testNotificationComposerSendClearsMessageFieldsAndStoresResult() async {
        let users = [makeUser(id: "user-1", role: .customer)]
        let userService = MockUserService(users: users)
        let result = AdminNotificationDispatchResult(
            notification: NotificationRecord(
                id: "notification-1",
                userId: "user-1",
                type: .system,
                title: "System Update",
                body: "We refreshed your timeline.",
                payload: ["type": "system"],
                isRead: false,
                createdAt: Date(timeIntervalSince1970: 0)
            ),
            successCount: 1,
            failureCount: 0,
            skippedByPreference: false
        )
        let notificationService = MockNotificationService(sendResult: .success(result))
        let store = await MainActor.run {
            AdminNotificationComposerStore(
                userService: userService,
                notificationService: notificationService
            )
        }

        await store.reload()
        await MainActor.run {
            store.selectUser(users[0])
            store.draft.title = "System Update"
            store.draft.body = "We refreshed your timeline."
        }

        let success = await store.send()

        XCTAssertTrue(success)
        await MainActor.run {
            XCTAssertEqual(notificationService.sentInputs.count, 1)
            XCTAssertEqual(notificationService.sentInputs.first?.userId, "user-1")
            XCTAssertEqual(store.deliveryResult?.successCount, 1)
            XCTAssertEqual(store.draft.title, "")
            XCTAssertEqual(store.draft.body, "")
            XCTAssertEqual(store.searchText, "Test User")
        }
    }

    func testNotificationComposerUpdateTypeClearsIrrelevantRouteFields() async {
        let store = await MainActor.run { AdminNotificationComposerStore() }

        await MainActor.run {
            store.draft.orderId = "order-1"
            store.draft.productId = "product-1"
            store.updateType(.orderUpdate)
            XCTAssertEqual(store.draft.orderId, "order-1")
            XCTAssertEqual(store.draft.productId, "")

            store.draft.productId = "product-1"
            store.updateType(.system)
            XCTAssertEqual(store.draft.orderId, "")
            XCTAssertEqual(store.draft.productId, "")
        }
    }

    func testComposerDefaultsToPromotionType() {
        // Promotion respects each customer's push setting; system does not.
        XCTAssertEqual(AdminNotificationDraft().type, .promotion)
    }

    func testLivePushNeedsSavedLiveAndSendsOnce() async {
        let saved = AdminHomeConfig(
            live: AdminHomeLiveConfig(active: true, url: "https://www.facebook.com/reflex.example/live", title: "Шинэ цуглуулга")
        )
        let notifications = MockNotificationService()
        let store = await MainActor.run {
            HomeConfigStore(service: StubHomeConfigService(config: saved), notificationService: notifications)
        }
        await store.reload()

        // Unsaved live edits block the push until saved.
        await MainActor.run { store.draft.liveTitle = "Өөр гарчиг" }
        await store.notifyCustomersAboutLive()
        XCTAssertTrue(notifications.sentInputs.isEmpty)

        await MainActor.run { store.draft.liveTitle = "Шинэ цуглуулга" }
        await store.notifyCustomersAboutLive()
        await store.notifyCustomersAboutLive()

        XCTAssertEqual(notifications.sentInputs.count, 1)
        XCTAssertEqual(notifications.sentInputs.first?.title, "Шинэ цуглуулга")
        XCTAssertEqual(notifications.sentInputs.first?.sendToAll, true)
        await MainActor.run {
            XCTAssertTrue(store.hasSentLiveNotice)
            XCTAssertFalse(store.canNotifyLive)
        }
    }
}

private struct StubHomeConfigService: AdminHomeConfigServicing {
    let config: AdminHomeConfig

    func fetchHomeConfig() async throws -> AdminHomeConfig { config }
    func saveHomeConfig(_ config: AdminHomeConfig) async throws -> AdminHomeConfig { config }
}
