import { test, expect, type Page } from "@playwright/test";

async function storedBasket(page:Page, signedIn = false) {
  return page.evaluate(async signedIn => {
    function result<T>(request:IDBRequest<T>) {
      return new Promise<T>((resolve,reject) => {
        request.onsuccess = () => resolve(request.result);
        request.onerror = () => reject(request.error);
      });
    }
    const db = await result(indexedDB.open("reflex-web-baskets"));
    try {
      const key = "reflex:demo:basket:" + (signedIn ? localStorage.getItem("reflex.demo.v1") : "");
      return await result(db.transaction("baskets").objectStore("baskets").get(key));
    } finally { db.close(); }
  },signedIn);
}

async function signIn(page: Page) {
  await page.getByLabel("Утасны дугаар").fill("99112233");
  await page.getByRole("button",{name:"Код авах",exact:true}).click();
  await page.getByLabel("Баталгаажуулах код").fill("123456");
  await page.getByRole("button",{name:"Нэвтрэх",exact:true}).click();
}

test("guest filters, saves, signs in at checkout and resumes pickup payment", async ({page}) => {
  await page.goto("/");
  await page.getByRole("link",{name:"Гадуур хувцас"}).click();
  await page.getByRole("checkbox",{name:"Зөвхөн хямдралтай"}).check();
  await expect(page.getByRole("article")).toHaveCount(2);
  await page.getByLabel("Эрэмбэлэх").selectOption("asc");
  await expect(page.getByRole("article").first()).toContainText("Богино пуховик");
  await page.getByRole("link",{name:"Shell хүрэм",exact:true}).click();
  await page.getByRole("button",{name:"Хадгалах",exact:true}).click();
  await page.getByRole("button",{name:"M",exact:true}).click();
  await page.getByRole("button",{name:"Сагсанд нэмэх"}).click();
  await page.getByRole("link",{name:"Сагс (1)"}).click();
  await page.getByText("Худалдан авах").click();
  await signIn(page);
  await page.getByRole("button",{name:"Дэлгүүрээс авах"}).click();
  await page.getByText("QPay-аар төлөх").click();
  await expect(page.getByRole("heading",{name:"QPay төлбөр"})).toBeVisible();
  await page.reload();
  await page.getByText("Туршилтаар төлөх").click();
  await expect(page.getByText("Захиалгын явц")).toBeVisible();
  await expect(page.getByRole("link",{name:"Сагс (0)"})).toBeVisible();
  await page.getByRole("link",{name:"Хадгалсан",exact:true}).first().click();
  await expect(page.getByRole("article")).toContainText("Shell хүрэм");
  await page.goto("/orders");
  await expect(page.getByRole("main")).toContainText("224,000₮");
});

test("phone search, filters, quick add and delivery with coupon",async ({page}) => {
  await page.setViewportSize({width:390,height:844});
  await page.goto("/");
  await page.locator(".offer").filter({hasText:"15,000₮"}).getByRole("button",{name:"Купон авах"}).click();
  await signIn(page);
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await expect(page.getByRole("link",{name:"Авсан"})).toBeVisible();
  await page.locator("header").getByRole("link",{name:"Хайх"}).click();
  await page.getByRole("searchbox").fill("shell");
  await page.getByRole("searchbox").press("Enter");
  await page.getByRole("button",{name:"Шүүх"}).click();
  await page.getByRole("dialog").getByRole("button",{name:"M",exact:true}).click();
  await page.getByText("Үзэх (1)").last().click();
  await page.getByRole("button",{name:"Shell хүрэм нэмэх"}).click();
  await page.getByRole("dialog").getByRole("button",{name:"M",exact:true}).click();
  await page.getByRole("dialog").getByText("Сагслах").click();
  await page.getByRole("link",{name:"Сагс (1)"}).click();
  await page.getByText("Худалдан авах").click();
  await page.getByLabel("Дүүрэг").selectOption({index:1});
  await page.getByLabel("Хороо").selectOption({index:1});
  await page.getByLabel("Байр, гудамж").fill("Жишээ 12");
  await page.getByLabel("Тоот").fill("8");
  await page.getByText("Хаяг хадгалах").click();
  await expect(page.getByText("215,000₮")).toBeVisible();
  await page.getByText("QPay-аар төлөх").click();
  await page.getByText("Туршилтаар төлөх").click();
  await expect(page.getByText("Захиалгын явц")).toBeVisible();
  await expect(page.getByText(/Жишээ 12/)).toBeVisible();
  await expect(page.getByRole("main").getByRole("status")).toContainText("215,000₮");
  expect(await page.locator("body").evaluate(body => body.scrollWidth)).toBeLessThanOrEqual(390);
});

test("cancelled checkout keeps the basket and private data stays with its owner", async ({page}) => {
  await page.goto("/account");
  await signIn(page);
  await page.getByLabel("Нэр",{exact:true}).fill("Жишээ");
  await page.getByRole("button",{name:"Хадгалах",exact:true}).click();
  await expect(page.getByText("Профайл хадгалагдлаа")).toBeVisible();
  await page.getByRole("link",{name:"REFLEX"}).click();
  await page.getByRole("button",{name:"Ноосон малгай нэмэх"}).click();
  await page.getByRole("button",{name:"Сагсанд нэмэх"}).click();
  await page.getByRole("link",{name:"Сагс (1)"}).click();
  await page.getByText("Худалдан авах").click();
  await page.getByRole("button",{name:"Дэлгүүрээс авах"}).click();
  await page.getByText("QPay-аар төлөх").click();
  page.once("dialog", dialog => dialog.accept());
  await page.getByText("Захиалга цуцлах").click();
  await expect(page.getByRole("heading",{name:"Цуцлагдсан"})).toBeVisible();
  await expect(page.getByRole("link",{name:"Сагс (1)"})).toBeVisible();
  await page.getByRole("link",{name:"Профайл"}).click();
  await expect(page.getByLabel("Нэр",{exact:true})).toHaveValue("Жишээ");
  await page.getByRole("button",{name:"Гарах"}).click();
  await expect(page.getByRole("link",{name:"Сагс (0)"})).toBeVisible();
  await page.goto("/orders");
  await expect(page.getByRole("button",{name:"Код авах"})).toBeVisible();
});

test("phone home keeps its category and position across tabs and product details", async ({page}) => {
  await page.setViewportSize({width:320,height:540});
  await page.goto("/");
  const tabs = page.getByRole("navigation",{name:"Үндсэн цэс"});
  const categories = page.getByRole("navigation",{name:"Ангилал",exact:true});
  await expect(tabs.getByRole("link")).toHaveCount(5);
  await categories.getByText("Гадуур хувцас").click();
  await expect(page.getByRole("article")).toHaveCount(4);
  await expect(tabs.getByText("Нүүр")).toHaveAttribute("aria-current","page");
  await categories.getByText("Бүгд").click();
  await page.getByRole("navigation",{name:"Ангиллаар үзэх"}).getByText("Өмд").click();
  await expect(tabs.getByText("Дэлгүүр")).toHaveAttribute("aria-current","page");
  await expect(page.getByRole("article")).toHaveCount(2);
  await page.getByRole("button",{name:"Буцах"}).click();
  await expect(page.getByRole("link",{name:"ӨМД 2"})).toBeVisible();
  await page.getByRole("main").getByRole("link",{name:"Хайх"}).click();
  await expect(page.getByRole("article")).toHaveCount(8);
  await page.getByRole("searchbox").fill("shell");
  await expect(page.getByRole("article")).toHaveCount(1);
  await tabs.getByText("Нүүр").click();
  await categories.getByText("Шинэ").click();
  await page.evaluate(() => window.scrollTo(0,100));
  await expect.poll(() => page.evaluate(() => window.scrollY)).toBe(100);
  await tabs.getByText("Профайл").click();
  await expect(page.getByRole("link",{name:"Хадгалсан"})).toBeVisible();
  await tabs.getByText("Нүүр").click();
  await expect(categories.getByText("Шинэ")).toHaveAttribute("aria-current","page");
  await expect.poll(() => page.evaluate(() => window.scrollY)).toBe(100);
  // The full card extends behind the bottom tabs. Tap the visible photo so
  // Playwright doesn't scroll the label into view before opening the product.
  await page.getByRole("link",{name:"График жинс",exact:true}).locator(".photo").click();
  await expect(page.getByRole("heading",{name:"График жинс",exact:true})).toBeVisible();
  await page.getByRole("button",{name:"Буцах"}).click();
  await expect(categories.getByText("Шинэ")).toHaveAttribute("aria-current","page");
  await expect.poll(() => page.evaluate(() => window.scrollY)).toBe(100);
  expect(await page.locator("body").evaluate(body => body.scrollWidth)).toBeLessThanOrEqual(320);
  await page.setViewportSize({width:1280,height:800});
  await expect(page.getByRole("link",{name:"REFLEX"})).toBeVisible();
  await expect(tabs).toHaveCount(0);
});

test("phone search history, size availability and pickup survive the guest sign-in flow", async ({page}) => {
  await page.setViewportSize({width:375,height:720});
  await page.goto("/search");
  const field = page.getByRole("searchbox");
  await field.fill("shell");
  await expect(page.getByRole("article")).toHaveCount(1);
  await field.press("Enter");
  await page.getByLabel("Эрэмбэлэх").selectOption("asc");
  await page.getByRole("link",{name:"Хайх",exact:true}).click();
  await expect(field).toHaveValue("shell");
  await expect(page.getByLabel("Эрэмбэлэх")).toHaveValue("asc");
  await page.getByRole("button",{name:"Арилгах"}).click();
  await page.reload();
  await page.getByRole("button",{name:"shell",exact:true}).click();
  await page.getByRole("button",{name:"Shell хүрэм нэмэх"}).click();
  const sheet = page.getByRole("dialog");
  await expect(sheet.getByRole("button",{name:"XL",exact:true})).toBeDisabled();
  await expect(sheet.getByText("Сагслах")).toBeDisabled();
  await sheet.getByRole("button",{name:"M",exact:true}).click();
  await sheet.getByText("Сагслах").click();
  await page.getByRole("link",{name:"Сагс (1)"}).click();
  await expect(page.getByText("230,000₮")).toBeVisible();
  await page.getByLabel("Хүлээн авах").selectOption("pickup");
  await expect(page.getByText("Нийт").locator("..")).toContainText("224,000₮");
  await page.getByText("Худалдан авах").click();
  await signIn(page);
  await expect(page.getByRole("button",{name:"Дэлгүүрээс авах"})).toHaveAttribute("aria-pressed","true");
  await page.goto("/search");
  await expect(page.getByText("ЭРЭЛТТЭЙ")).toBeVisible();
  await expect(page.getByText("СҮҮЛД ХАЙСАН")).toHaveCount(0);
});

test("pickup survives a cart reselect and adding another item from the product page", async ({page}) => {
  await page.setViewportSize({width:320,height:640});
  await page.goto("/product/18");
  const add = page.getByText("Сагсанд нэмэх");
  const viewCart = page.getByRole("link",{name:"Сагс харах →"});
  const delivery = page.getByLabel("Хүлээн авах");
  const total = page.getByText("Нийт").locator("..");
  await add.click();
  await viewCart.click();
  await delivery.selectOption("pickup");
  await page.getByRole("link",{name:"Сагс (1)"}).click();
  await expect(delivery).toHaveValue("pickup");
  await expect(total).toContainText("36,000₮");
  await page.getByRole("link",{name:"Ноосон малгай"}).click();
  await add.click();
  await viewCart.click();
  await expect(delivery).toHaveValue("pickup");
  await expect(total).toContainText("72,000₮");
  await expect(page.getByRole("link",{name:"Худалдан авах"})).toHaveAttribute("href","/checkout?delivery=pickup");
  await delivery.selectOption("delivery");
  await page.getByRole("link",{name:"Хайх",exact:true}).click();
  await page.getByRole("link",{name:"Сагс (2)"}).click();
  await expect(delivery).toHaveValue("delivery");
  await expect(total).toContainText("78,000₮");
});

test("phone pickup buys only the selected variant and leaves the existing basket intact",async ({page}) => {
  await page.setViewportSize({width:390,height:844});
  await page.goto("/product/18");
  await page.getByText("Сагсанд нэмэх").click();
  await expect(page.getByRole("link",{name:"Сагс харах →"})).toBeVisible();
  await page.goto("/product/30");
  await page.getByText("Шууд авах").click();
  await expect(page.getByRole("alert")).toHaveText("Хэмжээ сонгоно уу.");
  await page.getByRole("button",{name:"M",exact:true}).click();
  await page.getByRole("button",{name:"Дэлгүүрээс авах"}).click();
  await signIn(page);
  await expect(page.getByRole("main")).not.toContainText("Ноосон малгай");
  await expect(page.getByRole("main")).toContainText("Shell хүрэм");
  await page.getByText("QPay-аар төлөх").click();
  await page.getByText("Туршилтаар төлөх").click();
  await expect(page.getByRole("main").getByRole("status")).toContainText("224,000₮");
  await page.getByRole("link",{name:"Сагс (1)"}).click();
  await expect(page.getByRole("main")).toContainText("Ноосон малгай");
  await expect(page.getByRole("main")).not.toContainText("Shell хүрэм");
});

test("cancelled partial QPay receipts preserve the basket and show the requested refund", async ({page}) => {
  await page.goto("/product/18");
  await page.getByText("Сагсанд нэмэх").click();
  await page.getByRole("link",{name:"Сагс (1)"}).click();
  await page.getByText("Худалдан авах").click();
  await signIn(page);
  await page.getByRole("button",{name:"Дэлгүүрээс авах"}).click();
  await page.getByText("QPay-аар төлөх").click();
  await expect(page.getByText("Туршилтаар төлөх")).toBeVisible();
  await expect.poll(async () => (await storedBasket(page,true)).pending?.length).toBe(1);
  await page.evaluate(() => {
    const key = "reflex.demo.v1." + localStorage.getItem("reflex.demo.v1");
    const account = JSON.parse(localStorage.getItem(key)!);
    const order = account.orders[0];
    order.status = "cancelled";
    order.paymentStatus = "paid";
    Object.assign(order.paymentSession,{status:"paid",paidAmount:7000});
    order.refundRequest = {orderId:order.id, requestedBy:"system", reason:"cancelled",
      amount:7000, status:"requested", createdAt:order.updatedAt};
    localStorage.setItem(key,JSON.stringify(account));
  });
  await page.reload();
  await expect(page.getByRole("heading",{name:"Цуцлагдсан"})).toBeVisible();
  await expect.poll(async () => (await storedBasket(page,true)).pending?.length).toBe(0);
  await expect(page.getByRole("link",{name:"Сагс (1)"})).toBeVisible();
  await expect(page.getByRole("main").getByRole("status")).toHaveText("Буцаан олгох хүсэлт илгээсэн · 7,000₮");
  await page.getByRole("link",{name:"Сагс руу буцах"}).click();
  await expect(page.getByRole("main")).toContainText("Ноосон малгай");
});

test("returning from a bank after leaving the invoice removes only the paid items", async ({page,context}) => {
  await page.goto("/product/18");
  await page.getByText("Сагсанд нэмэх").click();
  await page.getByRole("link",{name:"Сагс (1)"}).click();
  await page.getByText("Худалдан авах").click();
  await signIn(page);
  await page.getByRole("button",{name:"Дэлгүүрээс авах"}).click();
  await page.getByText("QPay-аар төлөх").click();
  await expect(page.getByRole("heading",{name:"QPay төлбөр"})).toBeVisible();
  await page.goto("/product/30");
  await page.getByRole("button",{name:"M",exact:true}).click();
  await page.getByText("Сагсанд нэмэх").click();
  await expect(page.getByRole("link",{name:"Сагс (2)"})).toBeVisible();
  // Simulate the provider callback while the receipt page is closed.
  await page.evaluate(() => {
    const key = "reflex.demo.v1." + localStorage.getItem("reflex.demo.v1");
    const account = JSON.parse(localStorage.getItem(key)!);
    account.orders[0].paymentStatus = "paid";
    account.orders[0].status = "confirmed";
    localStorage.setItem(key,JSON.stringify(account));
  });
  await page.close();
  const reopened = await context.newPage();
  await reopened.goto("/cart");
  await expect(reopened.getByRole("link",{name:"Сагс (1)"})).toBeVisible();
  await expect(reopened.getByRole("main")).toContainText("Shell хүрэм");
  await expect(reopened.getByRole("main")).not.toContainText("Ноосон малгай");
});

test("repair a legacy delivery address before payment without duplicating it", async ({page}) => {
  await page.goto("/account");
  await signIn(page);
  await expect(page.getByLabel("Нэр",{exact:true})).toBeVisible();
  await page.evaluate(() => {
    const key = "reflex.demo.v1." + localStorage.getItem("reflex.demo.v1");
    const account = JSON.parse(localStorage.getItem(key)!);
    account.profile.addresses = [{id:"legacy",city:"Улаанбаатар",district:"Баянзүрх",khoroo:"1",
      building:"Жишээ 12",apartment:"8",isDefault:true}];
    localStorage.setItem(key,JSON.stringify(account));
  });
  await page.goto("/product/18");
  await page.getByText("Сагсанд нэмэх").click();
  await page.getByRole("link",{name:"Сагс (1)"}).click();
  await page.getByText("Худалдан авах").click();
  const pay = page.getByText("QPay-аар төлөх");
  await expect(pay).toBeDisabled();
  await page.getByRole("button",{name:"Хаяг засах"}).click();
  await expect(page.getByLabel("Байр, гудамж")).toHaveValue("Жишээ 12");
  await page.getByLabel("Дүүрэг").selectOption({index:1});
  await page.getByLabel("Хороо").selectOption({index:1});
  await page.getByText("Хаяг хадгалах").click();
  await expect(pay).toBeEnabled();
  await expect(page.getByRole("radio")).toHaveCount(1);
});

test("a late checkout keeps the current page, new basket items and favorites", async ({page}) => {
  await page.goto("/product/18");
  await page.getByText("Сагсанд нэмэх").click();
  await page.getByRole("link",{name:"Сагс (1)"}).click();
  await page.getByText("Худалдан авах").click();
  await signIn(page);
  await page.getByRole("button",{name:"Дэлгүүрээс авах"}).click();
  // Hold the demo mutation at its asynchronous checkout-key step.
  await page.evaluate(() => {
    const digest = crypto.subtle.digest.bind(crypto.subtle);
    crypto.subtle.digest = async (algorithm, data) => {
      await new Promise<void>(resolve => window.addEventListener("resume-checkout", () => resolve(), {once:true}));
      return digest(algorithm,data);
    };
  });
  await page.getByText("QPay-аар төлөх").click();
  await expect(page.getByText("Захиалга үүсгэж байна…")).toBeVisible();
  await page.getByRole("link",{name:"REFLEX"}).click();
  await page.getByRole("link",{name:"Shell хүрэм",exact:true}).click();
  await page.getByRole("button",{name:"Хадгалах",exact:true}).click();
  await page.getByRole("button",{name:"M",exact:true}).click();
  await page.getByText("Сагсанд нэмэх").click();
  await page.evaluate(() => window.dispatchEvent(new Event("resume-checkout")));
  await expect.poll(async () => (await storedBasket(page,true))?.pending?.length).toBe(1);
  await expect(page).toHaveURL(/\/product\/30$/);
  await page.reload();
  await expect(page.getByRole("link",{name:"Сагс (2)"})).toBeVisible();
  await expect(page.getByRole("button",{name:"Хадгалснаас хасах"})).toBeVisible();
});

test("guest import failure preserves sign-in and the guest basket for retry", async ({page}) => {
  await page.goto("/product/18");
  await page.getByText("Сагсанд нэмэх").click();
  // Inject the failure only after the initial guest write has committed.
  await expect(page.getByRole("link",{name:"Сагс (1)"})).toBeVisible();
  await page.evaluate(() => {
    const put = IDBObjectStore.prototype.put;
    IDBObjectStore.prototype.put = function(value,key) {
      if (key === "reflex:demo:basket:") throw new DOMException("Quota","QuotaExceededError");
      return put.call(this,value,key);
    };
  });
  await page.getByRole("link",{name:"Профайл"}).click();
  await signIn(page);
  await expect(page.getByRole("alert")).toContainText("Зочны сагсыг");
  expect((await storedBasket(page)).cart).toHaveLength(1);
  expect(await storedBasket(page,true)).toBeUndefined();
  await expect(page.getByLabel("Нэр",{exact:true})).toBeVisible();
  await page.reload();
  await expect(page.getByRole("link",{name:"Сагс (1)"})).toBeVisible();
});

test("a sale ending on a parked checkout updates the line and the amount due together", async ({page}) => {
  await page.clock.install({time:new Date(2026,11,20,23,59,30)});
  await page.goto("/product/30");
  await page.getByRole("button",{name:"M",exact:true}).click();
  await page.getByText("Сагсанд нэмэх").click();
  await page.getByRole("link",{name:"Сагс (1)"}).click();
  await page.getByText("Худалдан авах").click();
  await signIn(page);
  await page.getByRole("button",{name:"Дэлгүүрээс авах"}).click();
  const total = page.getByText("Нийт",{exact:true}).locator("..");
  await expect(total).toContainText("224,000₮");
  await page.clock.fastForward(45_000);
  await expect(total).toContainText("280,000₮");
  await expect(page.locator(".purchase-line")).toContainText("280,000₮");
});

test("a stale address editor cannot drop an address added in another tab", async ({page,context}) => {
  await page.goto("/account");
  await signIn(page);
  await page.getByRole("link",{name:"Хаяг",exact:true}).click();
  await page.getByText("Хаяг нэмэх").click();
  const second = await context.newPage();
  await second.goto("/account?tab=addresses");
  await second.getByText("Хаяг нэмэх").click();
  for (const [index,editor] of [page,second].entries()) {
    await editor.getByLabel("Дүүрэг").selectOption({index:1});
    await editor.getByLabel("Хороо").selectOption({index:1});
    await editor.getByLabel("Байр, гудамж").fill("Жишээ " + index);
    await editor.getByLabel("Тоот").fill("8");
    await editor.getByText("Хаяг хадгалах").click();
    if (!index) await expect(editor.getByText(/Жишээ 0/)).toBeVisible();
  }
  await expect(second.getByRole("alert")).toContainText("Хаяг өөрчлөгдсөн");
  await second.getByText("Хаяг хадгалах").click();
  await expect(second.getByText(/Жишээ 0/)).toBeVisible();
  await expect(second.getByText(/Жишээ 1/)).toBeVisible();
});

test("an open cart invoice must be paid or cancelled before another one can be created", async ({page}) => {
  await page.goto("/product/18");
  await page.getByText("Сагсанд нэмэх").click();
  async function checkout(login = false) {
    await page.getByRole("link",{name:"Сагс (1)"}).click();
    await page.getByText("Худалдан авах").click();
    if (login) await signIn(page);
    await page.getByRole("button",{name:"Дэлгүүрээс авах"}).click();
  }
  await checkout(true);
  await page.getByText("QPay-аар төлөх").click();
  await expect(page.getByText("Туршилтаар төлөх")).toBeVisible();
  const receipt = page.url();
  await checkout();
  await page.getByText("QPay-аар төлөх").click();
  await expect(page.getByText("Өмнөх захиалгыг харах")).toBeVisible();
  expect(await page.evaluate(() =>
    JSON.parse(localStorage.getItem("reflex.demo.v1." + localStorage.getItem("reflex.demo.v1"))!).orders.length)).toBe(1);
  await page.getByText("Өмнөх захиалгыг харах").click();
  await expect(page).toHaveURL(receipt);
  await page.getByText("Туршилтаар төлөх").click();
  await expect(page.getByRole("link",{name:"Сагс (0)"})).toBeVisible();
});

test("a browser blocking storage can still browse as a guest", async ({page}) => {
  await page.addInitScript(() => {
    Storage.prototype.getItem = () => { throw new DOMException("Blocked","SecurityError"); };
  });
  await page.goto("/shop");
  await expect(page.getByRole("article").first()).toBeVisible();
  await page.goto("/product/18");
  await expect(page.getByText("Сагсанд нэмэх")).toBeEnabled();
});

test("a deleted address keeps its draft until the shopper explicitly creates a new one", async ({page}) => {
  await page.goto("/account?tab=addresses");
  await signIn(page);
  await page.getByText("Хаяг нэмэх").click();
  await page.getByLabel("Дүүрэг").selectOption({index:1});
  await page.getByLabel("Хороо").selectOption({index:1});
  await page.getByLabel("Байр, гудамж").fill("Анхны хаяг");
  await page.getByLabel("Тоот").fill("8");
  await page.getByText("Хаяг хадгалах").click();
  await page.getByRole("button",{name:"Засах",exact:true}).click();
  await page.getByLabel("Байр, гудамж").fill("Шинэ байр");
  const previous = await page.evaluate(() => {
    const key = "reflex.demo.v1." + localStorage.getItem("reflex.demo.v1");
    const account = JSON.parse(localStorage.getItem(key)!);
    const id = account.profile.addresses.pop().id;
    localStorage.setItem(key,JSON.stringify(account));
    return id;
  });
  await page.getByText("Хаяг хадгалах").click();
  await expect(page.getByText(/Энэ хаяг устсан/)).toBeVisible();
  await expect(page.getByLabel("Байр, гудамж")).toHaveValue("Шинэ байр");
  await expect(page.getByText("Хаяг хадгалах")).toHaveCount(0);
  await page.getByText("Шинэ хаяг болгон хадгалах").click();
  await expect(page.getByText(/Шинэ байр/)).toBeVisible();
  const saved = await page.evaluate(() =>
    JSON.parse(localStorage.getItem("reflex.demo.v1." + localStorage.getItem("reflex.demo.v1"))!).profile.addresses);
  expect(saved).toHaveLength(1);
  expect(saved[0].id).not.toBe(previous);
});

test("legacy favorites migrate with the first addition and update the other tab", async ({page,context}) => {
  await page.goto("/");
  await page.evaluate(() => localStorage.setItem("reflex:demo:basket:",JSON.stringify({cart:[],favorites:["18"]})));
  const other = await context.newPage();
  await other.goto("/product/18");
  await expect(other.getByRole("button",{name:"Хадгалснаас хасах"})).toBeVisible();
  await page.goto("/product/18");
  await page.getByText("Сагсанд нэмэх").click();
  await expect(other.getByRole("link",{name:"Сагс (1)"})).toBeVisible();
  expect((await storedBasket(other)).favorites).toEqual(["18"]);
  expect(await page.evaluate(() => localStorage.getItem("reflex:demo:basket:"))).toBeNull();
});

test("a transient read failure keeps the last visible basket", async ({page}) => {
  await page.goto("/product/18");
  await page.getByText("Сагсанд нэмэх").click();
  await expect(page.getByRole("link",{name:"Сагс (1)"})).toBeVisible();
  await page.evaluate(() => {
    const get = IDBObjectStore.prototype.get;
    IDBObjectStore.prototype.get = function() {
      IDBObjectStore.prototype.get = get;
      throw new DOMException("Read failed","UnknownError");
    };
    window.dispatchEvent(new Event("focus"));
  });
  await expect(page.getByRole("status")).toHaveText("Сагсыг ачаалж чадсангүй.");
  await expect(page.getByRole("link",{name:"Сагс (1)"})).toBeVisible();
  expect((await storedBasket(page)).cart).toHaveLength(1);
});

test("two stale tabs retain both cart and favorite additions", async ({page,context}) => {
  const second = await context.newPage();
  for (const tab of [page,second]) {
    // Hold each tab at its initial view of the basket.
    await tab.addInitScript(() => Object.defineProperty(window,"BroadcastChannel",{value:undefined}));
  }
  await Promise.all([page.goto("/product/18"),second.goto("/product/30")]);
  await second.getByRole("button",{name:"M",exact:true}).click();
  await Promise.all([page,second].map(async tab => {
    await tab.getByRole("button",{name:"Хадгалах",exact:true}).click();
    await tab.getByText("Сагсанд нэмэх").click();
  }));
  await expect.poll(async () => {
    const saved = await storedBasket(page);
    return [saved?.cart.length,saved?.favorites.length];
  }).toEqual([2,2]);
  await page.goto("/cart");
  await expect(page.locator(".purchase-line")).toHaveCount(2);
});

async function loseInvoiceResponse(page:Page) {
  // The demo commits the order before the browser receives the reply.
  await page.evaluate(() => {
    const write = Storage.prototype.setItem;
    Storage.prototype.setItem = function(key,value) {
      write.call(this,key,value);
      if (key.startsWith("reflex.demo.v1.") && JSON.parse(value).orders?.length) {
        Storage.prototype.setItem = write;
        throw Error("Lost invoice response");
      }
    };
  });
  await page.getByText("QPay-аар төлөх").click();
  await expect(page.getByText("Lost invoice response")).toBeVisible();
}

async function startBasketPickup(page:Page, login = false) {
  await page.goto("/product/18");
  await page.getByText("Сагсанд нэмэх").click();
  await page.getByRole("link",{name:"Сагс (1)"}).click();
  await page.getByText("Худалдан авах").click();
  if (login) await signIn(page);
  await page.getByRole("button",{name:"Дэлгүүрээс авах"}).click();
}

test("an exact retry after removal recovers the original invoice and preserves the new unit",async ({page}) => {
  await startBasketPickup(page,true);
  await loseInvoiceResponse(page);
  await page.goto("/cart");
  await page.getByLabel("Устгах").click();
  await expect(page.getByText("Сагс хоосон байна")).toBeVisible();
  await startBasketPickup(page);
  await page.getByText("QPay-аар төлөх").click();
  await page.getByText("Туршилтаар төлөх").click();
  await expect(page.getByText("Захиалгын явц")).toBeVisible();
  await expect(page.getByRole("link",{name:"Сагс (1)"})).toBeVisible();
  await page.goto("/orders");
  await expect(page.locator(".purchase-row")).toHaveCount(1);
});

test("manual receipt recovery retires the key before an identical repeat purchase", async ({page}) => {
  await startBasketPickup(page,true);
  await loseInvoiceResponse(page);
  await page.goto("/orders");
  await page.locator(".purchase-row").first().click();
  const first = page.url();
  await page.getByText("Туршилтаар төлөх").click();
  await page.getByText("Төлсөн барааг сагснаас хасах").click();
  await expect(page.getByRole("link",{name:"Сагс (0)"})).toBeVisible();
  await startBasketPickup(page);
  await page.getByText("QPay-аар төлөх").click();
  await expect(page).toHaveURL(/\/orders\//);
  expect(page.url()).not.toBe(first);
  await expect(page.getByText("Туршилтаар төлөх")).toBeVisible();
  await page.goto("/orders");
  await expect(page.locator(".purchase-row")).toHaveCount(2);
});

test("retrying the original Buy Now page after payment elsewhere returns the paid order",async ({page,context}) => {
  await page.setViewportSize({width:390,height:844});
  await page.goto("/product/18");
  await page.getByRole("button",{name:"Дэлгүүрээс авах"}).click();
  await signIn(page);
  await loseInvoiceResponse(page);
  const other = await context.newPage();
  await other.goto("/orders");
  await other.locator(".purchase-row").first().click();
  await other.getByText("Туршилтаар төлөх").click();
  await expect(other.getByText("Захиалгын явц")).toBeVisible();
  await page.reload();
  await page.getByText("QPay-аар төлөх").click();
  await expect(page).toHaveURL(other.url());
  await expect(page.getByText("Захиалгын явц")).toBeVisible();
  await page.goto("/orders");
  await expect(page.locator(".purchase-row")).toHaveCount(1);
});

test("a paid direct order with a lost response does not capture the next purchase",async ({page}) => {
  await page.setViewportSize({width:390,height:844});
  async function pickup() {
    await page.goto("/product/18");
    await page.getByRole("button",{name:"Дэлгүүрээс авах"}).click();
  }
  await pickup();
  await signIn(page);
  await loseInvoiceResponse(page);
  await page.goto("/orders");
  await page.locator(".purchase-row").first().click();
  await page.getByText("Туршилтаар төлөх").click();
  await expect(page.getByText("Захиалгын явц")).toBeVisible();
  const first = page.url();
  await pickup();
  await page.getByText("QPay-аар төлөх").click();
  await expect(page.getByText("Туршилтаар төлөх")).toBeVisible();
  expect(page.url()).not.toBe(first);
  await page.goto("/orders");
  await expect(page.locator(".purchase-row")).toHaveCount(2);
});

test("Buy Now protects an open basket invoice and a failed match can be retried",async ({page}) => {
  await page.goto("/product/18");
  await page.getByText("Сагсанд нэмэх").click();
  await page.getByRole("link",{name:"Сагс (1)"}).click();
  await page.getByText("Худалдан авах").click();
  await signIn(page);
  await page.getByRole("button",{name:"Дэлгүүрээс авах"}).click();
  await loseInvoiceResponse(page);
  const attempt = (await storedBasket(page,true)).submitting;
  await page.setViewportSize({width:390,height:844});
  await page.goto("/product/18");
  await page.getByRole("button",{name:"Дэлгүүрээс авах"}).click();
  await page.getByText("QPay-аар төлөх").click();
  await expect(page.getByText("Өмнөх захиалгыг харах")).toBeVisible();
  expect((await storedBasket(page,true)).submitting).toEqual(attempt);
  const orders = await page.evaluate(() =>
    JSON.parse(localStorage.getItem("reflex.demo.v1." + localStorage.getItem("reflex.demo.v1"))!).orders);
  expect(orders).toHaveLength(1);
  expect(orders[0].paymentStatus).toBe("awaiting_payment");
  await page.getByText("Өмнөх захиалгыг харах").click();
  await expect(page.getByText("Туршилтаар төлөх")).toBeVisible();
  // Make only the demo's attempt index unavailable, leaving the order readable.
  const attempts = await page.evaluate(() => {
    const key = "reflex.demo.v1." + localStorage.getItem("reflex.demo.v1");
    const record = JSON.parse(localStorage.getItem(key)!);
    localStorage.setItem(key,JSON.stringify({...record,attempts:null}));
    return record.attempts;
  });
  await page.getByText("Туршилтаар төлөх").click();
  await expect(page.getByText("Сагсны захиалгыг шалгаж чадсангүй.")).toBeVisible();
  await page.evaluate(attempts => {
    const key = "reflex.demo.v1." + localStorage.getItem("reflex.demo.v1");
    const record = JSON.parse(localStorage.getItem(key)!);
    localStorage.setItem(key,JSON.stringify({...record,attempts}));
  },attempts);
  await page.getByText("Сагсыг дахин шалгах").click();
  await page.getByText("Төлсөн барааг сагснаас хасах").click();
  await expect(page.getByRole("link",{name:"Сагс (0)"})).toBeVisible();
});

test("a quick add can commit once without closing a later dialog",async ({page}) => {
  await page.goto("/");
  await page.getByRole("button",{name:"Ноосон малгай нэмэх"}).click();
  // Keep an IndexedDB transaction alive while the user closes and reopens the sheet.
  await page.evaluate(() => new Promise<void>(resolve => {
    const request = indexedDB.open("reflex-web-baskets");
    request.onsuccess = () => {
      const db = request.result;
      const tx = db.transaction("baskets","readwrite");
      let hold = true;
      window.addEventListener("release-basket",() => { hold = false; },{once:true});
      const read = () => {
        tx.objectStore("baskets").get("hold").onsuccess = () => { if (hold) read(); else db.close(); };
      };
      read();
      resolve();
    };
  }));
  const dialog = page.getByRole("dialog");
  const button = dialog.getByText("Сагсанд нэмэх");
  await button.evaluate(node => { if (node instanceof HTMLButtonElement) { node.click(); node.click(); } });
  await expect(button).toBeDisabled();
  await dialog.getByLabel("Хаах").click();
  await page.getByRole("button",{name:"Shell хүрэм нэмэх"}).click();
  await page.evaluate(() => window.dispatchEvent(new Event("release-basket")));
  await expect.poll(async () => (await storedBasket(page))?.cart[0]?.quantity).toBe(1);
  await expect(dialog).toContainText("Shell хүрэм");
});

test("a competing tab cannot displace an in-flight checkout",async ({page,context}) => {
  await page.goto("/product/18");
  await page.getByText("Сагсанд нэмэх").click();
  await page.getByRole("link",{name:"Сагс (1)"}).click();
  await page.getByText("Худалдан авах").click();
  await signIn(page);
  await page.getByRole("button",{name:"Дэлгүүрээс авах"}).click();
  const second = await context.newPage();
  await second.goto("/checkout?delivery=pickup");
  await expect(second.getByText("QPay-аар төлөх")).toBeEnabled();
  // Hold the first tab's transaction at its final basket commit.
  await page.evaluate(() => {
    const put = IDBObjectStore.prototype.put;
    IDBObjectStore.prototype.put = function(value,key) {
      const result = put.call(this,value,key);
      if (value?.pending?.length) {
        IDBObjectStore.prototype.put = put;
        document.body.dataset.attaching = "yes";
        let hold = true;
        window.addEventListener("release-receipt",() => { hold = false; },{once:true});
        const read = () => {
          this.get("hold").onsuccess = () => { if (hold) read(); };
        };
        read();
      }
      return result;
    };
  });
  await page.getByText("QPay-аар төлөх").click();
  await expect(page.locator("body")).toHaveAttribute("data-attaching","yes");
  try {
    await second.getByText("QPay-аар төлөх").click();
    await expect(second.getByText("Төлбөрийн хүсэлтийг шалгаж байна. Түр хүлээнэ үү.")).toBeVisible();
  } finally {
    await page.evaluate(() => window.dispatchEvent(new Event("release-receipt")));
  }
  await expect(page.getByText("Туршилтаар төлөх")).toBeVisible();
  expect((await storedBasket(page,true)).pending).toHaveLength(1);
  await second.goto("/orders");
  await expect(second.locator(".purchase-row")).toHaveCount(1);
});

test("an unseen basket order blocks a second invoice until the original payment is reconciled",async ({page}) => {
  await page.goto("/product/18");
  await page.getByText("Сагсанд нэмэх").click();
  await page.getByRole("link",{name:"Сагс (1)"}).click();
  await page.getByText("Худалдан авах").click();
  await signIn(page);
  await page.getByRole("button",{name:"Дэлгүүрээс авах"}).click();
  await loseInvoiceResponse(page);
  // Delay visibility of the first order until the second checkout is refused.
  const original = await page.evaluate(() => {
    const key = "reflex.demo.v1." + localStorage.getItem("reflex.demo.v1");
    const account = JSON.parse(localStorage.getItem(key)!);
    localStorage.setItem(key,JSON.stringify({...account,orders:[],attempts:[]}));
    return account;
  });
  await page.goto("/product/18");
  await page.getByText("Сагсанд нэмэх").click();
  await page.getByRole("link",{name:"Сагс (2)"}).click();
  await page.getByText("Худалдан авах").click();
  await page.getByRole("button",{name:"Дэлгүүрээс авах"}).click();
  await page.getByText("QPay-аар төлөх").click();
  await expect(page.getByRole("alert")).toContainText("Өмнөх захиалгаа шалгана уу");
  await expect(page.getByRole("link",{name:"Захиалгуудыг харах"})).toHaveAttribute("href","/orders");
  expect(await page.evaluate(() => {
    const key = "reflex.demo.v1." + localStorage.getItem("reflex.demo.v1");
    return JSON.parse(localStorage.getItem(key)!).orders.length;
  })).toBe(0);
  await page.evaluate(account => {
    localStorage.setItem("reflex.demo.v1." + account.profile.id,JSON.stringify(account));
  },original);
  await page.getByRole("link",{name:"Захиалгуудыг харах"}).click();
  await page.locator(".purchase-row").first().click();
  await page.getByText("Туршилтаар төлөх").click();
  await page.getByText("Төлсөн барааг сагснаас хасах").click();
  await expect(page.getByRole("link",{name:"Сагс (1)"})).toBeVisible();
  await page.reload();
  await expect(page.getByRole("link",{name:"Сагс (1)"})).toBeVisible();
  await expect(page.getByText("Төлсөн барааг сагснаас хасах")).toHaveCount(0);
});

async function interruptedReservation(page:Page) {
  await startBasketPickup(page,true);
  await loseInvoiceResponse(page);
  const attempt = (await storedBasket(page,true)).submitting;
  await page.evaluate(() => {
    const key = "reflex.demo.v1." + localStorage.getItem("reflex.demo.v1");
    const account = JSON.parse(localStorage.getItem(key)!);
    const order = account.orders[0];
    order.paymentStatus = "pending";
    order.paymentSession.status = "pending";
    order.paymentSession.invoiceId = null;
    localStorage.setItem(key,JSON.stringify(account));
  });
  return attempt;
}

test("removing and re-adding an item links a changed checkout to its unfinished order",async ({page}) => {
  await interruptedReservation(page);
  await page.goto("/cart");
  await page.getByLabel("Устгах").click();
  await expect(page.getByText("Сагс хоосон байна")).toBeVisible();
  await startBasketPickup(page);
  await page.getByLabel("Захиалгын тайлбар").fill("changed");
  await page.getByText("QPay-аар төлөх").click();
  await expect(page.getByRole("alert")).toContainText("Энэ бараа өмнөх захиалгад байгаа");
  const orders = await page.evaluate(() => {
    const key = "reflex.demo.v1." + localStorage.getItem("reflex.demo.v1");
    return JSON.parse(localStorage.getItem(key)!).orders;
  });
  expect(orders).toHaveLength(1);
  await expect(page.getByText("Өмнөх захиалгыг харах")).toHaveAttribute("href","/orders/" + orders[0].id);
});

test("Buy Now for an unrelated item is not blocked by a saved order without a QPay invoice",async ({page}) => {
  const attempt = await interruptedReservation(page);
  await page.setViewportSize({width:390,height:844});
  await page.goto("/product/30");
  await page.getByRole("button",{name:"M",exact:true}).click();
  await page.getByRole("button",{name:"Дэлгүүрээс авах"}).click();
  await page.getByText("QPay-аар төлөх").click();
  await expect(page.getByText("Туршилтаар төлөх")).toBeVisible();
  expect((await storedBasket(page,true)).submitting).toEqual(attempt);
});

test("phone search understands English, Mongolian and mixed descriptions", async ({page}) => {
  await page.setViewportSize({width:390,height:844});
  await page.goto("/search");
  const field = page.getByRole("searchbox");
  const items = page.getByRole("article");
  await field.fill("black leather jacket");
  await expect(items).toHaveCount(1);
  await expect(items).toContainText("Савхин хүрэм");
  await field.fill("har savihn hurem");
  await expect(items).toHaveCount(1);
  await expect(items).toContainText("Савхин хүрэм");
  await field.fill("сул футболк");
  await expect(items).toHaveCount(1);
  await expect(items).toContainText("Oversize футболк");
  await field.fill("хар t-shirt");
  await expect(items).toContainText("Oversize футболк");
  await field.fill("red t-shirt");
  await expect(page.getByText("Илэрц олдсонгүй")).toBeVisible();
});
