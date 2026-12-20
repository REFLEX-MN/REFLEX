import { getQPayConfig } from "../../config";
import { badRequest, serviceUnavailable } from "../errors";

type TokenCache = {
    accessToken: string;
    expiresAt: number;
};

let tokenCache: TokenCache | null = null;
let tokenRequest: Promise<string> | null = null;

const REQUEST_TIMEOUT_MS = 30_000;

function normalizeQrImage(value: string | null | undefined) {
    if (!value) return null;
    const trimmed = value.trim();
    if (!trimmed) return null;
    if (trimmed.startsWith("http://") || trimmed.startsWith("https://") || trimmed.startsWith("data:")) {
        return trimmed;
    }
    return `data:image/png;base64,${trimmed}`;
}

async function getAccessToken(): Promise<string> {
    if (tokenCache && tokenCache.expiresAt > Date.now() + 60_000) {
        return tokenCache.accessToken;
    }

    if (!tokenRequest) {
        tokenRequest = requestAccessToken().finally(() => {
            tokenRequest = null;
        });
    }
    return tokenRequest;
}

async function requestAccessToken(): Promise<string> {
    const qpayConfig = getQPayConfig();
    if (!qpayConfig.username || !qpayConfig.password || !qpayConfig.invoiceCode) {
        badRequest("qpay_config_missing", "QPay credentials are not configured");
    }

    const response = await fetch(`${qpayConfig.baseUrl}/auth/token`, {
        signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
        method: "POST",
        headers: {
            Authorization: `Basic ${Buffer.from(`${qpayConfig.username}:${qpayConfig.password}`).toString("base64")}`,
            "Content-Type": "application/json",
            "User-Agent": "REFLEX-Backend/1.0",
        },
    });

    if (!response.ok) {
        serviceUnavailable("qpay_auth_failed", `QPay auth failed with status ${response.status}`);
    }

    const body = await response.json() as { access_token?: string; expires_in?: number };
    if (!body.access_token || !body.expires_in) {
        badRequest("qpay_auth_invalid", "QPay auth response is invalid");
    }

    tokenCache = {
        accessToken: body.access_token,
        expiresAt: Date.now() + (body.expires_in * 1000),
    };
    return body.access_token;
}

// Error code thrown by checkQPayInvoice when QPay no longer knows the invoice
// (for example after we deleted it). Callers decide if that means "closed".
export const QPAY_INVOICE_NOT_FOUND = "qpay_invoice_not_found";

// QPay answers a deleted or unknown invoice with 404, or with an error code
// such as INVOICE_NOTFOUND or INVOICE_ALREADY_CANCELED.
async function isMissingInvoiceResponse(response: Response) {
    if (response.status === 404) return true;
    const body = await response.text().catch(() => "");
    return /INVOICE_?NOT_?FOUND|ALREADY_?CANCEL/i.test(body);
}

export type QPayInvoice = {
    invoiceId: string;
    qrText: string;
    qrImage: string | null;
    deepLinks: Array<{
        name: string;
        description?: string;
        logo?: string;
        link: string;
    }>;
};

export async function createQPayInvoice(input: {
    orderId: string;
    amount: number;
    description: string;
}): Promise<QPayInvoice> {
    const qpayConfig = getQPayConfig();
    const token = await getAccessToken();
    const response = await fetch(`${qpayConfig.baseUrl}/invoice`, {
        signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
        method: "POST",
        headers: {
            Authorization: `Bearer ${token}`,
            "Content-Type": "application/json",
            "User-Agent": "REFLEX-Backend/1.0",
        },
        body: JSON.stringify({
            invoice_code: qpayConfig.invoiceCode,
            sender_invoice_no: input.orderId,
            invoice_receiver_code: "terminal",
            invoice_description: input.description,
            amount: input.amount,
        }),
    });

    if (!response.ok) {
        serviceUnavailable("qpay_invoice_failed", `QPay invoice creation failed with status ${response.status}`);
    }

    const body = await response.json() as {
        invoice_id?: string;
        qr_text?: string;
        qr_image?: string | null;
        urls?: Array<{ name?: string; description?: string; logo?: string; link?: string }>;
    };

    if (!body.invoice_id || !body.qr_text) {
        badRequest("qpay_invoice_invalid", "QPay invoice response is invalid");
    }

    return {
        invoiceId: body.invoice_id,
        qrText: body.qr_text,
        qrImage: normalizeQrImage(body.qr_image || null),
        deepLinks: (body.urls || [])
            .filter((entry) => Boolean(entry.link))
            .map((entry) => ({
                name: entry.name || "QPay",
                description: entry.description,
                logo: entry.logo,
                link: entry.link as string,
            })),
    };
}

export async function checkQPayInvoice(invoiceId: string): Promise<{ isPaid: boolean; paidAmount: number | null }> {
    const qpayConfig = getQPayConfig();
    const token = await getAccessToken();
    const response = await fetch(`${qpayConfig.baseUrl}/payment/check`, {
        signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
        method: "POST",
        headers: {
            Authorization: `Bearer ${token}`,
            "Content-Type": "application/json",
            "User-Agent": "REFLEX-Backend/1.0",
        },
        body: JSON.stringify({
            object_type: "INVOICE",
            object_id: invoiceId,
        }),
    });

    if (!response.ok) {
        if (await isMissingInvoiceResponse(response)) {
            serviceUnavailable(QPAY_INVOICE_NOT_FOUND, `QPay does not know invoice ${invoiceId}`);
        }
        serviceUnavailable("qpay_check_failed", `QPay status check failed with status ${response.status}`);
    }

    const body = await response.json() as {
        count?: number;
        paid_amount?: number | string;
        rows?: Array<{ payment_status?: string }>;
    };

    const isPaid = Boolean(body.count && body.rows?.some((entry) => entry.payment_status === "PAID"));
    const paidAmount = typeof body.paid_amount === "number"
        ? body.paid_amount
        : typeof body.paid_amount === "string"
            ? Number(body.paid_amount)
            : null;

    return {
        isPaid,
        paidAmount: Number.isFinite(paidAmount) ? Math.round(paidAmount as number) : null,
    };
}

export async function cancelQPayInvoice(invoiceId: string): Promise<void> {
    const qpayConfig = getQPayConfig();
    const token = await getAccessToken();
    const response = await fetch(`${qpayConfig.baseUrl}/invoice/${encodeURIComponent(invoiceId)}`, {
        signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
        method: "DELETE",
        headers: {
            Authorization: `Bearer ${token}`,
            "User-Agent": "REFLEX-Backend/1.0",
        },
    });

    if (!response.ok && !(await isMissingInvoiceResponse(response))) {
        serviceUnavailable("qpay_invoice_cancel_failed", `QPay invoice cancellation failed with status ${response.status}`);
    }
}
