import { beforeEach, describe, expect, it, vi } from "vitest";

type StoredDoc = Record<string, unknown>;

const docs = new Map<string, StoredDoc>();
let blockedNotificationSet: {
    waitUntilBlocked: Promise<void>;
    waitForRelease: Promise<void>;
    release: () => void;
    blocked: () => void;
} | null = null;
let activeInstallationQueryGate: {
    count: number;
    waitForRelease: Promise<void>;
    release: () => void;
} | null = null;
let preferenceDefaultSetGate: {
    waitUntilBlocked: Promise<void>;
    waitForRelease: Promise<void>;
    release: () => void;
    blocked: () => void;
} | null = null;

function clone<T>(value: T): T {
    return JSON.parse(JSON.stringify(value)) as T;
}

function docKey(collection: string, id: string) {
    return `${collection}/${id}`;
}

function getDoc(collection: string, id: string) {
    return docs.get(docKey(collection, id));
}

function setDoc(collection: string, id: string, payload: StoredDoc, options?: { merge?: boolean }) {
    const key = docKey(collection, id);
    docs.set(key, options?.merge ? {
        ...(docs.get(key) || {}),
        ...clone(payload),
    } : clone(payload));
}

function makeSnapshot(collection: string, id: string) {
    const data = getDoc(collection, id);
    return {
        id,
        exists: data != null,
        data: () => (data ? clone(data) : undefined),
        get: (field: string) => data?.[field],
        ref: makeDocRef(collection, id),
    };
}

function makeDocRef(collection: string, id: string) {
    return {
        id,
        async get() {
            return makeSnapshot(collection, id);
        },
        async set(payload: StoredDoc, options?: { merge?: boolean }) {
            if (collection === "notifications" && id === "order_status_order_1_confirmed" && blockedNotificationSet && payload.title === "Updated title") {
                blockedNotificationSet.blocked();
                await blockedNotificationSet.waitForRelease;
            }
            if (
                collection === "notificationPreferences"
                && preferenceDefaultSetGate
                && payload.orderUpdates === true
                && payload.promotions === true
                && payload.newArrivals === false
            ) {
                preferenceDefaultSetGate.blocked();
                await preferenceDefaultSetGate.waitForRelease;
            }
            setDoc(collection, id, payload, options);
        },
        async create(payload: StoredDoc) {
            if (
                collection === "notificationPreferences"
                && preferenceDefaultSetGate
                && payload.orderUpdates === true
                && payload.promotions === true
                && payload.newArrivals === false
            ) {
                preferenceDefaultSetGate.blocked();
                await preferenceDefaultSetGate.waitForRelease;
            }
            if (getDoc(collection, id)) {
                throw { code: "already-exists" };
            }
            setDoc(collection, id, payload);
        },
    };
}

function matchesFilters(data: StoredDoc, filters: Array<{ field: string; value: unknown }>) {
    return filters.every((filter) => data[filter.field] === filter.value);
}

function makeQuery(collection: string, filters: Array<{ field: string; value: unknown }> = []) {
    return {
        where(field: string, op: string, value: unknown) {
            if (op !== "==") {
                throw new Error(`Unsupported operator: ${op}`);
            }
            return makeQuery(collection, [...filters, { field, value }]);
        },
        async get() {
            if (
                collection === "deviceInstallations"
                && activeInstallationQueryGate
                && filters.some((filter) => filter.field === "isActive" && filter.value === true)
            ) {
                activeInstallationQueryGate.count += 1;
                if (activeInstallationQueryGate.count >= 2) {
                    activeInstallationQueryGate.release();
                }
                await activeInstallationQueryGate.waitForRelease;
            }

            const snapshots = Array.from(docs.entries())
                .filter(([key]) => key.startsWith(`${collection}/`) && !key.slice(collection.length + 1).includes("/"))
                .map(([key]) => makeSnapshot(collection, key.slice(collection.length + 1)))
                .filter((snapshot) => matchesFilters(snapshot.data() || {}, filters));
            return {
                docs: snapshots,
                empty: snapshots.length === 0,
                size: snapshots.length,
            };
        },
    };
}

function blockNextNotificationSet() {
    let blocked!: () => void;
    let release!: () => void;
    blockedNotificationSet = {
        waitUntilBlocked: new Promise<void>((resolve) => {
            blocked = resolve;
        }),
        waitForRelease: new Promise<void>((resolve) => {
            release = resolve;
        }),
        release,
        blocked,
    };
    return {
        waitUntilBlocked: blockedNotificationSet.waitUntilBlocked,
        release: () => {
            release();
            blockedNotificationSet = null;
        },
    };
}

function blockActiveInstallationQueries() {
    let release!: () => void;
    activeInstallationQueryGate = {
        count: 0,
        waitForRelease: new Promise<void>((resolve) => {
            release = resolve;
        }),
        release,
    };
}

function blockPreferenceDefaultSet() {
    let blocked!: () => void;
    let release!: () => void;
    preferenceDefaultSetGate = {
        waitUntilBlocked: new Promise<void>((resolve) => {
            blocked = resolve;
        }),
        waitForRelease: new Promise<void>((resolve) => {
            release = resolve;
        }),
        release,
        blocked,
    };
    return {
        waitUntilBlocked: preferenceDefaultSetGate.waitUntilBlocked,
        release: () => {
            release();
            preferenceDefaultSetGate = null;
        },
    };
}

vi.mock("firebase-admin/firestore", () => ({
    FieldValue: {
        serverTimestamp: () => "2025-01-01T00:00:00.000Z",
    },
    Timestamp: class Timestamp {
        toDate() {
            return new Date("2025-01-01T00:00:00.000Z");
        }
    },
}));

vi.mock("../src/firebase", () => ({
    db: {
        collection(name: string) {
            return {
                doc(id: string) {
                    return makeDocRef(name, id);
                },
                where(field: string, op: string, value: unknown) {
                    return makeQuery(name).where(field, op, value);
                },
            };
        },
        batch() {
            const writes: Array<() => void> = [];
            return {
                set(ref: ReturnType<typeof makeDocRef>, payload: StoredDoc, options?: { merge?: boolean }) {
                    writes.push(() => ref.set(payload, options));
                },
                async commit() {
                    await Promise.all(writes.map((write) => write()));
                },
            };
        },
    },
    messaging: {
        sendEachForMulticast: vi.fn(),
    },
}));

describe("notifications", () => {
    beforeEach(() => {
        docs.clear();
        blockedNotificationSet = null;
        activeInstallationQueryGate = null;
        preferenceDefaultSetGate = null;
    });

    it("does not mark a notification unread when recreating an existing notification during a read", async () => {
        const { createNotification, markNotificationRead } = await import("../src/lib/notifications");
        setDoc("notifications", "order_status_order_1_confirmed", {
            id: "order_status_order_1_confirmed",
            userId: "user_1",
            type: "order_update",
            title: "Old title",
            body: "Old body",
            payload: {},
            isRead: false,
            createdAt: "2025-01-01T00:00:00.000Z",
        });
        const gate = blockNextNotificationSet();

        const recreatePromise = createNotification({
            id: "order_status_order_1_confirmed",
            userId: "user_1",
            type: "order_update",
            title: "Updated title",
            body: "Updated body",
            payload: { orderId: "order_1" },
        });
        await gate.waitUntilBlocked;
        const readRecord = await markNotificationRead("user_1", "order_status_order_1_confirmed");
        gate.release();
        await recreatePromise;

        expect(readRecord?.isRead).toBe(true);
        expect(getDoc("notifications", "order_status_order_1_confirmed")).toMatchObject({
            title: "Updated title",
            isRead: true,
        });
    });

    it("keeps one active installation after concurrent token registrations for one app slot", async () => {
        const { registerDeviceInstallation } = await import("../src/lib/notifications");
        blockActiveInstallationQueries();

        await Promise.all([
            registerDeviceInstallation({
                userId: "user_1",
                token: "token_a",
                platform: "ios",
                appId: "mn.reflex.customer",
            }),
            registerDeviceInstallation({
                userId: "user_1",
                token: "token_b",
                platform: "ios",
                appId: "mn.reflex.customer",
            }),
        ]);
        const activeDocs = Array.from(docs.values()).filter((doc) => doc.isActive === true);

        expect(activeDocs).toHaveLength(1);
    });

    it("does not overwrite explicit preferences when lazy default creation races an update", async () => {
        const { getNotificationPreferences, updateNotificationPreferences } = await import("../src/lib/notifications");
        const gate = blockPreferenceDefaultSet();

        const defaultPromise = getNotificationPreferences("user_1");
        await gate.waitUntilBlocked;
        const updated = await updateNotificationPreferences("user_1", {
            orderUpdates: false,
            promotions: false,
            newArrivals: true,
        });
        gate.release();
        await defaultPromise;

        expect(updated).toMatchObject({
            orderUpdates: false,
            promotions: false,
            newArrivals: true,
        });
        expect(getDoc("notificationPreferences", "user_1")).toMatchObject({
            orderUpdates: false,
            promotions: false,
            newArrivals: true,
        });
    });

    it.each<{ type: "promotion" | "system"; payload: Record<string, string>; expectedType: string }>([
        { type: "promotion", payload: {}, expectedType: "promotion" },
        { type: "system", payload: { type: "stock_alert", deepLink: "reflex://product/dress-1" }, expectedType: "stock_alert" },
        { type: "promotion", payload: { deepLink: "reflex://home" }, expectedType: "promotion" },
    ])("sends routing metadata to both platforms: $expectedType $payload", async ({ type, payload, expectedType }) => {
        const { sendPushNotification } = await import("../src/lib/notifications");
        const { messaging } = await import("../src/firebase");
        const send = vi.mocked(messaging.sendEachForMulticast);
        send.mockReset();
        send.mockResolvedValue({ successCount: 1, failureCount: 0, responses: [{ success: true }] });
        setDoc("deviceInstallations", "device-1", {
            userId: "user-1", token: "test-token", appId: "org.example.REFLEX", isActive: true,
        });
        await sendPushNotification({ userId: "user-1", title: "Update", body: "Details", type, payload });
        const expected = { ...payload, type: expectedType, notification_type: expectedType };
        expect(send).toHaveBeenCalledWith(expect.objectContaining({
            data: expected,
            apns: expect.objectContaining({ payload: expect.objectContaining(expected) }),
        }));
    });

    it("does not fan out customer push to duplicate-phone accounts", async () => {
        const { sendPushNotification } = await import("../src/lib/notifications");
        const { messaging } = await import("../src/firebase");
        const sendEachForMulticast = vi.mocked(messaging.sendEachForMulticast);
        sendEachForMulticast.mockClear();
        sendEachForMulticast.mockImplementation(async (request: { tokens?: string[] }) => ({
            successCount: request.tokens?.length ?? 0,
            failureCount: 0,
            responses: (request.tokens ?? []).map(() => ({ success: true })),
        }));

        setDoc("users", "user_1", {
            phone: "+97699112233",
        });
        setDoc("users", "user_2", {
            phone: "+97699112233",
        });
        setDoc("deviceInstallations", "device_1", {
            userId: "user_1",
            token: "target-token",
            appId: "org.example.REFLEX",
            isActive: true,
        });
        setDoc("deviceInstallations", "device_2", {
            userId: "user_2",
            token: "duplicate-phone-token",
            appId: "org.example.REFLEX",
            isActive: true,
        });

        await sendPushNotification({
            userId: "user_1",
            title: "Order update",
            body: "Your order changed.",
            type: "order_update",
            payload: { orderId: "order_1" },
        });

        const tokens = sendEachForMulticast.mock.calls.flatMap((call) => call[0]?.tokens ?? []);
        expect(tokens).toEqual(["target-token"]);
    });
});
