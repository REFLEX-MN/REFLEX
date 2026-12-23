const messages = new Map([
  ["earlier_order_paid", "Өмнөх захиалгын төлбөр баталгаажлаа. Захиалгаа шалгана уу."],
  ["earlier_order_unresolved", "Өмнөх төлбөрийг шалгаж чадсангүй. Түр хүлээгээд дахин оролдоно уу."],
  ["checkout_in_progress", "Төлбөрийн хүсэлтийг шалгаж байна. Түр хүлээнэ үү."],
  ["checkout_recovery_required", "Өмнөх нэхэмжлэх хүчингүй болсон. Дахин оролдоно уу."],
  ["product_out_of_stock", "Барааны үлдэгдэл хүрэлцэхгүй байна. Сагсаа шалгана уу."],
  ["order_already_paid", "Захиалга төлөгдсөн байна."],
  ["unauthorized", "Дахин нэвтэрнэ үү."],
]);

export class RequestError extends Error {
  constructor(readonly code: string, readonly orderId?: string) {
    super(messages.get(code) || "Хүсэлт амжилтгүй боллоо. Дахин оролдоно уу.");
  }
}
