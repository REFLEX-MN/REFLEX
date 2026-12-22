import XCTest
@testable import REFLEXCore

final class AdminServiceTests: XCTestCase {
    func testAdminProductDoesNotInventStockForEmptyServerInventory() async throws {
        let apiClient = MockAPIClient()
        var payload = productPayload(id: "empty-stock", sortOrder: 1)
        payload["stock"] = [String: Int]()
        apiClient.register(.get, path: "/v1/admin/products", payload: [payload])
        let products = try await AdminService(apiClient: apiClient).fetchAllProducts()
        XCTAssertEqual(products.first?.stock, [:])
        XCTAssertEqual(products.first?.totalStock, 0)
    }

    func testProductUpdateSendsEditorStockInsteadOfRefetchedBaseline() async throws {
        let apiClient = MockAPIClient()
        apiClient.register(.get, path: "/v1/admin/products", payload: [productPayload(id: "product-1", sortOrder: 1)])
        apiClient.register(.put, path: "/v1/admin/products/product-1", payload: productPayload(id: "product-1", sortOrder: 1))
        var input = ProductInput()
        input.name = "Rename after reservation"
        input.stock = ["M": 6]
        input.expectedStock = ["M": 6]
        try await AdminService(apiClient: apiClient).updateProduct(id: "product-1", input)
        let update = try XCTUnwrap(apiClient.requests.first { $0.path == "/v1/admin/products/product-1" })
        XCTAssertEqual(update.encodedBody?["expectedStock"] as? [String: Int], ["M": 6])
        XCTAssertEqual(update.encodedBody?["stock"] as? [String: Int], ["M": 6])
    }

    func testStockUpdatesSendBaselineBeforeChangingQuantity() async throws {
        for decrease in [false, true] {
            let apiClient = MockAPIClient()
            apiClient.register(.get, path: "/v1/admin/products", payload: [productPayload(id: "product-1", sortOrder: 1)])
            apiClient.register(.put, path: "/v1/admin/products/product-1", payload: productPayload(id: "product-1", sortOrder: 1))
            let service = AdminService(apiClient: apiClient)
            if decrease {
                try await service.decreaseStock(productId: "product-1", size: .m, quantity: 1)
            } else {
                try await service.updateStock(productId: "product-1", size: .m, count: 8)
            }
            XCTAssertEqual(apiClient.requests.last?.encodedBody?["expectedStock"] as? [String: Int], ["M": 5])
            XCTAssertEqual(apiClient.requests.last?.encodedBody?["stock"] as? [String: Int], ["M": decrease ? 4 : 8])
        }
    }

    func testOrderLookupFallsBackOnlyForAnOlderBackend() async throws {
        for code in ["not_found", "order_not_found"] {
            let client = MockAPIClient()
            let path = "/v1/admin/orders/order-1"
            client.registerFailure(.get, path: path, error: BackendAPIError.server(
                statusCode: 404, response: .init(error: "Not found", code: code, details: nil)
            ))
            client.register(.get, path: "/v1/admin/orders", payload: [orderPayload(id: "order-1")])

            let order = try await AdminService(apiClient: client).fetchOrder(id: "order-1")

            let legacy = code == "not_found"
            XCTAssertEqual(order?.id, legacy ? "order-1" : nil)
            XCTAssertEqual(client.requests.map(\.path), legacy ? [path, "/v1/admin/orders"] : [path])
        }
    }

    func testRefundAmountRejectsAmbiguousOrInvalidInput() {
        for text in ["", "10,000", "10 000", "10.5", "-1", "0", "1e3", "NaN", "20001"] {
            XCTAssertNil(AdminRefundRequestInput.parseAmount(text, maximum: 20000), text)
        }
        XCTAssertEqual(AdminRefundRequestInput.parseAmount(" 10000 ", maximum: 20000), 10000)
        XCTAssertEqual(AdminRefundRequestInput.parseAmount("20000", maximum: 20000), 20000)
    }

    func testRefundSettlementKeepsServerFulfillmentAndPaymentState() async throws {
        for paymentStatus in ["refunded", "paid"] {
            let client = MockAPIClient()
            var original = orderPayload(id: "delivered-order")
            original["status"] = "delivered"
            original["paymentStatus"] = "paid"
            var settled = original
            settled["paymentStatus"] = paymentStatus
            settled["refundRequest"] = [
                "orderId": "delivered-order", "requestedBy": "admin-1", "reason": "Return",
                "externalReference": "LOCAL-REFUND", "amount": paymentStatus == "paid" ? 500 : 1000,
                "status": "confirmed", "createdAt": "2025-01-01T00:00:00.000Z",
                "confirmedAt": "2025-01-02T00:00:00.000Z",
            ] as [String: Any]
            client.register(.get, path: "/v1/admin/orders/delivered-order", payload: original)
            client.register(.patch, path: "/v1/admin/orders/delivered-order/status", payload: settled)

            let updated = try await AdminService(apiClient: client).updateOrderPaymentStatus(
                orderId: "delivered-order", paymentStatus: .refunded
            )

            XCTAssertEqual(client.requests.last?.encodedBody?["status"] as? String, "cancelled")
            XCTAssertEqual(client.requests.last?.encodedBody?["paymentStatus"] as? String, "refunded")
            XCTAssertEqual(updated.status, .delivered)
            XCTAssertEqual(updated.paymentStatus.rawValue, paymentStatus)
            XCTAssertEqual(updated.refundRequest?.status, "confirmed")
            XCTAssertEqual(updated.refundRequest?.externalReference, "LOCAL-REFUND")
        }
    }

    func testFetchedOrderItemsDecodeNullableColor() async throws {
        let client = MockAPIClient()
        var payload = orderPayload(id: "order-color")
        payload["items"] = [
            ["productId": "dress", "productName": "Dress", "size": "M", "quantity": 1, "unitPrice": 120000, "color": "Black"],
            ["productId": "dress", "productName": "Dress", "size": "M", "quantity": 1, "unitPrice": 120000, "color": NSNull()],
            ["productId": "dress", "productName": "Dress", "size": "M", "quantity": 1, "unitPrice": 120000],
        ]
        client.register(.get, path: "/v1/admin/orders", payload: [payload])
        let orders = try await AdminService(apiClient: client).fetchAllOrders()
        XCTAssertEqual(orders.first?.items.map(\.color), ["Black", nil, nil])
    }

    func testCreateProductAppendsNextSortOrder() async throws {
        let apiClient = MockAPIClient()
        apiClient.register(.get, path: "/v1/admin/products", payload: [
            productPayload(id: "product-1", sortOrder: 2),
            productPayload(id: "product-2", sortOrder: 7),
        ])
        apiClient.register(.post, path: "/v1/admin/products", payload: productPayload(id: "product-3", sortOrder: 8))

        let service = AdminService(apiClient: apiClient)
        var input = ProductInput()
        input.name = "New Product"
        input.description = "Created in test"
        input.price = 120_000
        input.existingImageURLs = ["https://example.com/product.jpg"]
        input.sizes = [.m]
        input.stock = ["M": 5]

        _ = try await service.createProduct(input)

        XCTAssertEqual(apiClient.requests.map(\.path), ["/v1/admin/products", "/v1/admin/products"])
        XCTAssertEqual(apiClient.requests.last?.encodedBody?["sortOrder"] as? Int, 8)
    }

    func testUpdateProductPreservesExistingSortOrder() async throws {
        let apiClient = MockAPIClient()
        apiClient.register(.get, path: "/v1/admin/products", payload: [
            productPayload(id: "product-1", sortOrder: 11, images: ["https://example.com/current.jpg"]),
        ])
        apiClient.register(.put, path: "/v1/admin/products/product-1", payload: productPayload(id: "product-1", sortOrder: 11))

        let service = AdminService(apiClient: apiClient)
        var input = ProductInput()
        input.name = "Updated Product"
        input.description = "Updated in test"
        input.price = 210_000
        input.existingImageURLs = ["https://example.com/current.jpg"]
        input.sizes = [.l]
        input.stock = ["L": 3]

        try await service.updateProduct(id: "product-1", input)

        XCTAssertEqual(apiClient.requests.count, 2)
        XCTAssertEqual(apiClient.requests.last?.encodedBody?["sortOrder"] as? Int, 11)
    }

    func testUpdateProductSendsImageColorMetadata() async throws {
        let apiClient = MockAPIClient()
        apiClient.register(.get, path: "/v1/admin/products", payload: [
            productPayload(id: "product-1", sortOrder: 4, images: [
                "https://example.com/black.jpg",
                "https://example.com/red.jpg",
            ]),
        ])
        apiClient.register(.put, path: "/v1/admin/products/product-1", payload: productPayload(id: "product-1", sortOrder: 4))

        let service = AdminService(apiClient: apiClient)
        var input = ProductInput()
        input.name = "Updated Product"
        input.description = "Updated in test"
        input.price = 210_000
        input.existingImageURLs = [
            "https://example.com/black.jpg",
            "https://example.com/red.jpg",
        ]
        input.colors = ["Black", "Red"]
        input.existingImageColors = ["https://example.com/black.jpg": "Black"]
        input.sizes = [.m]
        input.stock = ["M": 3]

        try await service.updateProduct(id: "product-1", input)

        let images = try XCTUnwrap(apiClient.requests.last?.encodedBody?["images"] as? [[String: Any]])
        XCTAssertEqual(images[0]["color"] as? String, "Black")
        XCTAssertNil(images[1]["color"])
    }

    func testUpdateProductSendsExpectedStockNullsAndDeletesOnlyRemovedOpenedMedia() async throws {
        let apiClient = MockAPIClient()
        // Another admin added new.jpg after this form opened.
        apiClient.register(.get, path: "/v1/admin/products", payload: [
            productPayload(id: "product-1", sortOrder: 1, images: [
                "https://example.com/kept.jpg",
                "https://example.com/removed.jpg",
                "https://example.com/new.jpg",
            ]),
        ])
        apiClient.register(.put, path: "/v1/admin/products/product-1", payload: productPayload(id: "product-1", sortOrder: 1))

        let service = AdminService(apiClient: apiClient)
        var input = ProductInput()
        input.name = "Coat"
        input.price = 100_000
        input.existingImageURLs = ["https://example.com/kept.jpg"]
        input.openedMediaURLs = ["https://example.com/kept.jpg", "https://example.com/removed.jpg"]
        input.sizes = [.m]
        input.stock = ["M": 6]
        input.expectedStock = ["M": 4]

        try await service.updateProduct(id: "product-1", input)

        let body = try XCTUnwrap(apiClient.requests.first { $0.method == .put }?.encodedBody)
        XCTAssertEqual(body["expectedStock"] as? [String: Int], ["M": 4])
        XCTAssertTrue(body["salePrice"] is NSNull)
        XCTAssertTrue(body["categoryId"] is NSNull)
        XCTAssertTrue(body["externalUrl"] is NSNull)

        let deletedURLs = apiClient.requests
            .filter { $0.path == "/v1/admin/media" && $0.method == .delete }
            .compactMap { $0.queryItems?.first { $0.name == "url" }?.value }
        XCTAssertEqual(deletedURLs, ["https://example.com/removed.jpg"])
    }

    func testUpdateDeletedProductFailsWithoutSaving() async {
        let apiClient = MockAPIClient()
        apiClient.register(.get, path: "/v1/admin/products", payload: [[String: Any]]())

        let service = AdminService(apiClient: apiClient)
        var input = ProductInput()
        input.name = "Coat"
        input.sizes = [.m]
        input.stock = ["M": 1]

        do {
            try await service.updateProduct(id: "product-1", input)
            XCTFail("Expected productDeleted")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Энэ бараа устгагдсан байна")
        }
        XCTAssertFalse(apiClient.requests.contains { $0.method == .put })
    }

    func testUnsupportedVideoTypeStopsSaveBeforeAnyUpload() async {
        let apiClient = MockAPIClient()
        let service = AdminService(apiClient: apiClient)
        var input = ProductInput()
        input.name = "Coat"
        input.images = [Data([0x01])]
        input.videos = [ProductVideoInput(data: Data([0x01]), fileExtension: "avi", contentType: "video/x-msvideo")]

        do {
            _ = try await service.createProduct(input)
            XCTFail("Expected videoTypeNotSupported")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Зөвхөн MP4 эсвэл MOV видео оруулна уу")
        }
        XCTAssertTrue(apiClient.requests.isEmpty)
    }

    func testOversizedVideoStopsSaveBeforeAnyUpload() async {
        let apiClient = MockAPIClient()
        let service = AdminService(apiClient: apiClient)
        var input = ProductInput()
        input.name = "Coat"
        input.images = [Data([0x01])]
        input.videos = [ProductVideoInput(data: Data(count: AdminService.maxVideoUploadBytes + 1))]

        do {
            _ = try await service.createProduct(input)
            XCTFail("Expected videoTooLarge")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Видео хэт том байна (30MB-аас бага байх ёстой)")
        }
        XCTAssertTrue(apiClient.requests.isEmpty)
    }

    func testCreateCategoryWithTakenIdShowsClearError() async throws {
        let apiClient = MockAPIClient()
        apiClient.registerFailure(.put, path: "/v1/admin/categories/dresses", error: BackendAPIError.server(
            statusCode: 409,
            response: BackendErrorResponse(error: "Category exists", code: "category_exists", details: nil)
        ))

        let service = AdminService(apiClient: apiClient)
        do {
            try await service.createCategoryWithId("dresses", name: "Даашинз", icon: nil, imageURL: nil, sortOrder: 0)
            XCTFail("Expected categoryAlreadyExists")
        } catch {
            XCTAssertEqual(error.localizedDescription, AdminError.categoryAlreadyExists.localizedDescription)
        }
        // A blank icon goes out as explicit null so edits can clear it.
        XCTAssertTrue(apiClient.requests.first?.encodedBody?["icon"] is NSNull)
        XCTAssertEqual(apiClient.requests.first?.encodedBody?["createOnly"] as? Bool, true)
    }

    func testFetchAllProductsAcceptsLegacyProductAliases() async throws {
        let apiClient = MockAPIClient()
        apiClient.register(.get, path: "/v1/admin/products", payload: [
            legacyProductPayload(id: "legacy-product"),
        ])

        let service = AdminService(apiClient: apiClient)
        let products = try await service.fetchAllProducts()

        XCTAssertEqual(products.count, 1)
        XCTAssertEqual(products[0].id, "legacy-product")
        XCTAssertEqual(products[0].images, ["https://example.com/legacy.jpg"])
        XCTAssertTrue(products[0].isFeatured)
        XCTAssertTrue(products[0].isNewArrival)
        XCTAssertTrue(products[0].isActive)
        XCTAssertEqual(products[0].sortOrder, 0)
        XCTAssertEqual(products[0].totalStock, 5)
        XCTAssertNotNil(products[0].createdAt)
    }

    func testFetchAllProductsNeverInventsStockWhenNoneIsSaved() async throws {
        let apiClient = MockAPIClient()
        apiClient.register(.get, path: "/v1/admin/products", payload: [
            legacyProductPayload(id: "no-stock", overrides: ["stock": [String: Int]()]),
        ])

        let products = try await AdminService(apiClient: apiClient).fetchAllProducts()

        // Kept empty (not zero-filled) so it stays the exact expectedStock
        // baseline the backend compares against.
        XCTAssertEqual(products[0].stock, [:])
        XCTAssertTrue(products[0].isOutOfStock)
    }

    func testFetchAllProductsFallsBackToUpdatedAtWhenCreatedAtIsMissing() async throws {
        let apiClient = MockAPIClient()
        apiClient.register(.get, path: "/v1/admin/products", payload: [
            legacyProductPayload(
                id: "timestamp-fallback",
                overrides: [
                    "createdAt": NSNull(),
                    "updatedAt": "2025-02-03T10:11:12.000Z",
                ]
            ),
        ])

        let service = AdminService(apiClient: apiClient)
        let products = try await service.fetchAllProducts()

        XCTAssertEqual(products.count, 1)
        XCTAssertEqual(products[0].createdAt, ISO8601DateFormatter.reflexFractionalSeconds.date(from: "2025-02-03T10:11:12.000Z"))
    }

    func testFetchAllOrdersAndUsersOmitArtificialLimits() async throws {
        let apiClient = MockAPIClient()
        apiClient.register(.get, path: "/v1/admin/orders", payload: [orderPayload(id: "order-1")])
        apiClient.register(.get, path: "/v1/admin/users", payload: [userPayload(id: "user-1")])

        let service = AdminService(apiClient: apiClient)

        _ = try await service.fetchAllOrders()
        _ = try await service.fetchAllUsers()

        XCTAssertEqual(apiClient.requests.count, 2)
        XCTAssertNil(apiClient.requests[0].queryItems)
        XCTAssertNil(apiClient.requests[1].queryItems)
    }

    func testCreateCampaignPersistsCollectionLinkType() async throws {
        let apiClient = MockAPIClient()
        apiClient.register(.post, path: "/v1/admin/campaigns", payload: campaignPayload(id: "campaign-1", linkType: "collection", linkId: "winter-2026"))

        let service = AdminService(apiClient: apiClient)
        var input = CampaignInput()
        input.title = "Winter Collection"
        input.existingImageURL = "https://example.com/campaign.jpg"
        input.linkType = .collection
        input.linkId = "winter-2026"

        _ = try await service.createCampaign(input)

        XCTAssertEqual(apiClient.requests.last?.encodedBody?["linkType"] as? String, "collection")
        XCTAssertEqual(apiClient.requests.last?.encodedBody?["linkId"] as? String, "winter-2026")
    }

    func testFetchAllCampaignsRestoresCollectionLinkType() async throws {
        let apiClient = MockAPIClient()
        apiClient.register(.get, path: "/v1/admin/campaigns", payload: [
            campaignPayload(id: "campaign-1", linkType: "collection", linkId: "winter-2026"),
        ])

        let service = AdminService(apiClient: apiClient)
        let campaigns = try await service.fetchAllCampaigns()

        XCTAssertEqual(campaigns.count, 1)
        XCTAssertEqual(campaigns[0].linkType, .collection)
        XCTAssertEqual(campaigns[0].linkId, "winter-2026")
    }

    func testFetchDashboardOverviewUsesBackendDashboardEndpoint() async throws {
        let apiClient = MockAPIClient()
        apiClient.register(.get, path: "/v1/admin/dashboard", payload: dashboardPayload())

        let service = AdminService(apiClient: apiClient)
        let overview = try await service.fetchDashboardOverview()

        XCTAssertEqual(apiClient.requests.map(\.path), ["/v1/admin/dashboard"])
        XCTAssertEqual(overview.activeProducts, 12)
        XCTAssertEqual(overview.pendingOrders, 4)
        XCTAssertEqual(overview.actionablePayments, 5)
        XCTAssertEqual(overview.feedback.featureRequests, 3)
    }

    func testFetchDuplicateProductReportMapsGroups() async throws {
        let apiClient = MockAPIClient()
        apiClient.register(.post, path: "/v1/admin/maintenance/find-duplicate-products", payload: duplicateReportPayload())

        let service = AdminService(apiClient: apiClient)
        let report = try await service.fetchDuplicateProductReport()

        XCTAssertEqual(report.totalProducts, 42)
        XCTAssertEqual(report.duplicateGroups.count, 1)
        XCTAssertEqual(report.duplicateGroups[0].products.count, 2)
        XCTAssertEqual(report.duplicateGroups[0].products[1].id, "product-2")
    }

    func testDeleteDuplicateProductsSendsRequestBody() async throws {
        let apiClient = MockAPIClient()
        apiClient.register(.post, path: "/v1/admin/maintenance/delete-duplicate-products", payload: [
            "deleted": 2,
            "storageObjectsDeleted": 4,
        ])

        let service = AdminService(apiClient: apiClient)
        let result = try await service.deleteDuplicateProducts(
            productIDs: ["product-1", "product-2"],
            deleteStorageObjects: true
        )

        XCTAssertEqual(result.deleted, 2)
        XCTAssertEqual(result.storageObjectsDeleted, 4)
        XCTAssertEqual(apiClient.requests.last?.encodedBody?["productIds"] as? [String], ["product-1", "product-2"])
        XCTAssertEqual(apiClient.requests.last?.encodedBody?["deleteStorageObjects"] as? Bool, true)
    }

    func testApplySeedManifestPostsParsedJSONBody() async throws {
        let apiClient = MockAPIClient()
        apiClient.register(.post, path: "/v1/admin/maintenance/seed", payload: seedResultPayload())

        let service = AdminService(apiClient: apiClient)
        let result = try await service.applySeedManifest(json: """
        {
          "categories": [
            {
              "id": "outerwear",
              "name": "Outerwear",
              "icon": "snowflake",
              "imageUrl": null,
              "sortOrder": 2
            }
          ],
          "products": [],
          "campaigns": [],
          "bootstrapAdmins": []
        }
        """)

        XCTAssertEqual(result.categoriesUpserted, 1)
        XCTAssertEqual(apiClient.requests.last?.path, "/v1/admin/maintenance/seed")
        let categories = apiClient.requests.last?.encodedBody?["categories"] as? [[String: Any]]
        XCTAssertEqual(categories?.first?["id"] as? String, "outerwear")
        XCTAssertEqual(categories?.first?["sortOrder"] as? Int, 2)
    }

    func testSendNotificationUsesAdminEndpointAndPreservesPayload() async throws {
        let apiClient = MockAPIClient()
        apiClient.register(.post, path: "/v1/admin/notifications/send", payload: notificationDispatchPayload(type: "system"))

        let service = AdminService(apiClient: apiClient)
        let response = try await service.sendNotification(
            AdminNotificationInput(
                userId: "user-1",
                type: .system,
                title: "System Update",
                body: "We refreshed your order timeline.",
                payload: [
                    "type": "system",
                    "notification_type": "system",
                ]
            )
        )

        XCTAssertEqual(apiClient.requests.last?.path, "/v1/admin/notifications/send")
        XCTAssertEqual(apiClient.requests.last?.encodedBody?["userId"] as? String, "user-1")
        XCTAssertEqual(apiClient.requests.last?.encodedBody?["audience"] as? String, "single")
        XCTAssertEqual(apiClient.requests.last?.encodedBody?["type"] as? String, "system")
        XCTAssertEqual((apiClient.requests.last?.encodedBody?["payload"] as? [String: Any])?["notification_type"] as? String, "system")
        XCTAssertEqual(response.notification.type, .system)
        XCTAssertEqual(response.successCount, 1)
        XCTAssertEqual(response.failureCount, 0)
    }

    func testSendNotificationMapsLegacyGeneralTypeToBackendSystem() async throws {
        let apiClient = MockAPIClient()
        apiClient.register(.post, path: "/v1/admin/notifications/send", payload: notificationDispatchPayload(type: "system"))

        let service = AdminService(apiClient: apiClient)
        _ = try await service.sendNotification(
            AdminNotificationInput(
                userId: "user-1",
                type: .general,
                title: "Hello",
                body: "Legacy type should still send as system."
            )
        )

        XCTAssertEqual(apiClient.requests.last?.encodedBody?["type"] as? String, "system")
    }

    func testSendNotificationSupportsAllAudience() async throws {
        let apiClient = MockAPIClient()
        apiClient.register(.post, path: "/v1/admin/notifications/send", payload: notificationDispatchPayload(type: "system"))

        let service = AdminService(apiClient: apiClient)
        _ = try await service.sendNotification(
            AdminNotificationInput(
                sendToAll: true,
                type: .system,
                title: "Broadcast",
                body: "Hello everyone."
            )
        )

        XCTAssertEqual(apiClient.requests.last?.encodedBody?["audience"] as? String, "all")
        XCTAssertNil(apiClient.requests.last?.encodedBody?["userId"])
    }
}

private func dashboardPayload() -> [String: Any] {
    [
        "activeProducts": 12,
        "draftProducts": 3,
        "archivedProducts": 2,
        "ordersByStatus": [
            "pending": 4,
            "confirmed": 5,
            "processing": 2,
            "shipped": 6,
            "delivered": 18,
            "cancelled": 1,
        ],
        "paymentsByStatus": [
            "pending": 2,
            "awaiting_payment": 3,
            "paid": 20,
            "expired": 1,
            "failed": 0,
            "refunded": 1,
        ],
        "deliveriesByStatus": [
            "pending": 1,
            "queued": 1,
            "sent": 2,
            "delivered": 16,
            "failed_retryable": 1,
            "failed_terminal": 0,
            "cancelled": 0,
        ],
        "revenue": [
            "gross": 4_500_000,
            "paid": 4_100_000,
            "refunded": 120_000,
        ],
        "reviews": [
            "pending": 3,
            "approved": 14,
            "rejected": 2,
        ],
        "feedback": [
            "total": 11,
            "bugs": 2,
            "featureRequests": 3,
            "general": 4,
            "npsResponses": 7,
            "npsScore": 43,
        ],
    ]
}

private func duplicateReportPayload() -> [String: Any] {
    [
        "totalProducts": 42,
        "duplicateGroups": [
            [
                "key": "cashmere coat",
                "products": [
                    [
                        "id": "product-1",
                        "name": "Cashmere Coat",
                        "createdAt": "2025-01-01T00:00:00.000Z",
                        "primaryImageUrl": "https://example.com/1.jpg",
                    ],
                    [
                        "id": "product-2",
                        "name": "Cashmere Coat",
                        "createdAt": "2025-01-02T00:00:00.000Z",
                        "primaryImageUrl": "https://example.com/2.jpg",
                    ],
                ],
            ],
        ],
        "generatedAt": "2025-01-03T00:00:00.000Z",
    ]
}

private func seedResultPayload() -> [String: Any] {
    [
        "categoriesUpserted": 1,
        "productsUpserted": 0,
        "campaignsUpserted": 0,
        "deliveryMetadataSynced": 0,
        "bootstrapAdminsUpdated": 0,
        "reindexedProducts": 0,
        "startedAt": "2025-01-01T00:00:00.000Z",
        "completedAt": "2025-01-01T00:00:01.000Z",
    ]
}

private final class MockAPIClient: APIClientProtocol, @unchecked Sendable {
    struct RequestRecord {
        let path: String
        let method: HTTPMethod
        let queryItems: [URLQueryItem]?
        let encodedBody: [String: Any]?
        let headers: [String: String]?
    }

    private struct RouteKey: Hashable {
        let method: HTTPMethod
        let path: String
    }

    private var responses: [RouteKey: Any] = [:]
    private var failures: [RouteKey: Error] = [:]
    private(set) var requests: [RequestRecord] = []

    func register(_ method: HTTPMethod, path: String, payload: Any) {
        responses[RouteKey(method: method, path: path)] = payload
    }

    func registerFailure(_ method: HTTPMethod, path: String, error: Error) {
        failures[RouteKey(method: method, path: path)] = error
    }

    func request<Response>(
        _ path: String,
        method: HTTPMethod,
        body: (any Encodable & Sendable)?,
        requiresAuth: Bool,
        requiresAppCheck: Bool,
        idempotencyKey: String?,
        queryItems: [URLQueryItem]?,
        headers: [String: String]?
    ) async throws -> Response where Response: Decodable & Sendable {
        let encodedBody = try body.map(Self.encodeBody)
        requests.append(RequestRecord(
            path: path,
            method: method,
            queryItems: queryItems,
            encodedBody: encodedBody,
            headers: headers
        ))

        if let failure = failures[RouteKey(method: method, path: path)] {
            throw failure
        }
        guard let payload = responses[RouteKey(method: method, path: path)] else {
            throw TestError.missingResponse(path: path, method: method)
        }

        let data = try JSONSerialization.data(withJSONObject: payload, options: [])
        return try JSONDecoder.backendDecoder.decode(Response.self, from: data)
    }

    private static func encodeBody(_ body: any Encodable) throws -> [String: Any] {
        let data = try JSONEncoder.backendEncoder.encode(AnyEncodableWrapper(value: body))
        let json = try JSONSerialization.jsonObject(with: data, options: [])
        guard let dictionary = json as? [String: Any] else {
            throw TestError.invalidBody
        }
        return dictionary
    }
}

private struct AnyEncodableWrapper: Encodable {
    let value: any Encodable

    func encode(to encoder: Encoder) throws {
        try value.encode(to: encoder)
    }
}

private enum TestError: Error {
    case missingResponse(path: String, method: HTTPMethod)
    case invalidBody
}

private func productPayload(id: String, sortOrder: Int, images: [String] = ["https://example.com/image.jpg"]) -> [String: Any] {
    [
        "id": id,
        "name": "Product \(id)",
        "description": "Description",
        "price": 100000,
        "salePrice": NSNull(),
        "images": images.enumerated().map { index, url in
            [
                "url": url,
                "isVideo": false,
                "sortOrder": index,
            ]
        },
        "sizes": ["M"],
        "stock": ["M": 5],
        "categoryId": NSNull(),
        "featured": false,
        "isNewArrival": false,
        "status": "active",
        "externalUrl": NSNull(),
        "sortOrder": sortOrder,
        "createdAt": "2025-01-01T00:00:00.000Z",
        "updatedAt": "2025-01-01T00:00:00.000Z",
    ]
}

private func legacyProductPayload(id: String, overrides: [String: Any] = [:]) -> [String: Any] {
    var payload: [String: Any] = [
        "id": id,
        "name": "Legacy \(id)",
        "description": "Legacy description",
        "price": 100000,
        "salePrice": NSNull(),
        "images": [
            [
                "imageUrl": "https://example.com/legacy.jpg",
            ],
        ],
        "sizes": ["M"],
        "stock": ["M": 5],
        "categoryId": NSNull(),
        "isFeatured": true,
        "isNew": true,
        "active": true,
        "externalURL": NSNull(),
        "createdAt": "2025-01-01T00:00:00.000Z",
    ]

    overrides.forEach { key, value in
        payload[key] = value
    }

    return payload
}

private extension ISO8601DateFormatter {
    static let reflexFractionalSeconds: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}

private func orderPayload(id: String) -> [String: Any] {
    [
        "id": id,
        "userId": "user-1",
        "phone": "+97699112233",
        "deliveryAddress": [
            "id": "address-1",
            "city": "UB",
            "district": "SBD",
            "districtId": 1,
            "khoroo": "1",
            "horooId": 1,
            "building": "A",
            "apartment": "101",
            "phone": "+97699112233",
            "notes": NSNull(),
            "isDefault": true,
            "formatted": "UB, SBD, 1, A, 101",
        ],
        "items": [],
        "deliveryOption": "delivery",
        "subtotal": 1000,
        "deliveryFee": 0,
        "total": 1000,
        "status": "pending",
        "paymentStatus": "pending",
        "paymentMethod": "qpay",
        "createdAt": "2025-01-01T00:00:00.000Z",
        "updatedAt": "2025-01-01T00:00:00.000Z",
    ]
}

private func userPayload(id: String) -> [String: Any] {
    [
        "id": id,
        "phone": "+97699112233",
        "email": "user@example.com",
        "fullName": "User \(id)",
        "role": "customer",
        "createdAt": "2025-01-01T00:00:00.000Z",
        "updatedAt": "2025-01-01T00:00:00.000Z",
    ]
}

private func campaignPayload(id: String, linkType: String, linkId: String?) -> [String: Any] {
    [
        "id": id,
        "title": "Campaign \(id)",
        "subtitle": "Subtitle",
        "imageUrl": "https://example.com/campaign.jpg",
        "videoUrl": NSNull(),
        "ctaText": "ҮЗЭХ",
        "linkType": linkType,
        "linkId": linkId as Any,
        "externalUrl": NSNull(),
        "isActive": true,
        "sortOrder": 0,
        "createdAt": "2025-01-01T00:00:00.000Z",
        "updatedAt": "2025-01-01T00:00:00.000Z",
    ]
}

private func notificationDispatchPayload(type: String) -> [String: Any] {
    [
        "notification": [
            "id": "notification-1",
            "userId": "user-1",
            "type": type,
            "title": "System Update",
            "body": "We refreshed your order timeline.",
            "payload": [
                "type": type,
                "notification_type": type,
            ],
            "isRead": false,
            "createdAt": "2025-01-01T00:00:00.000Z",
        ],
        "successCount": 1,
        "failureCount": 0,
        "skippedByPreference": false,
    ]
}
