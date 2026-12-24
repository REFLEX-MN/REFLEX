const messages = new Map([
  ["basket_order_unresolved", "Өмнөх захиалгаа шалгана уу. Захиалга харагдахгүй бол анхны мэдээллээр дахин оролдоно уу."],
  ["earlier_order_open", "Өмнөх захиалгаа төлөх эсвэл цуцлаад дахин оролдоно уу."],
  ["earlier_order_paid", "Өмнөх захиалгын төлбөр баталгаажлаа. Захиалгаа шалгана уу."],
  ["earlier_order_unresolved", "Өмнөх төлбөрийг шалгаж чадсангүй. Түр хүлээгээд дахин оролдоно уу."],
  ["checkout_in_progress", "Төлбөрийн хүсэлтийг шалгаж байна. Түр хүлээнэ үү."],
  ["checkout_recovery_required", "Өмнөх нэхэмжлэх хүчингүй болсон. Дахин оролдоно уу."],
  ["product_out_of_stock", "Барааны үлдэгдэл хүрэлцэхгүй байна. Сагсаа шалгана уу."],
  ["order_already_paid", "Захиалга төлөгдсөн байна."],
  ["rate_limited", "Хэт олон хүсэлт илгээсэн байна. Түр хүлээгээд дахин оролдоно уу."],
  ["idempotency_in_progress", "Захиалгыг боловсруулж байна. Түр хүлээнэ үү."],
  ["product_inactive", "Энэ бараа худалдаанд байхгүй байна. Сагсаа шалгана уу."],
  ["delivery_address_invalid", "Хаягаа засаж дүүрэг, хороо, байр, тоотоо шалгана уу."],
  ["delivery_address_mismatch", "Хаягаа засаж дүүрэг, хороогоо дахин сонгоно уу."],
  ["delivery_address_required", "Хүргэлтийн хаягаа оруулна уу."],
  ["unauthorized", "Дахин нэвтэрнэ үү."],
]);

export class RequestError extends Error {
  constructor(readonly code: string, readonly orderId?: string) {
    super(messages.get(code) || (code?.startsWith("coupon_")
      ? "Купон хэрэглэх боломжгүй байна. Купоны сонголтоо шалгана уу."
      : "Хүсэлт амжилтгүй боллоо. Дахин оролдоно уу."));
  }
}
